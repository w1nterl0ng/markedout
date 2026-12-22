import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import Accelerate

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
    @Published var history = [EditSnapshot]()
    @Published var future = [EditSnapshot]()
    @Published var regroup:RegroupRequest?
    @Published var reference:[Bar]?
    var savedBars=[Bar]()
    let previewClock=Playhead()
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
    @Published var viewport = WaveZoom()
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
        if duration > 0 && viewport.scale > 1 {
            var next = viewport
            next.reveal(t/duration)
            if next != viewport { viewport = next }
        }
        guard !bars.isEmpty else { return }
        var i = selected
        while i > 0 && bars[i].start > t { i -= 1 }
        while i+1 < bars.count && bars[i+1].start <= t { i += 1 }
        if selected != i { selected = i }
        let bar = bars[i]
        let current=bar.beatNumber(at:t,end:end(i))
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
        if playing { stop(); return }
        if clock.seconds >= duration { locate(0) }
        playTimeline(bars,from:clock.seconds,to:duration,preview:false)
    }

    func playTimeline(_ timeline:[Bar], from start:Double, to finish:Double, preview:Bool) {
        guard let audio, start<finish else { return }
        stop()
        if preview { previewClock.seconds=start }
        do {
            if ticks.isEmpty { ticks = try [click(true),click(false)] }
            audio.currentTime = start
            audio.volume = 0.68
            let origin = audio.deviceCurrentTime + 0.12
            guard audio.play(atTime: origin) else { throw CocoaError(.fileReadUnknown) }
            playing = true
            var i=timeline.lastIndex(where:{ $0.start<=start }) ?? 0, nextBeat=0
            let update = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.playing, let audio=self.audio else { return }
                    let elapsed = audio.deviceCurrentTime - origin
                    let position = start + elapsed
                    if position >= finish || (elapsed > 0.2 && !audio.isPlaying) {
                        self.stop()
                        if !preview { self.locate(self.duration) }
                        return
                    }
                    if elapsed >= 0 {
                        if preview { self.previewClock.seconds=position }
                        else { self.locate(position) }
                    }
                    // Schedule ahead, but highlight only when the beat actually sounds.
                    while i < timeline.count {
                        let bar=timeline[i]
                        let at=bar.beatTime(nextBeat,end:timeline.boundary(i+1,duration:self.duration))
                        if at >= finish || at > position+0.085 { break }
                        if (preview || self.ticking) && at >= start-0.000001 && at >= position {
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
        let videoExtensions=["m4v","mp4","mov","mkv","avi","webm"]
        let extensions = ["wav","wave","mp3","m4a","aac","flac","aif","aiff","aifc","ogg","oga","opus","wma","caf"] + videoExtensions
        p.allowedContentTypes=extensions.compactMap { UTType(filenameExtension:$0) }
        guard p.runModal() == .OK, let url=p.url, canReplaceMap() else { return }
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
        status=videoExtensions.contains(url.pathExtension.lowercased()) ? "Extracting video soundtrack…" : "Preparing audio…"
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
            source=url; selected=0; bars=[]; history=[]; future=[]; savedBars=[]; reference=nil
            beat=0; viewport=WaveZoom(); locate(0); readWaveform(wav)
            status="Ready to analyze."
        } catch {
            if let folder { try? FileManager.default.removeItem(at:folder) }
            status="Could not open recording."
            self.error="Choose a playable mono or stereo recording. "+error.localizedDescription
        }
    }
    func openMap() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        if panel.runModal() == .OK, let u=panel.url {
            do {
                let rows=try readMap(u)
                if canReplaceMap() { install(rows) }
            } catch { self.error=error.localizedDescription }
        }
    }
    func exportTranscribe() {
        guard let source, let playbackURL, !busy, !bars.isEmpty else { return }
        stop()
        let panel=NSSavePanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"xsc") ?? .data]
        panel.directoryURL=source.deletingLastPathComponent()
        panel.nameFieldStringValue=source.deletingPathExtension().lastPathComponent+"-MarkedOut.xsc"
        guard panel.runModal() == .OK, let url=panel.url else { return }
        do {
            try TranscribeExport.write(bars,source:source,wav:playbackURL,to:url)
            status="Exported \(url.lastPathComponent). Keep the original audio with the transcription."
        } catch { self.error=error.localizedDescription }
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
            if gp { run(url) } else {savedBars=bars; status="Map saved."}
        } catch {self.error=error.localizedDescription}
    }
    func run(_ output: URL?=nil, scoresOnly:Bool=false) {
        guard !busy, let playbackURL else {return}
        let bpm=hint.isEmpty ? 0 : Double(hint) ?? -1
        if output==nil && bpm != 0 && !(50...260).contains(bpm) {
            error="Enter 50–260 BPM or leave the tempo blank.";return
        }
        stop()
        status=output==nil ? "Analyzing beats and meter at two speeds…" : "Embedding audio and writing the score…"
        var input=playbackURL
        if output != nil, let source, source.pathExtension.lowercased()=="mp3" { input=source }
        execute("launch.py", [output==nil ? "analyse":"export",input.path,project.path,output?.path ?? String(bpm)]) { success in
            guard success else {
                if scoresOnly { self.status="Using existing beat times. The map is unchanged." }
                return
            }
            if let output {
                self.status="Exported "+output.lastPathComponent
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } else {
                do {
                    let rows=try self.readMap(self.project)
                    if scoresOnly {
                        self.reference=rows
                        self.status="Checked downbeats. The current map is unchanged."
                    } else { try self.offerAnalysis(rows) }
                } catch {self.error=error.localizedDescription; self.status="Current map kept."}
            }
        }
    }
    func execute(_ script: String, _ arguments: [String], completion: @escaping (Bool)->Void) {
        let resources=Bundle.main.resourceURL!
        let runtime=resources.appendingPathComponent("runtime/bin/python3.14")
        let packaged=FileManager.default.isExecutableFile(atPath:runtime.path)
        let root=packaged ? resources : Bundle.main.bundleURL.deletingLastPathComponent()
        let p=Process(), pipe=Pipe()
        p.executableURL=packaged ? runtime : root.appendingPathComponent(".venv/bin/python")
        p.arguments=["-I","-B",root.appendingPathComponent(script).path]+arguments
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

}

final class Playhead: ObservableObject {
    @Published var seconds = 0.0
}

// Bound both memory and drawing work independently of recording length.
func waveformPeaks(_ url: URL) async throws -> [Float] {
    let file = try AVAudioFile(forReading:url)
    let format = file.processingFormat
    let step = max(1,Int((file.length+131071)/131072))
    let capacity = AVAudioFrameCount(max(step,(65536/step)*step))
    guard let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:capacity),
          let channels = buffer.floatChannelData else { throw CocoaError(.fileReadUnknown) }
    var peaks = [Float]()
    while file.framePosition < file.length {
        try Task.checkCancellation()
        try file.read(into:buffer,frameCount:capacity)
        let count = Int(buffer.frameLength)
        if count == 0 { break }
        for offset in stride(from:0,to:count,by:step) {
            var peak: Float = 0
            for c in 0..<Int(format.channelCount) {
                var value: Float = 0
                vDSP_rmsqv(channels[c]+offset,1,&value,vDSP_Length(min(step,count-offset)))
                peak = max(peak,value)
            }
            peaks.append(peak)
        }
    }
    let scale = max(peaks.max() ?? 0,0.00001)
    return peaks.map { $0/scale }
}
