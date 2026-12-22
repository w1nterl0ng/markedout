import SwiftUI

struct EditSnapshot {
    let bars:[Bar]
    let position:Double
}

struct RegroupRequest: Identifiable {
    let id=UUID()
    let original:[Bar]
    let index:Int
    let first:Meter
    let follow:Meter

    var limit:Int { original.regroupLimit(after:index) }

    // Old maps lack the audio model's downbeat probabilities. A long,
    // timing-only carry is the dangerous case. Never rescore a local split.
    func needsAudio(_ proposal:RegroupPlan) -> Bool {
        proposal.range.count>=8 && proposal.changesGrouping(of:original)
            && original[proposal.range].allSatisfy { $0.accents==nil }
            && first != follow && follow==original[index].signature
    }
}

extension Model {
    var snapshot: EditSnapshot { EditSnapshot(bars:bars,position:clock.seconds) }

    func restore(_ revision:EditSnapshot) {
        stop()
        selected=0
        bars=revision.bars
        locate(revision.position)
        status = bars==savedBars ? "Map restored." : "Changes in memory. Save the map to keep your edits."
    }

    func commit(_ rows:[Bar], at time:Double, changingLocks:Bool = false, numbering:Int? = nil) throws {
        var revised=rows
        if !revised.isEmpty {
            let first=numbering ?? bars.firstNumber
            revised[0].firstNumber=first==1 ? nil : first
        }
        try revised.validate(duration:duration)
        if !changingLocks && revised.filter(\.locked) != bars.filter(\.locked) {
            // Locking new bars is fine; changing or removing existing ones isn't.
            let locked=Dictionary(uniqueKeysWithValues:revised.filter(\.locked).map { ($0.start,$0) })
            guard bars.filter(\.locked).allSatisfy({ locked[$0.start] == $0 }) else {
                throw MapError("This edit would change a locked bar. Unlock it first.")
            }
        }
        guard revised != bars else { return }
        history.append(snapshot)
        if history.count>100 { history.removeFirst() }
        future=[]
        if changingLocks && playing {
            // Lock and label edits leave the running playback grid unchanged.
            bars=revised
            status=bars==savedBars ? "Map restored." : "Changes in memory. Save the map to keep your edits."
        } else {
            restore(EditSnapshot(bars:revised,position:time))
        }
    }

    func undo() {
        guard !busy, let last=history.popLast() else { return }
        future.append(snapshot)
        restore(last)
    }

    func redo() {
        guard !busy, let next=future.popLast() else { return }
        history.append(snapshot)
        restore(next)
    }

    func renumber(_ value:Int) throws {
        guard !busy, !bars.isEmpty else { return }
        try commit(bars,at:clock.seconds,changingLocks:true,numbering:value)
    }

    func toggleCurrentLock() {
        guard bars.indices.contains(selected) else { return }
        lock(!bars[selected].locked,range:selected..<selected+1)
    }

    func lock(_ enabled:Bool, range:Range<Int>) {
        guard !busy, range.lowerBound>=0, range.upperBound<=bars.count else { return }
        var revised=bars
        revised.setLock(enabled,in:range,duration:duration)
        do { try commit(revised,at:clock.seconds,changingLocks:true) }
        catch { self.error=error.localizedDescription }
    }

    func apply(_ i:Int, start:Double, meter:Meter) {
        do {
            let revised=try bars.editing(i,start:start,meter:meter,duration:duration)
            try commit(revised,at:revised[i].start)
        } catch { self.error=error.localizedDescription }
    }

    func split(_ i:Int, before beat:Int) {
        guard !busy, bars.indices.contains(i),
              let pieces=bars[i].split(before:beat,end:end(i)) else { return }
        var revised=bars
        revised.replaceSubrange(i...i,with:pieces)
        revised.setLock(true,in:i..<i+2,duration:duration)
        do { try commit(revised,at:revised[i].start) }
        catch { self.error=error.localizedDescription }
    }

    func merge(at i:Int) {
        guard !busy, let combined=bars.mergedPair(at:i,duration:duration) else { return }
        var revised=bars
        revised.replaceSubrange(i...i+1,with:[combined])
        revised.setLock(true,in:i..<i+1,duration:duration)
        do { try commit(revised,at:combined.start) }
        catch { self.error=error.localizedDescription }
    }

    func followingMeter(_ i:Int) -> Meter {
        // Prefer the established meter after an isolated pickup or long bar.
        if i+1<bars.count && bars[i+1].den==bars[i].den { return bars[i+1].signature }
        return bars[i].signature
    }

    func propose(_ i:Int, first:Meter, follow:Meter) {
        guard !busy, bars.indices.contains(i), !bars[i].locked else { return }
        stop()
        regroup=RegroupRequest(original:bars,index:i,first:first,follow:follow)
    }

    func applyRegrouping(_ proposal:RegroupPlan, to request:RegroupRequest) throws {
        guard !busy, bars==request.original else {
            throw MapError("The map has changed. Close the preview and try again.")
        }
        try commit(proposal.applying(to:request.original),at:request.original[request.index].start)
    }

    func readMap(_ url:URL) throws -> [Bar] {
        let decoded=try JSONDecoder().decode([Bar].self,from:Data(contentsOf:url))
        try decoded.validate(duration:duration)
        return decoded
    }

    func offerAnalysis(_ fresh:[Bar]) throws {
        reference=fresh
        if bars.isEmpty {
            install(fresh)
            return
        }
        let review=try AnalysisReview(original:bars,fresh:fresh,duration:duration)
        if review.bars==bars {
            status=review.retainedCount>0 ? "Map kept. The new downbeats did not fit the protected sections." : "No changes to the map."
            return
        }
        let dialog=NSAlert()
        dialog.messageText="Use the new analysis?"
        var summary="\(bars.count) bars → \(review.bars.count) bars. "
        if review.protectedCount>0 {
            summary+="\(review.protectedCount) locked, regrouped or section-start bars will stay in place."
        } else {
            summary+="No bars are protected. Use Lock through here to keep earlier work."
        }
        if review.retainedCount>0 {
            summary+=" \(review.retainedCount) other bars will stay because the new downbeats did not fit the fixed boundaries."
        }
        dialog.informativeText=summary+" You can undo this change."
        dialog.addButton(withTitle:"Keep current map")
        dialog.addButton(withTitle:"Use new analysis")
        if dialog.runModal() == .alertSecondButtonReturn {
            try commit(review.bars,at:clock.seconds)
        } else { status="Current map kept." }
    }

    func install(_ map:[Bar]) {
        history=[]
        future=[]
        savedBars=map
        restore(EditSnapshot(bars:map,position:map[0].start))
        status="Select a bar to listen or edit."
    }

    func canReplaceMap() -> Bool {
        guard bars != savedBars else { return true }
        let dialog=NSAlert()
        dialog.messageText="Leave this map without saving?"
        dialog.informativeText="Changes to the meter and locks are still in memory. Cancel and choose Save map to keep them."
        dialog.addButton(withTitle:"Cancel")
        dialog.addButton(withTitle:"Discard changes")
        return dialog.runModal() == .alertSecondButtonReturn
    }
}

enum MarkerStep { case beat, measure, section }

extension Model {
    func setSection(_ label:String) throws {
        guard !busy, bars.indices.contains(selected) else { return }
        let name=label.trimmingCharacters(in:.whitespacesAndNewlines)
        var revised=bars
        revised[selected].section=name.isEmpty ? nil : name
        // Only the annotation changes, even on a locked measure.
        try commit(revised,at:clock.seconds,changingLocks:true)
    }

    func navigate(_ step:MarkerStep, forward:Bool) {
        guard !busy, !bars.isEmpty else { return }
        let t=clock.seconds
        let direction=forward ? 1 : -1
        var i=selected
        while bars.indices.contains(i) {
            let bar=bars[i]
            if step != .section || bar.section != nil {
                let count=step == .beat ? bar.num : 1
                for n in 0..<count {
                    let target=bar.beatTime(forward ? n : count-1-n,end:end(i))
                    if forward ? target>t : target<t {
                        seek(target)
                        return
                    }
                }
            }
            i+=direction
        }
    }
}
