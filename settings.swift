import Cocoa

private let schemes = [(0xF9F7EE,0x292929),(0xFFFFFF,0x202124),(0xDFEBE0,0x233D34),(0x1D2228,0xDEDCD4)]
private let names = ["字号","背景不透明度","文字不透明度","行间距","段间距","左右边距","上下边距","滚动速度"]
private let keys = ["font","paperOpacity","textOpacity","lineGap","paragraphGap","horizontal","vertical","speed"]
private let defaults = [20,100,100,8,0,25,12,25]
private let limits = [13...42,0...100,10...100,0...32,0...40,0...78,0...35,5...120]

func rgb(_ n:Int)->NSColor {
    NSColor(srgbRed:CGFloat(n>>16 & 255)/255,green:CGFloat(n>>8 & 255)/255,blue:CGFloat(n & 255)/255,alpha:1)
}
func encoded(_ color:NSColor)->Int {
    let c = color.usingColorSpace(.sRGB) ?? .black
    return [c.redComponent,c.greenComponent,c.blueComponent].reduce(0){ ($0<<8) + Int(($1*255).rounded()) }
}

extension Reader {
    func setupPanel(){
        panel.title="叶读 · 阅读设置"
        panel.isReleasedWhenClosed=false
        panel.level = .floating
        panel.delegate=self
        panel.setFrameAutosaveName("preferences03")
        let root=panel.contentView!
        func put(_ v:NSView,_ x:Int,_ y:Int,_ width:Int,_ height:Int=26){
            v.frame=NSRect(x:x,y:y,width:width,height:height)
            root.addSubview(v)
        }
        func label(_ title:String,_ x:Int,_ y:Int,_ width:Int) {
            let l=NSTextField(labelWithString:title)
            l.font = .systemFont(ofSize:13,weight:.medium)
            put(l,x,y,width,19)
        }
        themes.segmentDistribution = .fillEqually
        themes.target=self
        themes.action = #selector(chooseTheme)
        put(themes,18,534,358,30)
        label("背景色",24,495,65)
        label("文字色",205,495,62)
        for (i,well) in [background,foreground].enumerated(){
            put(well,96+i*180,490,91,30)
            well.target=self
            well.action = #selector(custom)
        }
        label("正文字体",24,451,84)
        fonts.addItem(withTitle:"系统默认")
        for family in NSFontManager.shared.availableFontFamilies.sorted() {
            let display=NSFontManager.shared.localizedName(forFamily:family,face:nil)
            fonts.menu?.addItem(withTitle:display,action:nil,keyEquivalent:"").representedObject=family
            if family == prefs.string(forKey:"family") {fonts.selectItem(at:fonts.numberOfItems-1)}
        }
        fonts.target=self
        fonts.action = #selector(changeFont)
        put(fonts,122,445,252,30)
        for i in names.indices {
            let y=401-i*41
            label(names[i],24,y,98)
            let s=i==7 ? speed:NSSlider()
            s.minValue=Double(limits[i].lowerBound)
            s.maxValue=Double(limits[i].upperBound)
            s.doubleValue=(prefs.object(forKey:keys[i]) as? NSNumber)?.doubleValue ?? Double(defaults[i])
            s.target=self
            s.action = #selector(adjust(_:))
            s.tag=i
            s.isContinuous = i==1 || i==2 || i==7
            put(s,124,y-3,180)
            sliders.append(s)
            let value=NSTextField(labelWithString:"")
            value.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
            value.textColor = .secondaryLabelColor
            value.alignment = .right
            put(value,304,y,66,19)
            values.append(value)
        }
        let divider=NSBox()
        divider.boxType = .separator
        put(divider,24,91,346,1)
        let done=NSButton(title:"完成",target:panel,action:#selector(NSWindow.performClose(_:)))
        done.keyEquivalent="\r"
        let space=NSView()
        panelRow(root,centerY:62,[NSButton(title:"默认",target:self,action:#selector(resetStyle)),NSButton(title:"翻页排版",target:self,action:#selector(advanced)),space,
            NSButton(title:"鼠标穿透",target:self,action:#selector(pass)),done],flex:space)
        let hint=NSTextField(labelWithString:"设置自动保存   ·   菜单栏图标可解除穿透")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize:12)
        put(hint,24,16,350,20)
        themes.selectedSegment=(prefs.object(forKey:"palette") as? Int) ?? (prefs.bool(forKey:"dark") ? 3:0)
        chooseTheme()
        saveControls()
    }

    @objc func settings(){
        if !panel.isVisible,let screen=w.screen {
            let area=screen.visibleFrame
            let x=w.frame.maxX+10+panel.frame.width<=area.maxX ? w.frame.maxX+10:w.frame.minX-panel.frame.width-10
            panel.setFrameTopLeftPoint(NSPoint(x:max(area.minX,x),y:min(area.maxY,max(area.minY+panel.frame.height,w.frame.maxY))))
        }
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
    }
    func closeColors(){
        if background.isActive || foreground.isActive {
            background.deactivate()
            foreground.deactivate()
            NSColorPanel.shared.orderOut(nil)
        }
    }
    func windowWillClose(_ n:Notification){
        if n.object as? NSWindow === panel {closeColors()}
    }
    @objc func chooseTheme(){
        let index=themes.selectedSegment
        let colors=schemes.indices.contains(index) ? schemes[index] :
            ((prefs.object(forKey:"customBG") as? Int) ?? 0xF5F0E6,(prefs.object(forKey:"customFG") as? Int) ?? 0x392F27)
        background.color=rgb(colors.0)
        foreground.color=rgb(colors.1)
        prefs.set(index,forKey:"palette")
        paint()
    }
    @objc func custom(){
        themes.selectedSegment=4
        prefs.set(4,forKey:"palette")
        prefs.set(encoded(background.color),forKey:"customBG")
        prefs.set(encoded(foreground.color),forKey:"customFG")
        paint()
    }
    func saveControls(){
        for (i,s) in sliders.enumerated(){
            let v=Int(s.doubleValue.rounded())
            s.doubleValue=Double(v)
            values[i].stringValue="\(v)" + ([1,2].contains(i) ? "%":i==7 ? " 点/秒":" pt")
            prefs.set(v,forKey:keys[i])
        }
        size=sliders[0].doubleValue
        bg=sliders[1].doubleValue/100
        ink=sliders[2].doubleValue/100
        setSpeed()
    }
    @objc func adjust(_ s:NSSlider){
        let i=position()
        saveControls()
        if [1,2].contains(s.tag){paint()}
        else if s.tag != 7 {reflow(i)}
    }
    @objc func changeFont(){
        prefs.set(fonts.selectedItem?.representedObject as? String,forKey:"family")
        reflow(position())
    }
    @objc func resetStyle(){
        let i=position()
        for j in defaults.indices {sliders[j].doubleValue=Double(defaults[j])}
        fonts.selectItem(at:0)
        prefs.removeObject(forKey:"family")
        themes.selectedSegment=0
        saveControls()
        chooseTheme()
        reflow(i)
    }
    func reflow(_ i:Int){
        if single {singleLine()}
        busy=true
        style()
        jump(i)
        busy=false
        update()
    }
    func paint(){
        let color=background.color.usingColorSpace(.sRGB) ?? .white
        let dim=color.redComponent*0.3+color.greenComponent*0.6+color.blueComponent*0.1 < 0.53
        w.contentView?.layer?.backgroundColor=color.withAlphaComponent(bg).cgColor
        w.hasShadow=bg>0.95
        title.textColor=dim ? .white:.darkGray
        let accent=dim ? rgb(0x9BD7BF):jade
        info.textColor=accent
        track.color=accent;track.isHidden=focus;track.needsDisplay=true
        for b in (top.arrangedSubviews+bottom.arrangedSubviews).compactMap({$0 as? NSButton}) { b.contentTintColor=accent }
        paper.textColor=foreground.color.withAlphaComponent(ink)
    }
    func style(){
        let p=NSMutableParagraphStyle()
        p.lineSpacing=sliders[3].doubleValue
        p.paragraphSpacing=sliders[4].doubleValue
        paper.textContainerInset=NSSize(width:sliders[5].doubleValue,height:sliders[6].doubleValue)
        paper.textContainer?.containerSize = NSSize(width:scroll.contentSize.width-2*paper.textContainerInset.width,height:CGFloat.greatestFiniteMagnitude)
        let font=(fonts.selectedItem?.representedObject as? String).flatMap{
            NSFontManager.shared.font(withFamily:$0,traits:[],weight:5,size:size)
        } ?? NSFont.systemFont(ofSize:size)
        paper.textStorage?.beginEditing()
        paper.textStorage?.addAttributes([.font:font,.paragraphStyle:p],range:NSRange(location:0,length:paper.string.utf16.count))
        let ns=paper.string as NSString
        let heading=NSFontManager.shared.convert(font,toHaveTrait:.boldFontMask)
        for (label,offset) in toc where offset+label.utf16.count<=ns.length && !label.isEmpty {
            let range=NSRange(location:offset,length:label.utf16.count)
            if ns.substring(with:range)==label {
                paper.textStorage?.addAttribute(.font,value:heading,range:range)
            }
        }
        formatParagraphs(p)
        paper.textStorage?.endEditing()
        paint()
    }
}
