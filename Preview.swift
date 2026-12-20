import SwiftUI
import AVFoundation
import Accelerate

let mint = Color(red:0.36,green:0.90,blue:0.77)
let amber = Color(red:1,green:0.74,blue:0.36)
let panel = Color(red:0.105,green:0.133,blue:0.155)

final class Playhead: ObservableObject {
    @Published var seconds = 0.0
}

func timestamp(_ t: Double) -> String {
    let cs = Int((t*100).rounded())
    return String(format:"%d:%02d.%02d",cs/6000,cs/100%60,cs%100)
}

// Bound both memory and drawing work independently of recording length.
func waveformPeaks(_ url: URL) async throws -> [Float] {
    let file = try AVAudioFile(forReading:url)
    let format = file.processingFormat
    let step = max(1,Int((file.length+4095)/4096))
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

struct Waveform: View {
    let peaks: [Float]
    let bars: [Bar]
    let duration: Double
    let selected: Int
    var body: some View {
        Canvas { ctx,size in
            guard duration > 0 else { return }
            let w=size.width, h=size.height
            let columns=max(1,Int(w))
            var path=Path(), envelope=Path()
            if !peaks.isEmpty {
                for x in 0..<columns {
                    let lo=x*peaks.count/columns
                    let hi=max(lo+1,(x+1)*peaks.count/columns)
                    let slice=peaks[lo..<hi]
                    let top=CGFloat(slice.max() ?? 0)*h*0.48
                    envelope.move(to:CGPoint(x:CGFloat(x)+0.5,y:h/2-top))
                    envelope.addLine(to:CGPoint(x:CGFloat(x)+0.5,y:h/2+top))
                    let amp=max(0.6,CGFloat(slice.reduce(0,+))/CGFloat(slice.count)*h*0.44)
                    path.move(to:CGPoint(x:CGFloat(x)+0.5,y:h/2-amp))
                    path.addLine(to:CGPoint(x:CGFloat(x)+0.5,y:h/2+amp))
                }
                ctx.stroke(envelope,with:.color(mint.opacity(0.24)),lineWidth:1)
                ctx.stroke(path,with:.color(mint.opacity(0.62)),lineWidth:1)
            }
            for (i,bar) in bars.enumerated() {
                let x=w*bar.start/duration
                let color=bar.flag.isEmpty ? mint : amber
                if i==selected {
                    let end=i+1<bars.count ? bars[i+1].start : duration
                    ctx.fill(Path(CGRect(x:x,y:0,width:w*end/duration-x,height:h)),with:.color(mint.opacity(0.28)))
                }
                let alpha=bar.flag.isEmpty ? min(0.75,w/CGFloat(bars.count)/14) : 0.88
                ctx.fill(Path(CGRect(x:x,y:0,width:1,height:h)),with:.color(color.opacity(alpha)))
            }
        }
    }
}

struct Cursor: View {
    @ObservedObject var clock: Playhead
    let duration: Double
    var body: some View {
        GeometryReader { geo in
            let x=geo.size.width*clock.seconds/max(duration,0.001)
            Rectangle().fill(amber).frame(width:2).offset(x:x-1)
            Circle().fill(amber).frame(width:8,height:8).offset(x:x-4)
            Text(timestamp(clock.seconds)+"  /  "+timestamp(duration))
                .font(.system(.caption,design:.monospaced)).padding(.horizontal,8).padding(.vertical,4)
                .background(Color.black.opacity(0.75),in:Capsule())
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing).padding(6)
        }
    }
}

struct TimelinePanel: View {
    @ObservedObject var m: Model
    @State private var scrub: Double?
    var body: some View {
        VStack(spacing:12) {
            GeometryReader { geo in
                ZStack {
                    panel
                    Waveform(peaks:m.peaks,bars:m.bars,duration:m.duration,selected:m.selected)
                    Cursor(clock:m.clock,duration:m.duration)
                    if let scrub {
                        Rectangle().fill(.white).frame(width:1).offset(x:scrub-geo.size.width/2)
                    }
                }.clipShape(RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0)
                    .onChanged { scrub=min(geo.size.width,max(0,$0.location.x)) }
                    .onEnded { value in
                        scrub=nil
                        m.seek(value.location.x/geo.size.width*m.duration)
                    })
                .help("Click or drag to seek")
            }.frame(height:104)
            HStack(spacing:16) {
                Button { m.seek(0) } label: { Image(systemName:"backward.end.fill") }.help("Return to start")
                Button { m.play() } label: {
                    Label(m.playing ? "Pause":"Play",systemImage:m.playing ? "pause.fill":"play.fill")
                        .frame(width:68).foregroundStyle(.black)
                }.buttonStyle(.borderedProminent).tint(mint)
                if !m.bars.isEmpty {
                    Toggle("Click",isOn:$m.ticking)
                    Divider().frame(height:18)
                    Text("Bar \(m.selected+1)   ·   \(m.bars[m.selected].meter)   ·   Beat \(m.beat==0 ? "–" : String(m.beat))")
                        .monospacedDigit().foregroundStyle(mint)
                }
                Spacer()
                Text("Click the waveform to seek").foregroundStyle(.secondary)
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
                        MeasureCard(index:i,bar:b,tempo:m.tempo(i),list:list,
                                    active:m.selected==i,beat:m.selected==i ? m.beat : 0) { number in
                            guard m.bars.indices.contains(i) else { return }
                            let time=b.start + Double(number ?? 0)*(m.end(i)-b.start)/Double(b.num)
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
    let index: Int
    let bar: Bar
    let tempo: Double
    let list: Bool
    let active: Bool
    let beat: Int
    let select: (Int?) -> Void
    var body: some View {
        VStack(spacing:9) {
            HStack(spacing:7) {
                Text("#\(index+1)").foregroundStyle(mint)
                Text(bar.meter).bold()
                Spacer(minLength:0)
                Text(timestamp(bar.start)).foregroundStyle(.secondary)
                if list {
                    Text(String(format:"%.1f BPM",tempo)).frame(width:105)
                    Text(bar.flag).foregroundStyle(amber).frame(width:95,alignment:.leading)
                }
            }.font(.system(.callout,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.8)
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
                        }.buttonStyle(.plain).help("Play from beat \(n+1)")
                    }
                }
            }
        }.padding(10).padding(.top,2)
        .background(active ? mint.opacity(0.16) : panel)
        .overlay(alignment:.top) { Rectangle().fill(bar.flag.isEmpty ? mint.opacity(0.8) : amber).frame(height:3) }
        .clipShape(RoundedRectangle(cornerRadius:9))
        .overlay(RoundedRectangle(cornerRadius:9).stroke(active ? mint : .clear,lineWidth:1.5))
        .contentShape(Rectangle()).onTapGesture { select(nil) }
        .help(bar.flag.isEmpty ? "Select bar \(index+1)" : bar.flag)
    }
}
