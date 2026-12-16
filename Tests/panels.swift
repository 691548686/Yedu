setbuf(stdout,nil)
NSApp.appearance=NSAppearance(named:CommandLine.arguments.count>2 ? .darkAqua:.aqua)
let a=reader
a.online.root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("tests/empty")
a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
let o=a.online
var collisions=0
func inspect(_ panel:NSPanel,_ name:String){
 let root=panel.contentView!
 if ProcessInfo.processInfo.environment["YEDU_SHOT"] != nil {root.wantsLayer=true;root.layer?.backgroundColor=(CommandLine.arguments.count>2 ? NSColor(white:0.15,alpha:1):NSColor(white:0.97,alpha:1)).cgColor}
 panel.makeKeyAndOrderFront(nil)
 RunLoop.main.run(until:Date().addingTimeInterval(0.08))
 root.layoutSubtreeIfNeeded()
 func controls(_ v:NSView)->[NSView]{
    v.subviews.filter{!$0.isHidden}.flatMap{v -> [NSView] in
       if v is NSStackView{return controls(v)}
       return [v]
    }
 }
 let items=controls(root)
 for (n,v) in items.enumerated(){
    let frame=v.convert(v.bounds,to:root)
    for other in items.dropFirst(n+1){
        let overlap=frame.intersection(other.convert(other.bounds,to:root))
        if !overlap.isEmpty {print("Overlap",name,frame,overlap);collisions+=1}
    }
    if !root.bounds.contains(frame){print("out of bounds",name,frame);collisions+=1}
 }
 if let path=ProcessInfo.processInfo.environment["YEDU_SHOT"]{
    let b=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
    root.cacheDisplay(in:root.bounds,to:b)
    try! b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path+"/"+name+".png"))
 }
 panel.orderOut(nil)
}
o.picker.addItem(withTitle:String(repeating:"中文书源名称",count:12));o.picker.selectItem(at:1)
for n in 0...2 {o.render(n);inspect(o.panel,"online"+String(n))}
for n in 0...4 {a.displayTab(n);inspect(a.library,"library"+String(n))}
a.advanced();inspect(a.options.panel,"advanced")
a.settings();inspect(a.panel,"settings")
a.openControls();inspect(a.controls.options,"options")
o.editSource();inspect(o.extra.editor,"editor")
o.showPhone();inspect(o.phone.panel,"phone")
o.extra.download.title="12345/12345"
o.primary.title="定位到新源目录"
o.secondary.isHidden=false
o.third.isHidden=false
inspect(o.panel,"progress")
print("collisions",collisions)
assert(collisions==0)
print("panel layout PASS")
prefs.removePersistentDomain(forName:CommandLine.arguments[1])
