#!/usr/bin/env swift  // Draws AppIcon.icns: a dark rounded square with the box rules of a Sudoku
// grid and one solved cell picked out in amber.
import AppKit
import Foundation

let outputDirectory = URL(
  fileURLWithPath: CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath)
let iconset = outputDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let canvas: CGFloat = 1024

func drawIcon() -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  let context = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context

  // Rounded square with a vertical gradient.
  let inset = canvas * 0.07
  let bounds = NSRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)
  let shape = NSBezierPath(roundedRect: bounds, xRadius: canvas * 0.2, yRadius: canvas * 0.2)
  shape.addClip()
  let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.16, green: 0.23, blue: 0.38, alpha: 1),
    NSColor(srgbRed: 0.04, green: 0.06, blue: 0.11, alpha: 1),
  ])!
  gradient.draw(in: bounds, angle: -90)

  // The grid, with the box rules heavier than the cell rules.
  let gridSide = canvas * 0.56
  let origin = NSPoint(
    x: (canvas - gridSide) / 2, y: (canvas - gridSide) / 2 + canvas * 0.02)
  let cell = gridSide / 9
  for i in 0...9 {
    let isBoxLine = i % 3 == 0
    let path = NSBezierPath()
    let offset = CGFloat(i) * cell
    path.move(to: NSPoint(x: origin.x + offset, y: origin.y))
    path.line(to: NSPoint(x: origin.x + offset, y: origin.y + gridSide))
    path.move(to: NSPoint(x: origin.x, y: origin.y + offset))
    path.line(to: NSPoint(x: origin.x + gridSide, y: origin.y + offset))
    NSColor.white.withAlphaComponent(isBoxLine ? 0.85 : 0.3).setStroke()
    path.lineWidth = isBoxLine ? canvas * 0.012 : canvas * 0.004
    path.stroke()
  }

  // One solved cell, amber with its digit knocked out in the background colour.
  let highlight = NSRect(
    x: origin.x + cell * 4, y: origin.y + cell * 4, width: cell, height: cell
  ).insetBy(
    dx: cell * 0.08, dy: cell * 0.08)
  NSColor(srgbRed: 1, green: 0.72, blue: 0.2, alpha: 1).setFill()
  NSBezierPath(roundedRect: highlight, xRadius: cell * 0.18, yRadius: cell * 0.18).fill()

  let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: cell * 0.78, weight: .bold),
    .foregroundColor: NSColor(srgbRed: 0.04, green: 0.06, blue: 0.11, alpha: 1),
  ]
  let digit = NSAttributedString(string: "5", attributes: attributes)
  let size = digit.size()
  digit.draw(
    at: NSPoint(
      x: highlight.midX - size.width / 2, y: highlight.midY - size.height / 2))

  NSGraphicsContext.restoreGraphicsState()
  return rep
}

let rep = drawIcon()
let master = outputDirectory.appendingPathComponent("AppIcon-1024.png")
try rep.representation(using: .png, properties: [:])!.write(to: master)

let sizes: [(name: String, pixels: Int)] = [
  ("icon_16x16", 16), ("icon_16x16@2x", 32),
  ("icon_32x32", 32), ("icon_32x32@2x", 64),
  ("icon_128x128", 128), ("icon_128x128@2x", 256),
  ("icon_256x256", 256), ("icon_256x256@2x", 512),
  ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for size in sizes {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
  process.arguments = [
    "-z", "\(size.pixels)", "\(size.pixels)", master.path,
    "--out", iconset.appendingPathComponent("\(size.name).png").path,
  ]
  process.standardOutput = FileHandle.nullDevice
  process.standardError = FileHandle.nullDevice
  try process.run()
  process.waitUntilExit()
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = [
  "-c", "icns", iconset.path, "-o", outputDirectory.appendingPathComponent("AppIcon.icns").path,
]
try iconutil.run()
iconutil.waitUntilExit()
print("wrote \(outputDirectory.appendingPathComponent("AppIcon.icns").path)")
