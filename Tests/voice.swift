setbuf(stdout,nil)
if CommandLine.arguments.count>2 {prefs.removePersistentDomain(forName:CommandLine.arguments[1]);exit(0)}
let a=reader,o=a.online
o.root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("tests/voice")
let links=(0..<2).map{Link(title:"第\($0+1)章",url:URL(string:"https://example.invalid/\($0)")!)}
var b=SerialBook(source:"test",book:links[0],chapters:links)
b.last=links[0].url;o.books=[b];try o.persist()
for l in links {try String(repeating:"山中有风。\n",count:130).write(to:o.file(b,l),atomically:true,encoding:.utf8)}
prefs.set(b.id,forKey:"lastOnline")
a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
a.voice.volume=0
o.extra.ahead.state = .off;o.changeAhead()
let end=a.flow.parts[0].end
a.speakFrom(end-6)
assert(a.voice.running)
let until=Date().addingTimeInterval(12)
while Date()<until && a.flow.current==0 {RunLoop.main.run(until:Date().addingTimeInterval(0.1))}
print("voice chapter",a.flow.current,a.voice.span,a.voice.running)
assert(a.flow.current==1 && a.voice.running)
a.stop()
print("voice crossing PASS")
