// Player and window tracking adapted from the local Baili native background project.
import AppKit
import AVFoundation

struct HostWindow: Equatable {
    let number: Int
    let frame: NSRect

    static func frontWindow(for pid: pid_t) -> HostWindow? {
        guard let mainScreen = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 360, rect.height >= 260 else { continue }
            let frame = NSRect(x: rect.minX, y: mainScreen.frame.maxY - rect.maxY,
                               width: rect.width, height: rect.height)
            return HostWindow(number: number, frame: frame)
        }
        return nil
    }
}

@MainActor
final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class IntroShieldView:NSView {
    var onBlockedClick:(()->Void)?
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    override func mouseDown(with event:NSEvent){onBlockedClick?()}
    override func mouseUp(with event:NSEvent){}
    override func rightMouseDown(with event:NSEvent){onBlockedClick?()}
    override func rightMouseUp(with event:NSEvent){}
    override func otherMouseDown(with event:NSEvent){onBlockedClick?()}
    override func scrollWheel(with event:NSEvent){}
}

@MainActor
private final class SkipButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class Overlay: NSObject {
    enum Clip: String { case startup, wallpaper }

    private let player = AVQueuePlayer()
    private let film = AVPlayerLayer()
    private let subtitleView=SubtitleView(frame:.zero)
    private var subtitleObserver:Any?
    private var subtitleConfig=ClaudeSettings()
    private var subtitleIndex:Int?
    private(set) var currentSubtitle=""
    private(set) var audioTrackCount=0
    private var holding=false
    private var handoffHost:HostWindow?
    private var loadTask: Task<Void, Never>?
    private let skipButton=SkipButton(title:"跳过动画",target:nil,action:nil)
    private(set) var blockedClickCount=0
    private(set) var skipActivationCount=0
    private let window = PassivePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: true)
    private var looper: AVPlayerLooper?
    private var singleItem: AVPlayerItem?
    private var requestedPlayback = false
    private var showSkip = false
    private var lastHost: HostWindow?
    private(set) var expectedDuration:Double=0
    private var completed=false
    var onFinish: (() -> Void)?
    var onSkip: (() -> Void)?
    var onPresented: (() -> Void)?
    var onFailure: (() -> Void)?

    override init() {
        super.init()
        configure(window, title: "Claude 动画画面", clickThrough: true)
        window.level = .normal
        let view = IntroShieldView()
        view.onBlockedClick = {[weak self] in self?.blockedClickCount += 1}
        view.setAccessibilityElement(true);view.setAccessibilityRole(.group);view.setAccessibilityLabel("开场动画画面");view.setAccessibilityIdentifier("claude-intro-surface")
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        view.layer?.cornerRadius = 11
        window.contentView = view
        film.player = player
        film.videoGravity = .resizeAspectFill
        film.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        film.zPosition=0
        view.layer?.addSublayer(film)
        subtitleView.autoresizingMask=[.width,.height];view.addSubview(subtitleView);subtitleView.layer?.zPosition=10
        subtitleObserver=player.addPeriodicTimeObserver(forInterval:CMTime(seconds:1.0/30,preferredTimescale:600),queue:.main){[weak self] time in
            MainActor.assumeIsolated{self?.updateSubtitle(at:time.seconds)}
        }

        skipButton.target=self;skipButton.action=#selector(skipClicked)
        skipButton.bezelStyle = .rounded;skipButton.controlSize = .large
        skipButton.font = .systemFont(ofSize:14,weight:.semibold)
        skipButton.setAccessibilityLabel("跳过动画，进入Claude桌面")
        skipButton.setAccessibilityIdentifier("claude-intro-skip")
        skipButton.toolTip="结束当前开场动画并进入Claude"
        skipButton.wantsLayer=true;skipButton.layer?.zPosition=20
        skipButton.isHidden=true;view.addSubview(skipButton)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(finished(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        center.addObserver(self, selector: #selector(failed(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: nil)
    }

    private func configure(_ panel: NSPanel, title: String, clickThrough: Bool) {
        panel.title = title
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.isExcludedFromWindowsMenu = true
        panel.ignoresMouseEvents = clickThrough
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    func load(_ url: URL, clip: Clip, opacity: Double, volume: Float, sound: Bool) {
        clearMedia()
        showSkip = clip == .startup
        skipButton.isHidden = !showSkip
        window.ignoresMouseEvents = !showSkip
        window.level = showSkip ? .floating : .normal
        window.alphaValue = opacity
        player.volume = volume
        player.isMuted = !sound || volume == 0
        loadTask = Task { [weak self] in
            do {
                let original = AVURLAsset(url: url)
                let asset: AVAsset
                if clip == .startup {
                    asset = original
                } else {
                    guard let track = try await original.loadTracks(withMediaType: .video).first else { throw SharedMedia.MediaError.invalid }
                    let composition = AVMutableComposition()
                    guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw SharedMedia.MediaError.invalid }
                    let range = try await track.load(.timeRange)
                    try video.insertTimeRange(range, of: track, at: .zero)
                    video.preferredTransform = try await track.load(.preferredTransform)
                    asset = composition
                }
                let duration=try await asset.load(.duration)
                let audioTracks=try await original.loadTracks(withMediaType:.audio)
                guard !Task.isCancelled, let self else { return }
                self.expectedDuration=duration.seconds.isFinite ? duration.seconds:0
                self.audioTrackCount=audioTracks.count
                self.film.player = self.player
                let item = AVPlayerItem(asset: asset)
                if clip == .wallpaper {
                    self.player.actionAtItemEnd = .advance
                    self.looper = AVPlayerLooper(player: self.player, templateItem: item)
                } else {
                    self.player.actionAtItemEnd = .pause
                    #if BAILI_TEST_TARGET
                    item.forwardPlaybackEndTime = CMTime(seconds: 2, preferredTimescale: 600)
                    #endif
                    self.singleItem = item
                    self.player.insert(item, after: nil)
                }
                self.requestedPlayback = false
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("Claude 动画: media load failed %@", error.localizedDescription)
                self?.onFailure?()
            }
        }
    }

    func setSubtitles(_ config:ClaudeSettings){subtitleConfig=config;subtitleIndex=nil;updateSubtitle(at:playbackSeconds)}
    private func updateSubtitle(at time:Double){
        if holding{return}
        guard showSkip,subtitleConfig.showSubtitles,let index=subtitleConfig.subtitles.firstIndex(where:{$0.opacity(at:time,fade:subtitleConfig.subtitleFadeSeconds)>0}) else{subtitleView.label.alphaValue=0;currentSubtitle="";return}
        let cue=subtitleConfig.subtitles[index]
        if subtitleIndex != index {subtitleIndex=index;subtitleView.widthRatio=subtitleConfig.subtitleWidthRatio;subtitleView.setText(cue.text)}
        currentSubtitle=cue.text;subtitleView.label.alphaValue=cue.opacity(at:time,fade:subtitleConfig.subtitleFadeSeconds)
    }
    var subtitleOpacity:Double {Double(subtitleView.label.alphaValue)}
    var audioMuted:Bool {player.isMuted}
    var audioVolume:Float {player.volume}
    func setIntroVolume(_ value:Double){guard showSkip,!holding else{return};player.volume=Float(max(0,min(1,value)));player.isMuted=value<=0}
    func holdForHandoff(){
        holding=true;handoffHost=lastHost;player.pause();requestedPlayback=true;showSkip=false;skipButton.isHidden=true;window.ignoresMouseEvents=false
        subtitleView.setText("正在进入 Claude…");subtitleView.label.alphaValue=1
        window.level=NSWindow.Level(rawValue:NSWindow.Level.modalPanel.rawValue+1)
        if let host=lastHost{window.order(.above,relativeTo:host.number)}
    }
    func setOpacity(_ opacity: Double) { window.alphaValue = opacity }

    var coverLevel:Int {window.level.rawValue}
    func isAboveAllWindows(of pid:pid_t)->Bool {
        guard window.isVisible,let entries=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],let mine=entries.firstIndex(where:{($0[kCGWindowNumber as String] as? NSNumber)?.intValue==window.windowNumber}),let other=entries.firstIndex(where:{($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==pid}) else{return false};return mine<other
    }
    var hasReachedEnd:Bool {expectedDuration>0 && playbackSeconds.isFinite && playbackSeconds>=expectedDuration-0.25}
    var isAboveHost:Bool {
        guard window.isVisible,let host=lastHost,let entries=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]],
              let mine=entries.firstIndex(where:{($0[kCGWindowNumber as String] as? NSNumber)?.intValue==window.windowNumber}),
              let other=entries.firstIndex(where:{($0[kCGWindowNumber as String] as? NSNumber)?.intValue==host.number}) else{return false}
        return mine<other
    }
    var skipButtonVisible:Bool {window.isVisible && !skipButton.isHidden}
    var isDisplayingVideo: Bool { window.isVisible }
    var playbackSeconds: Double { player.currentTime().seconds }
    var canClickThrough: Bool { window.ignoresMouseEvents }
    var loopItemCount: Int { looper?.loopCount ?? 0 }

    var failedToDecode: Bool { player.currentItem?.status == .failed || looper?.status == .failed }

    func follow(_ requested: HostWindow) {
        let host=holding ? (handoffHost ?? requested):requested
        if lastHost != host {
            window.setFrame(host.frame, display: false)
            film.frame = window.contentView?.bounds ?? .zero
            subtitleView.frame=window.contentView?.bounds ?? .zero
            let size=window.contentView?.bounds.size ?? .zero
            skipButton.frame=NSRect(x:max(12,size.width-148),y:max(12,size.height-56),width:132,height:40)
        }
        if !requestedPlayback && player.currentItem != nil && !holding {
            requestedPlayback = true
            player.play()
        }
        guard film.isReadyForDisplay else { return }
        // A fixed startup level plus an embedded button avoids two windows fighting
        // for order. Never repeatedly raise a click-through movie over an active editor.
        if !window.isVisible || lastHost?.number != host.number {
            if showSkip || holding {window.orderFrontRegardless()}
            else {window.order(.above,relativeTo:host.number)}
            onPresented?()
        }
        lastHost = host
    }

    func suspend() {
        player.pause()
        requestedPlayback = false
        window.orderOut(nil)
        lastHost = nil
    }

    func clearMedia() {
        loadTask?.cancel()
        loadTask = nil
        suspend()
        holding=false;handoffHost=nil;showSkip=false;skipButton.isHidden=true;window.ignoresMouseEvents=true;window.level = .normal
        subtitleIndex=nil;currentSubtitle="";subtitleView.label.alphaValue=0
        expectedDuration=0
        completed=false
        looper?.disableLooping()
        looper = nil
        singleItem = nil
        player.removeAllItems()
        film.player = nil
    }

    func shutdown(){clearMedia();if let token=subtitleObserver{player.removeTimeObserver(token);subtitleObserver=nil};NotificationCenter.default.removeObserver(self)}

    @objc private func skipClicked() {
        guard showSkip,!holding,!completed else{return}
        completed=true;skipActivationCount+=1;player.pause();onSkip?()
    }

    @objc private func finished(_ notification: Notification) {
        guard let item = notification.object as? AVPlayerItem else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.singleItem === item, !self.completed else { return }
            guard self.hasReachedEnd else {self.player.play();return}
            self.completed=true
            self.onFinish?()
        }
    }

    @objc private func failed(_ notification: Notification) {
        guard let item = notification.object as? AVPlayerItem else { return }
        DispatchQueue.main.async { [weak self] in
            guard self?.player.currentItem === item else { return }
            self?.onFailure?()
        }
    }
}
