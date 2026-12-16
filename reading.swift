import Cocoa

final class ReadingBar:NSView {
    weak var reader:Reader?
    var fraction:CGFloat=0 {didSet{needsDisplay=true}}
    var color:NSColor = .systemGreen
    override func draw(_ dirtyRect:NSRect){
        let y=bounds.midY
        color.withAlphaComponent(0.17).setFill()
        NSBezierPath(roundedRect:NSRect(x:0,y:y-1,width:bounds.width,height:2),xRadius:1,yRadius:1).fill()
        color.setFill()
        let x=4+(bounds.width-8)*fraction
        NSRect(x:0,y:y-1,width:x,height:2).fill()
        NSBezierPath(ovalIn:NSRect(x:x-3.5,y:y-3.5,width:7,height:7)).fill()
    }
    override func resetCursorRects(){addCursorRect(bounds,cursor:.pointingHand)}
    override func mouseDown(with event:NSEvent){mouseDragged(with:event)}
    override func mouseDragged(with event:NSEvent){
        guard let r=reader else{return}
        let x=convert(event.locationInWindow,from:nil).x
        r.stop()
        r.seek(min(1,max(0,(x-4)/(bounds.width-8))))
    }
}

extension Reader {
    var todayKey:String{"readingDay."+String(Int(Calendar.current.startOfDay(for:Date()).timeIntervalSince1970))}
    func duration(_ seconds:Int)->String{
        if seconds<60{return "\(seconds) 秒"}
        if seconds<3600{return "\(seconds/60) 分钟"}
        return "\(seconds/3600) 小时 \(seconds/60%60) 分"
    }
    func recordVisit(_ id:String){
        var d=prefs.dictionary(forKey:"lastVisits") as? [String:Double] ?? [:]
        d[id]=Date().timeIntervalSince1970
        prefs.set(d,forKey:"lastVisits")
    }
    @objc func collection(){home.show()}
    func installReading(){
        let root=w.contentView!
        track.reader=self;track.translatesAutoresizingMaskIntoConstraints=false
        root.addSubview(track)
        NSLayoutConstraint.activate([track.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:25),track.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-25),track.heightAnchor.constraint(equalToConstant:14),track.centerYAnchor.constraint(equalTo:bottom.topAnchor,constant:-3)])
        track.toolTip="拖动跳转阅读位置"
        Timer.scheduledTimer(withTimeInterval:5,repeats:true){[weak self] _ in
            guard let s=self,s.w.occlusionState.contains(.visible),!s.toolsOpen,!s.key.isEmpty,
                s.timer != nil || Date().timeIntervalSince(s.lastActivity)<120 else{return}
            for k in [s.todayKey,"readingTotal"]{prefs.set(prefs.integer(forKey:k)+5,forKey:k)}
        }
    }
    func seek(_ fraction:CGFloat){
        if !flow.parts.isEmpty {
            let part=flow.parts[flow.current]
            jump(part.start+Int(fraction*Double(max(0,part.text.utf16.count-1))))
            return
        }
        let end=max(0,paper.frame.height-scroll.contentSize.height)
        let y=end*fraction
        if fraction==0 || fraction==1 {paper.scroll(NSPoint(x:0,y:y));return}
        let i=paper.characterIndexForInsertion(at:NSPoint(x:paper.textContainerOrigin.x+6,y:y+paper.textContainerOrigin.y))
        jump(i)
    }
    func page(_ forward:Bool){
        if single{advanceLine(forward);return}
        let y=scroll.contentView.bounds.minY
        let end=max(0,paper.frame.height-scroll.contentSize.height)
        let stride=max(size,scroll.contentSize.height-2*paper.textContainerOrigin.y-size*0.6)
        let target=max(0,min(end,y+(forward ? stride:-stride)))
        if target==0 || target==end {paper.scroll(NSPoint(x:0,y:target));return}
        let point=NSPoint(x:paper.textContainerOrigin.x+6,y:target+paper.textContainerOrigin.y)
        let index=paper.characterIndexForInsertion(at:point)
        jump(index)
        if abs(scroll.contentView.bounds.minY-y)<1 {paper.scroll(NSPoint(x:0,y:target))}
    }
    func chapter(_ forward:Bool){
        stop()
        if online.reading != nil {_=online.step(forward ? 1:-1);return}
        let current=toc.lastIndex{$0.1<=position()} ?? -1
        let n=current+(forward ? 1:-1)
        if toc.indices.contains(n){jump(toc[n].1)}
        else if !forward{jump(0)}
    }
    func chapterLabel(_ index:Int)->String{
        var lo=0,hi=toc.count
        while lo<hi {let mid=(lo+hi)/2;if toc[mid].1<=index{lo=mid+1}else{hi=mid}}
        return lo==0 ? "正文":toc[lo-1].0
    }
}

extension Reader {
    func clipPartialLine(){
        guard !single,!paper.string.isEmpty,let lm=paper.layoutManager,let tc=paper.textContainer else{
            scroll.layer?.mask=nil;return
        }
        let view=scroll.contentView.bounds
        let y=view.maxY-paper.textContainerOrigin.y
        let glyph=lm.glyphIndex(for:NSPoint(x:8,y:y-0.5),in:tc)
        guard glyph<lm.numberOfGlyphs else{scroll.layer?.mask=nil;return}
        let row=lm.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil)
        let cut=y-row.minY
        if cut>0 && row.maxY>y+sliders[3].doubleValue && cut<view.height*0.5 {
            let layer=scroll.layer?.mask ?? CALayer()
            CATransaction.begin();CATransaction.setDisableActions(true)
            layer.backgroundColor=NSColor.black.cgColor
            layer.frame=NSRect(x:0,y:scroll.isFlipped ? 0:cut,width:scroll.bounds.width,height:view.height-cut)
            scroll.layer?.mask=layer
            CATransaction.commit()
        }else{scroll.layer?.mask=nil}
    }
}
