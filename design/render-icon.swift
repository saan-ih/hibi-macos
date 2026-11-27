import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func cgColor(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255,
        green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255,
        alpha: alpha
    )
}

func nsColor(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255,
        green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255,
        alpha: alpha
    )
}

for size in sizes {
    guard let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        fatalError("Could not create icon canvas")
    }

    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)

    // Warm rice-paper background (opaque square; macOS applies icon rounding)
    context.setFillColor(cgColor(0xF8F7F2))
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))

    // Subtle outer border
    context.setStrokeColor(cgColor(0xE2E1D9))
    context.setLineWidth(14)
    context.addPath(CGPath(roundedRect: CGRect(x: 84, y: 84, width: 856, height: 856), cornerWidth: 180, cornerHeight: 180, transform: nil))
    context.strokePath()

    // Deep sumi-ink rounded square seal
    let sealRect = CGRect(x: 162, y: 162, width: 700, height: 700)
    context.setFillColor(cgColor(0x20211F))
    context.addPath(CGPath(roundedRect: sealRect, cornerWidth: 156, cornerHeight: 156, transform: nil))
    context.fillPath()

    // Delicate matcha inner border inside the sumi seal
    let innerSeal = CGRect(x: 196, y: 196, width: 632, height: 632)
    context.setStrokeColor(cgColor(0x85977B, alpha: 0.55))
    context.setLineWidth(10)
    context.addPath(CGPath(roundedRect: innerSeal, cornerWidth: 130, cornerHeight: 130, transform: nil))
    context.strokePath()

    // Draw vertical Japanese "日々" using AppKit / CoreText in flipped graphics context
    let rep = NSGraphicsContext(cgContext: context, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = rep

    let font = NSFont(name: "Hiragino Mincho ProN W6", size: 285)
        ?? NSFont(name: "YuMincho-Demibold", size: 285)
        ?? NSFont.systemFont(ofSize: 285, weight: .semibold)

    let topAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: nsColor(0xF4F3ED)
    ]
    let bottomAttrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: nsColor(0xA7BD98)
    ]

    let topChar = NSAttributedString(string: "日", attributes: topAttrs)
    let bottomChar = NSAttributedString(string: "々", attributes: bottomAttrs)

    let topSize = topChar.size()
    let bottomSize = bottomChar.size()

    // In non-flipped CGContext, y=0 is bottom. Top "日" sits higher, "々" sits lower.
    topChar.draw(at: NSPoint(x: (1024 - topSize.width) / 2, y: 492))
    bottomChar.draw(at: NSPoint(x: (1024 - bottomSize.width) / 2, y: 238))

    NSGraphicsContext.restoreGraphicsState()

    // Small warm ochre hanko dot in top-right corner of the seal
    context.setFillColor(cgColor(0xDDB975))
    context.fillEllipse(in: CGRect(x: 706, y: 706, width: 52, height: 52))

    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(
            url.appendingPathComponent("icon-\(size).png") as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
          ) else {
        fatalError("Could not create PNG")
    }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { fatalError("Could not save PNG") }
}
