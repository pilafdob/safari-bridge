import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Resizes and crops screenshots in memory. Nothing is written to disk.
enum Picture {
  /// The longest side Claude reads without shrinking the image itself, which would shift its coordinates.
  static let longest = 1568.0

  static func fit(_ s: CGSize, within limit: Double = longest) -> Double { min(1, limit / max(s.width, s.height)) }

  /// `crop` is in page pixels, and `page` is the size of the page the picture shows. Returns a base64 JPEG.
  static func jpeg(_ dataURL: String, page: CGSize, crop: CGRect? = nil, size: CGSize) -> String? {
    guard let comma = dataURL.firstIndex(of: ","), let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])),
          let source = CGImageSourceCreateWithData(data as CFData, nil), var image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          page.width > 0, page.height > 0, size.width >= 1, size.height >= 1 else { return nil }
    if let crop {
      let x = Double(image.width) / page.width, y = Double(image.height) / page.height
      guard let part = image.cropping(to: CGRect(x: crop.minX * x, y: crop.minY * y, width: crop.width * x, height: crop.height * y)) else { return nil }
      image = part
    }
    guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: Int(size.width), height: Int(size.height)))
    let out = NSMutableData()
    guard let small = c.makeImage(), let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(d, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
    return CGImageDestinationFinalize(d) ? (out as Data).base64EncodedString() : nil
  }
}
