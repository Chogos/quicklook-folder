// Invoked by build.sh. Uses this Mac's native folder artwork at build time.
// Generated .icns files belong in build/, never in the open-source Resources/.
import AppKit

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: make-icon output.icns")
}
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
let folderIcon = NSWorkspace.shared.icon(forFileType: "public.folder")

func pngRepresentation(pixels: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                        pixelsWide: pixels, pixelsHigh: pixels,
                                        bitsPerSample: 8, samplesPerPixel: 4,
                                        hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB,
                                        bytesPerRow: pixels * 4, bitsPerPixel: 32),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Cannot create native folder icon representation")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    folderIcon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
                    from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Cannot encode native folder icon")
    }
    return png
}

// ICNS supports PNG payloads directly, without requiring Xcode asset tools.
func lengthBytes(_ length: Int) -> Data {
    var bigEndian = UInt32(length).bigEndian
    return withUnsafeBytes(of: &bigEndian) { Data($0) }
}

let representations = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64),
    ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)
]
var pngCache: [Int: Data] = [:]
var body = Data()
for (type, pixels) in representations {
    let png: Data
    if let cached = pngCache[pixels] {
        png = cached
    } else {
        png = try pngRepresentation(pixels: pixels)
        pngCache[pixels] = png
    }
    body.append(Data(type.utf8))
    body.append(lengthBytes(png.count + 8))
    body.append(png)
}
var icns = Data("icns".utf8)
icns.append(lengthBytes(body.count + 8))
icns.append(body)
try icns.write(to: destination, options: .atomic)
