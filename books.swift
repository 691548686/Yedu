import Cocoa
import UniformTypeIdentifiers

let bookTypes:[UTType] = [.plainText,UTType(filenameExtension:"epub") ?? UTType(importedAs:"org.idpf.epub-container"),UTType(filenameExtension:"mobi") ?? UTType(importedAs:"com.mobipocket.mobi")]

private func archiveFiles(_ url:URL,select:((String)->Bool)?=nil)throws->[String:Data]{
    let bad=RuleError("EPUB 压缩包损坏或包含加密内容")
    guard let a=archive_read_new() else{throw bad}
    defer{archive_read_free(a)}
    archive_read_support_format_zip(a)
    guard archive_read_open_filename(a,url.path,65536)==0 else{throw bad}
    var entry:OpaquePointer?,out=[String:Data](),bytes=0,buffer=[UInt8](repeating:0,count:32768)
    while true {
        let result=archive_read_next_header(a,&entry)
        if result==1{break}
        guard result>=(-20),let ptr=archive_entry_pathname_utf8(entry) ?? archive_entry_pathname(entry) else{throw bad}
        let name=String(cString:ptr).precomposedStringWithCanonicalMapping
        let ext=(name as NSString).pathExtension.lowercased()
        if let select {if !select(name){continue}} else if ["jpg","jpeg","png","webp","gif","otf","ttf","woff","css","js","mp3","mp4","svg"].contains(ext) || name.hasSuffix("/"){continue}
        var d=Data()
        while true{
            let n=archive_read_data(a,&buffer,32768)
            guard n>=0 else{throw bad}
            if n==0{break}
            bytes+=n
            if bytes>128*1024*1024 || out.count>30000 {throw RuleError("EPUB 解压后的文字资源过大")}
            d.append(buffer,count:n)
        }
        out[name]=d
    }
    return out
}
private func resolvePath(_ ref:String,_ path:String)->String {
    let part=String(ref.prefix{$0 != "#" && $0 != "?"})
    let raw=part.removingPercentEncoding ?? part
    let parent=("/"+path as NSString).deletingLastPathComponent
    let full=raw.hasPrefix("/") ? raw:parent+"/"+raw
    return String((full as NSString).standardizingPath.dropFirst()).precomposedStringWithCanonicalMapping
}
private func xml(_ data:Data)throws->XMLDocument {
    try XMLDocument(data:data,options:[.nodeLoadExternalEntitiesNever])
}
struct BookText {
    var text=""
    var sections=[(String,Int)]()
    var title:String?
    mutating func append(_ data:Data,_ name:String?=nil)throws{
        guard let html=decode(data) ?? String(data:data,encoding:.windowsCP1252) else{throw RuleError("章节编码无法识别")}
        let p=try Page(html,URL(string:"https://localhost/")!)
        let body=try p.values("//body",body:true).joined(separator:"\n")
        if body.isEmpty{return}
        let headings=try p.values("//h1|//h2|//h3").filter{!$0.isEmpty}
        let label=name ?? headings.first ?? body.components(separatedBy:.newlines).first
        if !text.isEmpty{text+="\n\n"}
        let start=text.utf16.count
        if headings.count>1 {
            let ns=body as NSString
            var pos=0
            for h in headings {
                let range=ns.range(of:h,options:[],range:NSRange(location:pos,length:ns.length-pos))
                if range.location != NSNotFound {sections.append((String(h.prefix(90)),start+range.location));pos=NSMaxRange(range)}
            }
        }else{sections.append((String((label ?? "第 \(sections.count+1) 节").prefix(80)),start))}
        text+=body
    }
    static func epub(_ u:URL)throws->BookText{
        let f=try archiveFiles(u)
        guard let data=f["META-INF/container.xml"],let path=try xml(data).nodes(forXPath:"//*[local-name()='rootfile']/@full-path").first?.stringValue,let opf=f[path] else{throw RuleError("EPUB 缺少有效的书籍清单")}
        let doc=try xml(opf)
        var b=BookText(),files=[String:String](),labels=[String:String]()
        b.title=try doc.nodes(forXPath:"//*[local-name()='metadata']/*[local-name()='title']").first?.stringValue
        for case let item as XMLElement in try doc.nodes(forXPath:"//*[local-name()='manifest']/*[local-name()='item']"){
            guard let id=item.attribute(forName:"id")?.stringValue,let ref=item.attribute(forName:"href")?.stringValue else{continue}
            let key=resolvePath(ref,path)
            files[id]=key
            let ncx=key.lowercased().hasSuffix(".ncx")
            if ncx || item.attribute(forName:"properties")?.stringValue?.contains("nav")==true,let d=f[key],let nav=try? xml(d) {
                let nodes=(try? nav.nodes(forXPath:ncx ? "//*[local-name()='navPoint']":"//*[local-name()='nav']//*[local-name()='a']")) ?? []
                for node in nodes {
                    let href=try node.nodes(forXPath:ncx ? "./*[local-name()='content']/@src":"./@href").first?.stringValue
                    let name=try node.nodes(forXPath:ncx ? "./*[local-name()='navLabel']":".").first?.stringValue
                    if let href,let name,!name.isEmpty {let target=resolvePath(href,key);if labels[target]==nil{labels[target]=name}}
                }
            }
        }
        for id in try doc.nodes(forXPath:"//*[local-name()='spine']/*[local-name()='itemref']/@idref"){
            guard let key=files[id.stringValue ?? ""],let d=f[key],!d.isEmpty else{continue}
            try b.append(d,labels[key])
        }
        return b
    }
    static func mobi(_ u:URL)throws->BookText{
        let bad=RuleError("MOBI 已损坏或使用不支持的格式")
        guard let m=mobi_init() else{throw bad}
        defer{mobi_free(m)}
        guard mobi_load_filename(m,u.path)==MOBI_SUCCESS else{throw bad}
        if mobi_is_encrypted(m){throw RuleError("无法打开受 DRM 保护的 MOBI")}
        guard let raw=mobi_init_rawml(m) else{throw bad}
        defer{mobi_free_rawml(raw)}
        guard mobi_parse_rawml(raw,m)==MOBI_SUCCESS else{throw bad}
        var b=BookText(),part=raw.pointee.markup
        var name=[CChar](repeating:0,count:2048)
        if mobi_get_fullname(m,&name,2048)==MOBI_SUCCESS {b.title=String(cString:name)}
        while let p=part {
            if let data=p.pointee.data,p.pointee.size>0 {try b.append(Data(bytes:data,count:p.pointee.size))}
            part=p.pointee.next
        }
        return b
    }
    static func open(_ u:URL)throws->BookText {
        var b=BookText()
        switch u.pathExtension.lowercased(){
        case "epub":b=try epub(u)
        case "mobi":b=try mobi(u)
        default:
            guard let s=decode(try Data(contentsOf:u)),!s.contains("\0") else{throw RuleError("文本编码无法识别")}
            b.text=s
        }
        guard !b.text.isEmpty else{throw RuleError("没有可阅读的文字内容")}
        return b
    }
}

enum CoverStore {
    static let queue:OperationQueue={
        let q=OperationQueue();q.maxConcurrentOperationCount=1;q.qualityOfService = .utility;return q
    }()
    static let cache=NSCache<NSString,NSImage>()
    static func thumbnail(_ url:URL)throws->CGImage?{
        let bytes:Data
        switch url.pathExtension.lowercased(){
        case "epub":
            let meta=try archiveFiles(url,select:{$0.lowercased().hasSuffix(".opf")})
            guard let file=meta.keys.sorted().first,let data=meta[file] else{return nil}
            let opf=try xml(data)
            let old=try opf.nodes(forXPath:"//*[local-name()='meta' and @name='cover']/@content").first?.stringValue ?? "cover"
            var path:String?
            for case let item as XMLElement in try opf.nodes(forXPath:"//*[local-name()='manifest']/*[local-name()='item']"){
                guard item.attribute(forName:"media-type")?.stringValue?.hasPrefix("image/")==true,
                      let href=item.attribute(forName:"href")?.stringValue else{continue}
                if item.attribute(forName:"id")?.stringValue==old || item.attribute(forName:"properties")?.stringValue?.contains("cover-image")==true {
                    path=resolvePath(href,file);break
                }
                if href.lowercased().contains("cover"){path=resolvePath(href,file)}
            }
            guard let path,let d=try archiveFiles(url,select:{$0==path})[path] else{return nil}
            bytes=d
        case "mobi":
            guard let m=mobi_init() else{return nil}
            defer{mobi_free(m)}
            guard mobi_load_filename(m,url.path)==MOBI_SUCCESS,!mobi_is_encrypted(m),
                  let h=mobi_get_exthrecord_by_tag(m,EXTH_COVEROFFSET)?.pointee,let d=h.data,h.size==4 else{return nil}
            let index=mobi_get_first_resource_record(m)
            guard index>=0,index<1000000 else{return nil}
            let offset=Int(mobi_decode_exthvalue(d,Int(h.size)))
            guard let rec=mobi_get_record_by_seqnumber(m,index+offset)?.pointee,let data=rec.data,rec.size<20000000 else{return nil}
            bytes=Data(bytes:data,count:rec.size)
        default:return nil
        }
        guard let source=CGImageSourceCreateWithData(bytes as CFData,nil) else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:420,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary)
    }
    static func apply(_ path:String,to view:NSView,above text:NSView){
        let url=URL(fileURLWithPath:path)
        guard ["epub","mobi"].contains(url.pathExtension.lowercased()) else{return}
        func show(_ image:NSImage,_ view:NSView,_ text:NSView){
            let imageView=NSImageView(frame:view.bounds)
            imageView.image=image;imageView.imageScaling = .scaleAxesIndependently
            view.addSubview(imageView);text.isHidden=true
        }
        queue.addOperation{[weak view,weak text] in
            guard view != nil else{return}
            let stamp=(try? url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
            let key=(path+"|"+String(stamp)) as NSString
            let existing=cache.object(forKey:key)
            let thumb=existing==nil ? try? thumbnail(url):nil
            DispatchQueue.main.async{[weak view,weak text] in
                guard let view,let text,let image=existing ?? thumb.map({NSImage(cgImage:$0,size:.zero)}) else{return}
                cache.countLimit=96;cache.setObject(image,forKey:key)
                show(image,view,text)
            }
        }
    }
}
