#!/usr/bin/env swift

// Draws an Icon Composer file's layers flat into an .iconset, for source builds on Xcode before 26,
// whose actool can't compile one. Usage: render-flat-icon.swift <AppIcon.icon> <output.iconset>

import AppKit

struct Icon: Decodable {
    struct Fill: Decodable {
        let gradient: [String]
        enum CodingKeys: String, CodingKey { case gradient = "linear-gradient" }
    }
    struct Layer: Decodable {
        let fill: Fill
        let image: String
        enum CodingKeys: String, CodingKey { case fill, image = "image-name" }
    }
    struct Group: Decodable { let layers: [Layer] }
    let fill: Fill
    let groups: [Group]
}

/// A colour written as `display-p3:r,g,b,a` or `extended-srgb:r,g,b,a`.
func color(_ text: String) -> CGColor {
    let parts = text.split(separator: ":")
    let space = parts[0] == "display-p3" ? CGColorSpace.displayP3 : CGColorSpace.extendedSRGB
    let components = parts[1].split(separator: ",").map { CGFloat(Double($0)!) }
    return CGColor(colorSpace: CGColorSpace(name: space)!, components: components)!
}

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let icon = try JSONDecoder().decode(
    Icon.self, from: Data(contentsOf: source.appendingPathComponent("icon.json")))
let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
// macOS insets an icon's body 100 pt in its 1024 pt canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

func draw(_ fill: Icon.Fill, in context: CGContext) {
    let gradient = CGGradient(
        colorsSpace: p3, colors: fill.gradient.map(color) as CFArray, locations: nil)!
    context.drawLinearGradient(
        gradient, start: CGPoint(x: body.midX, y: body.maxY),
        end: CGPoint(x: body.midX, y: body.minY), options: [])
}

func render(pixels: Int) throws -> Data {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: p3,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    context.addPath(CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.clip()
    draw(icon.fill, in: context)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for layer in icon.groups.flatMap(\.layers).reversed() {
        let url = source.appendingPathComponent("Assets").appendingPathComponent(layer.image)
        guard let image = NSImage(contentsOf: url) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        // The layer's shape masks its gradient.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        image.draw(in: body)
        context.setBlendMode(.sourceIn)
        draw(layer.fill, in: context)
        context.endTransparencyLayer()
    }
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: points * scale).write(to: output.appendingPathComponent(name))
    }
}
