// Crops MoveKit exercise posters into square exercise thumbnails, ready for
// `npm run catalog -- upload-thumbnails`.
//
// Usage (from worker/, macOS only):
//   swift scripts/crop-exercise-thumbnails.swift --posters <poster-dir> --output <dir> \
//     [--links catalog/movekit.yaml] [--size 320]
//
// For each `exercise-key: movekit-slug` line in the links file it reads `<poster-dir>/<slug>.png`,
// finds the figure by comparing every pixel with the poster's background colour, and writes a
// square JPEG `<output>/<exercise-key>.jpg` centred on the figure with a small margin. Wide figures
// are padded with the poster background rather than cropped.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func argument(_ name: String) -> String? {
  let arguments = CommandLine.arguments
  guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
  return arguments[index + 1]
}

guard let posterDirectory = argument("--posters"), let outputDirectory = argument("--output") else {
  FileHandle.standardError.write(Data("Usage: swift scripts/crop-exercise-thumbnails.swift --posters <dir> --output <dir> [--links catalog/movekit.yaml] [--size 320]\n".utf8))
  exit(2)
}
let linksPath = argument("--links") ?? "catalog/movekit.yaml"
let size = Int(argument("--size") ?? "320") ?? 320
/// How far a pixel's summed RGB difference from the background must be to count as figure.
let figureThreshold = 45
/// Extra space around the figure, as a fraction of its longer side.
let margin = 0.08

let links: [(exercise: String, slug: String)] = try String(contentsOfFile: linksPath, encoding: .utf8)
  .split(separator: "\n")
  .compactMap { line in
    guard line.hasPrefix("  "), !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") else { return nil }
    let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    return parts.count == 2 && !parts[1].isEmpty ? (parts[0], parts[1]) : nil
  }
try FileManager.default.createDirectory(atPath: outputDirectory, withIntermediateDirectories: true)

var missing: [String] = []
for link in links {
  let posterURL = URL(fileURLWithPath: posterDirectory).appendingPathComponent("\(link.slug).png")
  guard let source = CGImageSourceCreateWithURL(posterURL as CFURL, nil),
        let poster = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    missing.append("\(link.exercise) (\(link.slug).png)")
    continue
  }
  let width = poster.width, height = poster.height
  var pixels = [UInt8](repeating: 0, count: width * height * 4)
  // Draw and scan inside the closure that vends the buffer, so its pointer never outlives it.
  let scan = pixels.withUnsafeMutableBytes { buffer -> (background: (Int, Int, Int), bounds: (Int, Int, Int, Int)) in
    let reading = CGContext(
      data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    reading.draw(poster, in: CGRect(x: 0, y: 0, width: width, height: height))

    // The top-left corner is always empty background.
    let corner = (10 * width + 10) * 4
    let background = (Int(buffer[corner]), Int(buffer[corner + 1]), Int(buffer[corner + 2]))
    var minX = width, minY = height, maxX = 0, maxY = 0
    for y in stride(from: 0, to: height, by: 2) {
      for x in stride(from: 0, to: width, by: 2) {
        let index = (y * width + x) * 4
        let difference = abs(Int(buffer[index]) - background.0) + abs(Int(buffer[index + 1]) - background.1)
          + abs(Int(buffer[index + 2]) - background.2)
        if difference > figureThreshold {
          minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
      }
    }
    return (background, (minX, minY, maxX, maxY))
  }
  let background = scan.background
  var (minX, minY, maxX, maxY) = scan.bounds
  if minX > maxX { minX = 0; maxX = width - 1; minY = 0; maxY = height - 1 }

  let side = Double(max(maxX - minX, maxY - minY)) * (1 + margin)
  let centreX = Double(minX + maxX) / 2, centreY = Double(minY + maxY) / 2
  let output = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
  )!
  output.setFillColor(
    red: CGFloat(background.0) / 255, green: CGFloat(background.1) / 255, blue: CGFloat(background.2) / 255, alpha: 1
  )
  output.fill(CGRect(x: 0, y: 0, width: size, height: size))
  output.interpolationQuality = .high
  let scale = Double(size) / side
  // Core Graphics puts the origin at the bottom left; the pixel rows above were read top down.
  let originX = -(centreX - side / 2) * scale
  let originY = -(Double(height) - centreY - side / 2) * scale
  output.draw(poster, in: CGRect(x: originX, y: originY, width: Double(width) * scale, height: Double(height) * scale))

  let destinationURL = URL(fileURLWithPath: outputDirectory).appendingPathComponent("\(link.exercise).jpg")
  let destination = CGImageDestinationCreateWithURL(destinationURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(
    destination, output.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
  )
  guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("Could not write \(destinationURL.path)\n".utf8))
    exit(1)
  }
}

print("Wrote \(links.count - missing.count) thumbnail(s) to \(outputDirectory).")
if !missing.isEmpty {
  FileHandle.standardError.write(Data("Missing posters:\n\(missing.map { "- \($0)" }.joined(separator: "\n"))\n".utf8))
  exit(1)
}
