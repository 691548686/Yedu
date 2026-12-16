import Cocoa

struct ReadingScene:Codable {
    var name:String,frame:String,values:[Double],family:String?,palette:Int,paper:Int,text:Int
    var single:Bool,focus:Bool,pin:Bool,pass:Bool,flags:[Bool],timed:Bool,delay:Double
}
final class SceneStore {
    let menu=NSMenu()
    var saved=(try? JSONDecoder().decode([ReadingScene].self,from:prefs.data(forKey:"scenes1") ?? Data())) ?? []
    var original:ReadingScene? {
        didSet {prefs.set(original.flatMap{try? JSONEncoder().encode($0)},forKey:"dailyScene")}
    }
    var index=0
    var waiting=false
    func persist(){prefs.set(try? JSONEncoder().encode(saved),forKey:"scenes1")}
}
extension Reader {
    func snapshot(_ name:String)->ReadingScene {
        ReadingScene(name:name,frame:NSStringFromRect(w.frame),values:sliders.map{$0.doubleValue},family:prefs.string(forKey:"family"),palette:themes.selectedSegment,paper:encoded(background.color),text:encoded(foreground.color),single:single,focus:focus,pin:pinned,pass:w.ignoresMouseEvents,flags:controls.checks.map{$0.state == .on},timed:options.timed,delay:options.delay)
    }
    func installScenes(){
        if let data=prefs.data(forKey:"dailyScene"),let scene=try? JSONDecoder().decode(ReadingScene.self,from:data){
            scenes.original=scene
        }
        let item=menu.insertItem(withTitle:"阅读场景",action:nil,keyEquivalent:"",at:9)
        item.submenu=scenes.menu
        rebuildScenes()
        installVoice()
    }
    func rebuildScenes(){
        let m=scenes.menu
        m.removeAllItems()
        for (i,name) in (["日常阅读","办公透明","夜间阅读","桌面字幕    ⌘2"]+scenes.saved.map{$0.name}).enumerated(){
            let item=m.addItem(withTitle:name,action:#selector(selectScene(_:)),keyEquivalent:"")
            item.tag=i;item.target=self
        }
        m.addItem(.separator())
        m.addItem(withTitle:"保存当前场景…",action:#selector(saveScene),keyEquivalent:"").target=self
        if !scenes.saved.isEmpty{
            let sub=NSMenu()
            m.addItem(withTitle:"删除场景",action:nil,keyEquivalent:"").submenu=sub
            for (i,s) in scenes.saved.enumerated(){
                let item=sub.addItem(withTitle:s.name,action:#selector(deleteScene(_:)),keyEquivalent:"")
                item.tag=i;item.target=self
            }
        }
    }
    @objc func saveScene(){
        let a=NSAlert(),field=NSTextField(frame:NSRect(x:0,y:0,width:260,height:24))
        a.messageText="保存阅读场景";field.placeholderString="输入新场景名称"
        a.informativeText="保存窗口位置、排版、透明度、悬浮和翻页设置。同名场景需要确认覆盖。"
        a.accessoryView=field;a.addButton(withTitle:"保存");a.addButton(withTitle:"取消")
        a.window.initialFirstResponder=field
        NSApp.activate(ignoringOtherApps:true)
        guard a.runModal() == .alertFirstButtonReturn else{return}
        let name=String(field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).prefix(32))
        guard !name.isEmpty else{NSSound.beep();return}
        if let i=scenes.saved.firstIndex(where:{$0.name==name}){
            let confirm=NSAlert();confirm.messageText="覆盖「"+name+"」？"
            confirm.addButton(withTitle:"覆盖");confirm.addButton(withTitle:"取消")
            guard confirm.runModal() == .alertFirstButtonReturn else{return}
            scenes.saved[i]=snapshot(name)
        }else{scenes.saved.append(snapshot(name))}
        scenes.persist();rebuildScenes()
    }
    @objc func deleteScene(_ item:NSMenuItem){
        let a=NSAlert();a.messageText="删除「"+item.title+"」？"
        a.addButton(withTitle:"取消");a.addButton(withTitle:"删除")
        if a.runModal() == .alertSecondButtonReturn {
            scenes.saved.remove(at:item.tag);scenes.index=0;scenes.persist();rebuildScenes()
        }
    }
    @objc func selectScene(_ item:NSMenuItem){switchScene(item.tag)}
    func switchScene(_ index:Int){
        guard !paper.string.isEmpty,!busy else{return}
        let original=scenes.original ?? snapshot("日常阅读")
        scenes.original=original
        var s=original
        let screen=w.screen ?? NSScreen.main
        let area=screen?.visibleFrame ?? w.frame
        if index>=4 {s=scenes.saved[index-4]}
        else if index==1 || index==3 {
            let caption=index==3
            s.single=true;s.focus=true;s.pin=true;s.pass=true;s.palette=caption ? 3:1
            s.values=[caption ? 20:14,caption ? 84:0,caption ? 100:65,0,0,16,0,25]
            let width=min(area.width,caption ? 820:580)
            s.frame=NSStringFromRect(NSRect(x:area.midX-width/2,y:area.minY+22,width:width,height:36))
        }else if index==2 {
            s.palette=3;s.values[0]=22;s.values[1]=100;s.values[2]=88
            s.focus=true;s.single=false;s.pin=false;s.pass=false
        }
        let anchor=position()
        stop()
        if single{singleLine()}
        if focus != s.focus {simple()}
        if pinned != s.pin {togglePin()}
        if w.ignoresMouseEvents != s.pass {pass()}
        for (b,on) in zip(controls.checks,s.flags){b.state=on ? .on:.off}
        changeFlags()
        prefs.set(s.timed,forKey:"timed");prefs.set(s.delay,forKey:"intervalSeconds")
        for (slider,value) in zip(sliders,s.values){slider.doubleValue=value}
        fonts.selectItem(at:fonts.itemArray.firstIndex{($0.representedObject as? String)==s.family} ?? 0)
        prefs.set(s.family,forKey:"family")
        themes.selectedSegment=s.palette
        if s.palette==4 {background.color=rgb(s.paper);foreground.color=rgb(s.text);custom()}
        saveControls();chooseTheme()
        let frame=NSRectFromString(s.frame)
        let visible=NSScreen.screens.first{$0.visibleFrame.contains(NSPoint(x:frame.midX,y:frame.midY))}?.visibleFrame ?? area
        if !s.single {w.setFrame(frame,display:true)}
        else {w.setContentSize(NSSize(width:frame.width,height:w.frame.height))}
        w.contentView?.layoutSubtreeIfNeeded()
        reflow(anchor)
        if s.single {singleLine()}
        w.setFrameOrigin(NSPoint(x:max(visible.minX,min(frame.minX,visible.maxX-w.frame.width)),y:max(visible.minY,min(frame.minY,visible.maxY-w.frame.height))))
        jump(anchor);update()
        scenes.index=index
        if index==0 {scenes.original=nil}
        if !w.isVisible {w.orderFrontRegardless()}
        if index==3 {autoplay()}
    }
    func captionTick(){
        guard single,let lm=paper.layoutManager,!paper.string.isEmpty else{stop();return}
        let start=min(position(),paper.string.utf16.count-1)
        var range=NSRange()
        _=lm.lineFragmentRect(forGlyphAt:lm.glyphIndexForCharacter(at:start),effectiveRange:&range)
        let line=(paper.string as NSString).substring(with:lm.characterRange(forGlyphRange:range,actualGlyphRange:nil))
        let delay=max(1.2,Double(line.count)*5/speed.doubleValue+Double(line.filter{"，。！？；…".contains($0)}.count)*0.25)
        let t=Timer(timeInterval:delay,repeats:false){[weak self] _ in
            guard let self else{return}
            let i=self.position()
            self.advanceLine(true)
            if self.position()==i {
                self.scenes.waiting=true
                if !self.extend(1){self.stop()}
            }else{self.captionTick()}
        }
        timer=t;RunLoop.main.add(t,forMode:.common)
    }
}
