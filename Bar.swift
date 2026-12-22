import Foundation

struct Meter: Equatable, Hashable, CustomStringConvertible {
    let num: Int
    let den: Int
    var description: String { "\(num)/\(den)" }
    var units: Int { num * (16 / den) }
    var valid: Bool { (1...32).contains(num) && [2,4,8,16].contains(den) }

    init(_ num: Int, _ den: Int) {
        self.num=num
        self.den=den
    }

    init(_ text: String) throws {
        let parts=text.trimmingCharacters(in:.whitespacesAndNewlines)
            .split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count == 2, let n=Int(parts[0]), let d=Int(parts[1]), Meter(n,d).valid else {
            throw MapError("Enter a meter such as 4/4 or 7/8. Use 1–32 beats and a denominator of 2, 4, 8 or 16.")
        }
        self.init(n,d)
    }

    static func pattern(_ text: String) throws -> [Meter] {
        let values=text.split(separator:",",omittingEmptySubsequences:false)
        guard (1...16).contains(values.count) else {
            throw MapError("Choose up to 16 meters for the repeating pattern.")
        }
        return try values.map { try Meter(String($0)) }
    }
}

struct MapError: LocalizedError {
    let message: String
    init(_ message: String) { self.message=message }
    var errorDescription: String? { message }
}

struct Bar: Codable, Equatable {
    var start: Double
    var num: Int
    var den: Int
    var flag: String
    var section: String?
    // Map-wide numbering lives on the first row for legacy JSON compatibility.
    var firstNumber: Int?

    // Optional fields keep older JSON arrays readable. A lock owns the whole
    // interval, including the boundary normally stored on the following row.
    var lockedEnd: Double?
    var regrouped: Bool?
    var grid: [Double]?        // Interior sixteenth positions when tempo varies.
    var accents: [Double]?     // Downbeat evidence per displayed beat, if known.

    var signature: Meter { Meter(num,den) }
    var meter: String { signature.description }
    var locked: Bool { lockedEnd != nil }
    var hasEditProtection: Bool { locked || regrouped == true }
    var protectedFromAnalysis: Bool { hasEditProtection || section != nil }

    func time(unit: Int, end: Double) -> Double {
        if unit == 0 { return start }
        if unit == signature.units { return end }
        if let grid { return grid[unit-1] }
        return start+(end-start)*Double(unit)/Double(signature.units)
    }

    // Playback, seeking, highlights, ordinary splits and regrouping share one clock.
    func beatTime(_ index: Int, end: Double) -> Double {
        time(unit:index*(16/den),end:end)
    }

    func beatNumber(at time: Double, end: Double) -> Int {
        guard time>=start, time<end else { return 0 }
        var beat=1
        while beat<num && beatTime(beat,end:end)<=time { beat+=1 }
        return beat
    }

    mutating func setGrid(_ interior: [Double], end: Double) {
        // Keep precise intermediate beats when joining portions with different tempi.
        grid=nil
        if interior.enumerated().contains(where:{ abs($0.element-time(unit:$0.offset+1,end:end))>1e-10 }) {
            grid=interior
        }
    }

    // Beat numbers match the one-based labels in the measure grid.
    func split(before beat: Int, end: Double) -> [Bar]? {
        guard !locked, beat>1, beat<=num else { return nil }
        let left=beat-1
        let cut=beatTime(left,end:end)
        guard cut>start, cut<end else { return nil }
        var a=Bar(start:start,num:left,den:den,flag:flag=="Meter" ? "" : flag)
        a.section=section
        var b=Bar(start:cut,num:num-left,den:den,flag:"")
        if let grid {
            a.setGrid(Array(grid.prefix(a.signature.units-1)),end:cut)
            b.setGrid(Array(grid.suffix(b.signature.units-1)),end:end)
        }
        if let accents {
            a.accents=Array(accents.prefix(left))
            b.accents=Array(accents.dropFirst(left))
        }
        return [a,b]
    }
}

extension Array where Element == Bar {
    var firstNumber:Int { first?.firstNumber ?? 1 }
    func number(_ index:Int) -> Int { firstNumber+index }

    func boundary(_ index: Int, duration: Double) -> Double {
        index==count ? duration : self[index].start
    }

    func validate(duration: Double) throws {
        guard !isEmpty, duration.isFinite, duration>0 else {
            throw MapError("Choose a nonempty map and a playable recording.")
        }
        for (i,b) in enumerated() {
            if let number=b.firstNumber, i != 0 || !(-999999...999999).contains(number) {
                throw MapError("Invalid first measure number.")
            }
            let end=boundary(i+1,duration:duration)
            guard b.signature.valid, b.start.isFinite, b.start>=0, b.start<end, end<=duration else {
                throw MapError("Check the meter and start of bar \(number(i)). Bar lines must increase inside the recording.")
            }
            if let lock=b.lockedEnd, !lock.isFinite || abs(lock-end)>0.000001 {
                throw MapError("The end of locked bar \(number(i)) has moved. Open this map with the original recording.")
            }
            if let grid=b.grid {
                guard grid.count==b.signature.units-1, zip([b.start]+grid,grid+[end]).allSatisfy({ $0<$1 }) else {
                    throw MapError("Invalid beat positions in bar \(number(i)).")
                }
            }
            if let values=b.accents, values.count != b.num || !values.allSatisfy({ $0.isFinite }) {
                throw MapError("Invalid downbeat evidence in bar \(number(i)).")
            }
        }
    }

    func mergedPair(at i: Int, duration: Double? = nil) -> Bar? {
        guard indices.contains(i), indices.contains(i+1) else { return nil }
        let a=self[i], b=self[i+1]
        guard !a.locked, !b.locked, b.section==nil, a.den==b.den, a.num+b.num<=32 else { return nil }
        var combined=Bar(start:a.start,num:a.num+b.num,den:a.den,flag:a.flag,section:a.section)
        if let duration {
            let end=boundary(i+2,duration:duration)
            let left=(1...a.signature.units).map { a.time(unit:$0,end:b.start) }
            let right=(1..<b.signature.units).map { b.time(unit:$0,end:end) }
            combined.setGrid(left+right,end:end)
        }
        if let left=a.accents, let right=b.accents { combined.accents=left+right }
        return combined
    }

    mutating func setLock(_ lock: Bool, in range: Range<Int>, duration: Double) {
        for i in range {
            let end=boundary(i+1,duration:duration)
            self[i].lockedEnd=lock ? end : nil
            self[i].regrouped=nil
        }
    }

    // An explicit timing correction may move the previous bar's end only if
    // that bar is editable too. Keep exact times when the displayed value rounds.
    func editing(_ i:Int, start:Double, meter:Meter, duration:Double) throws -> [Bar] {
        guard indices.contains(i), !self[i].locked else { throw MapError("Unlock this bar to edit it.") }
        let bar=self[i], end=boundary(i+1,duration:duration)
        let s=abs(start-bar.start)<0.00000051 ? bar.start : start
        guard meter.valid, s.isFinite, s>=0, s<end, i==0 || s>self[i-1].start else {
            throw MapError("Keep the start between adjacent bar lines.")
        }
        var result=self
        if s != bar.start && i>0 {
            guard !self[i-1].locked else {
                throw MapError("Bar \(number(i-1)) is locked. Unlock it before moving its end.")
            }
            result[i-1].grid=nil
            result[i-1].accents=nil
        }
        if s != bar.start || meter != bar.signature {
            result[i]=Bar(start:s,num:meter.num,den:meter.den,flag:"",section:bar.section)
        }
        result[i].flag=""
        result.setLock(true,in:i..<i+1,duration:duration)
        return result
    }
}

extension Array where Element == Bar {
    func regroupLimit(after index:Int) -> Int {
        self[(index+1)...].firstIndex { $0.locked || $0.section != nil } ?? count
    }
}
