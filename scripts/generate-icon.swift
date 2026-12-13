#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    // Transparent canvas with macOS-standard ~10% inset squircle
    let inset = s * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(cardPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.07, green: 0.14, blue: 0.28, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient (Windows 11 deep sapphire -> vibrant azure)
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    let colors = [
        NSColor(calibratedRed: 0.04, green: 0.24, blue: 0.56, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.08, green: 0.48, blue: 0.92, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.22, green: 0.72, blue: 0.99, alpha: 1.0).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: cardRect.minX, y: cardRect.minY),
        end: CGPoint(x: cardRect.maxX, y: cardRect.maxY),
        options: []
    )

    // Subtle inner rim highlight
    ctx.addPath(cardPath)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.015))
    ctx.strokePath()

    // Draw Windows 11-inspired 4-pane Snap Grid (left half tall, right top/bottom quarters)
    let gridPad = cardRect.width * 0.20
    let gridRect = cardRect.insetBy(dx: gridPad, dy: gridPad)
    let gap = gridRect.width * 0.09
    let halfW = (gridRect.width - gap) / 2.0
    let halfH = (gridRect.height - gap) / 2.0
    let tileCorner = max(2.0, s * 0.045)

    // Left-half snapped window pane (tall)
    let leftPane = CGRect(x: gridRect.minX, y: gridRect.minY, width: halfW, height: gridRect.height)
    // Top-right snapped quarter (AppKit coordinates: y goes up)
    let topRightPane = CGRect(x: gridRect.minX + halfW + gap, y: gridRect.minY + halfH + gap, width: halfW, height: halfH)
    // Bottom-right snapped quarter
    let bottomRightPane = CGRect(x: gridRect.minX + halfW + gap, y: gridRect.minY, width: halfW, height: halfH)

    let panes: [(CGRect, CGFloat)] = [
        (leftPane, 0.96),
        (topRightPane, 0.86),
        (bottomRightPane, 0.72)
    ]

    for (rect, alpha) in panes {
        let p = CGPath(roundedRect: rect, cornerWidth: tileCorner, cornerHeight: tileCorner, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.025, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.addPath(p)
        ctx.setFillColor(NSColor.white.withAlphaComponent(alpha).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: iconsetDir.appendingPathComponent(filename))
    }
}
