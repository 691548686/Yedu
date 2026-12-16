setbuf(stdout,nil)
let base=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("./")
let epub=base.appendingPathComponent("fixtures/book.epub")
let b=try BookText.open(epub)
print("EPUB",b.title as Any,b.sections,b.text)
assert(b.title=="书名甲" && b.sections.map{$0.0}==["序言","归来"] && b.text.hasPrefix("第一个"))
let samples=ProcessInfo.processInfo.environment["YEDU_MOBI_FIXTURES"]
if let path=samples {
let folder=URL(fileURLWithPath:path)
for name in ["sample-unicode-uncompressed","sample-unicode-huffdic","sample-cp1252","sample-ncx","sample-drm-v1"] {
 do{
 let book=try BookText.open(folder.appendingPathComponent(name+".mobi"))
 print(name,book.text.count,book.sections.count,book.text.prefix(40))
 assert(!name.contains("drm") && book.text.count>50)
 }catch{print(error);assert(name.contains("drm"))}
}
}
final class PhoneFixture:URLProtocol {
 static var posts=0
 override class func canInit(with request:URLRequest)->Bool{true}
 override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
 override func stopLoading(){}
 override func startLoading(){
 let u=request.url!
 let result:Any
 switch u.lastPathComponent{
 case "getBookshelf":result=[["bookUrl":"https://example.org/甲?x=+&b=c","name":"渡口","author":"李","durChapterIndex":1,"durChapterPos":200]]
 case "getChapterList":result=[["title":"第一章","index":0],["title":"第二章","index":1]]
 case "getBookContent":
 let q=URLComponents(url:u,resolvingAgainstBaseURL:false)!.queryItems!
 assert(q[0].value=="https://example.org/甲?x=+&b=c" && q[1].value=="1")
 result=String(repeating:"春来江水绿如蓝。\n",count:250)
 case "saveBookProgress":
 assert(request.httpMethod=="POST")
 var data=request.httpBody ?? Data()
 if let s=request.httpBodyStream{s.open();var buf=[UInt8](repeating:0,count:4096);let n=s.read(&buf,maxLength:4096);data=Data(buf.prefix(n));s.close()}
 let item=try! JSONSerialization.jsonObject(with:data) as! [String:Any]
 assert(item["durChapterIndex"] as? Int==1 && item["durChapterPos"] as? Int==177)
 Self.posts+=1;result=true
 default:fatalError()
 }
 let r=HTTPURLResponse(url:u,statusCode:200,httpVersion:nil,headerFields:nil)!
 client?.urlProtocol(self,didReceive:r,cacheStoragePolicy:.notAllowed)
 client?.urlProtocol(self,didLoad:try! JSONSerialization.data(withJSONObject:["isSuccess":true,"data":result]))
 client?.urlProtocolDidFinishLoading(self)
 }
}
let a=reader,o=a.online
o.root=base.appendingPathComponent("tests/"+CommandLine.arguments[1])
a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
if CommandLine.arguments.count>2 {
 assert(o.books.count==1 && a.paper.string.contains("春来") && o.reading != nil)
 print("offline restart PASS")
 prefs.removePersistentDomain(forName:CommandLine.arguments[1]);exit(0)
}
a.load(epub);assert(a.toc.count==2)
if let path=samples {
a.load(URL(fileURLWithPath:path).appendingPathComponent("sample-unicode-huffdic.mobi"))
assert(a.paper.string.count>50)
}
let config=URLSessionConfiguration.ephemeral
config.protocolClasses=[PhoneFixture.self]
o.network=URLSession(configuration:config)
o.showPhone();o.phone.address.stringValue="192.168.0.77:1122";o.connectPhone()
RunLoop.main.run(until:Date().addingTimeInterval(0.5))
print(o.phone.status.stringValue)
assert(o.phone.shelf.count==1)
o.openPhoneBook()
RunLoop.main.run(until:Date().addingTimeInterval(0.7))
print(o.phone.status.stringValue,a.position())
assert(a.paper.string.hasPrefix("第二章") && abs(a.position()-200)<20 && PhoneFixture.posts==0)
Task{@MainActor in
 try await o.sendProgress(o.books[0],o.books[0].legado!,1,177)
}
RunLoop.main.run(until:Date().addingTimeInterval(0.5))
assert(PhoneFixture.posts==1)
print("Legado PASS")
prefs.synchronize()
