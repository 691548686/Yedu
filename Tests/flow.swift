setbuf(stdout,nil)
let a=reader,o=a.online
let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("tests/"+CommandLine.arguments[1])
o.root=root
func tick(_ seconds:Double=0.45){RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
if CommandLine.arguments.count>2 {
 a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
 tick()
 print("restart",a.title.stringValue,a.relativePosition,prefs.integer(forKey:"checkpoint"))
 assert(a.key==prefs.string(forKey:"checkpointKey") && abs(a.relativePosition-prefs.integer(forKey:"checkpoint"))<3)
 prefs.removePersistentDomain(forName:CommandLine.arguments[1]);exit(0)
}
var b:SerialBook
do {
 let links=(0..<9).map{Link(title:"第\($0+1)章",url:URL(string:"https://example.invalid/\($0)")!)}
 b=SerialBook(source:"test",book:links[0],chapters:links)
}
b.last=b.chapters[0].url
o.books=[b];try o.persist()
for l in b.chapters{
 let url=o.file(b,l)
 try String(repeating:"长风破浪会有时，直挂云帆济沧海。\n",count:130).write(to:url,atomically:true,encoding:.utf8)
}
prefs.set(b.id,forKey:"lastOnline")
a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
let deadline=Date().addingTimeInterval(4)
while a.flow.parts.count<2 && Date()<deadline{tick(0.1)}
assert(a.flow.parts.count==2)
let end=a.flow.parts[1].start
a.jump(end-60);tick()
if let dir=ProcessInfo.processInfo.environment["YEDU_SHOT"],let root=a.w.contentView,let image=root.bitmapImageRepForCachingDisplay(in:root.bounds){
 root.cacheDisplay(in:root.bounds,to:image)
 try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir+"/boundary.png"))
}
let boundary=a.lineY(end)
assert(a.scroll.contentView.bounds.minY<boundary && a.scroll.contentView.bounds.maxY>boundary)
let origin=a.scroll.contentView.bounds.minY
a.speed.doubleValue=120
a.paper.scroll(NSPoint(x:0,y:boundary-20))
a.autoplay();tick(0.7);a.stop()
assert(a.key==b.chapterID(b.chapters[1]))
print("auto crossing PASS")
print("cross",a.title.stringValue,a.relativePosition)
assert(a.key==b.chapterID(b.chapters[1]))
a.move(origin-a.scroll.contentView.bounds.minY);tick()
assert(a.key==b.chapterID(b.chapters[0]))
o.extra.ahead.state = .off;o.changeAhead()
prefs.set(0,forKey:b.chapterID(b.chapters[1]))
o.read(b,1);tick()
assert(a.scrollChapter(delta:1,precise:false,phase:[],momentum:[],time:10))
tick()
assert(a.flow.parts.count==2 && a.key==b.chapterID(b.chapters[0]))
a.chapter(true);tick()
o.extra.ahead.state = .on;o.changeAhead()
print("reverse wheel PASS")
assert(a.key==b.chapterID(b.chapters[1]));a.jump(a.flow.base+160);tick()
let anchor=a.relativePosition
tick()
print("anchor",anchor,a.relativePosition)
assert(abs(a.relativePosition-anchor)<3)
a.mark();assert(a.marks.contains(anchor));a.library.orderOut(nil)
a.jump(a.flow.base+400);a.bookmarks();a.visit()
assert(abs(a.relativePosition-anchor)<3)
do {
 for i in 2...7{
    assert(a.flow.parts.contains{$0.link.url==b.chapters[i].url})
    a.chapter(true);tick();print("navigate",i,a.title.stringValue,a.flow.parts.count)
    assert(a.key==b.chapterID(b.chapters[i]) && a.flow.parts.count<=5)
 }
 print("window PASS")
 a.chapter(false);tick()
 assert(a.key==b.chapterID(b.chapters[6]))
 a.chapter(true);tick()
 assert(a.key==b.chapterID(b.chapters[7]))
}
a.advanced();a.options.mode.selectedSegment=1;a.options.interval.doubleValue=4
a.options.indent.state = .on;a.options.compact.state = .on
assert(a.applyOptions());a.autoplay()
let first=a.position()
assert(a.timer?.timeInterval==4)
a.timer?.fire();a.stop()
assert(a.position()>first)
a.paper.setSelectedRange(NSRange(location:0,length:3))
assert(a.paper.selectedRange().length==3 && a.paper.isSelectable)
print("timer, selection PASS")
a.paper.setSelectedRange(NSRange(location:0,length:0))
a.advanced();a.options.pattern.stringValue="^卷[一二三].*$";assert(a.applyOptions())
assert(chapters("卷一 风\n正文\n卷二 雨",custom:true).count==2)
print("regex PASS")
a.advanced();a.defaultOptions();assert(a.applyOptions())
a.seek(0.33);tick();assert(a.key==b.chapterID(b.chapters[7]))
prefs.set(a.relativePosition,forKey:"checkpoint");prefs.set(a.key,forKey:"checkpointKey");prefs.synchronize()
print("continuous PASS",a.title.stringValue,a.relativePosition)
