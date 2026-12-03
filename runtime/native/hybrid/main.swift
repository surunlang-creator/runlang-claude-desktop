import AppKit
import AVFoundation
import UniformTypeIdentifiers
import ApplicationServices
import Darwin

private let claudeID = "com.anthropic.claudefordesktop"

@MainActor
private final class ClaudeCompanion: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let workspace = NSWorkspace.shared
    private let library = SharedMedia()
    private let overlay = Overlay()
    private let glow = GlowConnector()
    private var handoffPending=false
    private var handoffDeadline=Date.distantPast
    private var deferredGlow=false
    private var deferredGlowForce=false
    private var glowStatus = "流光准备中"
    private var nextHeartbeatCheck = Date.distantPast
    private var pageBackgroundReady = false
    private var pageGlowReady = false
    private var nextGlowRetry = Date.distantPast
    private var nextStateWrite = Date.distantPast
    private var settings = ClaudeSettings.load()
    private var statusItem: NSStatusItem?
    private var host: NSRunningApplication?
    private var timer: Timer?
    private var pending: Overlay.Clip?
    private var active: Overlay.Clip?
    private var usingBuiltIn = false
    private var readyDeadline: Date?
    private var logFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ClaudeStreamlight.log")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {try settings.save()}catch{log("字幕与音量配置保存失败：\(error.localizedDescription)")}
        overlay.setSubtitles(settings)
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(externalSettings),name:NSNotification.Name("local.claude-baili.settings-changed"),object:nil)
        glow.onNotice = {[weak self] in guard let self,let host=self.host else{return};self.log("接入提示遮挡验证：\(self.handoffPending && self.overlay.isAboveAllWindows(of:host.processIdentifier))，交接层级 \(self.overlay.coverLevel)")}
        glow.onStatus = { [weak self] text in self?.glowStatus=text; self?.log(text) }
        DistributedNotificationCenter.default().addObserver(self, selector:#selector(externalReplay), name:NSNotification.Name("local.claude-baili.replay"), object:nil)
        DistributedNotificationCenter.default().addObserver(self, selector:#selector(externalReopen), name:NSNotification.Name("local.claude-baili.reopen"), object:nil)
        overlay.onFinish = { [weak self] in self?.finishIntro(skipped:false) }
        overlay.onSkip = { [weak self] in self?.finishIntro(skipped:true) }
        overlay.onFailure = { [weak self] in self?.recover() }
        overlay.onPresented = { [weak self] in
            guard let self, let active = self.active else { return }
            self.readyDeadline = nil
            self.log("已显示 \(active == .startup ? "开场" : "循环背景")，PID \(self.host?.processIdentifier ?? 0)")
        }
        let events = workspace.notificationCenter
        events.addObserver(self, selector: #selector(launched(_:)), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        events.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        events.addObserver(self, selector: #selector(terminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let title = "runlang · Claude桌面"
        item.button?.image = NSImage(systemSymbolName: "sparkles.tv", accessibilityDescription: title)
            ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: title)
        if let u=Bundle.main.url(forResource:"ClaudeDesktop",withExtension:"png"),let icon=NSImage(contentsOf:u){icon.size=NSSize(width:18,height:18);icon.isTemplate=false;item.button?.image=icon}
        item.button?.toolTip = title
        item.button?.setAccessibilityLabel(title)
        let menu = NSMenu(title: title)
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: claudeID).first {
            bind(app, cold: (settings.playIntro || CommandLine.arguments.contains("--replay")) && !CommandLine.arguments.contains("--background"))
        }
        log("2.3.2 开场单窗口交互，菜单栏已就绪")
        openClaude()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if settings.playIntro && active != .startup && pending != .startup { replay() } else { openClaude() }
        requestGlow()
        return false
    }

    private func claude(from note: Notification) -> NSRunningApplication? {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == claudeID else { return nil }
        return app
    }

    @objc private func launched(_ note: Notification) {
        guard let app = claude(from: note) else { return }
        bind(app, cold: true)
    }

    @objc private func activated(_ note: Notification) {
        if let app = claude(from: note), app.processIdentifier != host?.processIdentifier {
            let recent = app.launchDate.map { Date().timeIntervalSince($0) < 4 } ?? false
            bind(app, cold: recent)
        }
        tick()
    }

    @objc private func terminated(_ note: Notification) {
        guard let app = claude(from: note), app.processIdentifier == host?.processIdentifier else { return }
        reset()
    }

    private func bind(_ app: NSRunningApplication, cold: Bool) {
        guard app.processIdentifier != host?.processIdentifier else { return }
        reset()
        host = app
        pageBackgroundReady=false
        let boundPID=app.processIdentifier
        DispatchQueue.main.asyncAfter(deadline:.now()+1){[weak self] in guard let self,self.host?.processIdentifier==boundPID else{return};self.requestGlow()}
        pending = cold && settings.playIntro ? .startup : (settings.loopBackground ? .wallpaper : nil)
        let watcher = Timer(timeInterval: 0.15, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(watcher, forMode: .common)
        timer = watcher
        log("发现 Claude \(cold ? "冷启动" : "已在运行")，PID \(app.processIdentifier)")
        tick()
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        host = nil
        handoffPending=false
        pageGlowReady=false;pageBackgroundReady=false;deferredGlow=false;deferredGlowForce=false
        nextHeartbeatCheck = .distantPast;nextGlowRetry = .distantPast
        active = nil
        pending = nil
        readyDeadline = nil
        overlay.clearMedia()
        glow.stop()
    }

    @objc private func tick() {
        guard let host else { return }
        if host.isTerminated { reset(); return }
        let front=workspace.frontmostApplication?.processIdentifier
        let ownInteraction=(active == .startup || pending == .startup || handoffPending) && front == ProcessInfo.processInfo.processIdentifier
        guard !host.isHidden, (front == host.processIdentifier || ownInteraction),
              let target = HostWindow.frontWindow(for: host.processIdentifier) else {
            readyDeadline = nil
            overlay.suspend()
            return
        }
        if let next = pending {
            pending = nil
            load(next)
        }
        guard active != nil else { return }
        updateBridgeState()
        if handoffPending {
            if (pageGlowReady && !glow.busy && pageBackgroundReady) || Date()>=handoffDeadline || !AXIsProcessTrusted() {
                handoffPending=false;log("开场交接完成，进入页面");showBackground()
            }else{overlay.follow(target)}
            return
        }
        if active == .wallpaper && pageBackgroundReady { readyDeadline=nil; overlay.suspend(); return }
        if overlay.failedToDecode || readyDeadline.map({ Date() >= $0 }) == true { recover(); return }
        if !overlay.isDisplayingVideo && readyDeadline == nil { readyDeadline = Date().addingTimeInterval(12) }
        overlay.follow(target)
    }

    private func updateBridgeState() {
        let now=Date(), folder=ClaudeSettings.file.deletingLastPathComponent()
        if now>=nextHeartbeatCheck {
            nextHeartbeatCheck=now.addingTimeInterval(0.5)
            let data=try? Data(contentsOf:folder.appendingPathComponent("glow-state.json"))
            let state=data.flatMap{try? JSONSerialization.jsonObject(with:$0) as? [String:Any]}
            let at=(state?["at"] as? Double ?? 0)/1000
            let fresh=(state?["pid"] as? NSNumber)?.int32Value == host?.processIdentifier && now.timeIntervalSince1970-at<4
            pageGlowReady=fresh && state?["version"] as? String == "2.3.1" && (state?["bridgeActive"] as? Bool == true || state?["mounted"] as? Bool == true)
            if pageGlowReady && !glow.busy {glowStatus="Claude桌面外观已加载"}
            pageBackgroundReady=pageGlowReady && (state?["backgroundReady"] as? Bool == true || state?["backgroundVisible"] as? Bool == false)
            if active != .startup && pending != .startup && !pageGlowReady && !glow.busy && AXIsProcessTrusted() && now>=nextGlowRetry {nextGlowRetry=now.addingTimeInterval(15);requestGlow()}
        }
        if now>=nextStateWrite {
            nextStateWrite=now.addingTimeInterval(0.5)
            let state:[String:Any]=["version":"2.3.2","helperPID":ProcessInfo.processInfo.processIdentifier,"hostPID":host?.processIdentifier ?? 0,"clip":handoffPending ? "handoff" : (active == .startup ? "startup" : "wallpaper"),"seconds":overlay.playbackSeconds.isFinite ? overlay.playbackSeconds:0,"nativeVisible":overlay.isDisplayingVideo,"clickThrough":overlay.canClickThrough,"skipVisible":overlay.skipButtonVisible,"blockedClicks":overlay.blockedClickCount,"skipActivations":overlay.skipActivationCount,"aboveHost":overlay.isAboveHost,"coverLevel":overlay.coverLevel,"duration":overlay.expectedDuration,"subtitle":overlay.currentSubtitle,"subtitleOpacity":overlay.subtitleOpacity,"audioMuted":overlay.audioMuted,"audioVolume":overlay.audioVolume,"audioTrackCount":overlay.audioTrackCount,"pageBackgroundReady":pageBackgroundReady,"glowStatus":glowStatus,"accessibility":AXIsProcessTrusted(),"introEnabled":settings.playIntro,"loopEnabled":settings.loopBackground]
            if let data=try? JSONSerialization.data(withJSONObject:state){try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true);try? data.write(to:folder.appendingPathComponent("companion-state.json"),options:.atomic)}
        }
    }
    @objc private func externalReplay(){ replay() }
    @objc private func externalReopen(){ if settings.playIntro && active != .startup && pending != .startup {replay()} else {openClaude()};requestGlow() }
    @objc private func attachGlow(){requestGlow(force:true)}
    @objc private func grantGlow(){glow.access();requestGlow()}
    @objc private func removeGlow(){glow.remove()}
    func applicationWillTerminate(_ note:Notification){reset();overlay.shutdown();DistributedNotificationCenter.default().removeObserver(self);workspace.notificationCenter.removeObserver(self)}

    private func requestGlow(force:Bool=false){
        guard let host,!host.isTerminated else {openClaude();return}
        if (active == .startup && !handoffPending) || pending == .startup {deferredGlow=true;deferredGlowForce=deferredGlowForce||force;return}
        let shouldForce=force||deferredGlowForce;deferredGlow=false;deferredGlowForce=false
        if !shouldForce && pageGlowReady{return}
        glow.attach()
    }
    private func finishIntro(skipped:Bool){
        guard active == .startup,!handoffPending else{return}
        if !skipped && !overlay.hasReachedEnd {log("忽略提前结束通知，播放到 \(overlay.playbackSeconds)/\(overlay.expectedDuration) 秒");return}
        log("开场\(skipped ? "由用户跳过" : "完整结束")：\(overlay.playbackSeconds)/\(overlay.expectedDuration) 秒")
        if !pageGlowReady && AXIsProcessTrusted() {
            handoffPending=true;handoffDeadline=Date().addingTimeInterval(8);overlay.holdForHandoff();requestGlow(force:true)
        }else{showBackground()}
        if workspace.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {openClaude()}
    }

    private func load(_ clip: Overlay.Clip, builtIn: Bool = false) {
        let role: MediaRole = clip == .startup ? .intro : .loop
        let custom = builtIn ? nil : library.url(settings[role], for: role)
        guard let media = custom ?? Bundle.main.url(forResource: role.rawValue, withExtension: "mp4") else {
            active = nil
            overlay.clearMedia()
            return
        }
        active = clip
        usingBuiltIn = custom == nil
        readyDeadline = nil
        let volume = clip == .startup ? min(1, max(0, settings.introVolume)) : 0
        overlay.setSubtitles(settings)
        overlay.load(media, clip: clip, opacity: clip == .startup ? 1 : min(1, max(0, settings.residualAlpha)),
                     volume: Float(volume), sound: volume > 0)
    }

    private func recover() {
        guard let active else { return }
        log("动画解码或首帧等待失败 \(active.rawValue)")
        if !usingBuiltIn { load(active, builtIn: true) }
        else if active == .startup { showBackground() }
        else { self.active = nil; readyDeadline = nil; overlay.clearMedia() }
    }

    private func showBackground() {
        pending = nil
        if settings.loopBackground { load(.wallpaper) }
        else { active = nil; readyDeadline = nil; overlay.clearMedia() }
        requestGlow(force:deferredGlowForce)
    }

    private func change(_ update: (inout ClaudeSettings) -> Void) {
        var next = settings
        update(&next)
        do { try next.save(); settings = next }
        catch { showError(error); return }
        overlay.setSubtitles(settings);overlay.setIntroVolume(settings.introVolume)
        if active == .wallpaper && settings.loopBackground {
            overlay.setOpacity(settings.residualAlpha)
        }
    }

    @objc private func openClaude() {
        guard let url = host?.bundleURL ?? workspace.urlForApplication(withBundleIdentifier: claudeID) else {
            let alert = NSAlert()
            alert.messageText = "找不到 Claude Desktop"
            alert.runModal()
            return
        }
        host?.unhide()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        workspace.openApplication(at: url, configuration: configuration) { _, error in
            if let error { DispatchQueue.main.async { self.showError(error) } }
        }
    }

    @objc private func replay() {
        guard host != nil else { return }
        pending = .startup
        openClaude()
        tick()
    }

    @objc private func externalSettings(){settings=ClaudeSettings.load();overlay.setSubtitles(settings);overlay.setIntroVolume(settings.introVolume)}
    @objc private func toggleSubtitles(){change{$0.showSubtitles.toggle()}}
    @objc private func toggleIntro() { change { $0.playIntro.toggle() } }
    @objc private func toggleLoop() {
        change { $0.loopBackground.toggle() }
        if host != nil && active != .startup && pending != .startup { showBackground() }
    }
    @objc private func setOpacity(_ item: NSMenuItem) {
        change { $0.residualAlpha = Double(item.tag) / 100 }
    }
    @objc private func setVolume(_ item: NSMenuItem) {
        change { $0.introVolume = Double(item.tag) / 100 }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showError(_ error: Error) {
        NSApp.activate(ignoringOtherApps: true)
        NSAlert(error: error).runModal()
    }

    private func log(_ message: String) {
        let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(message)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: logFile) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: logFile, options: .atomic)
        }
    }

    @discardableResult
    private func add(_ title: String, to menu: NSMenu, action: Selector, state: Bool = false, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = state ? .on : .off
        item.isEnabled = enabled
        menu.addItem(item)
        return item
    }

    private func add(_ submenu: NSMenu, to menu: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let stateRow=NSMenuItem(title:glowStatus,action:nil,keyEquivalent:"");stateRow.isEnabled=false;menu.addItem(stateRow)
        add("加载 / 修复流光外观",to:menu,action:#selector(attachGlow))
        add("授权自动加载流光…",to:menu,action:#selector(grantGlow))
        add("移除页面流光",to:menu,action:#selector(removeGlow))
        menu.addItem(.separator())
        add("打开 Claude", to: menu, action: #selector(openClaude))
        add("播放一次开场动画", to: menu, action: #selector(replay), enabled: host != nil)
        menu.addItem(.separator())
        add("显示开场字幕",to:menu,action:#selector(toggleSubtitles),state:settings.showSubtitles)
        add("冷启动播放开场", to: menu, action: #selector(toggleIntro), state: settings.playIntro)
        add("显示循环背景", to: menu, action: #selector(toggleLoop), state: settings.loopBackground)
        let opacity = NSMenu(title: "背景不透明度")
        for percent in [10, 15, 20, 22, 25, 30, 40] {
            add("\(percent)%", to: opacity, action: #selector(setOpacity),
                state: Int((settings.residualAlpha * 100).rounded()) == percent).tag = percent
        }
        add(opacity, to: menu)
        let volume = NSMenu(title: "下次开场音量")
        for percent in [0, 25, 50, 75, 100] {
            add("\(percent)%", to: volume, action: #selector(setVolume),
                state: Int((settings.introVolume * 100).rounded()) == percent).tag = percent
        }
        add(volume, to: menu)
        let media = NSMenu(title: "共用视频素材库")
        for role in MediaRole.allCases { add(choices(for: role, codex: false), to: media) }
        if FileManager.default.fileExists(atPath: SharedMedia.codexApp.path) {
            let codex = NSMenu(title: "Codex 原图标 · 下次冷启动")
            for role in MediaRole.allCases { add(choices(for: role, codex: true), to: codex) }
            add(codex, to: media)
        }
        add("在访达中打开素材库", to: media, action: #selector(revealMedia))
        add(media, to: menu)
        menu.addItem(.separator())
        add("退出 Claude 动画监听", to: menu, action: #selector(quit))
    }

    private func choices(for role: MediaRole, codex: Bool) -> NSMenu {
        let menu = NSMenu(title: role.title)
        let current = codex ? library.codexSelection(role) ?? "baili" : settings[role] ?? ""
        let builtIns: [(String, String)] = codex
            ? [("白璃 · 原版", "baili"), ("淡紫龙娘", "wynneceles")] : [("Claude 原有视频", "")]
        for (label, value) in builtIns + library.files(role).map({ (SharedMedia.label($0), $0) }) {
            let row = add(label, to: menu, action: #selector(choose(_:)), state: current == value)
            row.representedObject = [role.rawValue, codex ? "codex" : "claude", value]
        }
        menu.addItem(.separator())
        add("导入视频…", to: menu, action: #selector(importVideo(_:))).representedObject = role.rawValue
        return menu
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let values = sender.representedObject as? [String], values.count == 3,
              let role = MediaRole(rawValue: values[0]) else { return }
        if values[1] == "codex" {
            do { try library.selectCodex(values[2], for: role) }
            catch { showError(error) }
            return
        }
        change { $0[role] = values[2].isEmpty ? nil : values[2] }
        if role == .loop && host != nil && active != .startup && pending != .startup { showBackground() }
    }

    @objc private func importVideo(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let role = MediaRole(rawValue: value) else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, UTType(filenameExtension: "m4v") ?? .movie]
        picker.prompt = "导入共用素材"
        NSApp.activate(ignoringOtherApps: true)
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { _ = try library.add(url, as: role) }
        catch { showError(error) }
    }

    @objc private func revealMedia() {
        do {
            try FileManager.default.createDirectory(at: library.root, withIntermediateDirectories: true)
            workspace.open(library.root)
        } catch { showError(error) }
    }
}

@MainActor
private func run() {
    let arguments = CommandLine.arguments
    if arguments.contains("--verify-package") {
        let paths = MediaRole.allCases.compactMap { Bundle.main.url(forResource: $0.rawValue, withExtension: "mp4") }
        for path in paths {
            let asset = AVURLAsset(url: path)
            guard asset.isPlayable, !asset.tracks(withMediaType: .video).isEmpty, asset.duration.seconds > 0 else { exit(2) }
            print("\(path.lastPathComponent) \(asset.duration.seconds)s")
        }
        guard paths.count == 2 else { exit(2) }
        print("Claude companion media verified")
        return
    }
    if arguments.contains("--check-accessibility") {print(AXIsProcessTrusted() ? "trusted" : "not-trusted");return}
    if arguments.contains("--request-accessibility") {let o=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary;print(AXIsProcessTrustedWithOptions(o));return}
    for (flag,kind) in [("--intro-sound","sound"),("--intro-subtitles","subtitles")] {
        if let at=arguments.firstIndex(of:flag),at+1<arguments.count,["on","off"].contains(arguments[at+1]) {
            var settings=ClaudeSettings.load();if kind=="sound"{settings.introVolume=arguments[at+1]=="on" ? 1:0}else{settings.showSubtitles=arguments[at+1]=="on"}
            do{try settings.save();DistributedNotificationCenter.default().postNotificationName(NSNotification.Name("local.claude-baili.settings-changed"),object:nil,userInfo:nil,deliverImmediately:true)}catch{fputs("Configuration update failed\n",stderr);exit(2)};return
        }
    }
    if arguments.contains("--replay"),NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "").contains(where:{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier}) {DistributedNotificationCenter.default().postNotificationName(NSNotification.Name("local.claude-baili.replay"),object:nil,userInfo:nil,deliverImmediately:true);return}
    let lockDir=ClaudeSettings.file.deletingLastPathComponent();try? FileManager.default.createDirectory(at:lockDir,withIntermediateDirectories:true)
    let fd=open(lockDir.appendingPathComponent("companion.lock").path,O_CREAT|O_RDWR,S_IRUSR|S_IWUSR)
    guard fd>=0,flock(fd,LOCK_EX|LOCK_NB)==0 else {DistributedNotificationCenter.default().postNotificationName(NSNotification.Name("local.claude-baili.reopen"),object:nil,userInfo:nil,deliverImmediately:true);return}
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = ClaudeCompanion()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

MainActor.assumeIsolated { run() }
