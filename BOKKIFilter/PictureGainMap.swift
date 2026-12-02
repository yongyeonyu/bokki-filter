import CameraLUTRender
import CoreGraphics
import Foundation
import ImageIO

extension PictureGeometry {
    /// The HDR gain map (already upright) framed like the picture: every pixel of the new map takes the nearest pixel of the old
    /// one where `sourcePoint` says it came from, so the map stays at its own resolution and lines up with the framed picture.
    /// `source` is the upright picture's size. Nil when the map cannot be read; the save then leaves it out.
    func framedGainMap(_ map: CameraLUTAuxiliaryImage, source: CGSize) -> CameraLUTAuxiliaryImage? {
        guard !isIdentity else { return map }
        let info = map.info as NSDictionary
        guard let data = info[kCGImageAuxiliaryDataInfoData as String] as? Data,
              let description = info[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String: Any],
              let width = description["Width"] as? Int, let height = description["Height"] as? Int,
              let bytesPerRow = description["BytesPerRow"] as? Int, width > 0, height > 0, bytesPerRow >= width,
              data.count >= bytesPerRow * height, source.width > 0, source.height > 0,
              let pixel = FilterEngine.bytesPerPixel(pixelFormat: (description["PixelFormat"] as? NSNumber)?.intValue, width: width,
                                                     bytesPerRow: bytesPerRow), pixel * width <= bytesPerRow else { return nil }
        let output = outputSize(source)
        // The map keeps its share of the picture's resolution.
        let kx = Double(width) / Double(source.width), ky = Double(height) / Double(source.height)
        let outWidth = max(1, Int((Double(output.width) * (turns % 2 == 1 ? ky : kx)).rounded()))
        let outHeight = max(1, Int((Double(output.height) * (turns % 2 == 1 ? kx : ky)).rounded()))
        var out = Data(count: outWidth * outHeight * pixel)
        data.withUnsafeBytes { (old: UnsafeRawBufferPointer) in
            out.withUnsafeMutableBytes { (new: UnsafeMutableRawBufferPointer) in
                for y in 0..<outHeight {
                    for x in 0..<outWidth {
                        let p = sourcePoint(CGPoint(x: (Double(x) + 0.5) / Double(outWidth), y: (Double(y) + 0.5) / Double(outHeight)),
                                            source: source)
                        let sx = min(max(Int(p.x * Double(width)), 0), width - 1)
                        let sy = min(max(Int(p.y * Double(height)), 0), height - 1)
                        let from = sy * bytesPerRow + sx * pixel, to = (y * outWidth + x) * pixel
                        for b in 0..<pixel { new[to + b] = old[from + b] }
                    }
                }
            }
        }
        var newDescription = description
        newDescription["Width"] = outWidth
        newDescription["Height"] = outHeight
        newDescription["BytesPerRow"] = outWidth * pixel
        var newInfo = info as? [String: Any] ?? [:]
        newInfo[kCGImageAuxiliaryDataInfoData as String] = out
        newInfo[kCGImageAuxiliaryDataInfoDataDescription as String] = newDescription
        return CameraLUTAuxiliaryImage(type: map.type, info: newInfo as CFDictionary)
    }
}
