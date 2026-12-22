import SwiftUI

// Fractions of the full recording, independent of sample rate and window size.
struct WaveZoom: Equatable {
    static let maximum = 64.0
    private(set) var scale = 1.0
    private(set) var start = 0.0
    var span: Double { 1 / scale }
    func position(_ fraction: Double) -> Double { (fraction-start)*scale }
    func fraction(_ position: Double) -> Double { start+position*span }

    mutating func move(to fraction: Double) {
        start = min(1-span,max(0,fraction))
    }

    mutating func zoom(by factor: Double, at position: Double) {
        let anchor = fraction(position)
        scale = max(1,min(Self.maximum,scale*factor))
        move(to:anchor-position*span)
    }

    mutating func reveal(_ fraction: Double) {
        if position(fraction) < 0 || position(fraction) > 1 {
            move(to:fraction-0.15*span)
        }
    }
}

// Handle wheel and pinch only inside the waveform. Leave other views' scrolling alone.
struct WaveInput: NSViewRepresentable {
    var zoom: (Double,Double) -> Void
    var gain: (Double) -> Void
    var pan: (Double) -> Void
    var drag: (Double?) -> Void
    var seek: (Double) -> Void
    var shortcut: ((NSEvent)->Bool)? = nil

    func makeNSView(context:Context) -> Surface { Surface(frame:.zero) }
    func updateNSView(_ view:Surface, context:Context) { view.input=self }

    final class Surface: NSView {
        var input: WaveInput?
        private var monitor:Any?
        override func viewWillMove(toWindow newWindow:NSWindow?) {
            super.viewWillMove(toWindow:newWindow)
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor=nil }
            guard newWindow != nil else { return }
            monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
                guard let self, let window=self.window, window.isKeyWindow,
                      window.attachedSheet==nil, !(window.firstResponder is NSTextView),
                      input?.shortcut?(event)==true else { return event }
                return nil
            }
        }
        func position(_ event:NSEvent) -> Double {
            min(1,max(0,convert(event.locationInWindow,from:nil).x/max(1,bounds.width)))
        }
        override func scrollWheel(with event:NSEvent) {
            let precise = event.hasPreciseScrollingDeltas
            let dy = event.scrollingDeltaY
            let dx = event.scrollingDeltaX
            if event.modifierFlags.contains(.command) {
                // Shift can redirect a vertical mouse wheel to the horizontal axis.
                let verticalScale = event.modifierFlags.contains(.shift)
                let delta = verticalScale && abs(dx)>abs(dy) ? dx : dy
                let steps = Double(delta) / (precise ? 160 : 3)
                let factor = pow(2,min(1,max(-1,steps)))
                if verticalScale { input?.gain(factor) }
                else { input?.zoom(factor,position(event)) }
            } else {
                let delta = abs(dx)>abs(dy) ? dx : dy
                input?.pan(-delta*(precise ? 1 : 40)/max(1,bounds.width))
            }
        }
        override func magnify(with event:NSEvent) {
            input?.zoom(max(0.1,1+event.magnification),position(event))
        }
        override func mouseDown(with event:NSEvent) { window?.makeFirstResponder(nil); input?.drag(position(event)) }
        override func mouseDragged(with event:NSEvent) { input?.drag(position(event)) }
        override func mouseUp(with event:NSEvent) {
            input?.drag(nil)
            input?.seek(position(event))
        }
    }
}
