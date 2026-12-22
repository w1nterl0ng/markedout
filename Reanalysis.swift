import Foundation

/// A second pass proposes replacements only inside gaps between protected
/// time spans. Bar numbers are deliberately never used to match two maps.
struct AnalysisReview {
    let bars:[Bar]
    let protectedCount:Int
    let retainedCount:Int
    let refreshedCount:Int

    init(original:[Bar], fresh:[Bar], duration:Double) throws {
        try fresh.validate(duration:duration)
        try original.validate(duration:duration)
        let protected=original.filter(\.protectedFromAnalysis).count
        protectedCount=protected
        if protected==0 {
            bars=fresh
            retainedCount=0
            refreshedCount=original.count
            return
        }
        var result=[Bar](), retained=0, refreshed=0
        let edges=fresh.map(\.start)+[duration]
        func matchingEdge(_ time:Double) -> Int? {
            let index=edges.closest(to:time)
            if index==fresh.count { return time==duration ? index : nil }
            let step=(edges[index+1]-edges[index])/Double(fresh[index].num)
            // Do not manufacture a tiny bar or move an anchor to a different beat.
            return abs(edges[index]-time)<=min(0.1,step*0.20) ? index : nil
        }
        var i=0
        while i<original.count {
            if original[i].protectedFromAnalysis {
                result.append(original[i])
                i+=1
                continue
            }
            let gap=i
            while i<original.count && !original[i].protectedFromAnalysis { i+=1 }
            let left=original[gap].start
            let right=original.boundary(i,duration:duration)
            if let a=matchingEdge(left), let b=matchingEdge(right), a<b,
               edges[a]<right, edges[b-1]<right, a+1==b || edges[a+1]>left {
                var replacement=Array(fresh[a..<b])
                if replacement[0].start != left { replacement[0].grid=nil }
                replacement[0].start=left
                if edges[b] != right { replacement[replacement.count-1].grid=nil }
                result+=replacement
                refreshed+=i-gap
            } else {
                result+=original[gap..<i]
                retained+=i-gap
            }
        }
        try result.validate(duration:duration)
        bars=result
        retainedCount=retained
        refreshedCount=refreshed
    }
}

private extension Array where Element == Double {
    func closest(to time:Double) -> Int {
        var lo=0, hi=count
        while lo<hi {
            let mid=(lo+hi)/2
            if self[mid]<time { lo=mid+1 } else { hi=mid }
        }
        if lo==count || lo>0 && time-self[lo-1] <= self[lo]-time { return lo-1 }
        return lo
    }
}

extension Array where Element == Bar {
    /// Older maps have no downbeat scores. Transfer only evidence within a
    /// fraction of one beat. No inferred timing replaces a user's grid here.
    func addingEvidence(from analysis:[Bar], duration:Double) -> [Bar] {
        var times=[Double](), scores=[Double]()
        for (i,bar) in analysis.enumerated() {
            guard let accents=bar.accents else { continue }
            let end=analysis.boundary(i+1,duration:duration)
            for n in 0..<bar.num {
                times.append(bar.beatTime(n,end:end))
                scores.append(accents[n])
            }
        }
        guard !times.isEmpty else { return self }
        var result=self
        for (i,b) in enumerated() where b.accents==nil && !b.locked {
            let end=boundary(i+1,duration:duration)
            let tolerance=Swift.min(0.12,0.24*(end-b.start)/Double(b.num))
            let matched=(0..<b.num).compactMap { n -> Double? in
                let time=b.beatTime(n,end:end)
                let k=times.closest(to:time)
                return abs(times[k]-time)<=tolerance ? scores[k] : nil
            }
            if matched.count==b.num { result[i].accents=matched }
        }
        return result
    }
}
