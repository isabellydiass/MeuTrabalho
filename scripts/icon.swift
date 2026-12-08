import AppKit
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = destination.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
 for scale in [1,2] {
  let pixels = size * scale
  let image = NSImage(size: NSSize(width: pixels, height: pixels))
  image.lockFocus()
  NSColor(calibratedRed: 0.12, green: 0.55, blue: 0.36, alpha: 1).setFill()
  NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: pixels, height: pixels), xRadius: CGFloat(pixels)*0.22, yRadius: CGFloat(pixels)*0.22).fill()
  let unit = CGFloat(pixels)/100
  NSColor.white.setFill()
  for (x,height) in [(23.0,43.0),(43.0,55.0),(63.0,33.0)] {
   NSBezierPath(roundedRect: NSRect(x: x*unit, y: (100-height)/2*unit, width: 14*unit, height: height*unit), xRadius: 4*unit, yRadius: 4*unit).fill()
  }
  image.unlockFocus()
  let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
  let suffix = scale == 2 ? "@2x" : ""
  try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
 }
}
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", destination.appendingPathComponent("AppIcon.icns").path]
try process.run(); process.waitUntilExit()
if process.terminationStatus != 0 { exit(process.terminationStatus) }
try FileManager.default.removeItem(at: iconset)
