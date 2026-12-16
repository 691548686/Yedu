import Cocoa

struct Entry {
    let title: String
    let detail: String
    var path: String? = nil
    var offset: Int = 0
    var length: Int = 0
}

extension Reader: NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    func setupLibrary() {
        library.title = "叶读 · 阅读工具"
        library.isReleasedWhenClosed = false
        library.level = .floating
        library.delegate = self
        library.center()
        let root = library.contentView!
        func put(_ v: NSView, _ x:Int,_ y:Int,_ width:Int,_ height:Int) {
            v.frame = NSRect(x:x,y:y,width:width,height:height)
            root.addSubview(v)
        }
        tabs.target = self
        tabs.action = #selector(refresh)
        tabs.segmentDistribution = .fillEqually
        put(tabs,16,454,448,30)
        query.delegate = self
        put(query,20,414,440,28)
        let container = NSScrollView()
        table.addTableColumn(NSTableColumn(identifier:.init("entry")))
        table.headerView = nil
        table.rowHeight = 53
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.doubleAction = #selector(visit)
        table.style = .fullWidth
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        container.hasVerticalScroller = true
        container.documentView = table
        put(container,20,65,440,338)
        table.sizeLastColumnToFit()
        countLabel.textColor = .secondaryLabelColor
        countLabel.lineBreakMode = .byTruncatingTail
        for (i,b) in [removeButton,extra,visitButton].enumerated() {
            b.target = self
            b.action = [#selector(removeRow),#selector(addRow),#selector(visit)][i]
            b.bezelStyle = .rounded
        }
        panelRow(root,centerY:33,[countLabel,removeButton,extra,visitButton],flex:countLabel)
        visitButton.keyEquivalent = "\r"

    }

    @objc func shelf(){ displayTab(0) }
    @objc func bookmarks(){ displayTab(2) }
    @objc func search(){ displayTab(3) }
    func displayTab(_ index:Int) {
        stop()
        tabs.selectedSegment = index
        refresh()
        NSApp.activate(ignoringOtherApps:true)
        library.makeKeyAndOrderFront(nil)
        library.makeFirstResponder(query)
        query.selectText(nil)
    }
    func controlTextDidChange(_ obj: Notification){ rebuild() }
    @objc func refresh(){
        query.stringValue = ""
        query.placeholderString = ["筛选书名","筛选最近读过的书","筛选本书书签","输入正文关键词，双击结果跳转","搜索章节标题"][tabs.selectedSegment]
        removeButton.isHidden = tabs.selectedSegment >= 3
        removeButton.title = ["移出书架","移除记录","删除书签","",""][tabs.selectedSegment]
        extra.title = ["添加书籍","打开书籍","添加书签","",""][tabs.selectedSegment]
        extra.isHidden = tabs.selectedSegment >= 3
        visitButton.title = tabs.selectedSegment < 2 ? "打开" : "跳转"
        rebuild()
    }

    func remember(_ path:String) {
        for list in ["shelf","recent"] {
            var paths = prefs.stringArray(forKey:list) ?? []
            paths.removeAll{$0 == path}
            paths.insert(path,at:0)
            prefs.set(list == "recent" ? Array(paths.prefix(50)):paths,forKey:list)
        }
    }
    var markKey:String { "marks." + key }
    var marks:[Int] { prefs.array(forKey:markKey) as? [Int] ?? [] }
    @objc func mark(){
        let i = relativePosition
        if !marks.contains(i) { prefs.set((marks + [i]).sorted(),forKey:markKey) }
        bookmarks()
        if let n = entries.firstIndex(where:{$0.offset == i+flow.base}) {
            table.selectRowIndexes([n],byExtendingSelection:false)
            table.scrollRowToVisible(n)
        }
    }
    func excerpt(_ text:NSString,_ start:Int)->String {
        let location = min(start,text.length)
        let range = NSRange(location:location,length:min(95,text.length-location))
        return text.substring(with:text.rangeOfComposedCharacterSequences(for:range))
            .replacingOccurrences(of:"\n",with:" ").trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func rebuild(){
        entries = []
        let mode = tabs.selectedSegment
        let term = query.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if mode < 2 {
            var paths = prefs.stringArray(forKey:mode == 0 ? "shelf":"recent") ?? []
            if mode == 0 { paths.sort{ ($0 as NSString).lastPathComponent.localizedStandardCompare(($1 as NSString).lastPathComponent) == .orderedAscending } }
            for path in paths {
                let url = URL(fileURLWithPath:path)
                let name = url.deletingPathExtension().lastPathComponent
                if term.isEmpty || name.localizedCaseInsensitiveContains(term) {
                    let percent = prefs.string(forKey:"progress."+path) ?? "未读"
                    entries.append(Entry(title:name,detail:percent+"   ·   "+url.deletingLastPathComponent().path,path:path))
                }
            }
        } else {
            let text = paper.string as NSString
            if mode == 4 {
                for (n,section) in toc.enumerated() where term.isEmpty || section.0.localizedCaseInsensitiveContains(term) {
                    entries.append(Entry(title:section.0,detail:"第 \(n+1) 节    ·    \(100*section.1/max(1,text.length))%",offset:section.1))
                }
            } else if mode == 2 {
                for offset in marks {
                    let i=offset+flow.base
                    let s = excerpt(text,i)
                    let chapter = toc.last{$0.1<=i}?.0 ?? "正文"
                    if term.isEmpty || (chapter+s).localizedCaseInsensitiveContains(term) {
                        entries.append(Entry(title:s,detail:chapter+"   ·   \(100*i/max(1,text.length))%",offset:i))
                    }
                }
            } else if !term.isEmpty {
                var cursor = 0
                while cursor < text.length && entries.count < 1000 {
                    let r = text.range(of:term,options:.caseInsensitive,range:NSRange(location:cursor,length:text.length-cursor))
                    if r.location == NSNotFound { break }
                    entries.append(Entry(title:excerpt(text,r.location),detail:chapterLabel(r.location),offset:r.location,length:r.length))
                    cursor = NSMaxRange(r)
                }
            }
        }
        countLabel.stringValue = entries.isEmpty ? (mode == 3 && term.isEmpty ? "搜索当前书籍":"暂无记录") : (mode == 3 && entries.count == 1000 ? "显示前 1000 条":"共 \(entries.count) 条")
        table.reloadData()
        if !entries.isEmpty { table.selectRowIndexes([0],byExtendingSelection:false); table.scrollRowToVisible(0) }
        visitButton.isEnabled = !entries.isEmpty
        removeButton.isEnabled = !entries.isEmpty
    }
    func numberOfRows(in tableView:NSTableView)->Int { entries.count }
    func tableView(_ tableView:NSTableView,viewFor column:NSTableColumn?,row:Int)->NSView? {
        let e = entries[row]
        let v = NSView(frame:NSRect(x:0,y:0,width:400,height:53))
        for (i,s) in [e.title,e.detail].enumerated() {
            let label = NSTextField(labelWithString:s)
            label.frame = NSRect(x:9,y:i == 0 ? 26:4,width:380,height:21)
            label.autoresizingMask = [.width]
            label.lineBreakMode = i == 0 ? .byTruncatingTail:.byTruncatingMiddle
            label.font = .systemFont(ofSize:i == 0 ? 14:12,weight:i == 0 ? .medium:.regular)
            label.textColor = i == 0 ? .labelColor:.secondaryLabelColor
            v.addSubview(label)
        }
        return v
    }
    @objc func visit(){
        guard entries.indices.contains(table.selectedRow) else{return}
        let e = entries[table.selectedRow]
        library.orderOut(nil)
        if let path = e.path { load(URL(fileURLWithPath:path)) }
        else {
            jump(e.offset)
            if e.length > 0 { paper.showFindIndicator(for:NSRange(location:e.offset,length:e.length)) }
        }
        reveal()
    }
    @objc func addRow(){
        if tabs.selectedSegment == 2 { mark();return }
        let p = NSOpenPanel()
        p.allowedContentTypes = bookTypes
        p.allowsMultipleSelection = true
        if p.runModal() == .OK {
            var paths = prefs.stringArray(forKey:"shelf") ?? []
            for u in p.urls where !paths.contains(u.path) { paths.append(u.path) }
            prefs.set(paths,forKey:"shelf")
            if p.urls.count == 1,let u = p.url { library.orderOut(nil);load(u);reveal() }
            else { shelf() }
        }
    }
    @objc func removeRow(){
        guard entries.indices.contains(table.selectedRow) else{return}
        let e = entries[table.selectedRow]
        if let path = e.path {
            let list = tabs.selectedSegment == 0 ? "shelf":"recent"
            prefs.set((prefs.stringArray(forKey:list) ?? []).filter{$0 != path},forKey:list)
        } else if tabs.selectedSegment == 2 { prefs.set(marks.filter{$0 != e.offset-flow.base},forKey:markKey) }
        rebuild()
    }
    @objc func setSpeed(){
        prefs.set(speed.doubleValue,forKey:"speed")
        speed.toolTip = "\(Int(speed.doubleValue)) 点 / 秒"
    }
    func stop(){
        scenes.waiting=false;endVoice()
        timer?.invalidate()
        timer = nil
        play.image = NSImage(systemSymbolName:"play.fill",accessibilityDescription:"自动滚动")
    }
    @objc func autoplay(){
        if timer != nil { stop();return }
        endVoice()
        if single {captionTick();return}
        play.image = NSImage(systemSymbolName:"pause.fill",accessibilityDescription:"暂停")
        if options.timed {
            let t=Timer(timeInterval:options.delay,repeats:true){[weak self] _ in
                guard let self else{return}
                if self.scroll.contentView.bounds.maxY>=self.paper.frame.height-1 {
                    if !self.extend(1){self.stop()}
                }else{self.page(true)}
            }
            timer=t;RunLoop.main.add(t,forMode:.common);return
        }
        var y = scroll.contentView.bounds.minY
        let t = Timer(timeInterval:1/30.0,repeats:true){[weak self] _ in
            guard let self else{return}
            let current = self.scroll.contentView.bounds.minY
            if abs(current-y)>2 { y=current }
            y += self.speed.doubleValue/30
            self.move(y-current)
            if y >= self.paper.frame.height-self.scroll.contentSize.height {
                y=max(0,self.paper.frame.height-self.scroll.contentSize.height)
                if !self.extend(1){self.stop()}
            }
        }
        timer = t
        RunLoop.main.add(t,forMode:.common)
    }
}
