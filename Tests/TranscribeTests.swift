import Foundation

@main struct TranscribeTests {
    static func main() throws {
        var bars=[Bar]()
        for n in [4,4,2,11,5,3,4] {
            bars.append(Bar(start:Double(bars.count)*2,num:n,den:4,flag:""))
        }
        bars[0].firstNumber=0
        bars[1].section="Verse"
        bars[4].section="Chœur, A"
        bars[5].grid=(1..<12).map { 10+Double($0)/6 }
        bars[5].grid?[3]=10.7
        let lines=try TranscribeExport.markers(bars,duration:14)
        assert(lines.count==12)
        assert(lines[0]=="M,-1,0,0,4,0:00:00.000000,")
        assert(lines[1]=="S,-1,0,Verse,0,0:00:02.000000,")
        assert(lines[2]=="M,-1,0,V2,2,0:00:04.000000,")
        assert(lines[3]=="M,-1,0,V3,11,0:00:06.000000,")
        assert(lines[4]=="S,-1,0,Chœur\\C A,5,0:00:08.000000,")
        assert(lines[6]=="B,-1,1,,0,0:00:10.700000,")
        assert(lines.last=="B,-1,1,,0,0:00:13.500000,")
        assert(TranscribeExport.stamp(3599.9999999)=="1:00:00.000000")
        if CommandLine.arguments.count==3 {
            let url=URL(fileURLWithPath:CommandLine.arguments[1])
            try TranscribeExport.write(bars,source:url,wav:url,to:URL(fileURLWithPath:CommandLine.arguments[2]))
        }
        print("Transcribe! mixed meter, pickup, labels, escaping and beat timing passed")
    }
}
