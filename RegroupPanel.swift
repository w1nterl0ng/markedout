import SwiftUI

struct RegroupPanel: View {
    @ObservedObject var m:Model
    let request:RegroupRequest
    @State private var checkedOnOpen=false
    @State private var first:String
    @State private var pattern:String
    @State private var mode=0
    @State private var boundary:String
    @State private var lockAll=false
    @State private var listenAtEnd=false
    @State private var hearingChange=true
    @Environment(\.dismiss) private var dismiss

    init(m:Model,request:RegroupRequest) {
        self.m=m
        self.request=request
        _first=State(initialValue:request.first.description)
        _pattern=State(initialValue:request.follow.description)
        _boundary=State(initialValue:String(request.original.number(request.index+1)))
    }

    private var base:Int { request.original.firstNumber }
    private var start:Int { request.index }
    private var limit:Int { request.limit }
    private var hardStop:String { limit<request.original.count ? "Boundary (#\(limit+base))" : "Song end" }

    private func proposal(suggest:Bool=false) throws -> RegroupPlan {
        let rows=m.reference.map { request.original.addingEvidence(from:$0,duration:m.duration) } ?? request.original
        let passage=try Passage(bars:rows,duration:m.duration,start:start)
        let stop:PassageEnd
        if suggest || mode==0 { stop = .suggested }
        else if mode==1 {
            guard let target=Int(boundary), target>start+base, target<=limit+base else {
                throw MapError("Enter an original bar number from \(start+base+1) to \(limit+base).")
            }
            stop = .before(target-base)
        } else { stop = .limit }
        return try passage.plan(first:Meter(first),pattern:Meter.pattern(pattern),until:stop,lockAll:lockAll)
    }

    var body: some View {
        let output=Result { try proposal() }
        let plan=try? output.get()
        let changed=plan?.changesGrouping(of:request.original)==true
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("Regroup from bar \(start+base)").font(.title2.bold())
                    Text("Keep the pulse and move the bar lines. Earlier bars stay in place.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(timestamp(request.original[start].start)).font(.system(.title3,design:.monospaced)).foregroundStyle(mint)
            }
            controls.disabled(m.busy || m.playing)
            switch output {
            case .success(let change): preview(change)
            case .failure(let error):
                Label(error.localizedDescription,systemImage:"exclamationmark.triangle")
                    .foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                Spacer()
            }
            Divider()
            HStack {
                if m.busy {
                    ProgressView().controlSize(.small)
                    Text("Checking downbeats…")
                    Button("Use timing only"){ m.process?.terminate() }
                } else if m.reference==nil && request.original[start..<limit].contains(where:{ $0.accents==nil && $0.flag != "Ending" }) {
                    Button("Check audio") { m.run(scoresOnly:true) }
                        .help("Listen for a return to the original downbeats without replacing your map.")
                        .disabled(m.playing)
                    Text("Timing only").foregroundStyle(.secondary)
                } else {
                    Text("Undo restores the whole passage.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(m.busy)
                Button("Apply regrouping") {
                    guard let plan else { return }
                    do {
                        try m.applyRegrouping(plan,to:request)
                        dismiss()
                    } catch { m.error=error.localizedDescription }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!changed || m.busy)
            }
        }.padding(22).frame(width:680,height:595,alignment:.topLeading)
        .background(Color(red:0.058,green:0.075,blue:0.09))
        .interactiveDismissDisabled(m.busy)
        .onAppear {
            guard !checkedOnOpen else { return }
            checkedOnOpen=true
            if m.reference==nil, let plan, request.needsAudio(plan) {
                m.run(scoresOnly:true)
            }
        }
        .alert("Marked Out",isPresented:Binding(get:{m.error != nil},set:{_ in m.error=nil})) { Button("OK"){m.error=nil} } message:{Text(m.error ?? "")}
    }

    private var controls:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:10) {
                Text("First bar")
                TextField("2/4",text:$first).frame(width:62).accessibilityLabel("First meter")
                Image(systemName:"arrow.right").foregroundStyle(mint)
                Text("Then repeat")
                TextField("4/4",text:$pattern).frame(width:128).accessibilityLabel("Repeating meters")
                Spacer()
                Text("For alternating bars, enter 3/4, 4/4").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Picker("Stop",selection:$mode) {
                    Text("Suggested").tag(0)
                    Text("Before bar").tag(1)
                    Text(hardStop).tag(2)
                }.pickerStyle(.segmented).frame(width:390)
                .onChange(of:mode) { old,new in
                    if new==1 && (old==0 || boundary==String(start+base+1)) {
                        let suggestion=try? proposal(suggest:true)
                        boundary=String((suggestion?.range.upperBound ?? limit)+base)
                    }
                }
                if mode==1 {
                    Text("Original #")
                    TextField("Bar",text:$boundary).frame(width:60)
                    Stepper("Before original bar",value:Binding(
                        get:{ min(limit+base,max(start+base+1,Int(boundary) ?? start+base+1)) },
                        set:{ boundary=String($0) }),in:(start+base+1)...(limit+base)).labelsHidden()
                }
            }
        }.textFieldStyle(.roundedBorder)
    }

    private func preview(_ plan:RegroupPlan) -> some View {
        let stop=plan.range.upperBound
        let next=stop+plan.countChange
        let locked=plan.replacement.filter(\.locked).count
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(plan.reason.label).fontWeight(.semibold)
                Spacer()
                if stop<request.original.count { Text("Original #\(stop+base) → #\(next+base)") }
                Text(timestamp(plan.stopTime)).monospacedDigit().foregroundStyle(mint)
            }
            PassageTable(original:request.original,plan:plan,showEnd:listenAtEnd)
            if !plan.changesGrouping(of:request.original) {
                Label("Same bar lines and meters. Choose another meter or stopping point.",systemImage:"info.circle")
                    .foregroundStyle(amber)
            } else if let tail=plan.closing {
                Label("A final \(tail.description) fits the remaining beats. Check the return before applying.",systemImage:"flag.fill")
                    .foregroundStyle(amber)
            } else {
                Label("All bars fit within the selected time.",systemImage:"checkmark.circle")
                    .foregroundStyle(mint)
            }
            HStack {
                Picker("Listen",selection:$listenAtEnd) {
                    Text("Start").tag(false)
                    Text("Return").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:150)
                .onChange(of:listenAtEnd){ m.stop() }
                Button { audition(plan,changed:false) } label:{
                    Label(m.playing && !hearingChange ? "Stop" : "Original",systemImage:m.playing && !hearingChange ? "stop.fill" : "play.fill")
                }
                Button { audition(plan,changed:true) } label:{
                    Label(m.playing && hearingChange ? "Stop" : "Regrouped",systemImage:m.playing && hearingChange ? "stop.fill" : "play.fill")
                }
                Spacer()
                if m.playing { ListenPosition(clock:m.previewClock) }
                else { Label("With click",systemImage:"metronome").foregroundStyle(.secondary) }
            }.disabled(m.busy)
            HStack {
                Toggle("Lock entire passage",isOn:$lockAll)
                Spacer()
                Text("\(locked) of \(plan.replacement.count) bars locked · Reanalysis keeps the full edit")
                    .font(.callout).foregroundStyle(.secondary)
            }.disabled(m.busy || m.playing)
        }
    }

    private func audition(_ plan:RegroupPlan, changed:Bool) {
        if m.playing && hearingChange==changed { m.stop(); return }
        hearingChange=changed
        let proposed=plan.applying(to:request.original)
        let join=start+plan.replacement.count
        let firstBar=listenAtEnd ? max(start,join-3) : max(0,start-1)
        let after=listenAtEnd ? min(proposed.count,join+2) : min(proposed.count,start+5,join+1)
        // A/B uses precisely the same piece of the recording for both takes.
        m.playTimeline(changed ? proposed : request.original,from:proposed[firstBar].start,
                       to:proposed.boundary(after,duration:m.duration),preview:true)
    }
}

private struct ListenPosition: View {
    @ObservedObject var clock:Playhead
    var body:some View { Text(timestamp(clock.seconds)).monospacedDigit().foregroundStyle(mint) }
}

private struct PassageTable:View {
    let original:[Bar]
    let plan:RegroupPlan
    let showEnd:Bool

    private func entry(_ b:Bar, _ number:Int) -> some View {
        HStack(spacing:9) {
            Text("#\(number)").frame(width:54,alignment:.leading)
            Text(b.meter).bold().frame(width:56,alignment:.leading)
            Text(timestamp(b.start))
            if b.locked { Image(systemName:"lock.fill").font(.caption) }
            if b.flag=="Closing bar" { Image(systemName:"flag.fill").foregroundStyle(amber) }
            Spacer(minLength:0)
        }.font(.system(.callout,design:.monospaced))
    }

    var body:some View {
        let count=max(plan.range.count,plan.replacement.count)
        let start=plan.range.lowerBound
        VStack(spacing:6) {
            HStack {
                Text("Current  ·  \(plan.range.count) bars").frame(maxWidth:.infinity,alignment:.leading)
                Text("Proposed  ·  \(plan.replacement.count) bars").frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(mint)
            }.font(.headline)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(0..<count,id:\.self) { k in
                            HStack {
                                Group {
                                    if k<plan.range.count { entry(original[start+k],original.number(start+k)) }
                                    else { Color.clear }
                                }.frame(maxWidth:.infinity)
                                Group {
                                    if k<plan.replacement.count { entry(plan.replacement[k],original.number(start+k)) }
                                    else { Color.clear }
                                }.frame(maxWidth:.infinity).foregroundStyle(mint)
                            }.frame(height:23).id(k)
                        }
                    }
                }.onChange(of:showEnd) { proxy.scrollTo(showEnd ? count-1 : 0,anchor:showEnd ? .bottom : .top) }
                .onChange(of:count) { proxy.scrollTo(showEnd ? count-1 : 0,anchor:showEnd ? .bottom : .top) }
            }
        }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:12))
    }
}
