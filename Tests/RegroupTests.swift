import Foundation

struct ExportFixture:Encodable { let duration:Double; let bars:[Bar] }

@main struct RegroupTests {
    static func check(_ condition:Bool,_ message:String,line:UInt = #line) {
        if !condition {
            FileHandle.standardError.write(Data("Failure at line \(line): \(message)\n".utf8))
            exit(1)
        }
    }

    static func expectFailure(_ message:String,_ action:() throws -> Void) {
        do { try action(); check(false,message) } catch { }
    }

    static func song(_ meters:[Meter], drifting:Bool=true) -> ([Bar],Double) {
        var time=0.087
        var bars=[Bar]()
        for (i,meter) in meters.enumerated() {
            let step=drifting ? 0.128+sin(Double(i)*1.23)*0.009 : 0.125
            bars.append(Bar(start:time,num:meter.num,den:meter.den,flag:""))
            time+=Double(meter.units)*step
        }
        return (bars,time)
    }

    static func timeline(_ bars:[Bar], _ duration:Double) -> [Double] {
        var grid=[Double]()
        for (i,b) in bars.enumerated() {
            let end=bars.boundary(i+1,duration:duration)
            for n in 0..<b.signature.units { grid.append(b.time(unit:n,end:end)) }
            for n in 0..<b.num {
                let t=b.beatTime(n,end:end)
                check(b.beatNumber(at:t,end:end)==n+1,"Highlight disagrees with click in \(b.meter)")
            }
        }
        return grid+[duration]
    }

    static func invariants(_ original:[Bar],_ plan:RegroupPlan,_ duration:Double,_ name:String) throws {
        let changed=plan.applying(to:original)
        try changed.validate(duration:duration)
        let start=plan.range.lowerBound
        let tail=original.count-plan.range.upperBound
        check(original.prefix(start)==changed.prefix(start),"\(name) moved a preceding bar")
        check(original.suffix(tail)==changed.suffix(tail),"\(name) moved a later bar")
        check(original.filter(\.locked).allSatisfy { changed.contains($0) },"\(name) altered a lock")
        check(changed[start].locked,"\(name) missed the initial lock")
        check(plan.replacement.allSatisfy(\.protectedFromAnalysis),"\(name) did not protect the change from reanalysis")
        check(changed.count==original.count+plan.countChange,name)
        let before=timeline(original,duration), after=timeline(changed,duration)
        check(before.count==after.count && zip(before,after).allSatisfy { abs($0-$1)<1e-9 },"\(name) moved a musical position")
        if let closing=plan.closing {
            check(plan.replacement.last?.flag=="Closing bar" && plan.replacement.last?.signature==closing,"\(name) unflagged partial")
        }
        let saved=try JSONEncoder().encode(changed)
        let reopened=try JSONDecoder().decode([Bar].self,from:saved)
        try reopened.validate(duration:duration)
        check(changed==reopened,"\(name) save/reopen")
    }

    static func cases() throws {
        let text=try String(contentsOfFile:"Tests/MeterCases.md",encoding:.utf8)
        var names=Set<String>()
        for line in text.split(separator:"\n") where line.hasPrefix("| ") && !line.hasPrefix("| Example ") {
            let fields=line.split(separator:"|").map { $0.trimmingCharacters(in:.whitespaces) }
            check(fields.count==6,String(line))
            let name=fields[0]
            check(names.insert(name).inserted,"duplicate \(name)")
            let input=try fields[1].split(separator:" ").map { try Meter(String($0)) }
            let first=try Meter(fields[2]), pattern=try Meter.pattern(fields[3])
            let stop:PassageEnd
            switch fields[4] {
            case "Auto": stop = .suggested
            case "All": stop = .limit
            default: stop = .before(Int(fields[4])!)
            }
            let (raw,duration)=song([Meter(3,4)]+input+[Meter(5,8)])
            var bars=raw
            bars.setLock(true,in:0..<1,duration:duration)
            bars.setLock(true,in:bars.count-1..<bars.count,duration:duration)
            let pass=try Passage(bars:bars,duration:duration,start:1)
            do {
                let plan=try pass.plan(first:first,pattern:pattern,until:stop)
                if CommandLine.arguments.count==2 {
                    let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
                    let url=folder.appendingPathComponent("case-\(names.count).json")
                    let fixture=ExportFixture(duration:duration,bars:plan.applying(to:bars))
                    try JSONEncoder().encode(fixture).write(to:url)
                }
                let result=plan.applying(to:bars).dropFirst().dropLast().map(\.meter).joined(separator:" ")
                check(result==fields[5],"\(name) expected \(fields[5]) but got \(result)")
                try invariants(bars,plan,duration,name)
                let locked=try pass.plan(first:first,pattern:pattern,until:stop,lockAll:true)
                check(locked.replacement.allSatisfy(\.locked),"\(name) lock all")
                let refreshed=try AnalysisReview(original:plan.applying(to:bars),fresh:raw,duration:duration)
                check(refreshed.bars==plan.applying(to:bars),"\(name) regression on second pass")
            } catch { check(false,"\(name) \(error.localizedDescription)") }
        }
        check(names.count>=50,"Missing musical examples")
        print("\(names.count) musical examples passed with tempo drift, locked neighbors, JSON round-trip and reanalysis")
    }

    static func fences() throws {
        let common=Meter(4,4), short=Meter(2,4)
        let (raw,duration)=song(Array(repeating:common,count:12))
        var bars=raw
        bars.setLock(true,in:1..<3,duration:duration)
        bars.setLock(true,in:8..<9,duration:duration)
        let pass=try Passage(bars:bars,duration:duration,start:3)
        check(pass.limit==8,"Lock after an edit")
        expectFailure("Start in a lock"){ _=try Passage(bars:bars,duration:duration,start:1) }
        expectFailure("Negative index"){ _=try Passage(bars:bars,duration:duration,start:-1) }
        expectFailure("Attempt to cross a lock"){ _=try pass.plan(first:short,pattern:[common],until:.before(9)) }
        expectFailure("Stop before starting"){ _=try pass.plan(first:short,pattern:[common],until:.before(3)) }
        expectFailure("Partial first bar"){ _=try pass.plan(first:Meter(32,2),pattern:[common]) }
        expectFailure("Second 2/4 masquerading as a requested 4/4"){
            _=try pass.plan(first:short,pattern:[common],until:.before(4))
        }
        expectFailure("Conflicting neighboring lock"){
            _=try Passage(bars:bars,duration:duration,start:7).plan(first:short,pattern:[common])
        }
        expectFailure("Move next start past locked bar end"){
            _=try bars.editing(3,start:bars[3].start-0.04,meter:short,duration:duration)
        }
        let rounded=Double(String(format:"%.6f",bars[3].start))!
        let edited=try bars.editing(3,start:rounded,meter:short,duration:duration)
        check(edited[3].start==bars[3].start && edited[3].locked && edited[4]==bars[4],"Rounded field moved a lock")
        check(bars[1].split(before:3,end:bars[2].start)==nil,"Split locked bar")
        check(bars.mergedPair(at:0)==nil && bars.mergedPair(at:2)==nil,"Merge into a lock")
        let fixed=try pass.plan(first:short,pattern:[common],until:.limit)
        check(fixed.reason == .lock && fixed.stopTime==bars[8].start,"Hard stop")
        var changed=fixed.applying(to:bars)
        check(changed[3].locked && changed[4].locked && !changed[5].locked,"Explicit meters protected")
        let second=try Passage(bars:changed,duration:duration,start:5).plan(first:Meter(3,4),pattern:[common])
        try invariants(changed,second,duration,"Overlapping follow-up correction")
        changed.setLock(false,in:3..<5,duration:duration)
        check(!changed[3].protectedFromAnalysis && !changed[4].locked,"Unlock for revision")
        var altered=bars
        altered[3].start+=0.01
        expectFailure("Inconsistent saved lock"){ try altered.validate(duration:duration) }
        var last=raw
        last.setLock(true,in:11..<12,duration:duration)
        expectFailure("Wrong recording duration"){ try last.validate(duration:duration+1) }
        var invalid=raw
        invalid[2].grid=[raw[2].start]
        expectFailure("Invalid grid"){ try invalid.validate(duration:duration) }
        invalid=raw; invalid[3].accents=[1]
        expectFailure("Invalid confidence array"){ try invalid.validate(duration:duration) }
        for text in ["0/4","-1/4","4/0","4/3","4//4","3/4,","33/4","",",4/4","3/4 4/4"] {
            expectFailure("Invalid meter \(text)"){ _=try Meter.pattern(text) }
        }
        let joined=raw.mergedPair(at:0,duration:duration)!
        let pieces=joined.split(before:5,end:raw[2].start)!
        check(pieces[1].start==raw[1].start,"Tempo drift lost on merge then split")
        let legacy=Data(#"[{"start":0,"num":4,"den":4,"flag":""}]"#.utf8)
        let decoded=try JSONDecoder().decode([Bar].self,from:legacy)
        try decoded.validate(duration:duration)
        check(!decoded[0].locked && decoded[0].grid==nil,"Legacy JSON")
        print("Lock barriers, conflicting edits, malformed input, old maps and split/merge timing passed")
    }

    static func evidence() throws {
        let four=Meter(4,4), two=Meter(2,4)
        let (raw,duration)=song(Array(repeating:four,count:12))
        func suggest(_ bars:[Bar]) throws -> RegroupPlan {
            try Passage(bars:bars,duration:duration,start:0).plan(first:two,pattern:[four])
        }
        var scored=raw
        for i in scored.indices {
            scored[i].accents=i<6 ? [-0.1,-0.6,0.7,-0.8] : [0.6,-0.5,-0.3,-0.6]
        }
        var proposal=try suggest(scored)
        check(proposal.range==0..<6 && proposal.reason == .accent,"Return after six original measures")
        check(proposal.replacement.count==7 && proposal.closing==two,"Recovery short bar")
        let legacyEnriched=raw.addingEvidence(from:scored,duration:duration)
        check(legacyEnriched==scored,"Evidence transferred from detected pulse")
        var locked=raw
        locked.setLock(true,in:0..<1,duration:duration)
        check(locked.addingEvidence(from:scored,duration:duration)[0]==locked[0],"Do not modify locked evidence")
        scored[7].accents=nil; scored[10].accents=nil
        proposal=try suggest(scored)
        check(proposal.reason == .end,"Do not rejoin on isolated evidence")
        var tempo=raw
        let cut=raw[5].start
        for i in 6..<tempo.count { tempo[i].start=cut+2*(tempo[i].start-cut) }
        proposal=try Passage(bars:tempo,duration:cut+2*(duration-cut),start:0).plan(first:two,pattern:[four])
        check(proposal.reason == .tempo && proposal.range==0..<5,"Half-time entry")
        var fade=raw
        fade[9].flag="Ending"
        proposal=try suggest(fade)
        check(proposal.reason == .section && proposal.range==0..<9,"Preserve inferred ending")
        var pickup=raw
        pickup[0].flag="Lead-in"; pickup[1].flag="Lead-in"
        proposal=try suggest(pickup)
        check(proposal.reason == .section && proposal.range==0..<2,"Preserve first full downbeat")
        var refreshed=raw
        refreshed[2].start+=0.01
        refreshed[4].num=3
        refreshed[7].start+=0.02
        var old=raw
        old.setLock(true,in:1..<2,duration:duration)
        old.setLock(true,in:7..<8,duration:duration)
        let result=try AnalysisReview(original:old,fresh:refreshed,duration:duration)
        check(result.bars[2].start==old[2].start && result.bars[4].num==3,"Anchored gap refresh")
        check(result.bars[1]==old[1] && result.bars[7]==old[7],"Protected bar overwritten")
        refreshed[2].start+=0.3
        let conservative=try AnalysisReview(original:old,fresh:refreshed,duration:duration)
        check(conservative.retainedCount==5 && conservative.bars==old,"Unmatched gap must stay intact")
        var split=raw
        split.replaceSubrange(0...0,with:raw[0].split(before:2,end:raw[1].start)!)
        let renumbered=try AnalysisReview(original:old,fresh:split,duration:duration)
        check(renumbered.bars[2]==old[1] && renumbered.bars[8]==old[7],"Locks follow absolute time")
        print("Downbeat evidence, false returns, tempo breaks, section ends and constrained reanalysis passed")
    }

    static func variations() throws {
        var seed:UInt64=111_211
        func pick(_ n:Int) -> Int {
            seed=seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed>>32)%n
        }
        func meter() -> Meter { Meter(1+pick(12),[2,4,8,16][pick(4)]) }
        var accepted=0, conflicts=0
        for trial in 0..<2400 {
            let (raw,duration)=song((0..<(6+pick(12))).map { _ in meter() })
            var bars=raw
            let start=1+pick(bars.count-4)
            let stop=start+1+pick(bars.count-start-1)
            bars.setLock(true,in:0..<start,duration:duration)
            bars.setLock(true,in:stop..<stop+1,duration:duration)
            let passage=try Passage(bars:bars,duration:duration,start:start)
            let first=meter(), pattern=(0..<(1+pick(4))).map { _ in meter() }
            let plan:RegroupPlan
            do {
                plan=try passage.plan(first:first,pattern:pattern,until:.limit)
            } catch let error as MapError {
                let length=bars[start..<stop].reduce(0) { $0+$1.signature.units }
                check(length<first.units+pattern[0].units || error.message.contains("closing bar"),"Unexpected rejection in trial \(trial)")
                conflicts+=1
                continue
            }
            try invariants(bars,plan,duration,"Trial \(trial)")
            accepted+=1
        }
        check(accepted>800 && conflicts>0,"Variation coverage \(accepted) vs \(conflicts)")
        print("2,400 seeded mixed-meter variants passed (\(accepted) applied, \(conflicts) conflicts)")
    }

    static func main() throws {
        try cases()
        try fences()
        try evidence()
        try variations()
    }
}
