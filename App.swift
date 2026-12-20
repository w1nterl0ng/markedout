import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct Bar: Codable, Equatable {
    var start: Double
    var num: Int
    var den: Int
    var flag: String
    var meter: String { "\(num)/\(den)" }
}

func click(_ accent: Bool) throws -> AVAudioPlayer {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1800)!
    buffer.frameLength = 1800
    for i in 0..<1800 {
        let t = Double(i)/44100
        buffer.floatChannelData![0][i] = Float(sin(t * (accent ? 11000 : 6900)) * exp(-110*t))
    }
    do {
        let file = try AVAudioFile(forWriting: url, settings: fmt.settings)
        try file.write(from: buffer)
    }
    let player = try AVAudioPlayer(data: Data(contentsOf: url))
    player.prepareToPlay()
    return player
}

@MainActor final class Model: ObservableObject {
    @Published var bars = [Bar]()
    @Published var source: URL?
    @Published var selected = 0
    @Published var busy = false
    @Published var status = "Select an audio recording to begin."
    @Published var playing = false
    @Published var hint = ""
    @Published var ticking = true
    @Published var error: String?
    @Published var history = [[Bar]]()
    var audio: AVAudioPlayer?
    var playbackURL: URL?
    var decodedFolder: URL?
    var preparingFolder: URL?
    func cleanUp() {
        stop(); waveformTask?.cancel()
        if let preparingFolder { try? FileManager.default.removeItem(at:preparingFolder) }
        if process?.isRunning == true { process?.terminate() }
        if let decodedFolder { try? FileManager.default.removeItem(at: decodedFolder) }
        try? FileManager.default.removeItem(at: project)
    }
    var ticks = [AVAudioPlayer]()
    var timer: Timer?
    var duration: Double { audio?.duration ?? 0 }
    var project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json")
    var process: Process?
    func end(_ i: Int) -> Double { i+1 < bars.count ? bars[i+1].start : duration }
    func tempo(_ i: Int) -> Double {
        240 * Double(bars[i].num) / Double(bars[i].den) / max(0.001,end(i)-bars[i].start)
    }
    let clock = Playhead()
    @Published var peaks = [Float]()
    @Published var beat = 0
    var waveformTask: Task<Void, Never>?

    func readWaveform(_ wav: URL) {
        waveformTask?.cancel()
        peaks = []
        waveformTask = Task {
            do {
                let samples = try await waveformPeaks(wav)
                if !Task.isCancelled { peaks = samples }
            } catch {
                if !Task.isCancelled { self.error = "Could not draw the waveform. " + error.localizedDescription }
            }
        }
    }

    func locate(_ time: Double) {
        let t = min(duration, max(0, time))
        clock.seconds = t
        guard !bars.isEmpty else { return }
        var i = selected
        while i > 0 && bars[i].start > t { i -= 1 }
        while i+1 < bars.count && bars[i+1].start <= t { i += 1 }
        if selected != i { selected = i }
        let bar = bars[i]
        let offset = (t-bar.start) / (end(i)-bar.start)
        let current = offset < 0 || t >= duration ? 0 : min(bar.num, 1+Int(offset*Double(bar.num)+1e-8))
        if beat != current { beat = current }
    }

    func seek(_ time: Double, autoplay: Bool = false) {
        let resume = autoplay || playing
        stop()
        locate(time)
        if resume && clock.seconds < duration { play() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        audio?.stop()
        ticks.forEach { $0.stop() }
        playing = false
    }

    func play() {
        guard let audio else { return }
        if playing { stop(); return }
        if clock.seconds >= duration { locate(0) }
        let start = clock.seconds
        do {
            if ticks.isEmpty { ticks = try [click(true),click(false)] }
            audio.currentTime = start
            audio.volume = 0.68
            let origin = audio.deviceCurrentTime + 0.12
            guard audio.play(atTime: origin) else { throw CocoaError(.fileReadUnknown) }
            playing = true
            var i = selected, nextBeat = 0
            let update = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.playing, let audio=self.audio else { return }
                    let elapsed = audio.deviceCurrentTime - origin
                    let position = start + elapsed
                    if position >= self.duration || (elapsed > 0.2 && !audio.isPlaying) {
                        self.stop()
                        self.locate(self.duration)
                        return
                    }
                    if elapsed >= 0 { self.locate(position) }
                    // Schedule ahead, but highlight only when the beat actually sounds.
                    while i < self.bars.count {
                        let bar = self.bars[i]
                        let dt = (self.end(i)-bar.start)/Double(bar.num)
                        let at = bar.start + Double(nextBeat)*dt
                        if at > position+0.085 { break }
                        if self.ticking && at >= start-0.000001 && at >= position {
                            let tick = self.ticks[nextBeat==0 ? 0 : 1]
                            tick.currentTime=0
                            tick.play(atTime:origin+at-start)
                        }
                        nextBeat+=1
                        if nextBeat==bar.num { nextBeat=0; i+=1 }
                    }
                }
            }
            timer = update
            RunLoop.main.add(update, forMode:.common)
        } catch { self.error=error.localizedDescription }
    }
    func choose() {
        let p=NSOpenPanel()
        let extensions = ["wav","wave","mp3","m4a","aac","flac","aif","aiff","aifc","ogg","oga","opus","wma","caf"]
        p.allowedContentTypes=extensions.compactMap { UTType(filenameExtension:$0) }
        guard p.runModal() == .OK, let url=p.url else { return }
        stop()
        if ["wav","wave"].contains(url.pathExtension.lowercased()) {
            openRecording(url, wav:url, folder:nil)
            return
        }
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        } catch { self.error=error.localizedDescription; return }
        let wav=folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent+".wav")
        preparingFolder=folder
        status="Preparing audio…"
        execute("src/prepare.py", [url.path,wav.path]) { success in
            self.preparingFolder=nil
            if success { self.openRecording(url, wav:wav, folder:folder) }
            else { try? FileManager.default.removeItem(at:folder) }
        }
    }
    func openRecording(_ url: URL, wav: URL, folder: URL?) {
        do {
            let player=try AVAudioPlayer(contentsOf:wav)
            guard (1...2).contains(player.numberOfChannels), player.duration>0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            audio=player
            if let decodedFolder { try? FileManager.default.removeItem(at:decodedFolder) }
            decodedFolder=folder; playbackURL=wav
            source=url; bars=[]; history=[]; selected=0
            beat=0; locate(0); readWaveform(wav)
            status="Ready to analyze."
        } catch {
            if let folder { try? FileManager.default.removeItem(at:folder) }
            status="Could not open recording."
            self.error="Choose a playable mono or stereo recording. "+error.localizedDescription
        }
    }
    func load(_ url: URL) throws {
        let map=try JSONDecoder().decode([Bar].self,from:Data(contentsOf:url))
        var prev = -1.0
        for bar in map {
            guard bar.start>=0, bar.start>prev, bar.start<duration,
                  (1...32).contains(bar.num), [2,4,8,16].contains(bar.den) else { throw CocoaError(.fileReadCorruptFile) }
            prev=bar.start
        }
        guard !map.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        stop(); selected=0; bars=map; history=[]; locate(map[0].start); status="Select a bar to listen or edit."
    }
    func openMap() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        if panel.runModal() == .OK, let u=panel.url {
            do { try load(u) } catch { self.error=error.localizedDescription }
        }
    }
    func save(_ gp: Bool) {
        guard let source else {return}
        stop()
        let panel=NSSavePanel()
        panel.allowedContentTypes=[gp ? UTType(filenameExtension:"gp") ?? .data : .json]
        panel.nameFieldStringValue=source.deletingPathExtension().lastPathComponent+(gp ? ".gp" : ".json")
        guard panel.runModal() == .OK, let url=panel.url else {return}
        do {
            if gp && url.pathExtension.lowercased() != "gp" { error="Choose a .gp file."; return }
            let enc=JSONEncoder()
            enc.outputFormatting=[.prettyPrinted,.sortedKeys]
            try enc.encode(bars).write(to:gp ? project : url,options:.atomic)
            if gp { run(url) } else {status="Map saved."}
        } catch {self.error=error.localizedDescription}
    }
    func run(_ output: URL?=nil) {
        guard let playbackURL else {return}
        let bpm=hint.isEmpty ? 0 : Double(hint) ?? -1
        if output==nil && bpm != 0 && !(50...260).contains(bpm) {
            error="Enter 50–260 BPM or leave the tempo blank.";return
        }
        stop()
        status=output==nil ? "Analyzing beats and meter at two speeds…" : "Embedding audio and writing the score…"
        execute("launch.py", [output==nil ? "analyse":"export",playbackURL.path,project.path,output?.path ?? String(bpm)]) { success in
            guard success else { return }
            if let output {
                self.status="Exported "+output.lastPathComponent
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } else {
                do {try self.load(self.project)} catch {self.error=error.localizedDescription}
            }
        }
    }
    func execute(_ script: String, _ arguments: [String], completion: @escaping (Bool)->Void) {
        let root=Bundle.main.bundleURL.deletingLastPathComponent()
        let p=Process(), pipe=Pipe()
        p.executableURL=root.appendingPathComponent(".venv/bin/python")
        p.arguments=["-I",root.appendingPathComponent(script).path]+arguments
        p.standardOutput=pipe; p.standardError=pipe
        busy=true; process=p
        do {
            try p.run()
            DispatchQueue.global().async {
                let data=pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                DispatchQueue.main.async {
                    self.busy=false; self.process=nil
                    if p.terminationStatus != 0 {
                        self.status="Stopped."
                        if p.terminationReason != .uncaughtSignal {self.error=String(String(decoding:data,as:UTF8.self).suffix(650))}
                    }
                    completion(p.terminationStatus == 0)
                }
            }
        } catch {
            busy=false; process=nil; status="Stopped."
            self.error=error.localizedDescription
            completion(false)
        }
    }
    func edit(_ action: ()->Void) {
        stop(); history.append(bars); action()
        locate(bars[selected].start)
        if history.count>100 {history.removeFirst()}
        status="Changes in memory. Save the map to keep your edits."
    }
}

struct Content: View {
    @StateObject var m=Model()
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
                    Text("Marked Out").font(.title2.bold())
                    Text(m.source?.lastPathComponent ?? "Guitar Pro 8  ·  Empty measures with synced audio").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button("Choose Audio…"){m.choose()}
                TextField("Auto BPM",text:$m.hint).frame(width:85)
                Button("Analyze"){m.run()}.disabled(m.source==nil).buttonStyle(.borderedProminent)
            }.disabled(m.busy)
            Divider()
            if m.source != nil {
                TimelinePanel(m:m).disabled(m.busy)
            }
            if m.bars.isEmpty {
                ContentUnavailableView("Map the recording", systemImage:"waveform",description:Text("Choose WAV, MP3, M4A, AAC, FLAC, AIFF, Ogg, Opus, WMA or CAF and click Analyze. Leave BPM blank for automatic detection.\nTo revisit an edit, choose the original recording and open its saved map."))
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
                Button("Export GP…"){m.save(true)}.disabled(m.bars.isEmpty || m.busy).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(minWidth:920,minHeight:690)
        .background(Color(red:0.058,green:0.075,blue:0.09))
        .preferredColorScheme(.dark).tint(mint)
        .onDisappear { m.stop() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in m.cleanUp() }
        .onChange(of:m.selected){sync()}.onChange(of:m.bars){sync()}
        .alert("Marked Out",isPresented:Binding(get:{m.error != nil},set:{_ in m.error=nil})){Button("OK"){m.error=nil}} message:{Text(m.error ?? "")}
    }
    var review: some View {
        HStack(spacing:20) {
            VStack(alignment:.leading, spacing:12) {
                HStack {
                    Text("Measures").font(.title3.bold())
                    Text(String(m.bars.count)).foregroundStyle(.secondary)
                    Spacer()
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
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Bar \(m.selected+1)").font(.title2.bold())
                    Spacer()
                    Text(String(format:"%.1f BPM",m.tempo(m.selected))).foregroundStyle(mint).monospacedDigit()
                }
                let flag=m.bars[m.selected].flag
                if !flag.isEmpty { Label(flag,systemImage:"flag.fill").foregroundStyle(amber) }
                Button("Play from bar") { m.seek(m.bars[m.selected].start,autoplay:true) }
                Divider()
                editor.disabled(m.playing)
                Spacer(minLength:0)
            }.padding(16).frame(width:250).background(panel,in:RoundedRectangle(cornerRadius:14))
        }
    }
    var editor: some View {
        let i=m.selected
        return VStack(alignment:.leading,spacing:12) {
            Text("Start in seconds").foregroundStyle(.secondary)
            TextField("Start in seconds",text:$stamp)
            HStack {
                Picker("Meter",selection:$num){ForEach(1...32,id:\.self){Text("\($0)")}}
                Text("/")
                Picker("",selection:$den){ForEach([2,4,8,16],id:\.self){Text("\($0)")}}.labelsHidden()
            }
            Button("Apply changes"){
                guard let s=Double(stamp),s>=0,s<m.end(i),i==0 || s>m.bars[i-1].start else {m.error="Keep the start between adjacent bar lines.";return}
                m.edit {m.bars[i]=Bar(start:s,num:num,den:den,flag:"")}
            }
            HStack {
                Button("Split"){
                    let bar=m.bars[i], left=bar.num/2
                    let cut=bar.start+(m.end(i)-bar.start)*Double(left)/Double(bar.num)
                    m.edit {
                        m.bars[i].num=left
                        m.bars.insert(Bar(start:cut,num:bar.num-left,den:bar.den,flag:""),at:i+1)
                    }
                }.disabled(m.bars[i].num<2)
                Button("Merge next"){
                    m.edit {
                        let next=m.bars.remove(at:i+1)
                        m.bars[i].num+=next.num
                    }
                }.disabled(i+1>=m.bars.count || m.bars[i].den != m.bars[i+1].den || m.bars[i].num+m.bars[i+1].num>32)
                Button("Undo"){
                    let previous=m.history.removeLast()
                    m.selected=min(i,previous.count-1); m.bars=previous; m.locate(previous[m.selected].start)
                }.disabled(m.history.isEmpty)
            }
            Text("Select a bar to edit it. Click a numbered beat to listen from there.").font(.callout).foregroundStyle(.secondary)
        }
    }
}
@main struct MarkedOut: App {
    var body: some Scene {
        Window("Marked Out",id:"main"){Content()}.defaultSize(width:1150,height:810)
    }
}
