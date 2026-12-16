import Cocoa

struct SerialBook: Codable {
    let source:String
    let book:Link
    var chapters:[Link]
    var last:URL?
    var unread=0
    var legado:Legado?
    var id:String{digest(source+"|"+book.url.absoluteString)}
    func chapterID(_ link:Link)->String{"online."+id+"."+digest(link.url.absoluteString)}
}
final class Online: NSObject,NSTableViewDataSource,NSTableViewDelegate {
    unowned let reader:Reader
    let extra=Extras()
    let phone=Phone()
    var rules:Rules = []
    var books=[SerialBook]()
    var results=[Link]()
    var selectedID="",resultSource=""
    var reading:String?
    var job:Task<Void,Never>?
    var generation=0
    var damaged=false
    static func onlineDirectory(in support:URL)->URL {
        return support.appendingPathComponent("app.yedu.reader/Online",isDirectory:true)
    }
    var root=Online.onlineDirectory(in:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0])
    var selected:Int? {books.firstIndex{$0.id==selectedID}}
    var source:Rule? {rules.indices.contains(picker.indexOfSelectedItem) ? rules[picker.indexOfSelectedItem]:nil}
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:660,height:570),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
    let picker=NSPopUpButton()
    let query=NSSearchField()
    let tabs=NSSegmentedControl(labels:["在线书架","搜索结果","章节目录"],trackingMode:.selectOne,target:nil,action:nil)
    let table=NSTableView()
    let message=NSTextField(labelWithString:"")
    let primary=NSButton(),secondary=NSButton(),third=NSButton(),cancel=NSButton()
    var mode:Int {tabs.selectedSegment}
    var rows:[(String,String)]=[]
    var network=URLSession(configuration:.ephemeral)
    init(_ owner:Reader){reader=owner;super.init()}
    func file(_ b:SerialBook,_ link:Link)->URL {root.appendingPathComponent(b.chapterID(link)+".txt")}
    func cached(_ b:SerialBook,_ link:Link)->Bool{FileManager.default.fileExists(atPath:file(b,link).path)}
    func persist()throws{
        guard !damaged else{throw RuleError("书架文件异常，已暂停写入")}
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try JSONEncoder().encode(books).write(to:root.appendingPathComponent("books.json"),options:.atomic)
    }
    func setup(){
        panel.title="叶读 · 在线阅读"
        panel.isReleasedWhenClosed=false
        panel.level = .floating
        panel.center()
        rules=prefs.array(forKey:"readerRules") as? Rules ?? []
        if let d=try? Data(contentsOf:root.appendingPathComponent("books.json")){
            do {books=try JSONDecoder().decode([SerialBook].self,from:d)}
            catch {damaged=true}
        }
        func put(_ v:NSView,_ x:Int,_ y:Int,_ width:Int,_ height:Int=30){
            v.frame=NSRect(x:x,y:y,width:width,height:height);panel.contentView?.addSubview(v)
        }
        func action(_ title:String,_ selector:Selector)->NSButton {
            NSButton(title:title,target:self,action:selector)
        }
        let root=panel.contentView!
        picker.target=self;picker.action = #selector(changedSource)
        picker.cell?.lineBreakMode = .byTruncatingTail
        panelRow(root,centerY:497,[picker,action("编辑源",#selector(editSource)),
            action("导入 JSON",#selector(importFile)),action("获取示例",#selector(examples)),
            action("移除源",#selector(removeSource))],flex:picker)
        query.placeholderString="输入书名或作者"
        query.target=self;query.action = #selector(search);query.sendsWholeSearchString=true
        panelRow(root,centerY:455,[query,action("Legado",#selector(showPhone)),
            action("全源搜索",#selector(searchAll)),action("搜索",#selector(search))],flex:query)
        tabs.target=self;tabs.action = #selector(tabChanged);tabs.segmentDistribution = .fillEqually
        put(tabs,17,398,626,32)
        let scroll=NSScrollView()
        table.addTableColumn(NSTableColumn(identifier:.init("online")))
        table.headerView=nil;table.rowHeight=47;table.style = .fullWidth
        table.dataSource=self;table.delegate=self;table.target=self;table.doubleAction = #selector(openRow)
        scroll.hasVerticalScroller=true;scroll.documentView=table
        put(scroll,20,100,620,288);table.sizeLastColumnToFit()
        message.font = .systemFont(ofSize:12);message.textColor = .secondaryLabelColor;message.lineBreakMode = .byTruncatingTail
        put(message,22,66,616,23)
        cancel.title="停止"
        for (button,selector) in [(cancel,#selector(stop)),(third,#selector(more)),
                                  (secondary,#selector(alternate)),(primary,#selector(openRow))] {
            button.target=self;button.action=selector;button.bezelStyle = .rounded
        }
        let spacer=NSView()
        panelRow(root,centerY:33,[cancel,spacer,third,secondary,primary],flex:spacer)
        primary.keyEquivalent="\r"
        setupExtras()
        reloadSources()
        render(0)
        note(damaged ? "书架文件无法读取，已暂停写入":rules.isEmpty ? "请导入 Reader 的 bs.json，或从 GitHub 获取原版示例。":"双击书籍继续阅读，刷新目录可检查更新。")
    }
    var busy:Bool {job != nil || extra.checking != nil || extra.transfer != nil}
    func note(_ s:String){message.stringValue=s;message.toolTip=s;cancel.isEnabled=busy}
    func reloadSources(){
        picker.removeAllItems()
        for r in rules {picker.addItem(withTitle:r["title"] ?? "")}
        if let name=prefs.string(forKey:"chosenSource"){picker.selectItem(withTitle:name)}
        if rules.isEmpty {picker.addItem(withTitle:"尚未添加书源")}
        picker.isEnabled = !rules.isEmpty
    }
    @objc func changedSource(){prefs.set(picker.titleOfSelectedItem,forKey:"chosenSource")}
    func install(_ d:Data)throws{
        let added=try importRules(d)
        for r in added {
            if let i=rules.firstIndex(where:{$0["title"]==r["title"]}){rules[i]=r}
            else{rules.append(r)}
        }
        prefs.set(rules,forKey:"readerRules")
        reloadSources()
        picker.selectItem(withTitle:added[0]["title"]!)
        changedSource()
        note("已载入 \(added.count) 条规则，共 \(rules.count) 个书源。同名规则已更新。")
    }
    @objc func importFile(){
        let p=NSOpenPanel();p.allowedContentTypes=[.json]
        if p.runModal() == .OK,let u=p.url {
            do{try install(Data(contentsOf:u))}catch{note(error.localizedDescription)}
        }
    }
    @objc func removeSource(){
        guard let r=source else{return}
        let a=NSAlert();a.messageText="移除「"+(r["title"] ?? "")+"」？";a.informativeText="书架与已缓存章节会保留。";a.addButton(withTitle:"移除");a.addButton(withTitle:"取消")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        rules.remove(at:picker.indexOfSelectedItem);prefs.set(rules,forKey:"readerRules");reloadSources();note("已移除书源")
    }
    @objc func examples(){
        run("正在获取 Reader 示例…"){
            let u=URL(string:"https://raw.githubusercontent.com/binbyu/Reader/6cb54406cf20adf2d6f7bc53efd90f7781bf6d3a/misc/bs.json")!
            let (data,_)=try await self.network.data(from:u)
            try Task.checkCancellation()
            try self.install(data)
        }
    }
    @objc func stop(){extra.token+=1;extra.transfer?.cancel();extra.transfer=nil;extra.download.title="整本缓存";extra.checking?.cancel();extra.preload?.cancel();cancelJob()}
    func cancelJob(){generation+=1;job?.cancel();job=nil;note("已停止，已下载的章节仍然保留")}
    func run(_ text:String,_ action:@escaping @MainActor () async throws->Void){
        cancelJob()
        let token=generation
        job=Task{@MainActor in
            do{try Task.checkCancellation();try await action()}
            catch{if !Task.isCancelled{self.note(error.localizedDescription)}}
            if token==self.generation{self.job=nil;self.cancel.isEnabled=self.busy}
        }
        note(text)
    }
    @objc func search(){
        guard let r=source else{note("请先添加书源");return}
        let term=query.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !term.isEmpty else{return}
        run("正在搜索…"){
            let hits=try await Engine(rule:r,session:self.network).search(term)
            try Task.checkCancellation()
            self.extra.origins=Array(repeating:r["title"]!,count:hits.count);self.extra.replacement=nil;self.results=hits;self.resultSource=r["title"]!
            self.render(1)
            self.note("\(self.resultSource) · 匹配 \(hits.count) 本"+(hits.isEmpty ? "，请换关键词或检查规则":"，双击加入书架并打开目录"))
        }
    }
    func render(_ tab:Int,_ highlight:Int?=nil){
        tabs.selectedSegment=tab
        rows=[]
        primary.title=["继续阅读","加入并看目录","阅读此章"][tab]
        secondary.title=["查看目录","","刷新目录"][tab]
        third.title=["检查更新","","缓存 10 章"][tab]
        if tab==0 {
            rows=books.map{b in
                let current=b.chapters.first{$0.url==b.last}?.title ?? "尚未阅读"
                return (b.book.title+(b.unread>0 ? "   ·   新增 \(b.unread) 章":""),"\(b.source)   ·   \(b.chapters.count) 章   ·   \(current)")
            }
        } else if tab==1 {
            rows=zip(results,extra.origins).map{($0.title,$0.author+"   ·   "+$1)}
            if extra.replacement != nil{primary.title="定位到新源目录"}
        } else if let i=selected {
            let b=books[i]
            rows=b.chapters.map{($0.title,($0.url==b.last ? "上次阅读   ·   ":"")+(cached(b,$0) ? "已缓存":"在线")+"   ·   "+b.book.title)}
        }
        table.reloadData()
        if !rows.isEmpty {
            let n=min(max(0,highlight ?? 0),rows.count-1)
            table.selectRowIndexes([n],byExtendingSelection:false);table.scrollRowToVisible(n)
        }
        extra.swap.isEnabled=tab != 1 && !rows.isEmpty
        extra.download.isEnabled=extra.swap.isEnabled
        primary.isEnabled = !rows.isEmpty
        secondary.isHidden=tab==1;third.isHidden=tab==1
        secondary.isEnabled = !rows.isEmpty;third.isEnabled = !rows.isEmpty
    }
    @objc func tabChanged(){
        if mode==2,let i=selected {displayDirectory(i)}
        else{render(mode);note(mode==0 ? "选择书籍后可检查更新":"请选择书源搜索，或从在线书架打开目录。")}
    }
    func displayDirectory(_ i:Int){
        let b=books[i];selectedID=b.id
        render(2,b.chapters.firstIndex{$0.url==b.last})
        note("\(b.book.title) · 共 \(b.chapters.count) 章。缓存从所选章节开始。")
    }
    func numberOfRows(in tableView:NSTableView)->Int{rows.count}
    func tableView(_ tableView:NSTableView,viewFor column:NSTableColumn?,row:Int)->NSView?{
        let v=NSView(frame:NSRect(x:0,y:0,width:600,height:47))
        for (i,text) in [rows[row].0,rows[row].1].enumerated(){
            let l=NSTextField(labelWithString:text);l.frame=NSRect(x:9,y:i==0 ? 24:3,width:579,height:20)
            l.lineBreakMode = .byTruncatingTail;l.font = .systemFont(ofSize:i==0 ? 14:12)
            l.textColor=i==0 ? .labelColor:.secondaryLabelColor;v.addSubview(l)
        }
        return v
    }
    @objc func openRow(){
        let n=table.selectedRow
        guard rows.indices.contains(n) else{return}
        if mode==1 {refresh(SerialBook(source:extra.origins[n],book:results[n],chapters:[]),from:extra.replacement)}
        else if mode==0 {let b=books[n];read(b,b.chapters.firstIndex{$0.url==b.last} ?? 0)}
        else if let i=selected {read(books[i],n)}
    }
    @objc func alternate(){
        let n=table.selectedRow
        guard rows.indices.contains(n) else{return}
        if mode==0 {displayDirectory(n)}
        else if let i=selected {refresh(books[i])}
    }
    @objc func more(){
        let n=table.selectedRow
        guard rows.indices.contains(n) else{return}
        if mode==0 {refresh(books[n]);return}
        guard let i=selected else{return}
        let b=books[i]
        run("正在缓存…"){
            let end=min(n+10,b.chapters.count)
            for j in n..<end {
                try Task.checkCancellation()
                self.note("正在缓存 \(j-n+1) / \(end-n)")
                _=try await self.content(b,b.chapters[j])
                if self.selectedID==b.id && self.mode==2{self.render(2,n)}
                try await Task.sleep(nanoseconds:350_000_000)
            }
            self.note("已缓存所选范围的 \(end-n) 章")
        }
    }
    func engine(_ name:String)throws->Engine{
        guard let r=rules.first(where:{$0["title"]==name}) else{throw RuleError("请重新导入书源："+name)}
        return Engine(rule:r,session:network)
    }
    func refresh(_ book:SerialBook,from previous:SerialBook?=nil){
        run("正在获取目录…"){
            let links=try await self.directoryFor(book)
            try Task.checkCancellation()
            let i=self.books.firstIndex{$0.id==book.id}
            var b=i.map{self.books[$0]} ?? book
            let old=Set(b.chapters.map{$0.url})
            let count=links.filter{!old.contains($0.url)}.count
            guard old.isSubset(of:Set(links.map{$0.url})) else{throw RuleError("更新目录缺少原章节，已保留旧目录。请检查书源。")}
            b.chapters=links
            if i != nil {b.unread+=count}
            if let i {self.books[i]=b}else{self.books.insert(b,at:0)}
            do{try self.persist()}catch{if let i{self.books[i]=book}else{self.books.removeFirst()};throw error}
            if let previous{
                self.selectedID=b.id
                let matched=self.match(previous,links)
                self.render(2,matched)
                self.note(matched==nil ? "未找到唯一对应章节，请手动选择。原书和进度已保留。":"已定位到对应章，请核对后双击阅读。原书和进度已保留。")
                return
            }
            self.displayDirectory(i ?? 0)
            self.note("\(b.book.title) · 共 \(links.count) 章"+(i==nil ? "，已加入在线书架":"，本次新增 \(count) 章"))
        }
    }
    func content(_ b:SerialBook,_ link:Link)async throws->String{
        let u=file(b,link)
        if let text=try? String(contentsOf:u,encoding:.utf8),!text.isEmpty{return text}
        let text:String
        if let client=b.legado{
            guard let index=b.chapters.firstIndex(where:{$0.url==link.url}),try client.chapterURL(index)==link.url else{throw RuleError("章节地址与目录不一致")}
            guard let value=try await Legado.request(link.url,network) as? String,!value.isEmpty else{throw RuleError("手机没有返回章节正文")}
            text=value
        }else{text=try await engine(b.source).chapter(link.url)}
        try Task.checkCancellation()
        try text.write(to:u,atomically:true,encoding:.utf8)
        return text
    }
    func present(_ b:SerialBook,_ link:Link,_ text:String){
        reader.recordVisit(b.id);reading=b.id;selectedID=b.id
        prefs.set(b.id,forKey:"lastOnline")
        reader.currentPath=nil
        let part=Segment(link,text)
        let offset=prefs.integer(forKey:b.chapterID(link))
        reader.flow.clear()
        reader.flow.parts=[part]
        reader.show(part.text,b.book.title+" · "+link.title,b.chapterID(link),[(link.title,0)])
        if offset>reader.position()+2 && reader.scroll.contentView.bounds.maxY>=reader.paper.frame.height-1 {
            reader.flow.pendingOffset=offset
        }
        reader.warmNext()
        panel.orderOut(nil)
    }
    func resume()->Bool{
        guard let id=prefs.string(forKey:"lastOnline"),let b=books.first(where:{$0.id==id}),let l=b.chapters.first(where:{$0.url==b.last}),let text=try? String(contentsOf:file(b,l),encoding:.utf8) else{return false}
        present(b,l,text);return true
    }
    func read(_ b:SerialBook,_ n:Int,fromWheel:Bool=false){
        guard b.chapters.indices.contains(n) else{return}
        let link=b.chapters[n]
        extra.preload?.cancel()
        run("正在打开 "+link.title){
            do {
                let text=try await self.content(b,link)
                try Task.checkCancellation()
                guard let i=self.books.firstIndex(where:{$0.id==b.id}) else{return}
                self.books[i].last=link.url
                if n==b.chapters.count-1{self.books[i].unread=0}
                try self.persist()
                let visible=self.panel.isVisible
                self.note("已缓存 · "+link.title)
                let keepLine=fromWheel && self.reader.single
                self.present(b,link,text)
                if fromWheel {
                    self.reader.jump(0)
                    if keepLine {self.reader.singleLine()}
                    self.reader.update()
                }
                if visible {self.reader.reveal()}
            } catch {
                if !Task.isCancelled && !self.panel.isVisible {self.panel.orderFront(nil)}
                throw error
            }
        }
    }
    func step(_ delta:Int,fromWheel:Bool=false)->Bool{
        guard let reading,let b=books.first(where:{$0.id==reading}),let i=b.chapters.firstIndex(where:{$0.url==b.last}),b.chapters.indices.contains(i+delta) else{return false}
        if let part=reader.flow.parts.first(where:{$0.link.url==b.chapters[i+delta].url}){
            reader.jump(part.start)
        }else if job==nil {read(b,i+delta,fromWheel:true)}
        return true
    }
}
extension Reader {
    @objc func browse(){
        stop()
        online.render(0,online.books.firstIndex{$0.id==online.reading})
        if !online.busy && !online.rules.isEmpty {online.note("选择书籍检查更新，或在上方搜索。只访问你信任的书源。")}
        NSApp.activate(ignoringOtherApps:true)
        online.panel.makeKeyAndOrderFront(nil)
        online.panel.makeFirstResponder(online.query)
    }
}
