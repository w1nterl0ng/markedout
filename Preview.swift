import SwiftUI

let mint = Color(red:0.36,green:0.90,blue:0.77)
let amber = Color(red:1,green:0.74,blue:0.36)
let panel = Color(red:0.105,green:0.133,blue:0.155)

func timestamp(_ t: Double) -> String {
    let cs = Int((t*100).rounded())
    return String(format:"%d:%02d.%02d",cs/6000,cs/100%60,cs%100)
}

struct Waveform: View {
    let gain: Double
    let showBeats: Bool
    let peaks: [Float]
    let bars: [Bar]
    let duration: Double
    let selected: Int
    let viewport: WaveZoom
    var body: some View {
        Canvas { ctx,size in
            guard duration > 0 else { return }
            let w=size.width, h=size.height
            let columns=max(1,Int(w))
            var path=Path(), envelope=Path()
            if !peaks.isEmpty {
                for x in 0..<columns {
                    let lo=min(peaks.count-1,Int(viewport.fraction(Double(x)/w)*Double(peaks.count)))
                    let hi=min(peaks.count,max(lo+1,Int(viewport.fraction(Double(x+1)/w)*Double(peaks.count))))
                    let slice=peaks[lo..<hi]
                    let top=min(h/2,CGFloat(slice.max() ?? 0)*h*0.48*gain)
                    envelope.move(to:CGPoint(x:CGFloat(x)+0.5,y:h/2-top))
                    envelope.addLine(to:CGPoint(x:CGFloat(x)+0.5,y:h/2+top))
                    let amp=min(h/2,max(0.6,CGFloat(slice.reduce(0,+))/CGFloat(slice.count)*h*0.44*gain))
                    path.move(to:CGPoint(x:CGFloat(x)+0.5,y:h/2-amp))
                    path.addLine(to:CGPoint(x:CGFloat(x)+0.5,y:h/2+amp))
                }
                ctx.stroke(envelope,with:.color(mint.opacity(0.24)),lineWidth:1)
                ctx.stroke(path,with:.color(mint.opacity(0.62)),lineWidth:1)
            }
            for (i,bar) in bars.enumerated() {
                let x=w*viewport.position(bar.start/duration)
                if x>w { break }
                let end=i+1<bars.count ? bars[i+1].start : duration
                let right=w*viewport.position(end/duration)
                if right<0 { continue }
                if i==selected {
                    ctx.fill(Path(CGRect(x:x,y:0,width:right-x,height:h)),with:.color(mint.opacity(0.28)))
                }
                if showBeats && bar.num>1 {
                    var ticks=Path()
                    for beat in 1..<bar.num {
                        let time=bar.beatTime(beat,end:end)
                        let bx=w*viewport.position(time/duration)
                        ticks.move(to:CGPoint(x:bx,y:1))
                        ticks.addLine(to:CGPoint(x:bx,y:h))
                    }
                    ctx.stroke(ticks,with:.color(amber.opacity(0.78)),
                               style:StrokeStyle(lineWidth:1,lineCap:.round,dash:[1,4]))
                }
                let color=bar.flag.isEmpty ? amber : Color(red:1,green:0.48,blue:0.29)
                ctx.fill(Path(CGRect(x:x-1,y:0,width:2,height:h)),with:.color(color.opacity(0.92)))
            }
        }
    }
}

struct Cursor: View {
    @ObservedObject var clock: Playhead
    let duration: Double
    let viewport: WaveZoom
    var body: some View {
        GeometryReader { geo in
            let x=geo.size.width*viewport.position(clock.seconds/max(duration,0.001))
            Rectangle().fill(.white).frame(width:2).offset(x:x-1)
            Circle().fill(.white).frame(width:8,height:8).offset(x:x-4)
            Text(timestamp(clock.seconds)+"  /  "+timestamp(duration))
                .font(.system(.caption,design:.monospaced)).padding(.horizontal,8).padding(.vertical,4)
                .background(Color.black.opacity(0.75),in:Capsule())
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing).padding(6)
        }
    }
}

private struct MeasureRuler: View {
    @ObservedObject var m:Model
    var body:some View {
        Canvas { ctx,size in
            guard m.duration>0 else { return }
            var next=0.0
            var nextSection=0.0
            for (i,b) in m.bars.enumerated() {
                let x=size.width*m.viewport.position(b.start/m.duration)
                if x<0 { continue }
                if x>=size.width { break }
                if let name=b.section, x>=nextSection {
                    let label=Text(String(name.prefix(16))).font(.caption.bold()).foregroundColor(amber)
                    ctx.draw(label,at:CGPoint(x:x,y:8),anchor:.leading)
                    nextSection=x+ctx.resolve(label).measure(in:size).width+10
                }
                if x>=next {
                    let number=Text(String(m.bars.number(i))).font(.caption.monospacedDigit().bold()).foregroundColor(.white)
                    ctx.draw(number,at:CGPoint(x:x,y:25),anchor:.leading)
                    next=x+ctx.resolve(number).measure(in:size).width+10
                }
                ctx.fill(Path(CGRect(x:x,y:34,width:1,height:5)),with:.color(amber))
            }
        }.frame(height:39)
    }
}

struct TimelinePanel: View {
    @ObservedObject var m: Model
    @State private var gain=1.0
    @State private var showBeats=false
    @State private var scrub: Double?
    @State private var grabOffset: Double?
    @State private var editingSection=false
    @State private var name=""
    private func editSection() {
        m.stop()
        let used=Set(m.bars.compactMap { $0.section?.uppercased() })
        name=m.bars[m.selected].section ?? "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init).first { !used.contains($0) } ?? ""
        editingSection=true
    }
    private func shortcut(_ event:NSEvent) -> Bool {
        guard !m.busy, !m.bars.isEmpty, m.regroup==nil, !editingSection else { return false }
        let mods=event.modifierFlags.intersection([.shift,.control,.option,.command])
        if mods.isEmpty && event.charactersIgnoringModifiers?.lowercased()=="l" {
            if !event.isARepeat { m.toggleCurrentLock() }
            return true
        }
        if mods.isEmpty && event.charactersIgnoringModifiers=="s" {
            if !event.isARepeat { editSection() }
            return true
        }
        guard event.keyCode==123 || event.keyCode==124 else { return false }
        let step:MarkerStep
        switch mods {
        case []: step = .beat
        case .option: step = .measure
        case .command: step = .section
        default: return false
        }
        m.navigate(step,forward:event.keyCode==124)
        return true
    }
    private var markers:some View {
        HStack {
            Button(m.bars[m.selected].section == nil ? "Add section (S)" : "Edit section (S)") { editSection() }
            Menu {
                ForEach(m.bars.indices,id:\.self) { i in
                    if let label=m.bars[i].section {
                        Button("\(label)  ·  Bar \(m.bars.number(i))") { m.seek(m.bars[i].start) }
                    }
                }
            } label: {
                Text(m.bars[...m.selected].last(where:{ $0.section != nil })?.section ?? "Sections")
                    .lineLimit(1)
            }.frame(width:150).disabled(!m.bars.contains { $0.section != nil })
            Spacer()
            FirstNumberField(m:m)
            Spacer()
            Text("← → Beat      ⌥ ← → Measure      ⌘ ← → Section").font(.caption).foregroundStyle(.secondary)
        }
        .alert("Section starting at bar \(m.bars.number(m.selected))",isPresented:$editingSection) {
            TextField("Section name",text:$name)
            Button("Cancel",role:.cancel) {}
            if m.bars[m.selected].section != nil {
                Button("Remove",role:.destructive) { saveSection("") }
            }
            Button("Save") { saveSection(name) }
                .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
        }
    }
    private func saveSection(_ value:String) {
        do { try m.setSection(value) } catch { m.error=error.localizedDescription }
    }
    private func zoom(_ factor: Double, at pointer: Double? = nil) {
        let cursor=m.viewport.position(m.clock.seconds/m.duration)
        m.viewport.zoom(by:factor,at:pointer ?? ((0...1).contains(cursor) ? cursor : 0.5))
    }
    private var zoomControls: some View {
        HStack(spacing:8) {
            Button(String(format:"Wave %.2f×",gain)) { gain=1 }
                .font(.caption).monospacedDigit()
                .help("⇧⌘ Scroll to scale waveform height. Click to reset. ⌘ Scroll to zoom.")
            Button { zoom(0.5) } label: { Image(systemName:"minus.magnifyingglass") }
                .keyboardShortcut("-",modifiers:.command).disabled(m.viewport.scale<=1).help("Zoom out")
            Text(String(format:"%.1f×",m.viewport.scale)).monospacedDigit().frame(width:48)
            Button { zoom(2) } label: { Image(systemName:"plus.magnifyingglass") }
                .keyboardShortcut("+",modifiers:.command).disabled(m.viewport.scale>=WaveZoom.maximum).help("Zoom in")
            Button("Fit") { m.viewport=WaveZoom() }
                .keyboardShortcut("0",modifiers:.command).disabled(m.viewport.scale<=1).help("Show entire recording")
        }
    }
    var body: some View {
        VStack(spacing:12) {
            if !m.bars.isEmpty { markers }
            VStack(spacing:0) {
            if !m.bars.isEmpty { MeasureRuler(m:m) }
            GeometryReader { geo in
                ZStack {
                    panel
                    Waveform(gain:gain,showBeats:showBeats,peaks:m.peaks,bars:m.bars,duration:m.duration,selected:m.selected,viewport:m.viewport)
                    Cursor(clock:m.clock,duration:m.duration,viewport:m.viewport)
                    if let scrub {
                        Rectangle().fill(.white).frame(width:1).offset(x:(scrub-0.5)*geo.size.width)
                    }
                    WaveInput(zoom:{ zoom($0,at:$1) },gain:{ gain=min(16,max(0.125,gain*$0)) },pan:{ delta in
                        let target=m.viewport.fraction(delta)
                        m.viewport.move(to:target)
                    },drag:{ scrub=$0 },seek:{ m.seek(m.viewport.fraction($0)*m.duration) },shortcut:shortcut)
                    .allowsHitTesting(!m.busy)
                    .help("Click or drag to seek. Command-scroll or pinch to zoom. Shift-Command-scroll to scale waveform height. Scroll to pan.")
                }.clipShape(RoundedRectangle(cornerRadius:10))
            }.frame(height:104).onChange(of:m.source) { gain=1 }
            }
            HStack {
                Text(timestamp(m.viewport.start*m.duration))
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.12))
                        Capsule().fill(mint.opacity(m.viewport.scale>1 ? 1 : 0.3)).frame(width:geo.size.width*m.viewport.span)
                            .offset(x:geo.size.width*m.viewport.start)
                    }.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged { value in
                        let offset=value.startLocation.x/geo.size.width-m.viewport.start
                        let grab=grabOffset ?? ((0...m.viewport.span).contains(offset) ? offset : m.viewport.span/2)
                        grabOffset=grab
                        m.viewport.move(to:value.location.x/geo.size.width-grab)
                    }.onEnded { _ in grabOffset=nil })
                }.frame(height:8).help("Drag to move through the recording")
                Text(timestamp(m.viewport.fraction(1)*m.duration))
            }.font(.system(.caption,design:.monospaced)).foregroundStyle(.secondary)
            HStack(spacing:16) {
                Button { m.seek(0) } label: { Image(systemName:"backward.end.fill") }.help("Return to start")
                Button { m.play() } label: {
                    Label(m.playing ? "Pause":"Play",systemImage:m.playing ? "pause.fill":"play.fill")
                        .frame(width:68).foregroundStyle(.black)
                }.buttonStyle(.borderedProminent).tint(mint)
                .keyboardShortcut(.space,modifiers:[])
                .help("Play or pause (Space)")
                if !m.bars.isEmpty {
                    Toggle("Click",isOn:$m.ticking)
                    Toggle("Beats",isOn:$showBeats).help("Show beats inside each measure on the waveform")
                    Divider().frame(height:18)
                    Text("Bar \(m.bars.number(m.selected))   ·   \(m.bars[m.selected].meter)   ·   Beat \(m.beat==0 ? "–" : String(m.beat))")
                        .monospacedDigit().foregroundStyle(mint)
                }
                Spacer()
                zoomControls
            }
        }
    }
}

struct MeasureMap: View {
    @ObservedObject var m: Model
    let list: Bool
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns:[list ? GridItem(.flexible()) : GridItem(.adaptive(minimum:158),spacing:9)],spacing:9) {
                    ForEach(Array(m.bars.enumerated()),id:\.offset) { i,b in
                        MeasureCard(number:m.bars.number(i),bar:b,tempo:m.tempo(i),list:list,
                                    active:m.selected==i,beat:m.selected==i ? m.beat : 0,
                                    previousMerge:m.bars.mergedPair(at:i-1),follow:m.followingMeter(i),
                                    regroup:{ first in
                                        // Close AppKit's context menu before presenting a sheet.
                                        m.stop()
                                        DispatchQueue.main.asyncAfter(deadline:.now()+0.23) {
                                            guard m.bars.indices.contains(i), m.bars[i]==b else { return }
                                            m.propose(i,first:first,follow:m.followingMeter(i))
                                        }
                                    },
                                    toggleLock:{ m.lock(!b.locked,range:i..<i+1) },
                                    lockThrough:{ m.lock(true,range:0..<i+1) },
                                    split:{ m.split(i,before:$0) },
                                    merge:{ m.merge(at:i-1) }) { number in
                            guard m.bars.indices.contains(i) else { return }
                            let time=b.beatTime(number ?? 0,end:m.end(i))
                            m.seek(time,autoplay:number != nil)
                        }.id(i)
                    }
                }.padding(2)
            }
            .onChange(of:m.selected) { proxy.scrollTo(m.selected) }
            .onChange(of:list) { proxy.scrollTo(m.selected,anchor:.center) }
        }
    }
}

struct MeasureCard: View {
    let number: Int
    let bar: Bar
    let tempo: Double
    let list: Bool
    let active: Bool
    let beat: Int
    let previousMerge: Bar?
    let follow: Meter
    let regroup: (Meter) -> Void
    let toggleLock: () -> Void
    let lockThrough: () -> Void
    let split: (Int) -> Void
    let merge: () -> Void
    let select: (Int?) -> Void

    @ViewBuilder private var protection: some View {
        Button(bar.locked ? "Unlock this bar" : "Lock this bar",action:toggleLock)
        Button("Lock through here",action:lockThrough)
    }

    @ViewBuilder private func menu(before beat: Int) -> some View {
        if !bar.locked {
            let first=beat>1 ? Meter(beat-1,bar.den) : follow
            Button(beat>1 ? "Regroup from here (\(first.description) → \(follow.description))…" : "Regroup in \(follow.description) from here…") {
                regroup(first)
            }
            if beat>1 {
                Button("Split this bar only (\(first.description) + \(bar.num-beat+1)/\(bar.den))") { split(beat) }
            }
            if let previousMerge {
                Button("Merge with previous (\(previousMerge.meter))", action:merge)
            } else {
                Button("Merge with previous") {}.disabled(true)
            }
            Divider()
        }
        protection
    }

    var body: some View {
        VStack(spacing:9) {
            HStack(spacing:7) {
                Text("#\(number)").foregroundStyle(mint)
                Text(bar.meter).bold()
                if bar.locked {
                    Image(systemName:"lock.fill").font(.caption2).foregroundStyle(mint)
                } else if bar.regrouped==true {
                    Image(systemName:"arrow.right").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                Text(timestamp(bar.start)).foregroundStyle(.secondary)
                if list {
                    Text(String(format:"%.1f BPM",tempo)).frame(width:105)
                    Text(bar.flag).foregroundStyle(amber).frame(width:95,alignment:.leading)
                }
            }.font(.system(.callout,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.75)
            .contentShape(Rectangle())
            .contextMenu { menu(before:1) }
            if !list {
                let columns = min(8,bar.num)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:1),spacing:3),count:columns),spacing:3) {
                    ForEach(0..<bar.num,id:\.self) { n in
                        let current=active && beat==n+1
                        Button { select(n) } label: {
                            Text(String(n+1)).font(.system(size:12,weight:.medium,design:.rounded))
                                .foregroundStyle(current ? Color.black : (n==0 ? mint : .white))
                                .frame(maxWidth:.infinity,minHeight:25)
                                .background(current ? amber : Color.white.opacity(0.075),in:RoundedRectangle(cornerRadius:5))
                        }.buttonStyle(.plain)
                        .contextMenu { menu(before:n+1) }
                        .help("Play from beat \(n+1). Right-click to regroup, split or lock.")
                    }
                }
            }
        }.padding(10).padding(.top,2)
        .background(active ? mint.opacity(0.16) : panel)
        .overlay(alignment:.top) { Rectangle().fill(bar.flag.isEmpty ? mint.opacity(0.8) : amber).frame(height:3) }
        .clipShape(RoundedRectangle(cornerRadius:9))
        .overlay(RoundedRectangle(cornerRadius:9).stroke(active ? mint : .clear,lineWidth:1.5))
        .contentShape(Rectangle()).onTapGesture { select(nil) }
        .help(bar.flag.isEmpty ? "Select bar \(number)" : bar.flag)
    }
}

private struct FirstNumberField:View {
    @ObservedObject var m:Model
    @State private var draft=""
    @FocusState private var focused:Bool

    var body:some View {
        HStack(spacing:6) {
            Text("First bar")
            TextField("1",text:$draft)
                .focused($focused).frame(width:66)
                .onSubmit { focused=false }
                .onChange(of:focused) {
                    guard !focused else { return }
                    defer { draft=String(m.bars.firstNumber) }
                    guard let value=Int(draft.trimmingCharacters(in:.whitespaces)),
                          (-999999...999999).contains(value) else {
                        m.error="Enter a whole number from −999999 to 999999. Use 0 for a pickup."
                        return
                    }
                    do { try m.renumber(value) } catch { m.error=error.localizedDescription }
                }
                .onChange(of:m.bars.firstNumber,initial:true) { draft=String(m.bars.firstNumber) }
        }.help("Use 0 for a pickup so the second measure is bar 1. Press Return to apply.")
    }
}
