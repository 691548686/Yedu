import Cocoa

final class Extras {
    var origins=[String]()
    var replacement:SerialBook?
    var transfer:Task<Void,Never>?
    var token=0
    var preload:Task<Void,Never>?
    var timer:Timer?
    var checking:Task<Void,Never>?
    let schedule=NSPopUpButton()
    let ahead=NSButton()
    let swap=NSButton(),download=NSButton()
    let editor=NSPanel(contentRect:NSRect(x:0,y:0,width:640,height:530),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
    var fields=[String:NSTextField]()
    var editing:Rule=[:]
}

extension Online {
    func setupExtras(){
        let x=extra
        let root=panel.contentView!
        x.swap.title="换源";x.swap.target=self;x.swap.action = #selector(swapSource)
        x.download.title="整本缓存";x.download.target=self;x.download.action = #selector(whole)
        x.swap.bezelStyle = .rounded;x.download.bezelStyle = .rounded
        x.ahead.setButtonType(.switch)
        x.ahead.title="预载下一章"
        x.ahead.target=self;x.ahead.action = #selector(changeAhead)
        x.ahead.state=prefs.object(forKey:"preload") as? Bool == false ? .off:.on
        x.schedule.addItems(withTitles:["定时追更关闭","每小时追更","每 6 小时追更","每天追更"])
        x.schedule.selectItem(at:prefs.integer(forKey:"interval"))
        x.schedule.target=self;x.schedule.action = #selector(setSchedule)
        let gap=NSView()
        panelRow(root,centerY:539,[x.swap,x.download,x.ahead,gap,
            NSButton(title:"全部查更",target:self,action:#selector(checkAll)),x.schedule],flex:gap)
        setSchedule()
    }

    @objc func changeAhead(){
        prefs.set(extra.ahead.state == .on,forKey:"preload")
        if extra.ahead.state == .off {
            if !reader.flow.demand.contains(1){reader.flow.tasks[1]?.cancel()}
        }else{reader.warmNext()}
    }
    func activeBook()->SerialBook?{
        if mode==0 && books.indices.contains(table.selectedRow){return books[table.selectedRow]}
        if mode==2,let i=selected{return books[i]}
        return nil
    }
    @objc func whole(){
        guard let b=activeBook() else{return}
        let missing=b.chapters.filter{!cached(b,$0)}
        guard !missing.isEmpty else{note("全部章节均已缓存");return}
        downloadMissing(b,missing)
    }
    func downloadMissing(_ b:SerialBook,_ links:[Link]){
        extra.preload?.cancel()
        guard extra.transfer==nil else{note("已有整本缓存任务，请先停止或等待完成");return}
        extra.token+=1
        let token=extra.token
        extra.transfer=Task{@MainActor in
            defer {
                if token==self.extra.token {
                    self.extra.transfer=nil
                    self.cancel.isEnabled=self.busy
                    self.extra.download.title="整本缓存"
                }
            }
            do{
            var failed=0,success=0,streak=0
            for l in links {
                try Task.checkCancellation()
                self.extra.download.title="\(success+failed+1)/\(links.count)"
                if self.job==nil {self.note("整本缓存 · \(b.book.title) · \(success+failed+1)/\(links.count) · 失败 \(failed)")}
                do{_=try await self.content(b,l);success+=1;streak=0}
                catch{try Task.checkCancellation();failed+=1;streak+=1}
                if streak>=3{break}
                try await Task.sleep(nanoseconds:650_000_000)
            }
            if self.mode==2 && self.selectedID==b.id{self.render(2,self.table.selectedRow)}
            self.note("新增缓存 \(success) 章，失败 \(failed) 章，未尝试 \(links.count-success-failed) 章。再次点击可续传。")
            }catch{}
        }
        note("准备缓存 \(links.count) 章…")
    }

    @objc func searchAll(){multi(nil)}
    @objc func swapSource(){
        guard let b=activeBook() else{return}
        query.stringValue=b.book.title
        multi(b)
    }
    func multi(_ old:SerialBook?){
        let term=query.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let pool=rules.filter{$0["title"] != old?.source}
        guard !pool.isEmpty else{note("没有其他书源，请先导入");return}
        guard !term.isEmpty else{note("请输入书名或作者");return}
        let session=network
        run("正在搜索 \(pool.count) 个书源…"){
            self.results=[];self.extra.origins=[];self.extra.replacement=old
            self.render(1)
            var failed=0,finished=0
            await withTaskGroup(of:(String,[Link]?).self){group in
                var index=0
                func enqueue(){
                    guard index<pool.count,!Task.isCancelled else{return}
                    let r=pool[index];index+=1
                    group.addTask{(r["title"]!,try? await Engine(rule:r,session:session).search(term))}
                }
                for _ in 0..<4{enqueue()}
                for await (name,hits) in group {
                    if Task.isCancelled{group.cancelAll();return}
                    finished+=1
                    if let hits {
                        self.extra.origins+=Array(repeating:name,count:hits.count)
                        self.results+=hits
                        if self.mode==1 {self.render(1,self.table.selectedRow)}
                    } else {failed+=1}
                    self.note("搜索 \(finished)/\(pool.count) · \(self.results.count) 本 · \(failed) 源失败")
                    enqueue()
                }
            }
            try Task.checkCancellation()
            self.note("共 \(self.results.count) 本 · \(failed) 源失败 · "+(old==nil ? "双击查看目录":"请核对书名及作者，双击定位章节。原书将保留。"))
        }
    }

    func match(_ old:SerialBook,_ links:[Link])->Int?{
        guard let last=old.chapters.first(where:{$0.url==old.last}) else{return nil}
        func normalize(_ s:String)->String{s.filter{!$0.isWhitespace}}
        let exact=links.indices.filter{normalize(links[$0].title)==normalize(last.title)}
        if exact.count==1{return exact[0]}
        func number(_ s:String)->String?{
            guard let r=s.range(of:#"第[零〇一二三四五六七八九十百千万两0-9０-９]+[章节回]"#,options:.regularExpression) else{return nil}
            return String(s[r])
        }
        guard let n=number(normalize(last.title)) else{return nil}
        let hits=links.indices.filter{number(normalize(links[$0].title))==n}
        return hits.count==1 ? hits[0]:nil
    }

    @objc func setSchedule(){
        extra.timer?.invalidate()
        let n=extra.schedule.indexOfSelectedItem
        prefs.set(n,forKey:"interval")
        if n==0{extra.checking?.cancel();return}
        let period=Double([0,1,6,24][n])*3600
        extra.timer=Timer.scheduledTimer(withTimeInterval:period,repeats:true){[weak self] _ in self?.checkAll()}
        note("叶读运行期间每 \(Int(period/3600)) 小时检查一次在线书架")
    }
    @objc func checkAll(){
        guard extra.checking==nil,!books.isEmpty,!damaged else{return}
        let list=books
        note("正在检查书架更新…")
        extra.checking=Task{@MainActor in
            defer{self.extra.checking=nil;self.cancel.isEnabled=self.busy}
            var total=0,failed=0
            for b in list {
                if Task.isCancelled{return}
                do {
                    let links=try await self.directoryFor(b)
                    try Task.checkCancellation()
                    guard let i=self.books.firstIndex(where:{$0.id==b.id}) else{continue}
                    let old=Set(self.books[i].chapters.map{$0.url})
                    guard old.isSubset(of:Set(links.map{$0.url})) else{failed+=1;continue}
                    let count=links.count-old.count
                    if count>0 {
                        let before=self.books[i]
                        self.books[i].chapters=links;self.books[i].unread+=count
                        do{try self.persist()}catch{self.books[i]=before;throw error}
                        total+=count
                    }
                }catch{failed+=1}
                if Task.isCancelled{return}
                if self.mode==0{self.render(0,self.table.selectedRow)}
                if self.job==nil{self.note("全部查更 · 新增 \(total) 章 · \(failed) 本异常，已保留原目录")}
                try? await Task.sleep(nanoseconds:450_000_000)
            }
        }
        cancel.isEnabled=true
    }
}

private let schema=[
("title","书源名"),("host","站点地址"),("queryUrl","搜索地址（%s）"),("queryMethod","请求方式"),("queryParams","POST 参数"),("queryCharset","关键词编码"),("bookNameXpath","书名 XPath"),("bookMainpageXpath","书籍链接 XPath"),("bookAuthorXpath","作者 XPath"),("enableChapterPage","独立目录页"),("chapterPageXpath","目录入口 XPath"),("chapterTitleXpath","章节标题 XPath"),("chapterUrlXpath","章节链接 XPath"),("enableChapterNext","目录分页"),("chapterNextUrlXpath","下页链接 XPath"),("chapterNextKeywordXpath","下页文字 XPath"),("chapterNextKeyword","目录下页关键词"),("contentXpath","正文 XPath"),("enableContentNext","正文分页"),("contentNextUrlXpath","正文下页链接 XPath"),("contentNextKeywordXpath","正文下页文字 XPath"),("contentNextKeyword","正文下页关键词"),("contentFilterType","正文过滤"),("contentFilterKeyword","关键词或正则")]
extension Online {
    @objc func editSource(){
        let x=extra,p=x.editor
        x.editing=source ?? [:]
        p.title="书源规则 · 改名后另存为新书源"
        p.level = .floating;p.isReleasedWhenClosed=false
        if x.fields.isEmpty {
            let scroll=NSScrollView(frame:NSRect(x:12,y:62,width:616,height:454))
            scroll.hasVerticalScroller=true
            let v=NSView(frame:NSRect(x:0,y:0,width:594,height:CGFloat(schema.count*39)))
            for (i,pair) in schema.enumerated(){
                let y=(schema.count-i-1)*39+6
                let l=NSTextField(labelWithString:pair.1)
                l.frame=NSRect(x:12,y:y+2,width:146,height:22)
                let field=NSTextField(frame:NSRect(x:160,y:y,width:421,height:26))
                field.font = .monospacedSystemFont(ofSize:12,weight:.regular)
                field.placeholderString=["queryMethod":"0 GET / 1 POST","queryCharset":"0 自动 / 1 UTF-8 / 2 GBK","contentFilterType":"0 关闭 / 1 关键词 / 2 正则"][pair.0] ?? (pair.0.hasPrefix("enable") ? "0 关闭 / 1 开启":pair.0)
                field.toolTip=field.placeholderString
                x.fields[pair.0]=field
                v.addSubview(l);v.addSubview(field)
            }
            scroll.documentView=v;scroll.contentView.scroll(to:NSPoint(x:0,y:v.frame.height-scroll.contentSize.height))
            p.contentView?.addSubview(scroll)
            let space=NSView()
            panelRow(p.contentView!,centerY:32,[
                NSButton(title:"新建",target:self,action:#selector(clearEditor)),space,
                NSButton(title:"取消",target:self,action:#selector(closeEditor)),
                NSButton(title:"保存",target:self,action:#selector(saveEditor))],flex:space)
        }
        for (k,f) in x.fields {f.stringValue=x.editing[k] ?? ""}
        p.center();p.makeKeyAndOrderFront(nil)
    }
    @objc func clearEditor(){
        extra.editing=[:]
        for f in extra.fields.values{f.stringValue=""}
        extra.editor.makeFirstResponder(extra.fields["title"])
    }
    @objc func closeEditor(){extra.editor.orderOut(nil)}
    @objc func saveEditor(){
        do{
            var r=extra.editing
            for (k,f) in extra.fields {r[k]=f.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)}
            if r["title"] != extra.editing["title"] && rules.contains(where:{$0["title"]==r["title"]}) {throw RuleError("已有同名书源，请换一个名称")}
            for (k,label) in schema where k.hasPrefix("enable") || ["queryMethod","queryCharset","contentFilterType"].contains(k){
                if r[k]=="" {r[k]="0"}
                let values=["queryCharset","contentFilterType"].contains(k) ? ["0","1","2"]:["0","1"]
                guard values.contains(r[k] ?? "") else{throw RuleError(label+" 的可选值为 "+values.joined(separator:"、"))}
            }
            let req=try Engine(rule:r).request("测试",false)
            let page=try Page("<html><body></body></html>",req.url!)
            for (k,v) in r where k.hasSuffix("Xpath") && !v.isEmpty {_=try page.values(v)}
            if r["contentFilterType"]=="2"{_=try NSRegularExpression(pattern:r["contentFilterKeyword"] ?? "")}
            try install(JSONEncoder().encode(r))
            closeEditor()
        }catch{
            let alert=NSAlert();alert.messageText="未保存书源";alert.informativeText=error.localizedDescription;alert.runModal()
        }
    }
}
