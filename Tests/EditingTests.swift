import AVFoundation
import Foundation

@main struct EditingTests {
    @MainActor static func main() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:folder) }
        let wav=folder.appendingPathComponent("silent.wav")
        do {
            let format=AVAudioFormat(standardFormatWithSampleRate:8000,channels:1)!
            let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8000)!
            buffer.frameLength=8000
            buffer.floatChannelData![0].update(repeating:0,count:8000)
            let file=try AVAudioFile(forWriting:wav,settings:format.settings)
            for _ in 0..<32 { try file.write(from:buffer) }
        }
        let m=Model()
        m.audio=try AVAudioPlayer(contentsOf:wav)
        let original=(0..<16).map { Bar(start:2*Double($0),num:4,den:4,flag:"") }
        m.install(original)
        assert(m.bars.number(0)==1)
        m.toggleCurrentLock()
        assert(m.bars[0].locked)
        try m.renumber(0)
        assert(m.bars.number(1)==1 && m.bars[0].locked)
        m.undo()
        assert(m.bars.number(0)==1)
        m.redo()
        m.toggleCurrentLock()
        assert(!m.bars[0].locked)
        m.split(0,before:3)
        assert(m.bars.firstNumber==0 && m.bars[1].firstNumber==nil)
        try m.renumber(32)
        let numbered=folder.appendingPathComponent("numbered.json")
        try JSONEncoder().encode(m.bars).write(to:numbered)
        m.install(try m.readMap(numbered))
        assert(m.bars.number(1)==33 && m.bars[0].locked)
        m.install(original)
        try m.setSection("A")
        m.seek(8)
        try m.setSection(" Chorus ")
        m.navigate(.section,forward:false)
        assert(m.selected==0)
        m.navigate(.section,forward:true)
        assert(m.clock.seconds==8 && m.bars[4].section=="Chorus")
        m.navigate(.beat,forward:false)
        assert(m.clock.seconds==7.5)
        m.navigate(.measure,forward:true)
        assert(m.clock.seconds==8)
        let marked=m.bars
        let decoded=try JSONDecoder().decode([Bar].self,from:JSONEncoder().encode(marked))
        assert(decoded==marked && marked.mergedPair(at:3)==nil)
        let review=try AnalysisReview(original:marked,fresh:original,duration:m.duration)
        assert(review.bars==marked)
        let sectionPlan=try Passage(bars:marked,duration:m.duration,start:0)
            .plan(first:Meter(2,4),pattern:[Meter(4,4)],until:.limit)
        assert(sectionPlan.range==0..<4 && sectionPlan.replacement.first?.section=="A")
        m.lock(true,range:4..<5)
        try m.setSection("")
        assert(m.bars[4].section==nil && m.bars[4].locked)
        m.undo()
        assert(m.bars[4].section=="Chorus" && m.bars[4].locked)
        print("Section navigation, save, regroup, reanalysis and undo passed")
        m.install(original)
        m.split(1,before:3)
        assert(m.bars.count==17 && m.bars[1].locked && m.bars[2].locked)
        assert(m.history.count==1)
        let earlier=m.bars
        m.merge(at:1)
        assert(m.bars==earlier && m.history.count==1)
        m.seek(11.5)
        assert(m.selected==6 && m.beat==4)
        let editor=RegroupRequest(original:earlier,index:6,first:Meter(2,4),follow:Meter(4,4))
        let wide=try Passage(bars:earlier,duration:m.duration,start:6).plan(first:editor.first,pattern:[editor.follow])
        assert(editor.needsAudio(wide))
        let proposal=try Passage(bars:m.bars,duration:m.duration,start:6)
            .plan(first:Meter(2,4),pattern:[Meter(4,4)],until:.before(12))
        assert(m.bars==earlier && m.history.count==1)
        assert(!editor.needsAudio(proposal))
        try m.applyRegrouping(proposal,to:editor)
        let revised=m.bars
        do { try m.applyRegrouping(proposal,to:editor); assertionFailure("Stale preview was applied") }
        catch is MapError { assert(m.bars==revised) }
        assert(m.selected==6 && m.beat==1 && m.bars.count==18)
        assert(m.bars[6].meter=="2/4" && m.bars[7].meter=="4/4" && m.bars[7].start==11)
        assert(m.bars[6].locked && m.bars[7].locked && !m.bars[8].locked)
        assert(m.bars[12].flag=="Closing bar" && m.bars[13]==earlier[12])
        assert(m.bars.prefix(6)==earlier.prefix(6))
        m.undo()
        assert(m.bars==earlier && m.clock.seconds==11.5 && m.beat==4)
        m.redo()
        assert(m.bars==revised && m.clock.seconds==10)
        let map=folder.appendingPathComponent("session.json")
        try JSONEncoder().encode(m.bars).write(to:map)
        m.install(try m.readMap(map))
        assert(m.bars==revised && m.history.isEmpty && m.future.isEmpty)
        var invalid=m.bars
        invalid[6].num=3
        do { try m.commit(invalid,at:10); assertionFailure("Replaced a locked meter") }
        catch is MapError { assert(m.bars==revised && m.history.isEmpty) }
        let reviewed=try AnalysisReview(original:revised,fresh:original,duration:m.duration)
        assert(reviewed.bars==revised)
        m.lock(true,range:0..<6)
        assert(m.bars.prefix(8).allSatisfy(\.locked))
        m.undo()
        m.lock(false,range:6..<8)
        assert(m.future.isEmpty)
        m.merge(at:6)
        assert(m.bars[6].meter=="6/4" && m.bars[6].locked)
        m.undo()
        m.undo()
        assert(m.bars==revised)
        m.install(original)
        m.split(4,before:3)
        m.lock(false,range:5..<6)
        let second=try Passage(bars:m.bars,duration:m.duration,start:5)
            .plan(first:Meter(4,4),pattern:[Meter(4,4)],until:.before(11))
        try m.commit(second.applying(to:m.bars),at:9)
        assert(m.bars[4].locked && m.bars[4].meter=="2/4" && m.bars[5].meter=="4/4")
        assert(m.bars[5].start==9 && m.bars[6].start==11)
        m.install(original)
        for _ in 0..<105 { m.lock(!m.bars[0].locked,range:0..<1) }
        assert(m.history.count==100)
        for _ in 0..<110 { m.undo() }
        assert(m.history.isEmpty && m.future.count==100)
        m.cleanUp()
        print("Live model edits, locked neighbors, save/reopen, repeated changes, undo and redo passed")
    }
}
