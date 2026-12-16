import Cocoa
final class Fixture:URLProtocol {
 static var updated=false
 static var offline=false
 static var hits=0
 override class func canInit(with request:URLRequest)->Bool{true}
 override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
 override func stopLoading(){}
 override func startLoading(){
  Self.hits+=1
  if Self.offline{client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet));return}
  let url=request.url!
  let html:String
  switch url.path {
  case "/search":html="<h3 class='title'><a href='/book'>渡口</a></h3><div class='info'><a>小禾</a></div>"
  case "/book":html="<a id='dir' href='/dir'>目录</a>"
  case "/dir":html="<li><a href='1'>第一章</a></li><a class='next' href='list2'>下一页</a>"
  case "/list2":html="<li><a href='2'>第二章</a></li>"+(Self.updated ? "<li><a href='3'>第三章</a></li>":"")
  case "/1":html="<div id='body'>"+String(repeating:"测试第一章内容<br>",count:100)+"春天<br>花开<script>test</script>广告88</div><a class='next' href='more'>下一页</a>"
  case "/more":html="<div id='body'><p>第二页</p></div><a class='next' href='2'>下一章</a>"
  case "/2","/3":html="<div id='body'>"+String(repeating:"终章<br>",count:100)+"</div>"
  default: fatalError(url.absoluteString)
  }
  let r=HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:["Content-Type":"text/html; charset=utf-8"])!
  client?.urlProtocol(self,didReceive:r,cacheStoragePolicy:.notAllowed)
  client?.urlProtocol(self,didLoad:Data(html.utf8))
  client?.urlProtocolDidFinishLoading(self)
 }
}
setbuf(stdout,nil)
let a=reader
let o=a.online
o.root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("tests/"+CommandLine.arguments[1])
a.applicationDidFinishLaunching(Notification(name:Notification.Name("test")))
let config=URLSessionConfiguration.ephemeral
config.protocolClasses=[Fixture.self]
o.network=URLSession(configuration:config)
func waitDone(){
 let end=Date().addingTimeInterval(6)
 while o.job != nil && Date()<end{RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
 print(o.message.stringValue)
 assert(o.job==nil)
}
if CommandLine.arguments.count>2{
 assert(o.books.count==1 && a.paper.string.contains("终章") && o.reading != nil)
 print("offline restart PASS")
 prefs.removePersistentDomain(forName:CommandLine.arguments[1]);exit(0)
}
let d=try Data(contentsOf:URL(fileURLWithPath:"fixtures/bs.json"))
try o.install(d)
assert(o.rules.count==2)
for r in o.rules {
 let engine=Engine(rule:r)
 let req=try engine.request("春雨",r["queryCharset"]=="2")
 assert(req.url?.absoluteString.contains("%s")==false)
 let p=try Page("<html><body>test</body></html>",req.url!)
 for (k,v) in r where k.hasSuffix("Xpath") && !v.isEmpty {_=try p.values(v)}
}
let mixed=try Page("<span itemprop='headline'><div>不可用</div></span><span itemprop='headline'><div><a href='/ok'>第二章</a></div></span>",URL(string:"https://example.org")!)
let good=try Engine(rule:o.rules[0]).links(mixed,false);assert(good.count==1 && good[0].title=="第二章")
let j=try Page(#"{"data":{"bookList":[{"title":"A","bid":12},{"title":"B","bid":13}]}}"#,URL(string:"https://example.org")!)
let results=try Engine(rule:o.rules[1]).links(j,true)
assert(results.count==2 && results[1].url.absoluteString.hasSuffix("/13"))
var r=o.rules[0]
r["queryUrl"]="https://example.org/search"
r["queryMethod"]="1";r["queryParams"]="q=%s"
let request=try Engine(rule:r).request("中文",true)
assert(String(data:request.httpBody!,encoding:.utf8)=="q=%D6%D0%CE%C4")
r["enableChapterPage"]="1";r["chapterPageXpath"]="//a[@id='dir']/@href"
r["chapterTitleXpath"]="//li/a";r["chapterUrlXpath"]="//li/a/@href"
for key in ["chapter","content"]{
 r["enable"+key.capitalized+"Next"]="1";r[key+"NextUrlXpath"]="//a[@class='next']/@href";r[key+"NextKeywordXpath"]="//a[@class='next']";r[key+"NextKeyword"]="下一页"
}
r["contentXpath"]="//div[@id='body']";r["contentFilterType"]="2";r["contentFilterKeyword"]="广告[0-9]+"
r["query_url"]=r.removeValue(forKey:"queryUrl")
try o.install(JSONEncoder().encode(r))
print("2 sources, JSON concat, POST GBK, legacy fields PASS")
a.browse();o.query.stringValue="春雨";o.search();waitDone()
assert(o.results.count==1 && o.results[0].author=="小禾")
o.openRow();waitDone()
assert(o.books.first?.chapters.count==2)
o.more();waitDone()
o.extra.ahead.state = .off;o.changeAhead()
o.openRow();waitDone()
assert(a.paper.string.hasSuffix("春天\n花开\n第二页"))
Fixture.updated=true
a.browse();o.more();waitDone()
assert(o.books.first?.unread==1 && o.books.first?.chapters.count==3)
Fixture.offline=true
let count=Fixture.hits
a.seek(1)
assert(!a.scrollChapter(delta:-90,precise:true,phase:[],momentum:.changed,time:1))
assert(a.scrollChapter(delta:-5,precise:true,phase:.began,momentum:[],time:2))
assert(o.job==nil)
assert(a.scrollChapter(delta:-15,precise:true,phase:.changed,momentum:[],time:2.1))
RunLoop.main.run(until:Date().addingTimeInterval(0.4))
assert(a.flow.parts.count==2)
a.jump(a.flow.parts[1].start+10)
assert(a.scrollChapter(delta:-30,precise:true,phase:.changed,momentum:[],time:2.2))
assert(a.scrollChapter(delta:-80,precise:true,phase:[],momentum:.changed,time:2.4))
assert(o.job==nil && o.books[0].last==o.books[0].chapters[1].url)
print("wheel + inertia PASS")
assert(a.paper.string.contains("终章") && count==Fixture.hits)
print("offline cache PASS")
prefs.synchronize()
