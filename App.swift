import SwiftUI

struct Content: View {
    @StateObject var m=Model()
    @Environment(\.openWindow) private var openWindow
    @FocusState private var workspaceFocused:Bool
    @State var showList=false
    @State var stamp=""
    @State var num=4
    @State var den=4
    func sync() {
        if m.bars.indices.contains(m.selected) {
            let b=m.bars[m.selected]
            stamp=String(format:"%.6f",b.start); num=b.num; den=b.den
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:"waveform.badge.magnifyingglass").font(.largeTitle).foregroundStyle(mint)
                VStack(alignment:.leading) {
                    HStack(alignment:.firstTextBaseline) {
                        Text("Marked Out").font(.title2.bold())
                        Text(Bundle.main.object(forInfoDictionaryKey:"MarkedOutVersion") as? String ?? "")
                            .font(.caption.monospacedDigit()).foregroundStyle(mint)
                    }
                    Text(m.source?.lastPathComponent ?? "Guitar Pro 8  ·  Empty measures with synced audio").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                .focusable().focusEffectDisabled().focused($workspaceFocused)
                Spacer()
                Button("Open Media…"){m.choose()}
                TextField("Auto BPM",text:$m.hint).frame(width:85)
                Button(m.bars.isEmpty ? "Analyze" : "Reanalyze…"){m.run()}.disabled(m.source==nil).buttonStyle(.borderedProminent)
                Button { openWindow(id:"shortcuts") } label: {
                    Image(systemName:"questionmark.circle")
                }.buttonStyle(.plain).help("Keyboard shortcuts (⌘?)").accessibilityLabel("Keyboard shortcuts")
            }.disabled(m.busy)
            Divider()
            if m.source != nil {
                TimelinePanel(m:m).disabled(m.busy)
            }
            if m.bars.isEmpty {
                ContentUnavailableView("Map the recording", systemImage:"waveform",description:Text("Open an audio file or video and click Analyze. Video imports use the soundtrack only and require FFmpeg. Leave BPM blank for automatic detection.\nTo revisit an edit, choose the original recording and open its saved map."))
            } else {
                review.disabled(m.busy)
            }
            Divider()
            HStack {
                if m.busy {
                    ProgressView().controlSize(.small)
                    Button("Cancel"){m.process?.terminate()}
                }
                Text(m.status).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button("Open map…"){m.openMap()}.disabled(m.source==nil || m.busy)
                Button("Save map…"){m.save(false)}.disabled(m.bars.isEmpty || m.busy)
                Button("Export Transcribe!…"){m.exportTranscribe()}.disabled(m.bars.isEmpty || m.busy)
                Button("Export GP…"){m.save(true)}.disabled(m.bars.isEmpty || m.busy).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(minWidth:920,minHeight:690)
        .background(Color(red:0.058,green:0.075,blue:0.09))
        .preferredColorScheme(.dark).tint(mint)
        .defaultFocus($workspaceFocused,true)
        .sheet(item:$m.regroup,onDismiss:{ m.stop() }) { request in
            RegroupPanel(m:m,request:request)
        }
        .onDisappear { m.stop() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in m.cleanUp() }
        .onChange(of:m.selected){sync()}.onChange(of:m.bars){sync()}
        .alert("Marked Out",isPresented:Binding(get:{m.regroup==nil && m.error != nil},set:{_ in m.error=nil})){Button("OK"){m.error=nil}} message:{Text(m.error ?? "")}
    }
    var review: some View {
        HStack(spacing:20) {
            VStack(alignment:.leading, spacing:12) {
                HStack {
                    Text("Measures").font(.title3.bold())
                    Text(String(m.bars.count)).foregroundStyle(.secondary)
                    Spacer()
                    Button { m.undo() } label: { Image(systemName:"arrow.uturn.backward") }
                        .disabled(m.history.isEmpty).help("Undo").accessibilityLabel("Undo")
                    Button { m.redo() } label: { Image(systemName:"arrow.uturn.forward") }
                        .disabled(m.future.isEmpty).help("Redo").accessibilityLabel("Redo")
                    locks
                    let flags=m.bars.filter{!$0.flag.isEmpty}.count
                    Button {
                        for k in 1...m.bars.count {
                            let i=(m.selected+k)%m.bars.count
                            if !m.bars[i].flag.isEmpty { m.seek(m.bars[i].start); break }
                        }
                    } label: {
                        Label("Next flag (\(flags))",systemImage:"flag.fill").foregroundStyle(amber)
                    }.disabled(flags==0)
                    Picker("Display",selection:$showList) {
                        Image(systemName:"square.grid.2x2").tag(false)
                        Image(systemName:"list.bullet").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width:78)
                }
                MeasureMap(m:m, list:showList)
            }
            VStack(alignment:.leading,spacing:10) {
                let i=m.selected, bar=m.bars[i]
                HStack {
                    Text("Bar \(m.bars.number(i))").font(.title2.bold())
                    Spacer()
                    Text(String(format:"%.1f BPM",m.tempo(i))).foregroundStyle(mint).monospacedDigit()
                }
                HStack {
                    Button("Play from bar") { m.seek(bar.start,autoplay:true) }
                    Spacer()
                    Button { m.toggleCurrentLock() } label: {
                        Label(bar.locked ? "Unlock" : "Lock",systemImage:bar.locked ? "lock.open" : "lock")
                    }.help("Lock or unlock this measure (L)")
                }
                Divider()
                if !bar.flag.isEmpty { Label(bar.flag,systemImage:"flag.fill").foregroundStyle(amber) }
                if bar.locked {
                    Label("Timing and meter locked",systemImage:"lock.fill").foregroundStyle(mint)
                    Text("\(timestamp(bar.start)) – \(timestamp(m.end(i)))   ·   \(bar.meter)").monospacedDigit()
                    Text("Unlock to change this bar. Earlier edits and reanalysis stop at its start.")
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                } else {
                    editor.disabled(m.playing)
                }
                Spacer(minLength:0)
            }.padding(14).frame(width:254).background(panel,in:RoundedRectangle(cornerRadius:14))
        }
    }

    var locks: some View {
        let i=m.selected
        let count=m.bars.filter(\.locked).count
        return Menu {
            Button("Lock through bar \(m.bars.number(i))") { m.lock(true,range:0..<i+1) }
            Button("Unlock through bar \(m.bars.number(i))") { m.lock(false,range:0..<i+1) }
                .disabled(!m.bars[0...i].contains(where:\.hasEditProtection))
            Divider()
            Button("Go to next lock") {
                for k in 1...m.bars.count {
                    let j=(i+k)%m.bars.count
                    if m.bars[j].locked { m.seek(m.bars[j].start); break }
                }
            }.disabled(count==0)
            Button("Unlock all bars") { m.lock(false,range:0..<m.bars.count) }
                .disabled(!m.bars.contains(where:\.hasEditProtection))
        } label: {
            Label("\(count) locked",systemImage:"lock.fill")
        }.fixedSize().disabled(m.playing).help("Protect reviewed bars from regrouping and reanalysis")
    }

    var editor: some View {
        let i=m.selected, bar=m.bars[i]
        let fixed=i>0 && m.bars[i-1].locked
        let changed=bar.signature != Meter(num,den)
        let moved=abs((Double(stamp) ?? -1)-bar.start)>0.00000051
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("Start (s)").foregroundStyle(.secondary)
                TextField("Start in seconds",text:$stamp).disabled(fixed)
                if fixed { Image(systemName:"lock.fill").help("The previous bar's end is locked") }
            }
            HStack {
                Picker("Meter",selection:$num){ForEach(1...32,id:\.self){Text("\($0)")}}
                Text("/")
                Picker("",selection:$den){ForEach([2,4,8,16],id:\.self){Text("\($0)")}}.labelsHidden()
            }
            HStack {
                Button("Regroup…") {
                    let first=changed ? Meter(num,den) : Meter(max(1,bar.num/2),bar.den)
                    m.propose(i,first:first,follow:m.followingMeter(i))
                }.disabled(moved).help("Keep the beats and move bar lines forward").buttonStyle(.borderedProminent)
                Button(changed ? "Keep end" : "Apply changes") {
                    guard let start=Double(stamp) else { m.error="Enter a start time in seconds."; return }
                    m.apply(i,start:start,meter:Meter(num,den))
                }.help("Edit only this bar, keeping the following bar line fixed")
            }
            HStack {
                Button("Split"){ m.split(i,before:bar.num/2+1) }
                    .disabled(bar.num<2).help("Divide this bar as evenly as possible")
                Button("Merge next"){ m.merge(at:i) }
                    .disabled(m.bars.mergedPair(at:i)==nil)
            }
            Text(changed ? "Regroup keeps the pulse. Keep end changes this bar’s tempo." :
                 moved ? "Apply the new start before regrouping." :
                 bar.regrouped==true ? "Regrouped. Reanalysis keeps this bar. Lock it to stop later edits." :
                 "Right-click a beat to start a new bar or split just this measure.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}
@main struct MarkedOut: App {
    var body: some Scene {
        Window("Marked Out",id:"main"){Content()}.defaultSize(width:1150,height:810)
            .commands { ShortcutCommands() }
        Window("Keyboard Shortcuts",id:"shortcuts") { ShortcutGuide() }
            .windowResizability(.contentSize)
    }
}

private struct ShortcutCommands:Commands {
    @Environment(\.openWindow) private var openWindow
    var body:some Commands {
        CommandGroup(replacing:.help) {
            Button("Keyboard Shortcuts") { openWindow(id:"shortcuts") }
                .keyboardShortcut("/",modifiers:[.command,.shift])
        }
    }
}

private struct ShortcutGuide:View {
    private func row(_ action:String,_ keys:String) -> some View {
        HStack {
            Text(action)
            Spacer()
            Text(keys).font(.system(.body,design:.rounded).weight(.medium))
                .foregroundStyle(mint).padding(.horizontal,8).padding(.vertical,3)
                .background(mint.opacity(0.09),in:RoundedRectangle(cornerRadius:5))
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            Text("Playback and markers").font(.headline)
            row("Play or pause","Space")
            row("Previous or next beat","←   →")
            row("Previous or next measure","⌥ ←   ⌥ →")
            row("Previous or next section","⌘ ←   ⌘ →")
            row("Add, rename or remove a section","S")
            row("Lock or unlock the current measure","L")
            Text("If you’re editing text, click the waveform to use marker shortcuts.")
                .font(.callout).foregroundStyle(.secondary)
            Divider().padding(.vertical,4)
            Text("Waveform").font(.headline)
            row("Seek","Click or drag")
            row("Pan when zoomed in","Scroll")
            row("Zoom at the pointer","⌘ Scroll or pinch")
            row("Zoom in or out","⌘ +   ⌘ −")
            row("Fit the whole recording","⌘ 0")
            row("Adjust waveform height","⇧ ⌘ Scroll")
            row("Reset waveform height","Click Wave")
            Divider().padding(.vertical,4)
            row("Split or regroup measures","Right-click a beat")
            row("Open this guide","⌘ ?")
        }
        .padding(22).frame(width:480).fixedSize(horizontal:false,vertical:true)
        .background(panel).preferredColorScheme(.dark)
    }
}
