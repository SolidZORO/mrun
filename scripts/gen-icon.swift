import AppKit
import CoreText

let canvasSize: CGFloat = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Support/AppIcon.png"

func cgColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func nsColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(canvasSize),
    pixelsHigh: Int(canvasSize),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fputs("无法创建图标画布\n", stderr)
    exit(1)
}

bitmap.size = NSSize(width: canvasSize, height: canvasSize)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphicsContext
let context = graphicsContext.cgContext
context.setAllowsAntialiasing(true)
context.setShouldAntialias(true)
context.clear(CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize))

let canvas = CGRect(x: 0, y: 0, width: canvasSize, height: canvasSize)
let iconRect = canvas.insetBy(dx: 92, dy: 92)
let cornerRadius: CGFloat = 190
let iconPath = CGPath(
    roundedRect: iconRect,
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
)

context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: -14),
    blur: 30,
    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55)
)
context.addPath(iconPath)
context.setFillColor(cgColor(0x020604))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(iconPath)
context.clip()

let backgroundColors = [cgColor(0x06110B), cgColor(0x020604), cgColor(0x000000)] as CFArray
if let gradient = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
    colors: backgroundColors,
    locations: [0, 0.58, 1]
) {
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: 512, y: iconRect.maxY),
        end: CGPoint(x: 512, y: iconRect.minY),
        options: []
    )
}

let auraColors = [
    cgColor(0x1F9F53, 0.26),
    cgColor(0x0B3A1E, 0.1),
    cgColor(0x000000, 0),
] as CFArray
if let aura = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
    colors: auraColors,
    locations: [0, 0.46, 1]
) {
    context.drawRadialGradient(
        aura,
        startCenter: CGPoint(x: 512, y: 520),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 520),
        endRadius: 500,
        options: []
    )
}

let promptFont = NSFont.monospacedSystemFont(ofSize: 400, weight: .heavy)
let promptAttributed = NSAttributedString(
    string: ">_",
    attributes: [
        .font: promptFont,
        .foregroundColor: nsColor(0x5CFF86),
    ]
)
let promptLine = CTLineCreateWithAttributedString(promptAttributed)
let promptBounds = CTLineGetBoundsWithOptions(promptLine, [.useGlyphPathBounds])
let promptOrigin = CGPoint(
    x: (canvasSize - promptBounds.width) / 2 - promptBounds.minX,
    y: (canvasSize - promptBounds.height) / 2 - promptBounds.minY + 4
)

context.saveGState()
context.setShadow(offset: .zero, blur: 68, color: cgColor(0x2BFF6A, 0.48))
context.textPosition = promptOrigin
CTLineDraw(promptLine, context)
context.restoreGState()

context.saveGState()
context.setShadow(offset: .zero, blur: 20, color: cgColor(0x39FF88, 0.55))
context.textPosition = promptOrigin
CTLineDraw(promptLine, context)
context.restoreGState()

context.textPosition = promptOrigin
CTLineDraw(promptLine, context)

let innerBorder = CGPath(
    roundedRect: iconRect.insetBy(dx: 2.5, dy: 2.5),
    cornerWidth: cornerRadius - 2.5,
    cornerHeight: cornerRadius - 2.5,
    transform: nil
)
context.addPath(innerBorder)
context.setStrokeColor(cgColor(0x55FF86, 0.16))
context.setLineWidth(4)
context.strokePath()

context.restoreGState()
NSGraphicsContext.restoreGraphicsState()

guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
    fputs("无法编码 PNG\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: outputPath)
do {
    try FileManager.default.createDirectory(
        at: outputURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try pngData.write(to: outputURL)
    print("Generated: \(outputURL.path)")
} catch {
    fputs("写入图标失败：\(error)\n", stderr)
    exit(1)
}
