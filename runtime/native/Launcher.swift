import AppKit
import ApplicationServices
import Foundation

@main
struct Entry {
 static func main(){let app=NSApplication.shared;let delegate=Companion();app.delegate=delegate;app.setActivationPolicy(.accessory);app.run();withExtendedLifetime(delegate){}}
}
final class Companion:NSObject,NSApplicationDelegate {
 var item:NSStatusItem!
 var task:Process?
 var busy=false
 var poll:Timer?
 var deadline=Date.distantPast
 var removing=false
 var status="准备挂载"
 let official=URL(fileURLWithPath:"/Applications/Claude.app")
 func applicationDidFinishLaunching(_ note:Notification){
  item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength);item.button?.title="✦ Claude";refresh()
  NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(hostStarted(_:)),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
  attach()
 }
 func applicationShouldHandleReopen(_ app:NSApplication,hasVisibleWindows:Bool)->Bool{attach();return false}
 @objc func hostStarted(_ note:Notification){guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,app.bundleIdentifier=="com.anthropic.claudefordesktop" else{return};DispatchQueue.main.asyncAfter(deadline:.now()+3){self.attach()}}
 func refresh(){let menu=NSMenu();let row=NSMenuItem(title:status,action:nil,keyEquivalent:"");row.isEnabled=false;menu.addItem(row);menu.addItem(.separator());for(title,action)in [("挂载 / 重新挂载",#selector(attach)),("移除当前外观",#selector(remove)),("打开 Claude",#selector(openClaude)),("自动挂载权限…",#selector(access)),("使用说明",#selector(help)),("退出伴随启动器",#selector(quit))]{let m=NSMenuItem(title:title,action:action,keyEquivalent:"");m.target=self;menu.addItem(m)};item.menu=menu;item.button?.toolTip=status}
 @objc func openClaude(){NSWorkspace.shared.openApplication(at:official,configuration:NSWorkspace.OpenConfiguration()){_,_ in}}
 func attr(_ el:AXUIElement,_ key:String)->CFTypeRef?{var v:CFTypeRef?;return AXUIElementCopyAttributeValue(el,key as CFString,&v) == .success ? v:nil}
 func children(_ el:AXUIElement)->[AXUIElement]{attr(el,kAXChildrenAttribute) as? [AXUIElement] ?? []}
 func enableOfficialDebugger()->Bool{
  guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first else{return false}
  let ax=AXUIElementCreateApplication(app.processIdentifier)
  guard let raw=attr(ax,kAXMenuBarAttribute) else{return false}
  let menu=unsafeBitCast(raw,to:AXUIElement.self)
  for group in children(menu){let title=attr(group,kAXTitleAttribute) as? String ?? "";if title != "Developer" && title != "开发者"{continue}
   for submenu in children(group){for entry in children(submenu){let name=attr(entry,kAXTitleAttribute) as? String ?? "";if name.hasPrefix("Enable Main Process Debugger"){
     let checked=(attr(entry,"AXMenuItemMarkChar") as? String ?? "").isEmpty == false
     if checked{return true};return AXUIElementPerformAction(entry,kAXPressAction as CFString) == .success
   }}}
  };return false
 }
 func dismissNotice(){guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first else{return};let ax=AXUIElementCreateApplication(app.processIdentifier);let windows=attr(ax,kAXWindowsAttribute) as? [AXUIElement] ?? [];func walk(_ e:AXUIElement,_ d:Int)->[AXUIElement]{if d>5{return[]};return[e]+children(e).flatMap{walk($0,d+1)}};for w in windows{let all=walk(w,0);guard all.contains(where:{(attr($0,kAXValueAttribute) as? String ?? "").contains("Inspector session is active")}) else{continue};if let b=all.first(where:{(attr($0,kAXRoleAttribute) as? String)=="AXButton" && ["OK","好"].contains(attr($0,kAXTitleAttribute) as? String ?? "")}){AXUIElementPerformAction(b,kAXPressAction as CFString)}}}
 @objc func attach(){start(false)}
 @objc func remove(){start(true)}
 func start(_ remove:Bool){guard !busy else{return};removing=remove;busy=true;status="正在连接官方 Claude…";refresh();let running=NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first
  if running==nil{openClaude()};deadline=Date().addingTimeInterval(120);var attempted=false
  poll=Timer.scheduledTimer(withTimeInterval:0.5,repeats:true){[weak self]_ in guard let self else{return};if Date()>self.deadline{self.finish("未连接：请在 Claude 的 Developer 菜单开启主进程调试器后重试");return}
   if !attempted && NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first != nil {attempted=true;let auto=self.enableOfficialDebugger();if !auto{self.status="等待官方接口：Developer → Enable Main Process Debugger";self.refresh()}}
   self.checkPort()
  }
 }
 var checking=false
 func checkPort(){guard !checking else{return};checking=true;var request=URLRequest(url:URL(string:"http://127.0.0.1:6665/json/list")!);request.timeoutInterval=0.35;URLSession.shared.dataTask(with:request){data,response,error in DispatchQueue.main.async{self.checking=false;guard self.busy,error==nil,(response as? HTTPURLResponse)?.statusCode==200,data != nil else{return};self.poll?.invalidate();self.poll=nil;self.dismissNotice();self.runBridge()}}.resume()}
 func runBridge(){let candidates=["/usr/local/bin/node","/opt/homebrew/bin/node"];guard let node=candidates.first(where:{FileManager.default.isExecutableFile(atPath:$0)}),let resources=Bundle.main.resourceURL else{finish("需要 Node.js 22+（与参考插件相同）");return};let p=Process();p.executableURL=URL(fileURLWithPath:node);p.arguments=[resources.appendingPathComponent("runtime/src/launcher.mjs").path]+(removing ? ["--remove"]:[]);let out=Pipe();p.standardOutput=out;p.standardError=out;task=p;status=removing ? "正在移除外观…":"正在挂载流光与媒体…";refresh();p.terminationHandler={proc in let data=out.fileHandleForReading.readDataToEndOfFile();let message=String(data:data,encoding:.utf8) ?? "";DispatchQueue.main.async{self.writeLog(message);self.finish(proc.terminationStatus==0 ? (self.removing ? "已移除外观，调试接口已关闭":"已挂载，调试接口已关闭") : "挂载失败：请查看使用说明和日志")}};do{try p.run()}catch{finish("启动失败：\(error.localizedDescription)")}}
 func writeLog(_ text:String){let url=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ClaudeBailiPlugin.log");try? (Date().description+"\n"+text).write(to:url,atomically:true,encoding:.utf8)}
 func finish(_ text:String){poll?.invalidate();poll=nil;busy=false;task=nil;status=text;refresh()}
 @objc func access(){let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary;_ = AXIsProcessTrustedWithOptions(options);let alert=NSAlert();alert.messageText="自动挂载权限";alert.informativeText="辅助功能权限只用于点击 Claude 官方 Developer 菜单的调试开关。也可不授权，每次手动选择 Enable Main Process Debugger；插件随后自动连接，挂载完成就关闭接口。";alert.runModal()}
 @objc func help(){if let url=Bundle.main.resourceURL?.appendingPathComponent("使用说明.txt"){NSWorkspace.shared.open(url)}}
 @objc func quit(){NSApplication.shared.terminate(nil)}
 func applicationWillTerminate(_ note:Notification){poll?.invalidate();NSWorkspace.shared.notificationCenter.removeObserver(self)}
}
