import Foundation
import AVFoundation

enum TranscribeExport {
    static func escape(_ text:String) -> String {
        text.replacingOccurrences(of:"\\",with:"\\\\")
            .replacingOccurrences(of:",",with:"\\C")
            .replacingOccurrences(of:"\r\n",with:"\n")
            .replacingOccurrences(of:"\r",with:"\n")
            .replacingOccurrences(of:"\n",with:"\\n")
    }

    static func stamp(_ seconds:Double) -> String {
        let us=Int((seconds*1_000_000).rounded())
        return String(format:"%d:%02d:%02d.%06d",us/3600000000,us/60000000%60,us/1000000%60,us%1000000)
    }

    static func markers(_ bars:[Bar],duration:Double) throws -> [String] {
        try bars.validate(duration:duration)
        var lines=[String]()
        var previous=0
        var prefix=""
        for (i,b) in bars.enumerated() {
            let end=bars.boundary(i+1,duration:duration)
            let beats=(1..<b.num).map { b.beatTime($0,end:end) }
            // Transcribe! interpolates only between successive markers.
            let explicit=i+1==bars.count || beats.enumerated().contains { k,t in
                abs(t-(b.start+(end-b.start)*Double(k+1)/Double(b.num)))>0.0000005
            }
            let divisions=explicit ? 1 : b.num
            let field=divisions==previous ? 0 : divisions
            previous=divisions
            let label:String
            if let section=b.section {
                prefix=String(section.prefix(1)).uppercased()
                label="S,-1,0,"+escape(section)
            } else {
                // Fixed labels preserve pickup and custom numbering on load.
                label="M,-1,0,"+escape(prefix)+String(bars.number(i))
            }
            lines.append("\(label),\(field),\(stamp(b.start)),")
            if explicit {
                for t in beats { lines.append("B,-1,1,,0,\(stamp(t)),") }
            }
        }
        return lines
    }

    static func write(_ bars:[Bar],source:URL,wav:URL,to destination:URL) throws {
        guard destination.pathExtension.lowercased()=="xsc" else {
            throw MapError("Choose a .xsc file for Transcribe!.")
        }
        let audio=try AVAudioFile(forReading:wav)
        let rate=audio.fileFormat.sampleRate
        let duration=Double(audio.length)/rate
        let size=try source.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        let rows=try markers(bars,duration:duration)
        let file="""
        Transcribe! for Macintosh document. Version 6089.00
        Transcribe!,Macintosh OS-X,9,60,7,S,3

        SectionStart,Main
        ViewList,1,0,0
        SoundFileName,\(escape(source.lastPathComponent)),MacOSX,\(escape(source.path))
        SoundFileInfo,\(escape(source.pathExtension.uppercased())),,\(audio.fileFormat.channelCount),\(size),\(Int(rate)),\(audio.length),\(String(format:"%.8f",duration))
        MarkerNumberContinuously,1
        MarkerAutoSection,0
        MarkerAutoMeasure,0
        MarkerAutoBeat,1
        SectionEnd,Main

        SectionStart,View0
        FX_Speed,1,0,100000,0
        FitWholeFile,1
        SelectionLeft,0,0:00:00.000000
        SelectionRight,0,0:00:00.000000
        SectionEnd,View0

        SectionStart,Markers
        Howmany,\(rows.count)
        \(rows.joined(separator:"\n"))
        SectionEnd,Markers

        SectionStart,TextBlocks
        Howmany,0
        SectionEnd,TextBlocks

        """
        try file.write(to:destination,atomically:true,encoding:.utf8)
    }
}
