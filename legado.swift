import Cocoa

struct Legado:Codable {
    let base:URL
    let address:String
    func url(_ action:String,_ query:[URLQueryItem]=[])throws->URL{
        guard var c=URLComponents(url:base.appendingPathComponent(action),resolvingAgainstBaseURL:false) else{throw RuleError("无效的服务地址")}
        if !query.isEmpty{
            c.queryItems=query
            c.percentEncodedQuery=c.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        }
        guard let u=c.url else{throw RuleError("无效的书籍链接")}
        return u
    }
    func chaptersURL()throws->URL{try url("getChapterList",[URLQueryItem(name:"url",value:address)])}
    func chapterURL(_ index:Int)throws->URL{
        try url("getBookContent",[URLQueryItem(name:"url",value:address),URLQueryItem(name:"index",value:String(index))])
    }
    static func request(_ url:URL,_ network:URLSession,_ body:[String:Any]?=nil)async throws->Any{
        var req=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        if let body {
            req.httpMethod="POST"
            req.httpBody=try JSONSerialization.data(withJSONObject:body)
            req.setValue("application/json; charset=utf-8",forHTTPHeaderField:"Content-Type")
        }
        let (d,r)=try await network.data(for:req)
        try Task.checkCancellation()
        guard let response=r as? HTTPURLResponse,(200...299).contains(response.statusCode) else{throw RuleError("Legado 服务请求失败，请检查地址和端口")}
        guard let obj=try JSONSerialization.jsonObject(with:d) as? [String:Any] else{throw RuleError("服务返回的内容不是 Legado 数据")}
        guard obj["isSuccess"] as? Bool == true else{throw RuleError(obj["errorMsg"] as? String ?? "Legado 未确认请求成功")}
        return obj["data"] ?? NSNull()
    }
    func directory(_ session:URLSession)async throws->[Link]{
        guard let rows=try await Self.request(chaptersURL(),session) as? [[String:Any]],!rows.isEmpty else{throw RuleError("手机端没有返回目录")}
        return try rows.enumerated().map{n,row in
            let index=row["index"] as? Int ?? n
            guard index==n,let title=row["title"] as? String else{throw RuleError("目录序号不连续，请先在手机端刷新目录")}
            return Link(title:title,url:try chapterURL(index))
        }
    }
}
final class Phone {
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:512,height:266),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
    let address=NSTextField(),picker=NSPopUpButton(),status=NSTextField(wrappingLabelWithString:"")
    var shelf=[(SerialBook,Int,Int)]()
    var task:Task<Void,Never>?
    var base:URL?
}
extension Online {
    func directoryFor(_ b:SerialBook)async throws->[Link]{
        if let client=b.legado {
            let links=try await client.directory(network)
            guard zip(b.chapters,links).allSatisfy({$0.title==$1.title}) else{throw RuleError("手机目录顺序有变化，已保留缓存。请从 Legado 重新打开。")}
            return links
        }
        return try await engine(b.source).directory(b.book.url)
    }
    @objc func showPhone(){
        let p=phone.panel
        if phone.address.superview==nil{
            p.title="叶读 · Legado 手机书架";p.level = .floating;p.isReleasedWhenClosed=false;p.center()
            func put(_ v:NSView,_ x:Int,_ y:Int,_ width:Int,_ h:Int=28){
                v.frame=NSRect(x:x,y:y,width:width,height:h);p.contentView?.addSubview(v)
            }
            put(NSTextField(labelWithString:"在手机「阅读」中开启 Web 服务，输入同一局域网的服务地址。"),20,221,475)
            phone.address.placeholderString="http://192.168.1.100:1122"
            phone.address.stringValue=prefs.string(forKey:"legadoBase") ?? ""
            phone.address.target=self;phone.address.action = #selector(connectPhone)
            panelRow(p.contentView!,centerY:197,[phone.address,
                NSButton(title:"连接 / 刷新",target:self,action:#selector(connectPhone))],flex:phone.address)
            put(phone.picker,16,139,480,31)
            phone.status.textColor = .secondaryLabelColor
            phone.status.stringValue="只连接你信任的设备。打开时读取手机进度，平时只保存到 Mac。"
            put(phone.status,20,69,470,59)
            let space=NSView()
            panelRow(p.contentView!,centerY:34,[NSButton(title:"写回当前阅读进度…",target:self,action:#selector(uploadProgress)),
                space,NSButton(title:"从手机进度打开",target:self,action:#selector(openPhoneBook))],flex:space)
        }
        NSApp.activate(ignoringOtherApps:true)
        p.makeKeyAndOrderFront(nil)
    }
    func phoneBase()throws->URL{
        var s=phone.address.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if !s.contains("://"){s="http://"+s}
        let u=try webURL(s)
        guard u.query==nil,u.fragment==nil,u.password==nil else{throw RuleError("请填写不带参数的服务地址")}
        return u
    }
    func phoneJob(_ status:String,_ action:@escaping @MainActor ()async throws->Void){
        phone.task?.cancel()
        phone.status.stringValue=status
        phone.task=Task{@MainActor in
            do{try Task.checkCancellation();try await action()}
            catch{if !Task.isCancelled{self.phone.status.stringValue=error.localizedDescription}}
        }
    }
    @objc func connectPhone(){
        phone.shelf=[];phone.base=nil;phone.picker.removeAllItems()
        phoneJob("正在读取手机书架…"){
            let base=try self.phoneBase()
            let payload=try await Legado.request(base.appendingPathComponent("getBookshelf"),self.network)
            guard let items=payload as? [[String:Any]] else{throw RuleError("书架数据格式不匹配")}
            for item in items {
                guard let name=item["name"] as? String,let address=item["bookUrl"] as? String,!address.isEmpty else{continue}
                let client=Legado(base:base,address:address)
                let link=Link(title:name,url:try client.chaptersURL(),author:item["author"] as? String ?? "")
                let b=SerialBook(source:"Legado · "+(base.host ?? ""),book:link,chapters:[],legado:client)
                self.phone.shelf.append((b,item["durChapterIndex"] as? Int ?? 0,item["durChapterPos"] as? Int ?? 0))
                let label="\(self.phone.shelf.count). "+name+" · "+link.author+" · "+(item["durChapterTitle"] as? String ?? "")
                self.phone.picker.addItem(withTitle:label)
            }
            self.phone.base=base
            prefs.set(base.absoluteString,forKey:"legadoBase")
            self.phone.status.stringValue="已连接，共 \(self.phone.shelf.count) 本。选书后从手机进度打开，之后可在在线书架继续阅读。"
        }
    }
    @objc func openPhoneBook(){
        let i=phone.picker.indexOfSelectedItem
        guard phone.shelf.indices.contains(i),phone.base == (try? phoneBase()) else{phone.status.stringValue="请先连接或刷新书架";return}
        let (original,index,offset)=phone.shelf[i]
        phoneJob("正在加载目录及正文…"){
            var b=original
            b.chapters=try await self.directoryFor(b)
            guard b.chapters.indices.contains(index) else{throw RuleError("手机进度与目录不一致，请先在手机刷新")}
            let l=b.chapters[index]
            let old=self.books.firstIndex{$0.id==b.id}
            if let old,!zip(self.books[old].chapters,b.chapters).allSatisfy({$0.title==$1.title}) || self.books[old].chapters.count>b.chapters.count {
                throw RuleError("手机目录与本地章节不一致，已保留原书以免缓存错位")
            }
            try FileManager.default.createDirectory(at:self.root,withIntermediateDirectories:true)
            let text=try await self.content(b,l)
            try Task.checkCancellation()
            self.cancelJob()
            b.last=l.url
            let previous=self.books
            if let old {self.books[old]=b}else{self.books.insert(b,at:0)}
            do{try self.persist()}catch{self.books=previous;throw error}
            prefs.set(l.title.utf16.count+2+min(max(0,offset),text.utf16.count),forKey:b.chapterID(l))
            self.present(b,l,text)
            self.phone.status.stringValue="已打开 "+b.book.title
            self.phone.panel.orderOut(nil)
            self.reader.reveal()
        }
    }
    @objc func uploadProgress(){
        guard let b=books.first(where:{$0.id==reading}),let client=b.legado,client.base==(try? phoneBase()),let n=b.chapters.firstIndex(where:{$0.url==b.last}) else{phone.status.stringValue="请先打开此设备的 Legado 书籍";return}
        let l=b.chapters[n]
        let offset=max(0,reader.relativePosition-l.title.utf16.count-2)
        let a=NSAlert()
        a.messageText="覆盖手机端《"+b.book.title+"》的进度？"
        a.informativeText=client.base.absoluteString+"\n"+l.title+" · 正文位置 \(offset)"
        a.addButton(withTitle:"写回手机");a.addButton(withTitle:"取消")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        phoneJob("正在写入…"){
            try await self.sendProgress(b,client,n,offset)
            self.phone.status.stringValue="手机已确认写入进度。重新打开前请刷新书架。"
            self.phone.base=nil
        }
    }
    func sendProgress(_ b:SerialBook,_ client:Legado,_ n:Int,_ offset:Int)async throws{
        let body:[String:Any]=["name":b.book.title,"author":b.book.author,"bookUrl":client.address,"durChapterIndex":n,"durChapterTitle":b.chapters[n].title,"durChapterPos":offset,"durChapterTime":Int64(Date().timeIntervalSince1970*1000)]
        _=try await Legado.request(client.url("saveBookProgress"),network,body)
    }
}
