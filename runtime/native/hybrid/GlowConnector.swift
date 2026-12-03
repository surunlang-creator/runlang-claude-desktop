import AppKit
import ApplicationServices
import Foundation

@MainActor
final class GlowConnector:NSObject {
    var onNotice:(()->Void)?
    var onStatus:((String)->Void)?
    private(set) var status="流光准备中"
    private(set) var busy=false
    private var task:Process?
    private var poll:Timer?
    private var deadline=Date.distantPast
    private var removing=false
    private var generation=0
    private var checking=false
    private var requestedDebugger=false
    private let official=URL(fileURLWithPath:"/Applications/Claude.app")
    private func publish(_ text:String){guard status != text else{return};status=text;onStatus?(text)}
    func stop(){generation+=1;poll?.invalidate();poll=nil;task?.terminationHandler=nil;if task?.isRunning==true{task?.terminate()};task=nil;busy=false;checking=false}
    func attach(){start(false)}
    func remove(){start(true)}
    private func start(_ remove:Bool){
        guard !busy else{return};guard ["/usr/local/bin/node","/opt/homebrew/bin/node"].contains(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{publish("流光需要Node.js；原生开场照常播放");return};generation+=1;busy=true;removing=remove;requestedDebugger=false;deadline=Date().addingTimeInterval(120)
        publish("正在连接官方 Claude…")
        if NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").isEmpty{NSWorkspace.shared.openApplication(at:official,configuration:NSWorkspace.OpenConfiguration()){_,_ in}}
        let timer=Timer(timeInterval:0.5,target:self,selector:#selector(tick),userInfo:nil,repeats:true);RunLoop.main.add(timer,forMode:.common);poll=timer
    }
    private func attr(_ e:AXUIElement,_ key:String)->CFTypeRef?{var value:CFTypeRef?;return AXUIElementCopyAttributeValue(e,key as CFString,&value) == .success ? value:nil}
    private func children(_ e:AXUIElement)->[AXUIElement]{attr(e,kAXChildrenAttribute) as? [AXUIElement] ?? []}
    private func enableDebugger()->Bool{
        guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first else{return false}
        let ax=AXUIElementCreateApplication(app.processIdentifier);guard let raw=attr(ax,kAXMenuBarAttribute) else{return false};let menu=unsafeBitCast(raw,to:AXUIElement.self)
        for group in children(menu) where ["Developer","开发者"].contains(attr(group,kAXTitleAttribute) as? String ?? "") {
            for submenu in children(group){for row in children(submenu){guard (attr(row,kAXTitleAttribute) as? String ?? "").hasPrefix("Enable Main Process Debugger") else{continue}
                // Called only after a refused loopback connection. Clear a stale checkmark,
                // then let the next timer iteration turn the official switch on.
                let checked = !(attr(row,"AXMenuItemMarkChar") as? String ?? "").isEmpty
                let result=AXUIElementPerformAction(row,kAXPressAction as CFString) == .success
                return checked ? false:result
            }}
        };return false
    }
    private func dismissNotice(){
        guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:"com.anthropic.claudefordesktop").first else{return}
        let ax=AXUIElementCreateApplication(app.processIdentifier)
        func walk(_ e:AXUIElement,_ depth:Int)->[AXUIElement]{if depth>5{return[]};return[e]+children(e).flatMap{walk($0,depth+1)}}
        for w in attr(ax,kAXWindowsAttribute) as? [AXUIElement] ?? [] {let all=walk(w,0);guard all.contains(where:{(attr($0,kAXValueAttribute) as? String ?? "").contains("Inspector session is active")}) else{continue};if let button=all.first(where:{attr($0,kAXRoleAttribute) as? String=="AXButton" && ["OK","好"].contains(attr($0,kAXTitleAttribute) as? String ?? "")}){onNotice?();AXUIElementPerformAction(button,kAXPressAction as CFString)}}
    }
    @objc private func tick(){
        guard busy,!checking else{return};if Date()>deadline{finish("流光尚未连接：请检查官方开发者入口或辅助功能授权");return}
        checking=true;let run=generation
        var request=URLRequest(url:URL(string:"http://127.0.0.1:6665/json/list")!);request.timeoutInterval=0.5
        URLSession.shared.dataTask(with:request){[weak self] data,response,error in
            DispatchQueue.main.async{guard let self,self.generation==run,self.busy else{return};self.checking=false
                if error==nil,(response as? HTTPURLResponse)?.statusCode==200,data != nil {
                    self.poll?.invalidate();self.poll=nil;self.dismissNotice()
                    for delay in [0.25,0.75,1.5]{DispatchQueue.main.asyncAfter(deadline:.now()+delay){[weak self] in guard let self,self.generation==run else{return};self.dismissNotice()}}
                    self.runBridge(run);return
                }
                if !AXIsProcessTrusted(){self.publish("流光待授权：请允许 Claude桌面 的辅助功能权限");return}
                if !self.requestedDebugger,let e=error as NSError?,e.domain==NSURLErrorDomain,e.code==NSURLErrorCannotConnectToHost {self.requestedDebugger=self.enableDebugger()}
            }
        }.resume()
    }
    private func runBridge(_ run:Int){
        guard let node=["/usr/local/bin/node","/opt/homebrew/bin/node"].first(where:{FileManager.default.isExecutableFile(atPath:$0)}),let resources=Bundle.main.resourceURL else{finish("流光需要 Node.js 22+；原生动画不受影响");return}
        let p=Process(),pipe=Pipe();p.executableURL=URL(fileURLWithPath:node);p.arguments=[resources.appendingPathComponent("runtime/src/launcher.mjs").path]+(removing ? ["--remove"]:[]);p.standardOutput=pipe;p.standardError=pipe;task=p
        publish(removing ? "正在移除页面外观…":"正在加载 Claude桌面设置与流光…")
        p.terminationHandler={ [weak self] process in let data=pipe.fileHandleForReading.readDataToEndOfFile();let message=String(data:data,encoding:.utf8) ?? "";DispatchQueue.main.async{guard let self,self.generation==run else{return};let log=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/ClaudeBailiPlugin.log");try? (Date().description+"\n"+message).write(to:log,atomically:true,encoding:.utf8);self.finish(process.terminationStatus==0 ? (self.removing ? "已移除页面外观，接口已关闭":"流光已加载，接口已关闭") : "流光接入未完成；原生动画仍可使用")}}
        do{try p.run()}catch{finish("流光启动失败：\(error.localizedDescription)")}
    }
    private func finish(_ message:String){poll?.invalidate();poll=nil;busy=false;task=nil;checking=false;publish(message)}
    func access(){let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary;_ = AXIsProcessTrustedWithOptions(options)}
}
