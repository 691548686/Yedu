import Cocoa

final class ReadingOptions {
    let panel=NSPanel(contentRect:NSRect(x:0,y:0,width:452,height:422),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
    let mode=NSSegmentedControl(labels:["连续滚动","定时翻页"],trackingMode:.selectOne,target:nil,action:nil)
    let interval=NSSlider(value:15,minValue:3,maxValue:120,target:nil,action:nil)
    let seconds=NSTextField(labelWithString:"")
    let indent=NSButton(),compact=NSButton()
    let pattern=NSTextField(),percent=NSTextField(),note=NSTextField(wrappingLabelWithString:"")
    var timed:Bool{prefs.bool(forKey:"timed")}
    var delay:Double{max(3,prefs.object(forKey:"intervalSeconds") as? Double ?? 15)}
}
extension Reader {
    @objc func advanced(){
        let o=options,p=o.panel
        if o.mode.superview==nil {
            p.isReleasedWhenClosed=false;p.title="翻页与排版";p.level = .floating;p.center()
            let v=p.contentView!
            func put(_ view:NSView,_ x:Int,_ y:Int,_ width:Int,_ height:Int=26){
                view.frame=NSRect(x:x,y:y,width:width,height:height);v.addSubview(view)
            }
            func label(_ t:String,_ y:Int){
                let l=NSTextField(labelWithString:t);l.font = .systemFont(ofSize:13,weight:.medium);put(l,22,y,126,20)
            }
            label("自动阅读   P",378)
            o.mode.segmentDistribution = .fillEqually
            put(o.mode,162,372,270,32)
            label("翻页间隔",334)
            put(o.interval,160,332,204);put(o.seconds,369,333,65,21)
            o.interval.target=self;o.interval.action = #selector(secondsChanged)
            for (i,b) in [o.indent,o.compact].enumerated(){
                b.setButtonType(.switch);b.title=["首行缩进两字","收紧多余空行"][i]
                put(b,22+i*202,284,190)
            }
            label("TXT 章节正则",246)
            o.pattern.placeholderString="留空使用默认规则，仅匹配章节标题行"
            o.pattern.font = .monospacedSystemFont(ofSize:12,weight:.regular)
            put(o.pattern,22,207,408,30)

            o.percent.placeholderString="0 – 100"
            o.percent.target=self;o.percent.action = #selector(goPercent)
            let lead=NSTextField(labelWithString:"跳转进度 (%)");lead.widthAnchor.constraint(equalToConstant:120).isActive=true
            panelRow(v,centerY:171,[lead,o.percent,NSButton(title:"跳转",target:self,action:#selector(goPercent))],flex:o.percent,inset:20)

            o.note.font = .systemFont(ofSize:12)
            put(o.note,22,72,408,66)
            let gap=NSView()
            panelRow(v,centerY:36,[NSButton(title:"恢复默认",target:self,action:#selector(defaultOptions)),gap,
              NSButton(title:"保存",target:self,action:#selector(saveOptions)),
              NSButton(title:"保存并开始",target:self,action:#selector(startOptions))],flex:gap)
        }
        o.mode.selectedSegment=o.timed ? 1:0
        o.interval.doubleValue=o.delay;secondsChanged()
        o.indent.state=prefs.bool(forKey:"indent") ? .on:.off
        o.compact.state=prefs.bool(forKey:"compact") ? .on:.off
        o.pattern.stringValue=prefs.string(forKey:"tocPattern") ?? ""
        o.percent.stringValue=String(format:"%.1f",track.fraction*100)
        o.note.textColor = .secondaryLabelColor
        o.note.stringValue="连续滚动速度在阅读设置中调整。在线进度按当前章节计算。\n拖书名移动窗口，或按住 ⌥ 拖正文。选中文字后按 ⌘C 复制。"
        p.makeKeyAndOrderFront(nil)
    }
    @objc func secondsChanged(){options.seconds.stringValue="\(Int(options.interval.doubleValue.rounded())) 秒"}
    @objc func defaultOptions(){
        let o=options;o.mode.selectedSegment=0;o.interval.doubleValue=15;secondsChanged()
        o.indent.state = .off;o.compact.state = .off;o.pattern.stringValue=""
    }
    @objc func goPercent(){
        guard let n=Double(options.percent.stringValue),n.isFinite,(0...100).contains(n) else{
            options.note.stringValue="请输入 0 到 100 之间的数字";return
        }
        stop();seek(n/100);options.panel.orderOut(nil);reveal()
    }
    @objc func saveOptions(){_=applyOptions()}
    @objc func startOptions(){if applyOptions(){stop();autoplay()}}
    func applyOptions()->Bool{
        let o=options
        let rule=o.pattern.stringValue
        if !rule.isEmpty {
            guard rule.count<=512,let r=try? NSRegularExpression(pattern:rule,options:[.anchorsMatchLines]),
                  r.firstMatch(in:"",range:NSRange(location:0,length:0))==nil else{
                o.note.stringValue="章节正则无效或会匹配空文本，请修改后再保存。";return false
            }
        }
        let old=position()
        let changed=rule != (prefs.string(forKey:"tocPattern") ?? "")
        stop()
        prefs.set(rule,forKey:"tocPattern")
        prefs.set(o.mode.selectedSegment==1,forKey:"timed")
        prefs.set(o.interval.doubleValue.rounded(),forKey:"intervalSeconds")
        prefs.set(o.indent.state == .on,forKey:"indent")
        prefs.set(o.compact.state == .on,forKey:"compact")
        if changed,let path=currentPath,(path as NSString).pathExtension.lowercased()=="txt"{toc=chapters(paper.string,custom:true)}
        reflow(old);o.panel.orderOut(nil);reveal()
        return true
    }

    func formatParagraphs(_ p:NSMutableParagraphStyle){
        let indent=prefs.bool(forKey:"indent"),compact=prefs.bool(forKey:"compact")
        guard indent || compact else{return}
        let body=p.mutableCopy() as! NSMutableParagraphStyle
        body.firstLineHeadIndent=size*2
        let gap=p.mutableCopy() as! NSMutableParagraphStyle
        gap.maximumLineHeight=2;gap.lineSpacing=0;gap.paragraphSpacing=0
        let text=paper.string as NSString
        let storage=paper.textStorage
        let headings=Set(toc.map{$0.1})
        var cursor=0
        while cursor<text.length{
            var stop=0,end=0
            text.getParagraphStart(nil,end:&end,contentsEnd:&stop,for:NSRange(location:cursor,length:0))
            guard end>cursor else{break}
            let range=NSRange(location:cursor,length:end-cursor)
            if cursor==stop && compact{
                storage?.addAttributes([.font:NSFont.systemFont(ofSize:1),.paragraphStyle:gap],range:range)
            }else if indent && cursor<stop && !headings.contains(cursor) && ![9,32,12288].contains(text.character(at:cursor)) {
                storage?.addAttribute(.paragraphStyle,value:body,range:range)
            }
            cursor=end
        }
    }
}
