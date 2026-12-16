import Cocoa
import Carbon
import CryptoKit

let prefs = UserDefaults.standard
func decode(_ d:Data)->String? {
 if d.starts(with:[255,254]) || d.starts(with:[254,255]) {return String(data:d,encoding:.utf16)}
 let gb = String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
 return String(data:d,encoding:.utf8)?.trimmingCharacters(in:CharacterSet(charactersIn:"\u{feff}")) ?? String(data:d,encoding:gb)
}
func chapters(_ s:String,custom:Bool=false)->[(String,Int)] {
 let standard = try! NSRegularExpression(pattern:#"(?im)^[ \t　]*(?:第[ 〇零一二三四五六七八九十百千万两0-9０-９]+[章节回卷部篇幕集]|序章|楔子|前言|尾声|后记|番外|chapter\s+\d+)[^\r\n]{0,64}"#)
 let rule=custom ? prefs.string(forKey:"tocPattern") ?? "":""
 let r=rule.isEmpty ? standard:((try? NSRegularExpression(pattern:rule,options:.anchorsMatchLines)) ?? standard)
 let ns=s as NSString
 return r.matches(in:s,range:NSRange(location:0,length:s.utf16.count)).filter{$0.range.length>0 && $0.range.length<=200}.map{(ns.substring(with:$0.range).trimmingCharacters(in:.whitespaces),$0.range.location)}
}
class Window:NSWindow {
 // The borderless reader has no system title bar. Leave controls and text to AppKit.
 func canDragWindow(at point:NSPoint)->Bool {
    guard let r=delegate as? Reader, let root=contentView,
          let hit=root.hitTest(point) else{return false}
    if hit === root || hit === r.title || hit === r.info {return true}
    if hit === r.paper || hit === r.scroll.contentView {
        let x=r.scroll.convert(point,from:nil).x
        let inset=r.paper.textContainerInset.width
        return x < inset || x > r.scroll.bounds.width-inset
    }
    var view:NSView?=hit
    while let current=view {
        if current is NSControl {return false}
        if current === r.top || current === r.bottom {return true}
        view=current.superview
    }
    return false
 }
 override func sendEvent(_ event:NSEvent){
    if event.type == .leftMouseDown, canDragWindow(at:event.locationInWindow) {
        performDrag(with:event)
        return
    }
    super.sendEvent(event)
 }
 override var canBecomeKey:Bool { true }
 override var canBecomeMain:Bool { true }
}
class Paper:NSTextView {
 override func mouseDown(with e:NSEvent){
    let reader=NSApp.delegate as? Reader
    if e.modifierFlags.contains(.option) || (reader?.focus==true && !e.modifierFlags.contains(.shift)){window?.performDrag(with:e)}
    else{reader?.stop();super.mouseDown(with:e)}
 }
 override func menu(for event:NSEvent)->NSMenu? { (NSApp.delegate as? Reader)?.menu }
 override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation { .copy }
 override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
 guard let u = sender.draggingPasteboard.readObjects(forClasses:[NSURL.self])?.first as? URL else{return false}
 (NSApp.delegate as? Reader)?.load(u);return true
 }
}
let sample = """
第一章　雨停之前

　　晚班渡船离岸时，雨还在下。阿禾从大衣口袋里摸出一张旧船票，发现背面多了一行蓝色的小字。

　　“到了对岸，记得替我把灯关掉。”

　　她抬起头。河对岸的旧车站拆了已有七年，站台那盏绿灯却还亮着。隔着一层细密的雨，它像一颗刚刚发芽的豆子。

　　船老大递给她一把伞，说，今天末班车晚点，你还赶得上。


第二章　站台

　　石阶上长满青苔。阿禾沿着铁轨向前走，看见一只胖得出奇的橘猫蹲在售票窗口里，尾巴有一下没一下地扫着算盘。

　　“去哪儿？”它问。

　　“七年前。”她说。

　　猫用爪子把那张船票推了回来。“坐过站了。往回走，第二个路口左转。”


第三章　回程

　　路口是一间小小的厨房。父亲正低着头，认真地给一碗面撒上葱花。收音机里播着明天的天气，晴，偏南风二级。

　　“回来了？”他顺手把筷子递给她。

　　阿禾点点头，坐下来，直到把碗里最后一口汤喝完。出门时，她踮起脚，轻轻拉了一下灯绳。


尾声

　　对岸的绿灯熄了。雨也停了。


叶读  ·  使用提示

点左上角文件夹打开电子书，或把文件拖到正文。拖动书名或正文两侧留白移动窗口，也可以按住 ⌥ 拖动正文，空格翻页，方向键滚动。按 Esc 恢复普通模式，菜单栏图标始终可以找回窗口。
"""

class Reader:NSObject,NSApplicationDelegate,NSWindowDelegate {
 let library=NSPanel(contentRect:NSRect(x:0,y:0,width:480,height:500),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
 let tabs=NSSegmentedControl(labels:["本地","最近","书签","搜索","目录"],trackingMode:.selectOne,target:nil,action:nil)
 let table=NSTableView(), query=NSSearchField(), countLabel=NSTextField(labelWithString:"")
 let removeButton=NSButton(), extra=NSButton(), visitButton=NSButton()
 let speed=NSSlider(value:25,minValue:5,maxValue:120,target:nil,action:nil)
 var entries=[Entry](),timer:Timer?,play=NSButton(),currentPath:String?
 let w=Window(contentRect:NSRect(x:0,y:0,width:530,height:640),styleMask:[.borderless,.resizable],backing:.buffered,defer:false)
 let paper=Paper(), scroll=NSScrollView(), top=NSStackView(), bottom=NSStackView(), menu=NSMenu()
 let title=NSTextField(labelWithString:""), info=NSTextField(labelWithString:"")
 let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
 let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:394,height:584),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
 var toc=[(String,Int)](), key="", focus=false, pinned=false, busy=false
 var bg:CGFloat=1, ink:CGFloat=1, size:CGFloat=20
 var pin=NSButton()
 let scenes=SceneStore(),voice=Narrator()
 lazy var home=CollectionPanel(self)
 let options=ReadingOptions()
 let flow=ChapterFlow()
 let track=ReadingBar()
 var lastActivity=Date()
 var loadingID=UUID()
 lazy var online=Online(self)
 let controls=Controls()
 var single:Bool {controls.frame != nil}
 let jade=NSColor(srgbRed:0.16,green:0.48,blue:0.39,alpha:1)
 func button(_ icon:String,_ tip:String,_ action:Selector)->NSButton {
 let b=NSButton(image:NSImage(systemSymbolName:icon,accessibilityDescription:tip)!,target:self,action:action)
 b.isBordered=false;b.toolTip=tip;b.contentTintColor=jade;b.widthAnchor.constraint(equalToConstant:30).isActive=true
 return b
 }
 func applicationDidFinishLaunching(_ n:Notification){
 w.center();w.minSize=NSSize(width:360,height:160);w.isOpaque=false;w.backgroundColor = .clear;w.delegate=self;w.isReleasedWhenClosed=false
 w.setFrameAutosaveName("reading")
 let v=w.contentView!;v.wantsLayer=true;v.layer?.cornerRadius=15;v.layer?.masksToBounds=true
 for view in [top,scroll,bottom] {view.translatesAutoresizingMaskIntoConstraints=false;v.addSubview(view)}
 w.isMovable=true
 title.toolTip="拖动书名移动窗口";info.toolTip="拖动此处移动窗口"
 top.spacing=7;bottom.spacing=8;top.distribution = .fill;bottom.distribution = .fill;title.alignment = .center;info.alignment = .center
 pin=button("pin","置顶",#selector(togglePin))
 title.font = .systemFont(ofSize:14,weight:.medium);title.lineBreakMode = .byTruncatingMiddle
 info.font = .monospacedDigitSystemFont(ofSize:12,weight:.regular);info.lineBreakMode = .byTruncatingTail
 for l in [title,info] {l.setContentHuggingPriority(.defaultLow,for:.horizontal);l.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)}
 [button("folder","打开电子书  ⌘O",#selector(open)),button("list.bullet","章节目录",#selector(listChapters)),title,pin,button("textformat.size","阅读设置",#selector(settings)),button("viewfinder","极简模式  Esc 返回",#selector(simple)),button("minus","隐藏到菜单栏",#selector(hide))].forEach{top.addArrangedSubview($0)}
 play=button("play.fill","自动滚动 / 暂停  P",#selector(autoplay))
 [button("books.vertical","书架  ⌘L",#selector(collection)),button("magnifyingglass","全文搜索  ⌘F",#selector(search)),button("bookmark","添加书签  ⌘D",#selector(mark)),info,play,button("chevron.left","上一页",#selector(prev)),button("chevron.right","下一页",#selector(next))].forEach{bottom.addArrangedSubview($0)}
 NSLayoutConstraint.activate([top.leadingAnchor.constraint(equalTo:v.leadingAnchor,constant:14),top.trailingAnchor.constraint(equalTo:v.trailingAnchor,constant:-14),top.topAnchor.constraint(equalTo:v.topAnchor),top.heightAnchor.constraint(equalToConstant:52),bottom.leadingAnchor.constraint(equalTo:v.leadingAnchor,constant:16),bottom.trailingAnchor.constraint(equalTo:v.trailingAnchor,constant:-16),bottom.bottomAnchor.constraint(equalTo:v.bottomAnchor),bottom.heightAnchor.constraint(equalToConstant:42),scroll.leadingAnchor.constraint(equalTo:v.leadingAnchor),scroll.trailingAnchor.constraint(equalTo:v.trailingAnchor)])
 normal=[scroll.topAnchor.constraint(equalTo:top.bottomAnchor),scroll.bottomAnchor.constraint(equalTo:bottom.topAnchor,constant:-15)]
 full=[scroll.topAnchor.constraint(equalTo:v.topAnchor),scroll.bottomAnchor.constraint(equalTo:v.bottomAnchor)]
 NSLayoutConstraint.activate(normal)
 scroll.drawsBackground=false;scroll.hasVerticalScroller=false
 paper.drawsBackground=false;paper.isEditable=false;paper.isSelectable=true;paper.isVerticallyResizable=true;paper.autoresizingMask=[.width];paper.textContainer?.widthTracksTextView=true;paper.textContainerInset=NSSize(width:25,height:12)
 scroll.documentView=paper;paper.registerForDraggedTypes([.fileURL])
 item.button?.image=NSImage(systemSymbolName:"leaf.fill",accessibilityDescription:"叶读")
    ?? NSImage(systemSymbolName:"text.book.closed.fill",accessibilityDescription:"叶读")
 item.menu=menu
 for (t,a) in [("显示 / 隐藏",#selector(toggle)),("恢复普通窗口",#selector(recover)),("打开电子书…",#selector(open)),("阅读设置…",#selector(settings)),("极简模式",#selector(simple)),("窗口置顶",#selector(togglePin)),("鼠标穿透",#selector(pass)),("退出叶读",#selector(quit))] {menu.addItem(withTitle:t,action:a,keyEquivalent:"").target=self}
 installReading()
 menu.addItem(withTitle:"复制所选文字    ⌘C",action:#selector(NSText.copy(_:)),keyEquivalent:"").target=paper
 menu.addItem(withTitle:"翻页与排版    ⌘G",action:#selector(advanced),keyEquivalent:"").target=self
 setupPanel()
 setupLibrary()
 for (label,selector) in [("书架    ⌘L",#selector(collection)),("搜索    ⌘F",#selector(search)),("本书书签",#selector(bookmarks)),("自动滚动 / 暂停    P",#selector(autoplay))] {
 menu.insertItem(withTitle:label,action:selector,keyEquivalent:"",at:menu.items.count-1).target=self
 }
 setupControls()
 installScenes()
 menu.insertItem(withTitle:"Legado 手机书架",action:#selector(Online.showPhone),keyEquivalent:"",at:9).target=online
 online.setup()
 menu.insertItem(withTitle:"在线阅读    ⌘K",action:#selector(browse),keyEquivalent:"",at:9).target=self
 top.insertArrangedSubview(button("globe","在线阅读  ⌘K",#selector(browse)),at:1)
 NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak self] e in
 guard let self else{return e}
 if e.window === self.options.panel || e.window === self.home.window || e.window === self.online.phone.panel || e.window === self.online.extra.editor || e.window === self.library || e.window === self.online.panel {
 if e.keyCode == 53 { e.window?.orderOut(nil);self.reveal();return nil }
 if e.modifierFlags.contains(.command),let k=e.charactersIgnoringModifiers,let action=["v":"paste:","c":"copy:","a":"selectAll:","x":"cut:"][k] {NSApp.sendAction(NSSelectorFromString(action),to:nil,from:nil);return nil}
 return e
 }
 guard e.window===self.w else{return e}
 if e.modifierFlags.contains(.command) && [123,124].contains(e.keyCode){self.chapter(e.keyCode==124);return nil}
 if e.modifierFlags.contains(.command){switch e.charactersIgnoringModifiers {case "c":self.paper.copy(nil);case "a":self.paper.selectAll(nil);case "r":self.toggleVoice();case "2":self.switchScene(3);case "g":self.advanced();case "k":self.browse();case "1":self.singleLine();case ",":self.settings();case "l":self.collection();case "d":self.mark();case "f":self.search();case "o":self.open();case "q":self.quit();case "w":self.hide();default:return e}}
 else {switch e.keyCode {case 35:self.autoplay();case 53:self.recover();case 49,124,121:self.next();case 123,116:self.prev();case 125:self.scrollLine(38);case 126:self.scrollLine(-38);default:return e}}
 return nil}
 v.layoutSubtreeIfNeeded()
 if pending==nil && online.resume() {} else if let path=pending ?? prefs.string(forKey:"last"),FileManager.default.fileExists(atPath:path){load(URL(fileURLWithPath:path))}else{show(sample,"渡口  ·  试读","demo")}
 NotificationCenter.default.addObserver(self,selector:#selector(update),name:NSView.boundsDidChangeNotification,object:scroll.contentView)
 scroll.contentView.postsBoundsChangedNotifications=true
 if scenes.original != nil && !paper.string.isEmpty {switchScene(0)}
 reveal()
 }
 var normal=[NSLayoutConstraint](),full=[NSLayoutConstraint](),pending:String?
 func application(_ application:NSApplication,open urls:[URL]){if let u=urls.first {if normal.isEmpty{pending=u.path}else{load(u);recover()}}}
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{recover();return true}
 func reveal(){controls.inside=false;NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)}
 @objc func hide(){options.panel.orderOut(nil);home.window.orderOut(nil);online.phone.task?.cancel();online.phone.panel.orderOut(nil);online.closeEditor();online.panel.orderOut(nil);controls.options.orderOut(nil);controls.peek=false;w.level=(pinned || single) ? .floating:.normal;stop();library.orderOut(nil);closeColors();panel.orderOut(nil);w.orderOut(nil)}
 @objc func toggle(){if w.isVisible{hide()}else{w.ignoresMouseEvents=false;menu.items[6].state = .off;reveal()}}
 @objc func recover(){controls.peek=false;if scenes.original != nil {switchScene(0)};controls.checks[3].state = .off;changeFlags();if single{singleLine()};if focus{simple()};w.ignoresMouseEvents=false;menu.items[6].state = .off;bg=1;ink=1;sliders[1].doubleValue=100;sliders[2].doubleValue=100;saveControls();paint();reveal()}
 @objc func quit(){NSApp.terminate(nil)}
 @objc func togglePin(){pinned.toggle();w.level=(pinned || single) ? .floating:.normal;pin.image=NSImage(systemSymbolName:pinned ? "pin.fill":"pin",accessibilityDescription:"置顶");menu.items[5].state=pinned ? .on:.off}
 @objc func pass(){w.ignoresMouseEvents.toggle();menu.items[6].state=w.ignoresMouseEvents ? .on:.off}
 @objc func simple(){if single{singleLine();return};NSLayoutConstraint.deactivate(focus ? full:normal);focus.toggle();top.isHidden=focus;bottom.isHidden=focus;NSLayoutConstraint.activate(focus ? full:normal);menu.items[4].state=focus ? .on:.off;paint()}
 @objc func open(){let p=NSOpenPanel();p.allowedContentTypes=bookTypes;if p.runModal() == .OK,let u=p.url{load(u);reveal()}}
 func load(_ u:URL){
 let request=UUID()
 loadingID=request
 let work={ () throws -> BookText in
     var book=try BookText.open(u)
     if book.sections.count<2{
         let found=chapters(book.text,custom:u.pathExtension.lowercased()=="txt")
         if !found.isEmpty{book.sections=found}
     }
     return book
 }
 if ((try? u.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)>1_048_576{
     let previous=title.stringValue
     title.stringValue="正在载入 "+u.lastPathComponent
     DispatchQueue.global(qos:.userInitiated).async{
         let result=Result{try work()}
         DispatchQueue.main.async{
             guard self.loadingID==request else{return}
             self.title.stringValue=previous
             self.finishLoad(u,result)
         }
     }
 }else{finishLoad(u,Result{try work()})}
 }
 func finishLoad(_ u:URL,_ result:Result<BookText,Error>){
 do {
 let book=try result.get()
 flow.clear();online.stop();online.reading=nil;prefs.removeObject(forKey:"lastOnline");currentPath=u.path;remember(u.path);prefs.set(u.path,forKey:"last")
 let name=book.title?.isEmpty==false ? book.title!:u.deletingPathExtension().lastPathComponent
 prefs.set(name,forKey:"display."+u.path);recordVisit(u.path)
 show(book.text,name,SHA256.hash(data:Data(u.path.utf8)).description,book.sections)
 }catch{
 if key.isEmpty{show(sample,"渡口  ·  试读","demo")}
 let a=NSAlert();a.messageText="无法打开 "+u.lastPathComponent;a.informativeText=error.localizedDescription;a.runModal()
 }
 }
 func show(_ s:String,_ name:String,_ id:String,_ sections:[(String,Int)]?=nil){
 loadingID=UUID()
 busy=true;if single{singleLine()};stop();library.orderOut(nil);busy=true;key=id;title.stringValue=name;toc=sections ?? chapters(s);paper.string=s;style();jump(prefs.integer(forKey:key));busy=false;update()
 }
 func position()->Int{paper.characterIndexForInsertion(at:NSPoint(x:paper.textContainerOrigin.x+5,y:scroll.contentView.bounds.minY+paper.textContainerOrigin.y+size*0.5))}
 @objc func update(){
 guard !busy,!key.isEmpty else{return}
 lastActivity=Date()
 let i=position();let chapterPercent=follow(i);if chapterPercent==nil && prefs.integer(forKey:key) != i {prefs.set(i,forKey:key)}
 let percent=chapterPercent ?? (100*scroll.contentView.bounds.minY/max(1,paper.frame.height-scroll.contentSize.height))
 clipPartialLine()
 track.fraction=min(1,max(0,percent/100))
 if let path=currentPath { let value=String(format:"%.1f%%",max(0,min(100,percent))); if prefs.string(forKey:"progress."+path) != value {prefs.set(value,forKey:"progress."+path)} }
 info.stringValue=String(format:"%.1f%%    ",max(0,min(100,percent)))+chapterLabel(i)
 }
 func jump(_ i:Int){
 let y=lineY(i)
 paper.scroll(NSPoint(x:0,y:y))
 }
 func scrollLine(_ d:CGFloat){
 if d>0 && scroll.contentView.bounds.maxY>=paper.frame.height-1 && extend(1){return}
 if d<0 && scroll.contentView.bounds.minY<=0 && extend(-1){return}
 move(d)
 }
 func move(_ d:CGFloat){if single{advanceLine(d>0);return};paper.scroll(NSPoint(x:0,y:scroll.contentView.bounds.minY+d))}
 @objc func next(){if scroll.contentView.bounds.maxY>=paper.frame.height-1 && extend(1){return};page(true)}
 @objc func prev(){if scroll.contentView.bounds.minY<=0 && extend(-1){return};page(false)}
 @objc func listChapters(){if let i=online.books.firstIndex(where:{$0.id==online.reading}){browse();online.displayDirectory(i);return};displayTab(4)
 if let row=toc.lastIndex(where:{$0.1<=position()}){table.selectRowIndexes([row],byExtendingSelection:false);table.scrollRowToVisible(row)}
 }
 var sliders=[NSSlider]()
 var values=[NSTextField]()
 let fonts=NSPopUpButton(),background=NSColorWell(),foreground=NSColorWell()
 let themes=NSSegmentedControl(labels:["暖纸","素白","松绿","夜读","自定"],trackingMode:.selectOne,target:nil,action:nil)
}
let app=NSApplication.shared
let reader=Reader()
app.delegate=reader
app.setActivationPolicy(.accessory)
app.run()
