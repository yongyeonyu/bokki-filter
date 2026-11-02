import CameraLUTCore
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import UIKit

/// A look the app offers: a shared preset, or the untouched picture when `cube` is nil.
struct FilterLook: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let group: String?
    let cube: CubeLUT?

    static func == (a: FilterLook, b: FilterLook) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The photo being edited: what the shared engine needs, kept off the main thread.
actor FilterEngine {
    struct Photo: Sendable {
        let source: CIImage
        let preview: CIImage
        let thumbnail: CIImage
        let faces: [CGRect]
        let previewColors: CameraLUTFaceColors?
        let isHEIF: Bool
    }

    private let renderer = CameraLUTRenderer()
    private let readback = CIContext(options: [.cacheIntermediates: false])
    private var prepared: [String: CameraPreparedLUTCube] = [:]

    /// The shared cities, without the identity and Custom entries, with "Original" first.
    static func loadLooks() -> [FilterLook] {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("LUTs", isDirectory: true),
              let cubes = try? CameraLUTPresets.load(cubesIn: directory) else { return [] }
        let cities = cubes.compactMap { cube -> FilterLook? in
            guard let group = CameraLUTPresets.group(forIdentifier: cube.descriptor.identifier) else { return nil }
            return FilterLook(id: cube.descriptor.identifier, name: cube.descriptor.name, group: group, cube: cube)
        }
        return [FilterLook(id: "original", name: "Original", group: nil, cube: nil)] + cities
    }

    func warmUp() {
        CameraLUTRecipe.warmUpKernels()
    }

    func load(_ data: Data) -> Photo? {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        func scaled(_ side: CGFloat) -> CIImage {
            let k = min(1, side / max(source.extent.width, source.extent.height))
            return source.transformed(by: CGAffineTransform(scaleX: k, y: k))
        }
        let preview = scaled(1800)
        let faces = CameraFaceRegionDetector.detect(in: preview)
        let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceGetType($0) } as String?
        return Photo(source: source, preview: preview, thumbnail: scaled(240), faces: faces,
                     previewColors: CameraFaceRegionDetector.colors(in: preview, faces: faces),
                     isHEIF: type == "public.heic")
    }

    private func graded(_ image: CIImage, look: FilterLook, photo: Photo, intensity: Double, usesFaces: Bool = true,
                        includesFinish: Bool = true) throws -> CIImage {
        guard let cube = look.cube else { return image }
        let preparedCube: CameraPreparedLUTCube
        if let known = prepared[look.id] {
            preparedCube = known
        } else {
            preparedCube = try renderer.prepare(cube)
            prepared[look.id] = preparedCube
        }
        return try renderer.filteredImage(image, lut: cube, intensity: intensity, preparedCube: preparedCube, canvas: image.extent,
                                          faces: usesFaces ? photo.faces : [], faceColors: usesFaces ? photo.previewColors : nil,
                                          includesFinish: includesFinish)
    }

    func preview(_ photo: Photo, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true) -> UIImage? {
        render(photo.preview, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces)
    }

    func thumbnail(_ photo: Photo, look: FilterLook) -> UIImage? {
        render(photo.thumbnail, look: look, photo: photo, intensity: 1)
    }

    /// The graphs for one look at one strength.
    func scopes(_ photo: Photo, look: FilterLook, intensity: Double, usesFaces: Bool = true) -> LookScopes {
        var scopes = LookScopes()
        if let image = try? graded(photo.thumbnail, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces),
           let pixels = LookScopes.pixels(image.cropped(to: photo.thumbnail.extent), context: readback),
           let plain = LookScopes.pixels(photo.thumbnail, context: readback) {
            scopes.measure(bytes: pixels.bytes, plain: plain.bytes)
        }
        // The look alone, on known colours: no faces, no position-dependent finish.
        func throughLook(_ colors: [SIMD3<Float>]) -> CIImage? {
            LookScopes.strip(colors).flatMap { try? graded($0, look: look, photo: photo, intensity: intensity, usesFaces: false, includesFinish: false) }
        }
        if let image = throughLook(LookScopes.greyRamp), let ramp = LookScopes.pixels(image, context: readback) {
            scopes.curves = (0..<3).map { channel in
                stride(from: channel, to: ramp.bytes.count, by: 4).map { Float(ramp.bytes[$0]) / 255 }
            }
        }
        scopes.spectrumBefore = LookScopes.strip(LookScopes.hueRamp).flatMap(stripImage)
        scopes.spectrumAfter = throughLook(LookScopes.hueRamp).flatMap(stripImage)
        return scopes
    }

    private func stripImage(_ image: CIImage) -> UIImage? {
        readback.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)).map { UIImage(cgImage: $0) }
    }

    private func render(_ image: CIImage, look: FilterLook, photo: Photo, intensity: Double, usesFaces: Bool = true) -> UIImage? {
        guard let output = try? graded(image, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces),
              let cgImage = try? renderer.createCGImage(output.cropped(to: image.extent)) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// The full-resolution file to share, at full quality, keeping the photo's metadata.
    func export(_ photo: Photo, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true) throws -> URL {
        var properties = photo.source.properties
        properties[kCGImagePropertyOrientation as String] = 1
        let output = try graded(photo.source, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces)
            .cropped(to: photo.source.extent)
            .settingProperties(properties)
        let data = try renderer.heifRepresentation(of: output)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-\(look.name).heic")
        try data.write(to: url, options: .atomic)
        return url
    }
}
