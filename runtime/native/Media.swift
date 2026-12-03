import Foundation
import AVFoundation
import CoreImage
import AppKit

let outputLock = NSLock()
func emit(_ obj: [String:Any]) {
    guard let data=try? JSONSerialization.data(withJSONObject:obj) else{return}
    outputLock.lock();FileHandle.standardOutput.write(data);FileHandle.standardOutput.write(Data([10]));outputLock.unlock()
}
final class Channel {
    let id:String
    let player=AVPlayer()
    var output:AVPlayerItemVideoOutput?
    var loop=false
    var video=false
    var ready=false
    var ended: NSObjectProtocol?
    var lastTime:Double = -1
    var lastStatus:Double = 0
    let context=CIContext(options:[.cacheIntermediates:false])
    init(_ id:String){self.id=id}
    func load(_ path:String, video:Bool){
        if let observer=ended{NotificationCenter.default.removeObserver(observer)}
        player.pause();ready=false;lastTime = -1;self.video=video
        let item=AVPlayerItem(url:URL(fileURLWithPath:path))
        if video {let o=AVPlayerItemVideoOutput(pixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA]);item.add(o);output=o}else{output=nil}
        player.replaceCurrentItem(with:item)
        ended=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main){[weak self]_ in
            guard let self else{return}
            if self.loop {self.player.seek(to:.zero);self.player.play()}else{self.player.pause();emit(["id":self.id,"event":"ended"])}
        }
    }
    func tick(_ now:Double){
        guard let item=player.currentItem else{return}
        if item.status == .failed {if !ready{ready=true;emit(["id":id,"event":"error","error":item.error?.localizedDescription ?? "Media decode failed"])};return}
        if !ready && item.status == .readyToPlay {ready=true;emit(["id":id,"event":"loadeddata","duration":item.duration.seconds.isFinite ? item.duration.seconds : 0])}
        let t=player.currentTime();let seconds=t.seconds.isFinite ? t.seconds:0
        if now-lastStatus>0.25 {lastStatus=now;emit(["id":id,"event":"timeupdate","time":seconds,"duration":item.duration.seconds.isFinite ? item.duration.seconds:0,"paused":player.rate==0])}
        guard video,ready,abs(seconds-lastTime)>0.01,let output,output.hasNewPixelBuffer(forItemTime:t),let pb=output.copyPixelBuffer(forItemTime:t,itemTimeForDisplay:nil) else{return}
        lastTime=seconds
        var image=CIImage(cvPixelBuffer:pb)
        let scale=min(1,1280/image.extent.width)
        image=image.transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        let space=CGColorSpaceCreateDeviceRGB()
        if let jpeg=context.jpegRepresentation(of:image,colorSpace:space,options:[kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption:0.72]) {
            emit(["id":id,"event":"frame","data":jpeg.base64EncodedString(),"width":Int(image.extent.width),"height":Int(image.extent.height),"time":seconds])
        }
    }
    deinit{player.pause();if let ended{NotificationCenter.default.removeObserver(ended)}}
}
var channels=[String:Channel]()
func handle(_ command:[String:Any]){
    guard let id=command["id"] as? String,let op=command["op"] as? String else{return}
    if op=="dispose"{channels[id]=nil;return}
    let c=channels[id] ?? Channel(id);channels[id]=c
    switch op {
    case "load":if let path=command["path"] as? String {c.load(path,video:command["video"] as? Bool ?? false)}
    case "play":c.player.play();emit(["id":id,"event":"play"])
    case "pause":c.player.pause();emit(["id":id,"event":"pause"])
    case "seek":let time=max(0,command["value"] as? Double ?? 0);c.player.seek(to:CMTime(seconds:time,preferredTimescale:600));emit(["id":id,"event":"seeked","time":time])
    case "volume":c.player.volume=Float(max(0,min(1,command["value"] as? Double ?? 1)))
    case "muted":c.player.isMuted=command["value"] as? Bool ?? true
    case "loop":c.loop=command["value"] as? Bool ?? false
    default:break
    }
}
let ticker=Timer(timeInterval:1.0/30.0,repeats:true){_ in autoreleasepool{let t=ProcessInfo.processInfo.systemUptime;for channel in channels.values{channel.tick(t)}}}
RunLoop.main.add(ticker,forMode:.common)
DispatchQueue.global(qos:.userInitiated).async {
    while let line=readLine(){guard let data=line.data(using:.utf8),let cmd=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else{continue};DispatchQueue.main.async{handle(cmd)}}
    exit(0)
}
RunLoop.main.run()
