import AppKit

func render(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.current = ctx
    let scale = CGFloat(pixels)/1024
    ctx.cgContext.scaleBy(x:scale,y:scale)
    let tile = NSBezierPath(roundedRect:NSRect(x:100,y:100,width:824,height:824),xRadius:190,yRadius:190)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 21*scale
    shadow.shadowOffset = .init(width:0,height:-12*scale)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
    shadow.set()
    NSColor.black.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:NSColor(srgbRed:0.05,green:0.065,blue:0.09,alpha:1),
               ending:NSColor(srgbRed:0.15,green:0.22,blue:0.22,alpha:1))!.draw(in:tile,angle:90)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    tile.lineWidth = 4
    tile.stroke()
    let heights: [CGFloat] = [102,210,340,162,252,135,70]
    let green = NSGradient(starting:NSColor(srgbRed:0.06,green:0.82,blue:0.35,alpha:1),
                           ending:NSColor(srgbRed:0.42,green:1,blue:0.7,alpha:1))!
    for (i,h) in heights.enumerated() {
        let rect = NSRect(x:512 + CGFloat(i-3)*83 - 28,y:612-h/2,width:56,height:h)
        green.draw(in:NSBezierPath(roundedRect:rect,xRadius:28,yRadius:28),angle:90)
    }
    for (n,w) in [532,316].enumerated() {
        NSColor.white.withAlphaComponent(n == 0 ? 0.96 : 0.58).setFill()
        NSBezierPath(roundedRect:NSRect(x:512-w/2,y:350-n*88,width:w,height:48),xRadius:24,yRadius:24).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png,properties:[:])!
}
for size in [16,32,128,256,512] {
    for factor in [1,2] {
        let file = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        try render(size*factor).write(to:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(file))
    }
}
