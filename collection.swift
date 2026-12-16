import Cocoa

private let forest = rgb(0x214F44)
private let mist = rgb(0x637870)
private let names = ["全部藏书","本地书籍","在线连载","最近阅读"]
private let icons = ["books.vertical","externaldrive","globe","clock","plus.circle","magnifyingglass","iphone","list.bullet.rectangle"]
private let pairs = [(0x30594E,0x96BA93),(0x7D4938,0xE2A56F),(0x36455F,0x8EAAC5),(0x67485D,0xCC9A9A),(0x70582C,0xCDB36D),(0x285866,0x7DB7B6)]
private func label(_ text:String,_ size:CGFloat,_ color:NSColor,_ bold:Bool=false)->NSTextField {
    let f=NSTextField(labelWithString:text)
    f.font = .systemFont(ofSize:size,weight:bold ? .semibold:.regular)
    f.textColor=color;f.lineBreakMode = .byTruncatingTail
    return f
}
private func place(_ parent:NSView,_ v:NSView,_ x:Int,_ y:Int,_ width:Int,_ height:Int){
    v.frame=NSRect(x:x,y:y,width:width,height:height)
    parent.addSubview(v)
}

private final class Landscape:NSView {
    var seed=0
    var banner=false
    override func draw(_ dirtyRect:NSRect){
        let w=bounds.width,h=bounds.height
        let pair=pairs[seed%pairs.count]
        let base=rgb(pair.0),pale=rgb(pair.1)
        NSGradient(starting:base,ending:pale)!.draw(in:bounds,angle:banner ? 12:-72)
        let x=w*(banner ? 0.805:0.68),y=h*(banner ? 0.67:0.39)
        let radius:CGFloat=banner ? 22:13
        rgb(0xFFE0A0).setFill()
        NSBezierPath(ovalIn:NSRect(x:x-radius,y:y-radius,width:2*radius,height:2*radius)).fill()
        for i in 0..<4 {
            let path=NSBezierPath()
            path.move(to:.zero)
            for t in 0...200 {
                let u=CGFloat(t)/200
                let phase=CGFloat(i)*2.9+CGFloat(seed%19)
                let curve=sin(u*9+phase)*0.065+cos(u*22+phase)*0.035+sin(u*51)*0.009
                let z=(banner ? 0.48:0.32)-CGFloat(i)*0.077+curve
                path.line(to:NSPoint(x:u*w,y:h*z))
            }
            path.line(to:NSPoint(x:w,y:0));path.close()
            base.blended(withFraction:0.41-Double(i)*0.12,of:pale)!.withAlphaComponent(0.86).setFill()
            path.fill()
        }
        if banner {
            NSGradient(starting:base,ending:base.withAlphaComponent(0))!.draw(in:bounds,angle:0)
            for i in 0...4 {
                let t=CGFloat(i)
                let p=NSBezierPath()
                let a=x-111+t*15,b=y+sin(t*1.1)*10
                p.move(to:NSPoint(x:a,y:b));p.relativeLine(to:NSPoint(x:4,y:-2.5));p.relativeLine(to:NSPoint(x:5,y:3))
                base.setStroke();p.lineWidth=1.2;p.stroke()
            }
        } else {
            NSColor.black.withAlphaComponent(0.16).setFill();NSRect(x:0,y:0,width:5,height:h).fill()
            NSColor.white.withAlphaComponent(0.2).setFill();NSRect(x:6,y:0,width:1,height:h).fill()
        }
    }
}
private final class CoverButton:NSButton {
    override func resetCursorRects(){addCursorRect(bounds,cursor:.pointingHand)}
    override func mouseEntered(with e:NSEvent){layer?.backgroundColor=forest.withAlphaComponent(0.065).cgColor}
    override func mouseExited(with e:NSEvent){layer?.backgroundColor=NSColor.clear.cgColor}
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner as? CoverButton === self {removeTrackingArea(t)}
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],owner:self))
    }
}
private struct Volume {
    let id:String,title:String,kind:String,detail:String
    var book:SerialBook?=nil
}
final class CollectionPanel:NSObject,NSSearchFieldDelegate {
    unowned let owner:Reader
    let window=NSPanel(contentRect:NSRect(x:0,y:0,width:842,height:576),styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
    private let field=NSSearchField(),heading=label("",23,forest,true),count=label("",12,mist)
    private let current=label("",23,.white,true),progress=label("",12,.white.withAlphaComponent(0.86))
    private let stats=label("",13,forest,true),total=label("",12,mist)
    private let scroller=NSScrollView(),grid=NSView()
    private var filters=[NSButton](),items=[Volume]()
    private var filter=0
    init(_ owner:Reader){self.owner=owner;super.init()}
    func setup(){
        let p=window
        p.title="叶读 · 书架";p.titleVisibility = .hidden;p.titlebarAppearsTransparent=true
        p.isReleasedWhenClosed=false;p.isMovableByWindowBackground=true
        p.appearance=NSAppearance(named:.aqua);p.backgroundColor=rgb(0xFAFAF6);p.center()
        let v=p.contentView!
        v.wantsLayer=true;v.layer?.backgroundColor=rgb(0xFAFAF6).cgColor
        let rail=NSView();rail.wantsLayer=true;rail.layer?.backgroundColor=rgb(0xEBF0E9).cgColor
        place(v,rail,0,0,172,576)
        let brand=NSImageView(image:NSImage(named:"Yedu") ?? NSApp.applicationIconImage)
        place(v,brand,18,483,48,48);place(v,label("叶读",22,forest,true),73,493,80,30)
        let groups=names+["导入书籍","在线找书","手机书架","列表管理"]
        for (i,s) in groups.enumerated(){
            let y=422-i*39-(i>=4 ? 32:0)
            let b=NSButton(title:"  "+s,image:NSImage(systemSymbolName:icons[i],accessibilityDescription:s)!,target:self,action:#selector(navigate(_:)))
            b.tag=i;b.isBordered=false;b.imagePosition = .imageOnly;b.contentTintColor=forest
            b.font = .systemFont(ofSize:14,weight:.medium);b.wantsLayer=true;b.layer?.cornerRadius=9
            b.image=nil
            b.title=""
            let icon=NSImageView(image:NSImage(systemSymbolName:icons[i],accessibilityDescription:s)!)
            icon.contentTintColor=forest
            place(v,b,14,y,144,34)
            place(v,icon,32,y+7,20,20)
            place(v,label(s,14,forest),64,y+5,92,23)
            let overlay=NSButton(title:"",target:self,action:#selector(navigate(_:)))
            overlay.tag=i;overlay.isBordered=false;overlay.setAccessibilityLabel(s)
            place(v,overlay,14,y,144,34)
            filters.append(b)
        }
        place(v,label("今日阅读",12,mist),28,83,120,20)
        place(v,stats,28,54,130,24);place(v,total,28,29,134,21)
        place(v,heading,204,508,240,38)
        field.placeholderString="搜索书名、作者或来源";field.delegate=self
        place(v,field,577,514,230,28)
        let art=Landscape();art.wantsLayer=true;art.layer?.cornerRadius=15;art.layer?.masksToBounds=true;art.banner=true
        place(v,art,204,355,603,135)
        place(v,label("正在阅读",12,rgb(0xCDE6CD),true),228,451,200,20)
        place(v,current,227,410,395,36);place(v,progress,228,380,393,22)
        let resume=NSButton(title:"继续阅读  →",target:self,action:#selector(back))
        resume.isBordered=false;resume.wantsLayer=true;resume.layer?.cornerRadius=17
        resume.layer?.backgroundColor=rgb(0xFFF6DC).cgColor
        resume.attributedTitle=NSAttributedString(string:"继续阅读  →",attributes:[.foregroundColor:forest,.font:NSFont.systemFont(ofSize:14,weight:.semibold)])
        place(v,resume,670,375,115,34)
        place(v,count,205,310,501,24)
        scroller.drawsBackground=false;scroller.hasVerticalScroller=true;scroller.scrollerStyle = .overlay
        scroller.documentView=grid
        place(v,scroller,194,12,637,296)
    }
    func show(){
        owner.stop()
        if window.contentView?.subviews.isEmpty==true{setup()}
        field.stringValue=""
        current.stringValue=owner.title.stringValue
        progress.stringValue=owner.info.stringValue
        reload()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil);window.makeFirstResponder(nil)
    }
    @objc func back(){window.orderOut(nil);owner.reveal()}
    @objc func navigate(_ button:NSButton){
        switch button.tag{
        case 0...3:filter=button.tag;field.stringValue="";reload()
        case 4:
            let p=NSOpenPanel();p.allowedContentTypes=bookTypes;p.allowsMultipleSelection=true
            if p.runModal() == .OK {
                var paths=prefs.stringArray(forKey:"shelf") ?? []
                for u in p.urls where !paths.contains(u.path){paths.append(u.path)}
                prefs.set(paths,forKey:"shelf");filter=1;field.stringValue="";reload()
            }
        case 5:window.orderOut(nil);owner.browse()
        case 6:window.orderOut(nil);owner.online.showPhone()
        default:window.orderOut(nil);owner.displayTab(0)
        }
    }
    func controlTextDidChange(_ obj:Notification){reload()}
    func reload(){
        stats.stringValue=owner.duration(prefs.integer(forKey:owner.todayKey))
        total.stringValue="累计 "+owner.duration(prefs.integer(forKey:"readingTotal"))
        heading.stringValue=names[filter]
        for (i,b) in filters.enumerated(){b.layer?.backgroundColor=(i==filter ? rgb(0xD2E3D6):NSColor.clear).cgColor}
        let locals=(prefs.stringArray(forKey:filter==3 ? "recent":"shelf") ?? []).map{path->Volume in
            let u=URL(fileURLWithPath:path)
            let name=prefs.string(forKey:"display."+path) ?? u.deletingPathExtension().lastPathComponent
            return Volume(id:path,title:name,kind:u.pathExtension.uppercased(),detail:prefs.string(forKey:"progress."+path) ?? "未读")
        }
        let remote=owner.online.books.compactMap{b->Volume? in
            if filter==3 && b.last==nil{return nil}
            let n=b.chapters.firstIndex{$0.url==b.last}
            let progress=n.map{"第 \($0+1) 章"} ?? "未读"
            return Volume(id:b.id,title:b.book.title,kind:b.legado == nil ? "在线":"Legado",detail:b.unread>0 ? "新增 \(b.unread) 章":progress,book:b)
        }
        let q=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        items=(filter==1 ? locals:filter==2 ? remote:locals+remote).filter{v in
            q.isEmpty || [v.title,v.book?.source ?? "",v.book?.book.author ?? ""].contains{$0.localizedCaseInsensitiveContains(q)}
        }
        let dates=prefs.dictionary(forKey:"lastVisits") as? [String:Double] ?? [:]
        items=items.enumerated().sorted{a,b in
            let x=dates[a.element.id] ?? 0,y=dates[b.element.id] ?? 0
            return x==y ? a.offset<b.offset:x>y
        }.map{$0.element}
        count.stringValue="共 \(items.count) 本    ·    最近阅读优先"
        grid.subviews.forEach{$0.removeFromSuperview()}
        let height=max(296,((items.count+3)/4)*263)
        grid.frame=NSRect(x:0,y:0,width:618,height:height)
        if items.isEmpty{
            let empty=label(q.isEmpty ? "书架还空着，导入一本书或去在线找书吧。":"没有匹配的书籍",15,mist)
            empty.alignment = .center
            place(grid,empty,10,146,595,26)
        }
        for (i,item) in items.enumerated(){
            let tile=NSView()
            place(grid,tile,155*(i%4),height-260-(i/4)*263,151,259)
            let art=Landscape()
            art.seed=Int(digest(item.title).prefix(4),radix:16) ?? i
            art.wantsLayer=true;art.layer?.cornerRadius=6;art.layer?.masksToBounds=true
            place(tile,art,10,63,134,185)
            let text=label(item.title,18,.white,true)
            text.font=NSFont(name:"Songti SC Bold",size:19) ?? text.font
            text.maximumNumberOfLines=3;text.cell?.wraps=true;text.cell?.isScrollable=false
            place(tile,text,26,162,106,65)
            if item.book==nil {CoverStore.apply(item.id,to:art,above:text)}
            let cardName=label(item.title,14,forest,true)
            place(tile,cardName,10,32,134,22)
            place(tile,label(item.kind+"   ·   "+item.detail,12,mist),10,9,136,20)
            let button=CoverButton(title:"",target:self,action:#selector(choose(_:)))
            button.isBordered=false;button.tag=i;button.wantsLayer=true;button.layer?.cornerRadius=9
            button.toolTip=item.title+"\n"+(item.book?.source ?? item.id)
            button.setAccessibilityLabel(item.title)
            let context=NSMenu()
            let commands=item.book==nil ? ["在访达中显示",filter==3 ? "移除最近记录":"移出本地书架"]:["查看章节目录","检查更新","整本缓存"]
            for (action,title) in commands.enumerated(){
                let item=context.addItem(withTitle:title,action:#selector(manage(_:)),keyEquivalent:"")
                item.target=self;item.tag=action;item.representedObject=i
            }
            button.menu=context
            place(tile,button,0,0,151,259)
        }
        grid.scroll(NSPoint(x:0,y:height-296))
    }
    @objc func manage(_ sender:NSMenuItem){
        guard let index=sender.representedObject as? Int,items.indices.contains(index) else{return}
        let item=items[index]
        if let book=item.book {
            guard let n=owner.online.books.firstIndex(where:{$0.id==book.id}) else{reload();return}
            window.orderOut(nil)
            owner.browse()
            owner.online.render(0,n)
            switch sender.tag{
            case 0:owner.online.displayDirectory(n)
            case 1:owner.online.refresh(book)
            default:owner.online.whole()
            }
        }else if sender.tag==0{
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.id)])
        }else{
            let key=filter==3 ? "recent":"shelf"
            prefs.set((prefs.stringArray(forKey:key) ?? []).filter{$0 != item.id},forKey:key)
            reload()
        }
    }
    @objc func choose(_ button:NSButton){
        guard items.indices.contains(button.tag) else{return}
        let v=items[button.tag];window.orderOut(nil)
        if let b=v.book {
            owner.reveal()
            owner.online.read(b,b.chapters.firstIndex{$0.url==b.last} ?? 0)
        }else{owner.load(URL(fileURLWithPath:v.id));owner.reveal()}
    }
}
