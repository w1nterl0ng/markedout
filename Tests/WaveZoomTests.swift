// swiftc WaveZoom.swift Tests/WaveZoomTests.swift -o .build/test-zoom && .build/test-zoom
import AppKit

@main struct WaveZoomTests {
    @MainActor static func main() {
        var view = WaveZoom()
        for anchor in [0.0,0.1,0.5,0.93,1.0] {
            view = WaveZoom()
            for _ in 0..<8 {
                view.zoom(by:2,at:anchor)
                assert(abs(view.fraction(anchor)-anchor)<1e-10)
                for x in [0.0,0.3,1.0] {
                    assert(abs(view.position(view.fraction(x))-x)<1e-10)
                }
            }
            assert(view.scale==WaveZoom.maximum)
            view.move(to:2)
            assert(view.fraction(1)==1)
            view.move(to:-1)
            assert(view.start==0)
            view.reveal(0.65)
            assert(abs(view.position(0.65)-0.15)<1e-10)
            view.zoom(by:0.001,at:anchor)
            assert(view==WaveZoom())
        }
        // Exercise the actual wheel handler without posting events to the system.
        let surface = WaveInput.Surface(frame:NSRect(x:0,y:0,width:1000,height:100))
        var pan = 0.0, gain = 1.0
        surface.input = WaveInput(zoom:{ view.zoom(by:$0,at:$1) },gain:{ gain *= $0 },pan:{ pan=$0 },drag:{ _ in },seek:{ _ in })
        let wheel = CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:1,wheel1:3,wheel2:0,wheel3:0)!
        wheel.flags = .maskCommand
        surface.scrollWheel(with:NSEvent(cgEvent:wheel)!)
        assert(view.scale>1 && pan==0)
        let zoomed = view
        assert(gain==1)
        wheel.flags = [.maskCommand,.maskShift]
        surface.scrollWheel(with:NSEvent(cgEvent:wheel)!)
        assert(gain>1 && view==zoomed && pan==0)
        let horizontal = CGEvent(scrollWheelEvent2Source:nil,units:.line,wheelCount:2,wheel1:0,wheel2:-3,wheel3:0)!
        horizontal.flags = [.maskCommand,.maskShift]
        surface.scrollWheel(with:NSEvent(cgEvent:horizontal)!)
        assert(abs(gain-1)<1e-10 && view==zoomed && pan==0)
        wheel.flags = []
        surface.scrollWheel(with:NSEvent(cgEvent:wheel)!)
        assert(view==zoomed && pan != 0)
        print("Waveform zoom, seek, pan, follow and fit checks passed")
    }
}
