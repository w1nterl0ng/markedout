import Foundation

enum PassageEnd: Equatable {
    case suggested
    case before(Int) // Original zero-based bar index, never a renumbered bar.
    case limit
}

enum StopReason: Equatable {
    case marker, lock, end, chosen, aligned, accent, meter, tempo, section
    var label:String {
        switch self {
        case .marker: return "Next section marker"
        case .lock: return "Next locked bar"
        case .end: return "End of recording"
        case .chosen: return "Your stopping point"
        case .aligned: return "Bar lines meet again"
        case .accent: return "Original downbeats sound stronger here"
        case .meter: return "Existing meter change"
        case .tempo: return "Tempo change"
        case .section: return "Lead-in or ending"
        }
    }
}

struct RegroupPlan {
    let range: Range<Int>
    let replacement: [Bar]
    let reason: StopReason
    let stopTime: Double
    let closing: Meter?
    var countChange: Int { replacement.count-range.count }

    func changesGrouping(of original:[Bar]) -> Bool {
        if countChange != 0 { return true }
        return zip(original[range],replacement).contains { $0.signature != $1.signature || $0.start != $1.start }
    }

    func applying(to original:[Bar]) -> [Bar] {
        var result=original
        result.replaceSubrange(range,with:replacement)
        return result
    }
}

/// Rebar the original musical time, never the duration divided by a new BPM.
/// Sixteenth-note offsets let 3/4, 6/8 and irregular meters share the same clock.
struct Passage {
    let bars: [Bar]
    let duration: Double
    let start: Int
    let limit: Int
    private let offsets: [Int]

    init(bars: [Bar], duration: Double, start: Int) throws {
        try bars.validate(duration:duration)
        guard bars.indices.contains(start), !bars[start].locked else {
            throw MapError("Unlock the starting bar before regrouping.")
        }
        self.bars=bars
        self.duration=duration
        self.start=start
        limit=bars.regroupLimit(after:start)
        var units=[0]
        for bar in bars[start..<limit] { units.append(units.last!+bar.signature.units) }
        offsets=units
    }

    private func offset(_ i:Int) -> Int { offsets[i-start] }
    private func time(_ i:Int) -> Double { bars.boundary(i,duration:duration) }
    private func bpm(_ i:Int) -> Double {
        Double(bars[i].signature.units)*15/(time(i+1)-time(i))
    }

    // A single snare hit or syncopation should never cut a passage short.
    // Compare competing phases across four whole bars; use this as a suggestion only.
    private func originalDownbeatsReturn(at i:Int, phase:Int) -> Bool {
        guard i+4<=limit, phase>0, phase<bars[i].num else { return false }
        var margin=0.0
        for b in bars[i..<i+4] {
            guard b.signature==bars[i].signature, let scores=b.accents,
                  scores[0] >= 0.30, scores[0]-scores[phase] >= 0.15 else { return false }
            margin+=scores[0]-scores[phase]
        }
        return margin/4 >= 0.32
    }

    private func stop(first:Meter, pattern:[Meter], until:PassageEnd) throws -> (Int,StopReason) {
        let hardEnd:StopReason = limit<bars.count ? (bars[limit].section == nil ? .lock : .marker) : .end
        switch until {
        case .limit: return (limit,hardEnd)
        case .before(let target):
            guard target>start, target<=limit else {
                throw MapError("Choose a boundary after the first bar and no later than the next lock.")
            }
            return (target,target==limit ? hardEnd : .chosen)
        case .suggested: break
        }
        let original=bars[start].signature
        let follow=pattern[0]
        // When the first bar is an isolated odd length, the surrounding run
        // can still be regular (e.g. 6/4 followed by a long stretch of 4/4).
        let base = start+1<limit && bars[start+1].signature==follow ? follow : original
        let carry = pattern.count==1 && follow==base && (first != base || original != base)
        func aligns(_ end:Int) -> Bool {
            let rest=offset(end)-first.units
            return carry && rest>=follow.units && rest%follow.units==0
        }
        for i in (start+1)..<limit {
            if aligns(i) { return (i,.aligned) }
            let next=bars[i]
            if next.flag=="Ending" && bars[i-1].flag != "Ending" ||
                next.flag != "Lead-in" && bars[i-1].flag=="Lead-in" {
                return (i,.section)
            }
            let ratio=bpm(i)/bpm(i-1)
            if ratio>1.4 || ratio<1/1.4 { return (i,.tempo) }
            if next.signature != base {
                // An isolated short/long bar can absorb exactly the displaced beats.
                if next.den==base.den, aligns(i+1),
                   i+1==limit || bars[i+1].signature==base {
                    return (i+1,i+1==limit ? hardEnd : .aligned)
                }
                return (i,.meter)
            }
            if carry, offset(i)>=first.units+2*follow.units {
                let displacement=(first.units%base.units+base.units-offset(i)%base.units)%base.units
                let unit=16/base.den
                if displacement%unit==0, originalDownbeatsReturn(at:i,phase:displacement/unit) {
                    return (i,.accent)
                }
            }
        }
        return (limit,hardEnd)
    }

    func plan(first:Meter, pattern:[Meter], until:PassageEnd = .suggested,
              lockAll:Bool = false) throws -> RegroupPlan {
        guard first.valid, (1...16).contains(pattern.count), pattern.allSatisfy(\.valid) else {
            throw MapError("Choose a first meter and at least one repeating meter.")
        }
        let (end,reason)=try stop(first:first,pattern:pattern,until:until)
        let total=offset(end)
        let constraint = reason == .lock ? "locked bar \(bars.number(end))" : reason == .end ? "the end of the recording" : "bar \(bars.number(end))"
        guard total>=first.units else {
            throw MapError("There is not enough music for \(first) before \(constraint). Choose a shorter first bar or a later stopping point.")
        }
        if total>first.units && total<first.units+pattern[0].units {
            throw MapError("A full \(pattern[0]) after \(first) would cross \(constraint). Choose another stopping point or use Split for a local change.")
        }

        // Interpolate only inside existing beats. Old boundaries and interior timing
        // knots survive crossing a tempo change and further split/merge operations.
        var times=[Double](), evidence=[Int:Double](), flags=[Int:String]()
        times.reserveCapacity(total+1)
        for i in start..<end {
            let bar=bars[i]
            if !bar.flag.isEmpty { flags[offset(i)]=bar.flag }
            if let values=bar.accents {
                for (n,value) in values.enumerated() { evidence[offset(i)+n*(16/bar.den)]=value }
            }
            for tick in 0..<bar.signature.units { times.append(bar.time(unit:tick,end:time(i+1))) }
        }
        times.append(time(end))

        var result=[Bar](), cursor=0
        var closing:Meter?
        while cursor<total {
            let index=result.count
            var meter=index==0 ? first : pattern[(index-1)%pattern.count]
            let remaining=total-cursor
            if meter.units>remaining {
                // No dropped beat, invented pulse, padded silence or tempo stretch.
                guard let tail=([meter.den,4,8,16,2].compactMap { den -> Meter? in
                    let candidate=Meter(remaining/(16/den),den)
                    return candidate.valid && candidate.units==remaining ? candidate : nil
                }).first else {
                    throw MapError("The remaining beats need more than one closing bar. Choose another stopping point.")
                }
                meter=tail
                closing=tail
            }
            let next=cursor+meter.units
            let explicit=index<=pattern.count && closing==nil
            var row=Bar(start:times[cursor],num:meter.num,den:meter.den,flag:"")
            if cursor==0 { row.section=bars[start].section }
            if closing != nil { row.flag="Closing bar" }
            else if !explicit {
                row.flag=(cursor..<next).compactMap { flags[$0] }.first ?? ""
            }
            row.setGrid(Array(times[(cursor+1)..<next]),end:times[next])
            let values=(0..<meter.num).compactMap { evidence[cursor+$0*(16/meter.den)] }
            if values.count==meter.num { row.accents=values }
            if explicit || lockAll { row.lockedEnd=times[next] }
            else { row.regrouped=true }
            result.append(row)
            cursor=next
        }
        try result.validate(duration:time(end))
        return RegroupPlan(range:start..<end,replacement:result,reason:reason,stopTime:time(end),closing:closing)
    }
}
