import Foundation

struct IntroSubtitle:Codable,Equatable {
    var text:String
    var start:Double
    var end:Double
    func opacity(at time:Double,fade:Double)->Double {
        guard time.isFinite,start.isFinite,end.isFinite,end>start,time>=start,time<=end else{return 0}
        let f=max(0.001,fade)
        return max(0,min(1,(time-start)/f,(end-time)/f))
    }
}
struct ClaudeSettings:Codable {
    var playIntro=true
    var loopBackground=true
    var residualAlpha=0.25
    var introVolume=1.0
    var intro:String?
    var loop:String?
    var showSubtitles=true
    var subtitleFadeSeconds=0.5
    var subtitleWidthRatio=0.6
    var subtitles=[IntroSubtitle(text:"Under the moonlight... the blade awakens.",start:4.087,end:7.189),IntroSubtitle(text:"I am Claude. Ask me anything.",start:8.281,end:11.3)]
    init(){}
    init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self);let defaults=Self()
        func get<T:Decodable>(_ key:CodingKeys,_ fallback:T)->T{(try? c.decode(T.self,forKey:key)) ?? fallback}
        playIntro=get(.playIntro,defaults.playIntro);loopBackground=get(.loopBackground,defaults.loopBackground)
        residualAlpha=max(0,min(1,get(.residualAlpha,defaults.residualAlpha)));introVolume=max(0,min(1,get(.introVolume,defaults.introVolume)))
        intro=try? c.decodeIfPresent(String.self,forKey:.intro);loop=try? c.decodeIfPresent(String.self,forKey:.loop)
        showSubtitles=get(.showSubtitles,defaults.showSubtitles);subtitleFadeSeconds=max(0.001,get(.subtitleFadeSeconds,defaults.subtitleFadeSeconds));subtitleWidthRatio=max(0.2,min(0.95,get(.subtitleWidthRatio,defaults.subtitleWidthRatio)))
        subtitles=get(.subtitles,defaults.subtitles).filter{$0.start.isFinite && $0.end.isFinite && $0.end>$0.start && !$0.text.isEmpty}
    }
    static var directory:URL {FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/ClaudeBootAnimation")}
    static var file:URL {directory.appendingPathComponent("streamlight.json")}
    static func merged(in directory:URL)->[String:Any]{
        var merged=[String:Any]()
        for name in ["config.json","streamlight.json"] {
            guard let data=try? Data(contentsOf:directory.appendingPathComponent(name)),let values=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else{continue}
            merged.merge(values){_,new in new}
        }
        return merged
    }
    static func load(from directory:URL=Self.directory)->Self {
        guard let data=try? JSONSerialization.data(withJSONObject:merged(in:directory)),let s=try? JSONDecoder().decode(Self.self,from:data) else{return Self()};return s
    }
    func save(to directory:URL=Self.directory)throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        var merged=Self.merged(in:directory)
        let known=try JSONSerialization.jsonObject(with:JSONEncoder().encode(self)) as! [String:Any]
        merged.merge(known){_,new in new}
        if intro==nil{merged["intro"]=NSNull()};if loop==nil{merged["loop"]=NSNull()}
        try JSONSerialization.data(withJSONObject:merged,options:[.prettyPrinted,.sortedKeys]).write(to:directory.appendingPathComponent("streamlight.json"),options:.atomic)
    }
    subscript(_ role:MediaRole)->String?{get{role == .intro ? intro:loop}set{if role == .intro{intro=newValue}else{loop=newValue}}}
}
