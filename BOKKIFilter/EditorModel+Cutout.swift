import CoreImage
import SwiftUI

extension EditorModel {
    /// The cut-out button (PRO, photos only).
    func openCutout() {
        guard requirePro(), photo != nil, video == nil else { return }
        if cutoutCanvas == nil, let size = photo?.preview.extent.size { cutoutCanvas = MaskCanvas(shape: size) }
        if cutout == nil, let image = cutoutCanvas?.image { cutout = Cutout(mask: image) }
        showsCutout = true
    }

    /// A new picture, or nothing open: the cut-out belonged to the one before.
    func resetCutout() {
        cutout = nil
        cutoutCanvas = nil
        cutoutOverlay = nil
        samCache = nil
        cutoutHasPixels = false
        showsCutout = false
    }

    func clearCutout() {
        cutoutCanvas?.clear()
        commitCutout()
    }

    /// The brush. `from` and `to` are 0...1 across the picture, top left first.
    func paintCutout(from: CGPoint, to: CGPoint, radius: Double, erase: Bool) {
        cutoutCanvas?.stroke(from: from, to: to, radius: radius, erase: erase)
        commitCutout()
    }

    /// Everything that stands out, or the one thing under `tap`, joins the cut-out (with no tap the cut-out is replaced).
    func selectSubject(at tap: CGPoint? = nil) async {
        guard let photo, let canvas = cutoutCanvas else { return }
        let image = photo.preview
        // A tap goes to MobileSAM (one thing, picked well); with no tap, or if it cannot run, Apple's subject finder answers.
        let key = ObjectIdentifier(photo.source)
        let cached = samCache?.key == key ? samCache?.embedding : nil
        let attempt: (found: CGImage?, embedding: MobileSAM.Embedding?) = await Task.detached(priority: .userInitiated) {
            if let tap, MobileSAM.isAvailable {
                do {
                    let embedding = try cached ?? MobileSAM.shared.embed(image)
                    return (try MobileSAM.shared.mask(at: tap, in: embedding), embedding)
                } catch {
                    return (try? VisionCutout.subject(in: image, tap: tap), nil)
                }
            }
            return (try? VisionCutout.subject(in: image, tap: tap), nil)
        }.value
        if let embedding = attempt.embedding { samCache = (key, embedding) }
        let found = attempt.found
        guard self.photo?.source === photo.source, canvas === cutoutCanvas else { return }
        guard let found else {
            message = "No subject was found. Paint the part you want with the brush."
            return
        }
        if tap == nil { canvas.set(from: found) } else { canvas.add(from: found) }
        commitCutout()
    }

    func setBlend(_ width: Double) {
        guard var current = cutout else { return }
        current.feather = width
        cutout = current
    }

    func setOutside(_ strength: Double) {
        guard var current = cutout else { return }
        current.outside = strength
        cutout = current
    }

    /// The mask has changed: the picture and the red overlay follow. An empty mask is no cut-out at all, so the whole
    /// picture takes the look again.
    private func commitCutout() {
        guard let canvas = cutoutCanvas, let image = canvas.image else { return }
        var next = cutout ?? Cutout(mask: image)
        next.mask = image
        next.revision += 1
        cutoutHasPixels = canvas.coverage > 0.0005
        cutout = next
        cutoutOverlay = Self.overlay(of: image)
    }

    /// The mask as a red wash, for showing where it is.
    static func overlay(of mask: CGImage) -> UIImage? {
        let red = CIImage(cgImage: mask, options: [.colorSpace: NSNull()]).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0.45, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0.95, y: 0.15, z: 0.25, w: 0),
        ])
        return CIContext().createCGImage(red, from: red.extent).map { UIImage(cgImage: $0) }
    }
}
