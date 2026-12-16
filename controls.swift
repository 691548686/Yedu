import Cocoa
import Carbon

private let signature:UInt32 = 0x59454455
private let actions = ["显示 / 隐藏","上一页","下一页","按住显示","自动阅读","轮换场景","系统朗读"]
private let modifiers = [("⌃⌥",controlKey|optionKey),("⌃⇧",controlKey|shiftKey),("⌥⇧",optionKey|shiftKey),("⌃⌥⇧",controlKey|optionKey|shiftKey),("⌘⌥",cmdKey|optionKey)]
private let keys = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789").map(String.init)+["←","→","↑","↓","空格"]
private let codes:[UInt32] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6,29,18,19,20,21,23,22,26,28,25,123,124,126,125,49]
private let initial = [7,36,37,15,0,18,17]

final class Controls {
    var refs=[Int:EventHotKeyRef]()
    var frame:NSRect?
    var previousFocus=false,peek=false,inside=false
    let lineItem=NSMenuItem()
    let options=NSPanel(contentRect:NSRect(x:0,y:0,width:390,height:566),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
    var combos=[NSPopUpButton](), letters=[NSPopUpButton](), checks=[NSButton]()
    let status=NSTextField(labelWithString:"")
    var wheel:CGFloat=0
    var consumedSwipe=false
    var lastWheel:TimeInterval = -1
    var edgeDistance:CGFloat=0
}

extension Reader {
    func setupControls(){
        let c=controls
        c.lineItem.title="单行悬浮    ⌘1"
        c.lineItem.target=self
        c.lineItem.action = #selector(singleLine)
        menu.insertItem(c.lineItem,at:7)
        menu.insertItem(withTitle:"快捷键与悬浮设置…",action:#selector(openControls),keyEquivalent:"",at:8).target=self
        let p=c.options
        p.title="叶读 · 快捷键与悬浮"
        p.isReleasedWhenClosed=false
        p.level = .floating
        p.center()
        func put(_ v:NSView,_ x:Int,_ y:Int,_ width:Int,_ h:Int=25){
            v.frame=NSRect(x:x,y:y,width:width,height:h)
            p.contentView?.addSubview(v)
        }
        for i in actions.indices {
            let y=514-i*38
            put(NSTextField(labelWithString:actions[i]),23,y,118,20)
            let m=NSPopUpButton(), k=NSPopUpButton()
            m.addItems(withTitles:modifiers.map{$0.0})
            k.addItems(withTitles:keys+["停用"])
            let value=prefs.object(forKey:"shortcut.\(i)") as? Int ?? initial[i]
            m.selectItem(at:value/100); k.selectItem(at:value%100)
            c.combos.append(m);c.letters.append(k)
            put(m,147,y-4,96,30);put(k,256,y-4,113,30)
        }
        c.status.font = .systemFont(ofSize:12)
        put(c.status,23,249,352)
        for (i,name) in ["鼠标移出阅读窗口后隐藏","切换到其他应用后隐藏","在所有桌面显示","鼠标靠近时隐藏，移开恢复"].enumerated(){
            let b=NSButton(checkboxWithTitle:name,target:self,action:#selector(changeFlags))
            b.state=prefs.bool(forKey:"flag.\(i)") ? .on:.off
            c.checks.append(b)
            put(b,22,215-i*31,340)
        }
        let tip=NSTextField(wrappingLabelWithString:"在正文上按住 ⌥ 滚动调背景，按住 ⇧⌥ 调文字。\n按住显示仅在窗口隐藏时生效，松开即隐藏。")
        tip.font = .systemFont(ofSize:12)
        tip.textColor = .secondaryLabelColor
        put(tip,24,66,350,42)
        let space=NSView()
        panelRow(p.contentView!,centerY:32,[NSButton(title:"默认快捷键",target:self,action:#selector(defaultKeys)),
            space,NSButton(title:"应用快捷键",target:self,action:#selector(applyKeys))],flex:space)
        var specs=[kEventHotKeyPressed,kEventHotKeyReleased].map{EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))}
        InstallEventHandler(GetApplicationEventTarget(),{_,event,_ in
            var hot=EventHotKeyID()
            guard let event,GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&hot)==noErr,hot.signature==signature else{return OSStatus(eventNotHandledErr)}
            let id=Int(hot.id), down=GetEventKind(event)==UInt32(kEventHotKeyPressed)
            DispatchQueue.main.async{(NSApp.delegate as? Reader)?.hotAction(id,down)}
            return noErr
        },2,&specs,nil,nil)
        changeFlags()
        applyKeys()
        NSEvent.addLocalMonitorForEvents(matching:.scrollWheel){[weak self] e in
            guard let self,e.window===self.w else{return e}
            if e.modifierFlags.contains(.option){
                let s=self.sliders[e.modifierFlags.contains(.shift) ? 2:1]
                let delta=abs(e.scrollingDeltaY)>abs(e.scrollingDeltaX) ? e.scrollingDeltaY:e.scrollingDeltaX
                s.doubleValue += delta * (e.hasPreciseScrollingDeltas ? 0.5:4)
                self.adjust(s)
                return nil
            }
            if self.scrollChapter(delta:e.scrollingDeltaY,precise:e.hasPreciseScrollingDeltas,
                                  phase:e.phase,momentum:e.momentumPhase,time:e.timestamp){return nil}
            if self.single {
                if e.momentumPhase.isEmpty {
                    self.controls.wheel += e.scrollingDeltaY
                    if abs(self.controls.wheel)>=(e.hasPreciseScrollingDeltas ? 25:1){
                        self.advanceLine(self.controls.wheel<0)
                        self.controls.wheel=0
                    }
                }
                return nil
            }
            return e
        }
        Timer.scheduledTimer(withTimeInterval:0.15,repeats:true){[weak self] _ in self?.checkPointer()}
    }

    // An intentional downward scroll at the end turns exactly one chapter.
    // Ignore the tail of that gesture even if the next chapter fits on one screen.
    func scrollChapter(delta:CGFloat,precise:Bool,phase:NSEvent.Phase,
                       momentum:NSEvent.Phase,time:TimeInterval)->Bool {
        let c=controls
        guard online.reading != nil else{c.consumedSwipe=false;c.edgeDistance=0;return false}
        if !momentum.isEmpty {return c.consumedSwipe}
        let gap=time-c.lastWheel
        c.lastWheel=time
        if phase.contains(.began) || (phase.isEmpty && gap>0.25) || delta>0 {
            c.consumedSwipe=false
            c.edgeDistance=0
        }
        if c.consumedSwipe{return true}
        if delta>0 && scroll.contentView.bounds.minY<=0 && momentum.isEmpty {
            return extend(-1)
        }
        guard delta<0,scroll.contentView.bounds.maxY>=paper.frame.height-1 else{
            c.edgeDistance=0
            return false
        }
        c.edgeDistance-=delta
        if precise && c.edgeDistance<14{return true}
        guard extend(1) else{return false}
        c.consumedSwipe=true
        c.edgeDistance=0
        c.wheel=0
        return true
    }

    @objc func openControls(){
        NSApp.activate(ignoringOtherApps:true)
        controls.options.makeKeyAndOrderFront(nil)
    }
    @objc func changeFlags(){
        if controls.checks[3].state == .on {controls.checks[0].state = .off}
        controls.checks[0].isEnabled=controls.checks[3].state != .on
        w.alphaValue=1
        for (i,b) in controls.checks.enumerated(){prefs.set(b.state == .on,forKey:"flag.\(i)")}
        controls.inside=false
        w.collectionBehavior=controls.checks[2].state == .on ? [.canJoinAllSpaces,.fullScreenAuxiliary]:[]
    }
    var toolsOpen:Bool {options.panel.isVisible || home.window.isVisible || online.phone.panel.isVisible || online.extra.editor.isVisible || online.panel.isVisible || panel.isVisible || library.isVisible || controls.options.isVisible || NSApp.modalWindow != nil}
    func checkPointer(){
        let c=controls
        let near=c.checks[3].state == .on && !c.peek && w.isVisible && !toolsOpen && NSEvent.pressedMouseButtons==0 && w.frame.insetBy(dx:-6,dy:-6).contains(NSEvent.mouseLocation)
        if near {
            if w.alphaValue>0 {stop();w.alphaValue=0}
            return
        }
        if w.alphaValue==0 {w.alphaValue=1}
        guard w.isVisible,!c.peek,!toolsOpen,!w.ignoresMouseEvents,c.checks[0].state == .on else{c.inside=false;return}
        if w.frame.contains(NSEvent.mouseLocation){c.inside=true}
        else if c.inside && NSEvent.pressedMouseButtons==0 {c.inside=false;hide()}
    }
    func applicationDidResignActive(_ notification:Notification){
        if controls.checks.count>1 && controls.checks[1].state == .on && !controls.peek {hide()}
    }
    @objc func defaultKeys(){
        for i in actions.indices {
            controls.combos[i].selectItem(at:0)
            controls.letters[i].selectItem(at:initial[i])
        }
        applyKeys()
    }
    @objc func applyKeys(){
        let c=controls
        let new=actions.indices.map{c.combos[$0].indexOfSelectedItem*100+c.letters[$0].indexOfSelectedItem}
        let active=new.filter{$0%100<keys.count}
        c.status.textColor = .systemRed
        guard Set(active).count==active.count else{c.status.stringValue="有重复的快捷键，请更换后再应用";return}
        let old=actions.indices.map{prefs.object(forKey:"shortcut.\($0)") as? Int ?? initial[$0]}
        func bind(_ list:[Int])->[Int]{
            for ref in c.refs.values {UnregisterEventHotKey(ref)}
            c.refs.removeAll()
            var failed=[Int]()
            for (i,value) in list.enumerated() where value%100<keys.count {
                var ref:EventHotKeyRef?
                if RegisterEventHotKey(codes[value%100],UInt32(modifiers[value/100].1),EventHotKeyID(signature:signature,id:UInt32(i)),GetApplicationEventTarget(),0,&ref)==noErr,let ref {
                    c.refs[i]=ref
                } else {failed.append(i)}
            }
            return failed
        }
        let failed=bind(new)
        if failed.isEmpty{
            for (i,value) in new.enumerated(){prefs.set(value,forKey:"shortcut.\(i)")}
            c.status.textColor = .secondaryLabelColor
            c.status.stringValue="快捷键已生效，可在其他应用中使用"
        } else {
            if old != new {_ = bind(old)}
            c.status.stringValue=failed.map{actions[$0]}.joined(separator:"、")+" 注册失败，请换键"
        }
        let v=failed.isEmpty ? new[0]:old[0]
        menu.items[0].title="显示 / 隐藏    "+(c.refs[0] == nil ? "无快捷键":modifiers[v/100].0+keys[v%100])
    }
    func hotAction(_ id:Int,_ down:Bool){
        if id==3 {
            if down && !w.isVisible {
                controls.peek=true
                w.level = .floating
                w.orderFrontRegardless()
            } else if !down && controls.peek {hide()}
        } else if down {
            if id==0 {if w.alphaValue==0 {recover()}else if w.isVisible {hide()}else{w.orderFrontRegardless()}}
            else if w.isVisible && w.alphaValue>0 {
                switch id {
                case 1: stop();prev()
                case 2: stop();next()
                case 4: autoplay()
                case 5: switchScene((scenes.index+1) % (4+scenes.saved.count))
                case 6: toggleVoice()
                default: break
                }
            }
        }
    }

    @objc func singleLine(){
        let c=controls
        guard !paper.string.isEmpty else{return}
        let offset=position()
        stop()
        busy=true
        if let f=c.frame {
            c.frame=nil
            w.minSize=NSSize(width:360,height:160)
            w.maxSize=NSSize(width:10000,height:10000)
            w.setFrame(f,display:true)
            if !c.previousFocus {simple()}
            w.setFrameAutosaveName("reading")
            w.level=pinned ? .floating:.normal
            style()
        } else {
            c.previousFocus=focus
            c.frame=w.frame
            w.setFrameAutosaveName("")
            if !focus {
                NSLayoutConstraint.deactivate(normal)
                focus=true;top.isHidden=true;bottom.isHidden=true
                NSLayoutConstraint.activate(full)
                menu.items[4].state = .on
            }
            w.level = .floating
            paper.textContainerInset=NSSize(width:sliders[5].doubleValue,height:0)
            let lm=paper.layoutManager!
            let glyph=lm.glyphIndexForCharacter(at:min(offset,paper.string.utf16.count-1))
            let row=lm.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil)
            let h=ceil(max(lm.defaultLineHeight(for:paper.font ?? NSFont.systemFont(ofSize:size)),row.height-sliders[3].doubleValue))
            var f=w.frame
            f.origin.y=f.maxY-h
            f.size.height=h
            w.minSize=NSSize(width:360,height:h)
            w.maxSize=NSSize(width:10000,height:h)
            w.setFrame(f,display:true)
        }
        w.contentView?.layoutSubtreeIfNeeded()
        w.contentView?.layer?.cornerRadius=single ? 5:15
        track.isHidden=focus
        c.lineItem.state=single ? .on:.off
        jump(offset)
        busy=false
        update()
    }

    func advanceLine(_ forward:Bool){
        guard let lm=paper.layoutManager else{return}
        let text=paper.string as NSString
        var i=min(position(),text.length-1)
        while i>=0 && i<text.length {
            let glyph=lm.glyphIndexForCharacter(at:i)
            var range=NSRange()
            _=lm.lineFragmentRect(forGlyphAt:glyph,effectiveRange:&range)
            let chars=lm.characterRange(forGlyphRange:range,actualGlyphRange:nil)
            guard chars.length>0 else{return}
            i=forward ? NSMaxRange(chars):chars.location-1
            guard i>=0 && i<text.length else{return}
            if !(CharacterSet.whitespacesAndNewlines as NSCharacterSet).characterIsMember(text.character(at:i)) {jump(i);return}
            let next=lm.glyphIndexForCharacter(at:i)
            _=lm.lineFragmentRect(forGlyphAt:next,effectiveRange:&range)
            let line=lm.characterRange(forGlyphRange:range,actualGlyphRange:nil)
            if !text.substring(with:line).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {jump(i);return}
        }
    }
}
