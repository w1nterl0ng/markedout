import AppKit

// Render every icon size from the same 1024-point drawing.
let folder=URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=size*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        let ctx=NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let tile=NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:192,yRadius:192)
        NSGradient(starting:NSColor(srgbRed:0.05,green:0.08,blue:0.10,alpha:1),
                   ending:NSColor(srgbRed:0.13,green:0.20,blue:0.23,alpha:1))!.draw(in:tile,angle:90)
        NSColor(white:1,alpha:0.15).setStroke()
        tile.lineWidth=5
        tile.stroke()
        let mint=NSColor(srgbRed:0.36,green:0.92,blue:0.77,alpha:1)
        let amber=NSColor(srgbRed:1,green:0.72,blue:0.29,alpha:1)
        mint.setStroke()
        for (i,height) in [84,210,430,306,158,306,430,210,84].enumerated() {
            if i==4 { continue }
            let x=CGFloat(512+(i-4)*74)
            let y=CGFloat(height)/2
            let bar=NSBezierPath()
            bar.move(to:NSPoint(x:x,y:480-y))
            bar.line(to:NSPoint(x:x,y:480+y))
            bar.lineWidth=50
            bar.lineCapStyle = .round
            bar.stroke()
        }
        amber.setFill()
        NSBezierPath(roundedRect:NSRect(x:497,y:202,width:30,height:532),xRadius:15,yRadius:15).fill()
        let marker=NSBezierPath()
        marker.move(to:NSPoint(x:422,y:798))
        marker.line(to:NSPoint(x:602,y:798))
        marker.line(to:NSPoint(x:512,y:662))
        marker.close()
        marker.fill()
        let suffix=scale==2 ? "@2x" : ""
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
