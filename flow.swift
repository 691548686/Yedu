import Cocoa

struct Segment {
    let link:Link
    let text:String
    var start=0
    var end:Int {start+text.utf16.count}
    init(_ chapter:Link,_ body:String){
        link=chapter;text=chapter.title+"\n\n"+body
    }
}
final class ChapterFlow {
    var parts=[Segment]()
    var current=0
    var base:Int {parts.isEmpty ? 0:parts[current].start}
    var tasks=[Int:Task<Void,Never>]()
    var demand=Set<Int>()
    var failed=Set<Int>()
    var stamp=0
    var pendingOffset:Int?
    func clear(){
        stamp+=1
        for t in tasks.values{t.cancel()}
        tasks.removeAll();parts=[];current=0;failed=[];demand=[];pendingOffset=nil
    }
}

extension Reader {
    var relativePosition:Int{max(0,position()-flow.base)}
    func lineY(_ i:Int)->CGFloat{
        guard let lm=paper.layoutManager,let tc=paper.textContainer,!paper.string.isEmpty else{return 0}
        lm.ensureLayout(for:tc)
        let g=lm.glyphIndexForCharacter(at:max(0,min(i,paper.string.utf16.count-1)))
        return lm.lineFragmentRect(forGlyphAt:g,effectiveRange:nil).minY
    }
    func follow(_ i:Int)->Double?{
        let f=flow
        guard !f.parts.isEmpty,let id=online.reading else{return nil}
        let k=f.parts.lastIndex{$0.start<=i} ?? 0
        if k != f.current {
            guard let j=online.books.firstIndex(where:{$0.id==id}) else{return nil}
            let b=online.books[j],link=f.parts[k].link
            f.current=k
            key=b.chapterID(link)
            title.stringValue=b.book.title+" · "+link.title
            online.books[j].last=link.url
            if link.url==b.chapters.last?.url {online.books[j].unread=0}
            do{try online.persist()}catch{online.note(error.localizedDescription)}
            f.failed=[]
            warmNext()
        }
        let local=max(0,i-f.base)
        if prefs.integer(forKey:key) != local {prefs.set(local,forKey:key)}
        let view=scroll.contentView.bounds
        if view.minY<view.height && f.current==0 && view.minY>0 && f.tasks[-1]==nil && online.extra.ahead.state == .on {
            _=extend(-1,automatic:true,onlyCached:true)
        }
        if view.maxY>=paper.frame.height-1 && k==f.parts.count-1 && view.minY>0{return 100}
        return min(100,100*Double(local)/Double(max(1,f.parts[k].text.utf16.count)))
    }
    func warmNext(){
        guard online.extra.ahead.state == .on,flow.current==flow.parts.count-1,online.extra.transfer==nil else{return}
        _=extend(1,automatic:true)
    }
    @discardableResult func extend(_ direction:Int,automatic:Bool=false,onlyCached:Bool=false)->Bool {
        let f=flow
        guard !f.parts.isEmpty,let id=online.reading,
              let b=online.books.first(where:{$0.id==id}),
              let edge=(direction>0 ? f.parts.last:f.parts.first),
              let n=b.chapters.firstIndex(where:{$0.url==edge.link.url}),
              b.chapters.indices.contains(n+direction) else{return false}
        let link=b.chapters[n+direction]
        if automatic && f.failed.contains(direction){return false}
        if onlyCached && !online.cached(b,link){return false}
        if !automatic {f.demand.insert(direction);f.failed.remove(direction)}
        if f.tasks[direction] != nil{return true}
        if !automatic && !online.cached(b,link){info.stringValue="正在载入 · "+link.title}
        let stamp=f.stamp
        f.tasks[direction]=Task{@MainActor [weak self] in
            guard let self else{return}
            defer{if f.stamp==stamp {f.tasks[direction]=nil;f.demand.remove(direction)}}
            do{
                if automatic && !self.online.cached(b,link){try await Task.sleep(nanoseconds:350_000_000)}
                try Task.checkCancellation()
                let body=try await self.online.content(b,link)
                try Task.checkCancellation()
                guard f.stamp==stamp,self.online.reading==id else{return}
                let requested=f.demand.contains(direction)
                self.join(Segment(link,body),direction)
                if direction>0 && self.voice.waiting {
                    self.voice.waiting=false
                    self.speakFrom(self.voice.span.location)
                }else if direction>0 && self.scenes.waiting {
                    self.scenes.waiting=false
                    self.advanceLine(true);self.captionTick()
                }else if requested && self.timer==nil && !self.voice.running {
                    if self.single{self.advanceLine(direction>0)}
                    else {self.move(self.size*2.5*CGFloat(direction))}
                }
            }catch{
                if f.stamp != stamp || Task.isCancelled{return}
                f.failed.insert(direction)
                if f.demand.contains(direction){
                    self.stop()
                    self.info.stringValue="加载失败，滚动重试"
                    self.info.toolTip=error.localizedDescription
                }
            }
        }
        return true
    }
    func join(_ part:Segment,_ direction:Int){
        let f=flow
        let anchor=position(),old=scroll.contentView.bounds.minY
        let delta=old-lineY(anchor)
        let selection=paper.selectedRange()
        var shift=0
        busy=true
        if direction>0 {f.parts.append(part)}
        else {f.parts.insert(part,at:0);f.current+=1;shift=part.text.utf16.count+2}
        if f.parts.count>5 {
            if direction>0 && f.current>1 {
                shift-=f.parts.removeFirst().text.utf16.count+2;f.current-=1
            }else if direction<0 && f.current<f.parts.count-2 {
                f.parts.removeLast()
            }
        }
        if voice.running {
            voice.span.location+=shift
            if let limit=voice.limit {voice.limit=limit+shift}
        }
        var start=0
        for k in f.parts.indices {f.parts[k].start=start;start=f.parts[k].end+2}
        toc=f.parts.map{($0.link.title,$0.start)}
        let content=f.parts.map{$0.text}.joined(separator:"\n\n")
        paper.textStorage?.replaceCharacters(in:NSRange(location:0,length:paper.string.utf16.count),with:content)
        style()
        if selection.length>0 && selection.location+shift>=0 && NSMaxRange(selection)+shift<=content.utf16.count{
            paper.setSelectedRange(NSRange(location:selection.location+shift,length:selection.length))
        }
        if library.isVisible && tabs.selectedSegment>=2{rebuild()}
        let target=(direction>0 ? f.pendingOffset:nil) ?? (anchor+shift)
        paper.scroll(NSPoint(x:0,y:lineY(target)+(direction<0 || f.pendingOffset==nil ? delta:0)))
        if direction>0 {f.pendingOffset=nil}
        busy=false
        update()
    }
}
