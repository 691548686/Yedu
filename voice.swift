import Cocoa
import AVFoundation

final class Narrator:NSObject,AVSpeechSynthesizerDelegate {
    weak var owner:Reader?
    lazy var synth:AVSpeechSynthesizer = {
        let engine=AVSpeechSynthesizer()
        engine.delegate=self
        return engine
    }()
    var active:AVSpeechUtterance?
    var span=NSRange(),limit:Int?,waiting=false,paused=false
    var volume:Float=1
    var sleep:Timer?
    let menu=NSMenu()
    let play=NSMenuItem()
    var running:Bool{active != nil || waiting}
    func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance:AVSpeechUtterance){
        DispatchQueue.main.async{[weak self] in
            guard let self,self.active === utterance else{return}
            self.active=nil
            self.owner?.speakFrom(NSMaxRange(self.span))
        }
    }
    func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didCancel utterance:AVSpeechUtterance){
        DispatchQueue.main.async{[weak self] in
            if self?.active === utterance {self?.owner?.endVoice()}
        }
    }
}
extension Reader {
    func installVoice(){
        voice.owner=self
        menu.insertItem(withTitle:"系统朗读",action:nil,keyEquivalent:"",at:10).submenu=voice.menu
        let m=voice.menu
        voice.play.title="开始朗读    ⌘R";voice.play.target=self;voice.play.action = #selector(toggleVoice)
        m.addItem(voice.play)
        m.addItem(withTitle:"停止朗读",action:#selector(endVoice),keyEquivalent:"").target=self
        m.addItem(.separator())
        func choices(_ title:String,_ key:String,_ entries:[(String,String)],_ initial:String){
            let sub=NSMenu()
            m.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu=sub
            let selected=prefs.string(forKey:key) ?? initial
            for (name,value) in entries {
                let item=sub.addItem(withTitle:name,action:#selector(voiceOption(_:)),keyEquivalent:"")
                item.target=self;item.representedObject=[key,value];item.state=selected==value ? .on:.off
            }
        }
        let voices=AVSpeechSynthesisVoice.speechVoices().filter{$0.language.hasPrefix("zh")}
        choices("声音","voiceID",[("普通话 · 自动","")]+voices.map{($0.name+" · "+$0.language,$0.identifier)},"")
        choices("语速","voiceRate",[("慢","0.38"),("正常","0.5"),("快","0.57"),("更快","0.65")],"0.5")
        choices("定时停止","voiceMinutes",[("关闭","0"),("15 分钟","15"),("30 分钟","30"),("60 分钟","60")],"0")
    }
    @objc func voiceOption(_ item:NSMenuItem){
        guard let pair=item.representedObject as? [String] else{return}
        prefs.set(pair[1],forKey:pair[0])
        item.menu?.items.forEach{$0.state=$0 === item ? .on:.off}
        if pair[0]=="voiceMinutes" && voice.running {scheduleSleep()}
    }
    func scheduleSleep(){
        voice.sleep?.invalidate()
        let minutes=prefs.integer(forKey:"voiceMinutes")
        if minutes>0 {voice.sleep=Timer.scheduledTimer(withTimeInterval:Double(minutes*60),repeats:false){[weak self] _ in self?.endVoice()}}
    }
    @objc func endVoice(){
        let v=voice
        if v.span.length>0 {paper.layoutManager?.removeTemporaryAttribute(.backgroundColor,forCharacterRange:v.span)}
        v.span=NSRange();v.waiting=false;v.limit=nil;v.paused=false
        v.sleep?.invalidate();v.play.title="开始朗读    ⌘R"
        if v.active != nil {v.active=nil;v.synth.stopSpeaking(at:.immediate)}
    }
    @objc func toggleVoice(){
        let v=voice
        if v.waiting {endVoice();return}
        if v.active != nil {
            if v.paused {if v.synth.continueSpeaking(){v.paused=false}}
            else if v.synth.pauseSpeaking(at:.immediate){v.paused=true}
            v.play.title=v.paused ? "继续朗读    ⌘R":"暂停朗读    ⌘R"
            return
        }
        guard w.isVisible,!paper.string.isEmpty else{return}
        stop()
        let selection=paper.selectedRange()
        if selection.length>0 {v.limit=NSMaxRange(selection)}
        scheduleSleep()
        speakFrom(selection.length>0 ? selection.location:position())
    }
    func speakFrom(_ offset:Int){
        let v=voice,ns=paper.string as NSString
        if v.span.length>0 {paper.layoutManager?.removeTemporaryAttribute(.backgroundColor,forCharacterRange:v.span)}
        v.span=NSRange()
        let end=min(ns.length,v.limit ?? ns.length)
        var i=offset
        while i<end && (CharacterSet.whitespacesAndNewlines as NSCharacterSet).characterIsMember(ns.character(at:i)){i+=1}
        guard i<end else{
            if v.limit==nil && extend(1){v.waiting=true;v.span.location=end;return}
            endVoice();return
        }
        var boundary=end
        if single,let lm=paper.layoutManager {
            var line=NSRange()
            _=lm.lineFragmentRect(forGlyphAt:lm.glyphIndexForCharacter(at:i),effectiveRange:&line)
            boundary=min(end,NSMaxRange(lm.characterRange(forGlyphRange:line,actualGlyphRange:nil)))
        }
        var j=i
        while j<boundary && j-i<180 {
            let r=ns.rangeOfComposedCharacterSequence(at:j)
            j=NSMaxRange(r)
            if "。！？；!?\n".contains(ns.substring(with:r)){break}
        }
        v.span=NSRange(location:i,length:min(end,j)-i)
        let u=AVSpeechUtterance(string:ns.substring(with:v.span))
        let id=prefs.string(forKey:"voiceID") ?? ""
        u.voice=(id.isEmpty ? nil:AVSpeechSynthesisVoice(identifier:id)) ?? AVSpeechSynthesisVoice(language:"zh-CN")
        u.volume=v.volume
        u.rate=Float(prefs.string(forKey:"voiceRate") ?? "0.5") ?? 0.5
        v.active=u;v.play.title="暂停朗读    ⌘R"
        jump(i)
        paper.layoutManager?.addTemporaryAttribute(.backgroundColor,value:NSColor.systemGreen.withAlphaComponent(0.25),forCharacterRange:v.span)
        v.synth.speak(u)
    }
}
