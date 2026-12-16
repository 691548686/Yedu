import Foundation
import CryptoKit
import libxml2

struct RuleError: LocalizedError {
    let errorDescription:String?
    init(_ message:String){errorDescription=message}
}
typealias Rule = [String:String]
typealias Rules = [Rule]
func importRules(_ data:Data) throws -> Rules {
    guard let text=decode(data) else{throw RuleError("书源文件编码无法识别")}
    let obj=try JSONSerialization.jsonObject(with:Data(text.utf8))
    let rows=(obj as? [[String:Any]]) ?? [obj as? [String:Any] ?? [:]]
    let rules=rows.compactMap{row -> Rule? in
        var r=Rule()
        for (key,v) in row {
            let bits=key.components(separatedBy:"_")
            let k=bits[0]+bits.dropFirst().map{$0.prefix(1).uppercased()+$0.dropFirst()}.joined()
            r[k]=(v as? String) ?? (v as? NSNumber)?.stringValue
        }
        guard ["title","queryUrl","bookNameXpath","bookMainpageXpath","chapterTitleXpath","chapterUrlXpath","contentXpath"].allSatisfy({!(r[$0] ?? "").isEmpty}) else{return nil}
        return r
    }
    if rules.isEmpty{throw RuleError("没有有效的 Reader 书源，请选择 bs.json")}
    return rules
}
func digest(_ s:String)->String{ SHA256.hash(data:Data(s.utf8)).map{String(format:"%02x",$0)}.joined() }
struct Link:Codable {
    let title:String, url:URL
    var author=""
}
func webURL(_ s:String,_ base:URL?=nil)throws->URL{
    guard let url=URL(string:s,relativeTo:base)?.absoluteURL,["http","https"].contains(url.scheme?.lowercased() ?? ""),url.host != nil,url.user==nil,!s.isEmpty else{throw RuleError("无效的网页链接")}
    return url
}

private func nodeText(_ node:xmlNodePtr,_ body:Bool)->String {
    if body && node.pointee.type == XML_ELEMENT_NODE {
        let tag=String(cString:node.pointee.name).lowercased()
        if ["style","script","noscript"].contains(tag){return ""}
        if tag=="br"{return "\n"}
        var out="",child=node.pointee.children
        while let n=child {out+=nodeText(n,true);child=n.pointee.next}
        return out + (["p","div","li","h1","h2","h3","h4","blockquote","mbp:pagebreak"].contains(tag) ? "\n":"")
    }
    guard node.pointee.type != XML_COMMENT_NODE,let p=xmlNodeGetContent(node) else{return ""}
    defer{xmlFree(p)}
    return String(cString:p)
}
private func jsonPath(_ obj:Any,_ path:String)->[String]{
    var nodes=[obj]
    for piece in path.split(separator:"/").map(String.init){
        nodes=nodes.flatMap{ node -> [Any] in
            if piece=="*" {return node as? [Any] ?? []}
            if let v=(node as? [String:Any])?[piece]{return [v]}
            return []
        }
    }
    return nodes.compactMap{($0 as? String) ?? ($0 as? NSNumber)?.stringValue}
}
final class Page {
    let url:URL
    private var doc:xmlDocPtr?
    private var json:Any?
    init(_ s:String,_ base:URL)throws{
        url=base
        if let first=s.first(where:{!$0.isWhitespace}), first=="{" || first=="[" {json=try? JSONSerialization.jsonObject(with:Data(s.utf8))}
        if json != nil{return}
        let flags=HTML_PARSE_NONET.rawValue|HTML_PARSE_NOERROR.rawValue|HTML_PARSE_NOWARNING.rawValue|HTML_PARSE_RECOVER.rawValue
        doc=htmlReadMemory(s,Int32(s.utf8.count),nil,"UTF-8",Int32(flags))
        if doc==nil{throw RuleError("网页解析失败")}
    }
    deinit{if let doc{xmlFreeDoc(doc)}}
    func values(_ xpath:String,body:Bool=false)throws->[String]{
        if xpath.isEmpty{return []}
        if let json{
            if xpath.hasPrefix("concat("),let start=xpath.firstIndex(of:"'"),let end=xpath[xpath.index(after:start)...].firstIndex(of:"'"),let comma=xpath.lastIndex(of:","){
                let prefix=String(xpath[xpath.index(after:start)..<end])
                return jsonPath(json,String(xpath[xpath.index(after:comma)...].dropLast()).trimmingCharacters(in:.whitespaces)).map{prefix+$0}
            }
            return jsonPath(json,xpath)
        }
        guard let ctx=xmlXPathNewContext(doc) else{throw RuleError("无法创建 XPath 上下文")}
        defer{xmlXPathFreeContext(ctx)}
        guard let result=xmlXPathEvalExpression(xpath,ctx) else{throw RuleError("无效 XPath："+xpath)}
        defer{xmlXPathFreeObject(result)}
        guard let set=result.pointee.nodesetval?.pointee else{
            if let s=result.pointee.stringval{return [String(cString:s)]}
            return []
        }
        return (0..<Int(set.nodeNr)).compactMap{i in
            guard let n=set.nodeTab[i],n.pointee.type != XML_NAMESPACE_DECL else{return nil}
            return nodeText(n,body).trimmingCharacters(in:.whitespacesAndNewlines)
        }
    }
}
private let gb=String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
struct Engine {
    let rule:Rule
    var session=URLSession.shared
    func field(_ s:String)->String{rule[s] ?? ""}
    func enabled(_ k:String)->Bool{["1","true"].contains(field(k).lowercased())}
    func request(_ term:String,_ useGB:Bool)throws->URLRequest{
        guard let data=term.data(using:useGB ? gb:.utf8) else{throw RuleError("无法编码搜索词")}
        let q=data.map{String(format:"%%%02X",$0)}.joined()
        func subst(_ key:String)->String{field(key).replacingOccurrences(of:"%s",with:q)}
        var req=URLRequest(url:try webURL(subst("queryUrl"),URL(string:field("host"))),timeoutInterval:18)
        if field("queryMethod")=="1" {
            req.httpMethod="POST"
            req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
            req.httpBody=Data(subst("queryParams").utf8)
        }
        return req
    }
    func fetch(_ request:URLRequest)async throws->Page{
        try Task.checkCancellation()
        var req=request
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval=18
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15",forHTTPHeaderField:"User-Agent")
        let (data,res)=try await session.data(for:req)
        guard let response=res as? HTTPURLResponse,(200...299).contains(response.statusCode) else{throw RuleError("网站返回 HTTP \((res as? HTTPURLResponse)?.statusCode ?? 0)")}
        guard data.count<12_000_000 else{throw RuleError("网页过大")}
        let charset=response.textEncodingName?.lowercased() ?? ""
        let raw=charset.hasPrefix("gb") ? String(data:data,encoding:gb) : decode(data)
        guard let text=raw,let url=res.url else{throw RuleError("网页编码无法识别")}
        return try Page(text,url)
    }
    func links(_ page:Page,_ search:Bool)throws->[Link]{
        let titlePath=field(search ? "bookNameXpath":"chapterTitleXpath")
        let hrefPath=field(search ? "bookMainpageXpath":"chapterUrlXpath")
        var names=try page.values(titlePath)
        var urls=try page.values(hrefPath)
        if !search && !names.isEmpty && urls.isEmpty {
            throw RuleError("目录没有公开章节链接，章节可能屏蔽或规则已失效")
        }
        // For a union of descendants of each title, retain only rows with links.
        let paths=hrefPath.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
        if !search && !names.isEmpty && paths.allSatisfy({$0.hasPrefix(titlePath+"/")}) {
            let predicate=paths.map{String($0.dropFirst(titlePath.count+1))}.joined(separator:" or ")
            names=try page.values(titlePath+"["+predicate+"]")
            if urls.count>names.count {
                let preferred=try page.values(paths[0])
                if preferred.count==names.count {urls=preferred}
            }
        }
        let authors=try page.values(search ? field("bookAuthorXpath"):"")
        guard names.count==urls.count else{throw RuleError("标题和链接数量不一致，请检查书源规则")}
        return names.indices.compactMap{i in
            guard let url=try? webURL(urls[i],page.url),!names[i].isEmpty else{return nil}
            return Link(title:names[i],url:url,author:authors.count==names.count ? authors[i]:"")
        }
    }
    func search(_ term:String)async throws->[Link]{
        var useGB=field("queryCharset")=="2"
        if field("queryCharset")=="0" {
            var head=try request(term,false)
            head.httpBody=nil;head.httpMethod="HEAD"
            if let (_,response)=try? await session.data(for:head){useGB=response.textEncodingName?.lowercased().hasPrefix("gb") == true}
        }
        let page=try await fetch(request(term,useGB))
        return try links(page,true)
    }
    func nextPage(_ page:Page,_ key:String)throws->URL?{
        guard enabled("enable"+key.capitalized+"Next") else{return nil}
        let prefix=key+"Next"
        let urls=try page.values(field(prefix+"UrlXpath"))
        let matcher=field(prefix+"KeywordXpath")
        let labels=try page.values(matcher)
        for i in urls.indices where matcher.isEmpty || (labels.indices.contains(i) && labels[i]==field(prefix+"Keyword").trimmingCharacters(in:.whitespacesAndNewlines)){
            if let u=try? webURL(urls[i],page.url),u != page.url{return u}
        }
        return nil
    }
    func directory(_ url:URL)async throws->[Link]{
        var page=try await fetch(URLRequest(url:url))
        if enabled("enableChapterPage"){
            guard let href=try page.values(field("chapterPageXpath")).first else{throw RuleError("未找到目录入口")}
            page=try await fetch(URLRequest(url:webURL(href,page.url)))
        }
        var result=[Link](),seen=Set<URL>(),visited=Set<URL>()
        while visited.insert(page.url).inserted{
            let rows=try links(page,false)
            if rows.isEmpty{throw RuleError("未匹配到章节，请检查书源或网站状态")}
            result+=rows.filter{seen.insert($0.url).inserted}
            guard let next=try nextPage(page,"chapter"),!visited.contains(next) else{break}
            if visited.count>=150{throw RuleError("目录超过 150 页，已停止")}
            page=try await fetch(URLRequest(url:next))
        }
        return result
    }
    func chapter(_ url:URL)async throws->String{
        var next:URL?=url,visited=Set<URL>(),parts=[String]()
        while let u=next,visited.insert(u).inserted{
            if visited.count>40{throw RuleError("章节分页超过 40 页")}
            let p=try await fetch(URLRequest(url:u))
            let body=try p.values(field("contentXpath"),body:true).joined(separator:"\n")
            if body.isEmpty{throw RuleError("正文未匹配，请检查书源或网站状态")}
            parts.append(body)
            next=try nextPage(p,"content")
        }
        var text=parts.joined(separator:"\n")
        let filter=field("contentFilterKeyword")
        if !filter.isEmpty {
            if field("contentFilterType")=="1"{text=text.replacingOccurrences(of:filter,with:"")}
            if field("contentFilterType")=="2"{
                let re=try NSRegularExpression(pattern:filter)
                text=re.stringByReplacingMatches(in:text,range:NSRange(location:0,length:text.utf16.count),withTemplate:"")
            }
        }
        text=text.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.isEmpty{throw RuleError("过滤后正文为空")}
        return text
    }
}
