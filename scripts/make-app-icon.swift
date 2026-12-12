#!/usr/bin/env swift
// Draws the LoonieTracker app icon (a green dollar sign on a dark navy tile,
// matching the sidebar mark) into every size the AppIcon set needs.
//
// Usage: swift scripts/make-app-icon.swift

import AppKit

let folder = URL(fileURLWithPath: "App/LoonieTracker/Assets.xcassets/AppIcon.appiconset")

func icon(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: the tile is 824/1024 of the canvas, centred.
    let inset = size * 100 / 1024
    let tile = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let path = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.16, blue: 0.27, alpha: 1),
               ending: NSColor(srgbRed: 0.04, green: 0.07, blue: 0.13, alpha: 1))!.draw(in: path, angle: -90)
    let font = NSFont.systemFont(ofSize: tile.height * 0.62, weight: .bold)
    let text = NSAttributedString(string: "$", attributes: [
        .font: font, .foregroundColor: NSColor(srgbRed: 0.24, green: 0.86, blue: 0.59, alpha: 1),
    ])
    let bounds = text.size()
    text.draw(at: NSPoint(x: tile.midX - bounds.width / 2, y: tile.midY - bounds.height / 2))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! icon(pixels: points * scale).write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appendingPathComponent("Contents.json"))
print("Wrote \(folder.path)")
