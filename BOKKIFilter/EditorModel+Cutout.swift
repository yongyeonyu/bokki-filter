import CoreImage
import SwiftUI

extension EditorModel {
    /// The cut-out button (PRO, photos only).
    func openCutout() {
        guard requirePro(), photo != nil, video == nil else { return }
        if cutoutCanvas == nil, let size = photo?.preview.extent.size { cutoutCanvas = MaskCanvas(shape: size) }
        if cutout == nil, let image = cutoutCanvas?.image { cutout = Cutout(mask: image) }
        // Each visit starts with taps adding: taking away is asked for, never left over.
        cutoutDesk.pickRemoves = false
        cutoutDesk.lassoRemoves = false
        showsCutout = true
    }

    /// A new picture, or nothing open: the cut-out belonged to the one before.
    func resetCutout() {
        cutout = nil
        lightLayer = .whole
        cutoutCanvas = nil
        cutoutOverlay = nil
        forgetCutoutDrawings()
        samCache = nil
        if cutoutStroking { cutoutStroking = false; dragging = false }
        MaskEdges.brightnessCache.removeAll()
        MagneticLasso.edgeCache.removeAll()
        cutoutLab = nil
        colourMaskCache = nil
        lastColourPick = nil
        cutoutColour = nil
        brushColourOnly = false
        cutoutHistory.clear()
        cutoutHasPixels = false
        showsCutout = false
        cutoutDesk.trace.loop = []
        cutoutDesk.trace.brushAt = nil
        cutoutDesk.pickingColour = false
        cutoutDesk.working = false
    }

    /// A saved project's chosen part: the mask and the looks of its two parts, as they were left.
    func restoreCutout(_ saved: ProjectCutout, mask: CGImage) {
        adoptCutout(cutout(from: saved, mask: mask, lookID: selected))
    }

    /// A saved cut-out as the editor holds one. `lookID` is the look of the photo it belongs to.
    func cutout(from saved: ProjectCutout, mask: CGImage, lookID: String) -> Cutout {
        var restored = Cutout(mask: mask)
        restored.feather = saved.feather
        restored.inside = saved.inside
        restored.outside = saved.outside
        // A layer look deleted since is plain on that layer, not the photo's look in its place (`lacksLook` says so).
        func look(_ id: String?) -> FilterLook? {
            guard let id, id != lookID else { return nil }
            return looks.first { $0.id == id } ?? plainLook
        }
        restored.insideLook = look(saved.insideLookID)
        restored.outsideLook = look(saved.outsideLookID)
        restored.style = saved.style?.sanitized ?? CutoutStyle()
        return restored
    }

    /// Puts a kept cut-out on the open photo, with a canvas the tools can go on painting.
    func adoptCutout(_ kept: Cutout) {
        guard let size = photo?.preview.extent.size, let canvas = MaskCanvas(shape: size) else { return }
        canvas.set(from: kept.mask)
        cutoutCanvas = canvas
        cutoutHistory.clear()
        forgetCutoutDrawings()
        cutout = kept
        commitCutout()
    }

    /// What was drawn from the mask. A mask of another photo can carry the same revision and Blend width, so these never
    /// outlive their cut-out.
    private func forgetCutoutDrawings() {
        blendOverlayCache = nil
        blendBandCache = nil
        layerCoverageCache = nil
        layerEdgeCache = nil
    }

    func clearCutout() {
        guard cutoutHasPixels else { return }
        recordCutoutStep()
        cutoutCanvas?.clear()
        commitCutout()
    }

    /// The brush. `from` and `to` are 0...1 across the picture, top left first. A stroke is one undo step: call
    /// `beginCutoutStroke` when the finger goes down.
    func paintCutout(from: CGPoint, to: CGPoint, radius: Double, erase: Bool) {
        // With "Picked colour" the brush and the eraser touch only that colour; with no mask yet (still being made) nothing.
        if brushColourOnly, cutoutColour != nil {
            guard let region = colourMask() else { return }
            cutoutCanvas?.stroke(from: from, to: to, radius: radius, erase: erase, within: region)
        } else {
            cutoutCanvas?.stroke(from: from, to: to, radius: radius, erase: erase)
        }
        // A plain brush stroke always leaves something chosen; an eraser or a colour-only brush may not, so those wait for the end.
        commitCutout(painting: true, surelyChosen: !erase && !(brushColourOnly && cutoutColour != nil))
    }

    // MARK: Colour

    /// The photo in Lab at the canvas's size (made off the main actor the first time).
    func cutoutColours() async -> ColourRange.Lab? {
        guard let photo, let canvas = cutoutCanvas else { return nil }
        let key = ObjectIdentifier(photo.source)
        if let cached = cutoutLab, cached.key == key, cached.lab.width == canvas.width, cached.lab.height == canvas.height { return cached.lab }
        let image = photo.preview, size = (canvas.width, canvas.height)
        let lab = await Task.detached(priority: .userInitiated) { () -> ColourRange.Lab? in
            guard let rgba = MaskEdges.rgba(of: image, width: size.0, height: size.1) else { return nil }
            return ColourRange.Lab(rgba: rgba, width: size.0, height: size.1)
        }.value
        guard let lab, self.photo?.source === photo.source else { return nil }
        cutoutLab = (key, lab)
        return lab
    }

    /// The picked colour within Range, as a mask of the canvas's size (nil before the photo's colours are ready).
    func colourMask() -> CGImage? {
        guard let colour = cutoutColour, let lab = cutoutLab?.lab else { return nil }
        if let cache = colourMaskCache, cache.colour == colour, cache.range == colourRange { return cache.image }
        guard let image = ColourRange.image(lab.mask(colour: colour, range: colourRange), width: lab.width, height: lab.height) else { return nil }
        colourMaskCache = (colour, colourRange, image)
        return image
    }

    /// Takes the colour at `point` for the brush (nothing is chosen yet).
    func pickCutoutColour(at point: CGPoint) async {
        guard let lab = await cutoutColours() else { return }
        cutoutColour = lab.sample(at: point)
        brushColourOnly = true
    }

    /// The Colour tool: everything of the colour at `point` (within Range) joins the choice. One undo step.
    func selectColour(at point: CGPoint) async {
        guard let canvas = cutoutCanvas else { return }
        let lab = await cutoutColours()
        // Another picture or a reset meanwhile: this tap is not wanted any more.
        guard canvas === cutoutCanvas, !Task.isCancelled else { return }
        guard let lab else {
            message = Self.colourNotReadText
            return
        }
        cutoutColour = lab.sample(at: point)
        guard let region = colourMask(), let before = canvas.image else {
            message = Self.colourNotReadText
            return
        }
        recordCutoutStep()
        canvas.add(from: region)
        lastColourPick = before
        commitCutout()
    }

    /// Range moved after a colour was chosen: that choice is made again with the new range, in place (still one undo step).
    func redoColourRange() {
        guard let before = lastColourPick, let canvas = cutoutCanvas, let region = colourMask() else { return }
        canvas.set(from: before)
        canvas.add(from: region)
        commitCutout()
    }

    /// While a finger paints, the picture is drawn at the dragged-slider size and the chosen share is not counted on every
    /// move (a pass over the whole mask); both are done properly when the stroke ends (`endCutoutStroke`).
    func beginCutoutStroke() {
        recordCutoutStep()
        cutoutStroking = true
        dragging = true
    }

    func endCutoutStroke() {
        guard cutoutStroking else { return }
        cutoutStroking = false
        dragging = false
        commitCutout()
    }

    /// The stroke became a pinch (a second finger came down): it is taken back and leaves no undo step.
    func cancelCutoutStroke() {
        if cutoutStroking { cutoutStroking = false; dragging = false }
        guard let before = cutoutHistory.drop() else { return }
        cutoutCanvas?.set(from: before)
        commitCutout()
    }

    func undoCutout() {
        lastColourPick = nil
        guard let canvas = cutoutCanvas, let now = canvas.image, let before = cutoutHistory.undo(from: now) else { return }
        canvas.set(from: before)
        commitCutout()
    }

    func redoCutout() {
        lastColourPick = nil
        guard let canvas = cutoutCanvas, let now = canvas.image, let after = cutoutHistory.redo(from: now) else { return }
        canvas.set(from: after)
        commitCutout()
    }

    private func recordCutoutStep() {
        if let now = cutoutCanvas?.image { cutoutHistory.record(now) }
        lastColourPick = nil
    }

    /// The lasso: a loop drawn round a thing (0...1, top left first). MobileSAM finds the thing in the loop's box and its outline
    /// is kept inside the loop (with a little room, so an edge the line just touches stays whole). When the model is missing or
    /// finds next to nothing in the loop, the loop itself is the choice. Either way the edge is then fitted to the photo.
    func selectInLoop(_ drawn: [CGPoint]) async {
        guard let photo, let canvas = cutoutCanvas, drawn.count >= 3 else { return }
        // Magnetic: the line is pulled onto the photo's edges and is the choice as it is (no model in between).
        if magneticLasso {
            let image = photo.preview, sensitivity = lassoSensitivity
            let snapped = await Task.detached(priority: .userInitiated) { MagneticLasso.snap(drawn, in: image, sensitivity: sensitivity) }.value
            guard self.photo?.source === photo.source, canvas === cutoutCanvas, let tight = canvas.blank() else { return }
            tight.fill(loop: snapped, grow: 0)
            guard tight.coverage > 0.0005, let result = tight.image else {
                message = Self.nothingSelectedText
                return
            }
            takeLoop(result, into: canvas)
            return
        }
        let loop = drawn
        let xs = loop.map(\.x), ys = loop.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
        let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard box.width > 0.01 || box.height > 0.01 else { return }
        let image = photo.preview
        let key = ObjectIdentifier(photo.source)
        let cached = samCache?.key == key ? samCache?.embedding : nil
        let size = (canvas.width, canvas.height)
        let attempt: (found: CGImage?, embedding: MobileSAM.Embedding?) = await Task.detached(priority: .userInitiated) {
            guard MobileSAM.isAvailable, let embedding = try? cached ?? MobileSAM.shared.embed(image) else { return (nil, nil) }
            // A mask of next to nothing or of nearly everything is no answer: the drawn loop is the choice instead.
            guard let coarse = Self.usableModelMask(try? MobileSAM.shared.mask(for: MobileSAM.Prompt(box: box), in: embedding)) else {
                return (nil, embedding)
            }
            return (MaskEdges.refine(coarse, guide: image, width: size.0, height: size.1) ?? coarse, embedding)
        }.value
        if let embedding = attempt.embedding { samCache = (key, embedding) }
        guard self.photo?.source === photo.source, canvas === cutoutCanvas,
              let region = canvas.blank(), let inside = canvas.blank() else { return }
        region.fill(loop: loop, grow: 0.015)
        guard let regionMask = region.image else { return }
        if let found = attempt.found { inside.add(from: found, within: regionMask) }
        guard let tight = canvas.blank() else { return }
        tight.fill(loop: loop, grow: 0)
        let chosen = Self.lassoChoice(found: inside.coverage, loop: tight.coverage) == .found ? inside : tight
        guard let result = chosen.image else { return }
        takeLoop(result, into: canvas)
    }

    /// What a drawn loop chose joins the cut-out, or with Lasso on Remove leaves it (대표 2026-12-01). Taking away nothing is
    /// said and leaves no step.
    private func takeLoop(_ result: CGImage, into canvas: MaskCanvas) {
        guard cutoutDesk.lassoRemoves else {
            recordCutoutStep()
            canvas.add(from: result)
            commitCutout()
            return
        }
        guard let before = canvas.image else { return }
        let share = canvas.coverage
        canvas.subtract(from: result)
        guard Self.removedSomething(before: share, after: canvas.coverage) else {
            canvas.set(from: before)
            message = Self.nothingToRemoveText
            return
        }
        cutoutHistory.record(before)
        lastColourPick = nil
        commitCutout()
    }

    /// The model's mask, unless `isEmptyMask` finds it no answer.
    nonisolated static func usableModelMask(_ mask: CGImage?) -> CGImage? {
        guard let mask, !isEmptyMask(mask) else { return nil }
        return mask
    }

    nonisolated static let nothingSelectedText = "Nothing was selected. Try drawing around the subject again."
    nonisolated static let colourNotReadText = "That colour could not be selected. Try again, or paint the part with the brush."

    enum LassoChoice: Equatable { case found, loop }

    /// What the lasso keeps: the thing the model found, unless it is a small speck of the loop (under a tenth of it).
    nonisolated static func lassoChoice(found: Double, loop: Double) -> LassoChoice {
        loop > 0 && found >= loop * 0.1 ? .found : .loop
    }

    /// A mask that is no answer: next to nothing in it is chosen, or next to everything. A broken model output (logits all
    /// around −3) is a faint wash over the whole picture with no pixel past half; one that is on everywhere chose no thing.
    /// Measured as the share of pixels at least half on, at no more than 256 px on the long side.
    nonisolated static func isEmptyMask(_ mask: CGImage) -> Bool {
        let scale = min(1, 256 / Double(max(mask.width, mask.height, 1)))
        let width = max(1, Int(Double(mask.width) * scale)), height = max(1, Int(Double(mask.height) * scale))
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .low
            context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return true }
        return isUnusableShare(Double(bytes.reduce(0) { $0 + ($1 >= 128 ? 1 : 0) }) / Double(bytes.count))
    }

    /// The share of the picture a mask chooses, as `isEmptyMask` judges it: below the share that counts as a choice at all
    /// (`cutoutHasPixels`), or above 99.5 %.
    nonisolated static func isUnusableShare(_ share: Double) -> Bool {
        !share.isFinite || share <= 0.0005 || share > 0.995
    }

    nonisolated static let nothingToRemoveText = "Nothing chosen was found there. Take it away with Erase."

    /// Whether taking a thing away changed the choice enough to be a step of its own.
    nonisolated static func removedSomething(before: Double, after: Double) -> Bool { before - after > 0.0005 }

    /// Everything that stands out, or the one thing under `tap`, joins the cut-out (with no tap the cut-out is replaced).
    /// With Pick on Remove the tapped thing leaves the cut-out instead.
    func selectSubject(at tap: CGPoint? = nil) async {
        guard let photo, let canvas = cutoutCanvas else { return }
        let image = photo.preview
        // A tap goes to MobileSAM (one thing, picked well); with no tap, or if it cannot run, Apple's subject finder answers.
        let key = ObjectIdentifier(photo.source)
        let cached = samCache?.key == key ? samCache?.embedding : nil
        let size = (canvas.width, canvas.height)
        let sensitivity = pickSensitivity
        let removing = tap != nil && cutoutDesk.pickRemoves
        let attempt: (found: CGImage?, embedding: MobileSAM.Embedding?) = await Task.detached(priority: .userInitiated) {
            if let tap, MobileSAM.isAvailable {
                do {
                    let embedding = try cached ?? MobileSAM.shared.embed(image)
                    let coarse = try MobileSAM.shared.mask(at: tap, in: embedding, sensitivity: sensitivity)
                    // An empty answer is the model failing, not "nothing there": Apple's subject finder answers instead.
                    guard !Self.isEmptyMask(coarse) else { return (try? VisionCutout.subject(in: image, tap: tap, onlyTapped: removing), embedding) }
                    // The model's outline is a quarter of its square: the photo's own edges place it exactly.
                    return (MaskEdges.refine(coarse, guide: image, width: size.0, height: size.1) ?? coarse, embedding)
                } catch {
                    return (try? VisionCutout.subject(in: image, tap: tap, onlyTapped: removing), nil)
                }
            }
            if tap == nil {
                // Subject: Apple's finder first; when it finds nothing (or cannot run), MobileSAM is shown the most eye-catching
                // part of the photo, so the button always chooses something (대표 2026-12-01).
                if let found = try? VisionCutout.subject(in: image) { return (found, nil) }
                guard MobileSAM.isAvailable, let embedding = try? cached ?? MobileSAM.shared.embed(image) else { return (nil, nil) }
                let box = VisionCutout.salientBox(in: image) ?? VisionCutout.middleBox
                guard let coarse = Self.usableModelMask(try? MobileSAM.shared.mask(for: MobileSAM.Prompt(box: box), in: embedding)) else {
                    return (nil, embedding)
                }
                return (MaskEdges.refine(coarse, guide: image, width: size.0, height: size.1) ?? coarse, embedding)
            }
            return (try? VisionCutout.subject(in: image, tap: tap, onlyTapped: removing), nil)
        }.value
        if let embedding = attempt.embedding { samCache = (key, embedding) }
        let found = attempt.found
        guard self.photo?.source === photo.source, canvas === cutoutCanvas else { return }
        guard let found else {
            message = removing ? Self.nothingToRemoveText : "No subject was found. Paint the part you want with the brush."
            return
        }
        if removing {
            guard let before = canvas.image else { return }
            let share = canvas.coverage
            canvas.subtract(from: found)
            guard Self.removedSomething(before: share, after: canvas.coverage) else {
                canvas.set(from: before)
                message = Self.nothingToRemoveText
                return
            }
            cutoutHistory.record(before)
            lastColourPick = nil
            commitCutout()
            return
        }
        recordCutoutStep()
        if tap == nil { canvas.set(from: found) } else { canvas.add(from: found) }
        commitCutout()
    }

    func setBlend(_ width: Double) {
        guard var current = cutout else { return }
        current.feather = width
        cutout = current
    }

    func setInside(_ strength: Double) {
        guard var current = cutout else { return }
        current.inside = strength
        cutout = current
    }

    enum CutoutPart: String, Identifiable { case inside, outside; var id: String { rawValue } }

    /// The look a part has: its own, or the one chosen for the whole picture.
    func cutoutLook(_ part: CutoutPart) -> FilterLook? {
        (part == .inside ? cutout?.insideLook : cutout?.outsideLook) ?? selectedLook
    }

    /// Gives one layer its own look; the whole picture's look (the list, the name and a saved project show it) stays. A layer
    /// that took none of the look is given all of it, so the choice shows.
    func setCutoutLook(_ part: CutoutPart, to look: FilterLook) {
        guard var current = cutout else { return }
        let own = look.id == selected ? nil : look
        switch part {
        case .inside:
            current.insideLook = own
            if current.inside <= 0, look.id != plainLook.id { current.inside = 1 }
        case .outside:
            current.outsideLook = own
            if current.outside <= 0, look.id != plainLook.id { current.outside = 1 }
        }
        cutout = current
    }

    /// The backdrop and the outline of the cut-out (nothing to change without one).
    var cutoutStyle: CutoutStyle {
        get { cutout?.style ?? CutoutStyle() }
        set { cutout?.style = newValue.sanitized }
    }

    /// Reset in the Cutout tab: the backdrop belongs to the Background layer, the outline to the Selected one, both to Whole.
    func resetCutoutStyle() {
        var style = cutoutStyle
        if shownLightLayer != .selected { style.backdrop = Backdrop() }
        if shownLightLayer != .background { style.outline = CutoutOutline() }
        cutoutStyle = style
    }

    var shownCutoutStyleIsEmpty: Bool {
        let style = cutoutStyle
        return (shownLightLayer == .selected || style.backdrop == Backdrop())
            && (shownLightLayer == .background || style.outline == CutoutOutline())
    }

    /// The look of the picked layer: the one the list marks and the name shows.
    var shownLook: FilterLook? { shownLightLayer.part.map { cutoutLook($0) } ?? selectedLook }

    /// Its id for the look list (the ring, VoiceOver's "selected" and the scroll), the chosen look's while that one is unread.
    var shownLookID: String { shownLook?.id ?? selected }

    /// A layer's strength on the 1…10 scale of the slider under the picture.
    var insideStrength: Double {
        get { Self.sliderStrength(cutout?.inside ?? 1) }
        set { setInside(min(max(newValue, 1), 10) / 10) }
    }

    var outsideStrength: Double {
        get { Self.sliderStrength(cutout?.outside ?? 1) }
        set { setOutside(min(max(newValue, 1), 10) / 10) }
    }

    nonisolated static func sliderStrength(_ share: Double) -> Double { min(max((share * 10).rounded(), 1), 10) }

    func setOutside(_ strength: Double) {
        guard var current = cutout else { return }
        current.outside = strength
        cutout = current
    }

    /// The mask has changed: the picture and the red overlay follow. An empty mask is no cut-out at all, so the whole
    /// picture takes the look again.
    /// `painting`: a move of the brush or eraser. Within a stroke those leave the chosen share to the stroke's end; every
    /// other change counts it at once.
    private func commitCutout(painting: Bool = false, surelyChosen: Bool = false) {
        guard let canvas = cutoutCanvas, let image = canvas.image else { return }
        var next = cutout ?? Cutout(mask: image)
        next.mask = image
        next.revision += 1
        if !(painting && cutoutStroking) {
            cutoutHasPixels = canvas.coverage > 0.0005
        } else if surelyChosen {
            cutoutHasPixels = true
        }
        cutout = next
        cutoutOverlay = Self.overlay(of: image)
    }

    /// The red wash with the join as wide and as soft as Blend width makes it, so the setting shows on the picture.
    func blendOverlay() -> UIImage? {
        guard let canvas = cutoutCanvas, let current = cutout else { return cutoutOverlay }
        // Blend width moves in small steps here: each drawing is a blur and a read back on the main actor, and a dragged
        // slider asks for one on every tick. 0.0025 of the short side is under a pixel on the sheet's picture.
        let feather = Self.previewFeather(current.feather)
        guard feather > 0 else { return cutoutOverlay }
        // While a finger paints, the plain wash follows the brush; the blurred one is made once, when the finger lifts.
        guard !cutoutStroking else { return cutoutOverlay }
        if let cache = blendOverlayCache, cache.revision == current.revision, cache.feather == feather { return cache.image }
        let image = canvas.image.flatMap { Self.overlay(of: $0, feather: feather) }
        blendOverlayCache = (current.revision, feather, image)
        return image
    }

    nonisolated static func previewFeather(_ feather: Double) -> Double {
        guard feather.isFinite else { return 0 }
        return (feather / 0.0025).rounded() * 0.0025
    }

    private nonisolated static let overlayContext = CIContext(options: [.cacheIntermediates: false])

    /// The join Blend width makes, as a white band over the wash: brightest where the two sides meet half and half, fading
    /// out where one side takes over, as wide as the setting. Nil while Blend width is off.
    func blendBand() -> UIImage? {
        guard let canvas = cutoutCanvas, let current = cutout else { return nil }
        let feather = Self.previewFeather(current.feather)
        guard feather > 0 else { return nil }
        // While a finger paints, the last band stays; the new one is made when the finger lifts.
        if cutoutStroking { return blendBandCache?.image }
        if let cache = blendBandCache, cache.revision == current.revision, cache.feather == feather { return cache.image }
        let image = canvas.image.flatMap { Self.band(of: $0, feather: feather) }
        blendBandCache = (current.revision, feather, image)
        return image
    }

    nonisolated static func band(of mask: CGImage, feather: Double) -> UIImage? {
        let input = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
        let thin = max(1.5, Double(max(mask.width, mask.height)) / 300)
        let sigma = max(Cutout.clamped(feather, Cutout.featherRange, 0) * Double(min(mask.width, mask.height)), thin * 0.75)
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent)
        // a·(1 − a): 0 on either side, highest (¼) in the middle of the join.
        let band = soft.applyingFilter("CIColorInvert").applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: soft])
        let drawn = band.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 3.4, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
        return overlayContext.createCGImage(drawn, from: input.extent).map { UIImage(cgImage: $0) }
    }

    /// The mask as a red wash, for showing where it is. `feather` softens it the way `Cutout` joins the two parts on the
    /// picture (a share of the shorter side).
    nonisolated static func overlay(of mask: CGImage, feather: Double = 0) -> UIImage? {
        var input = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
        let sigma = Cutout.clamped(feather, Cutout.featherRange, 0) * Double(min(mask.width, mask.height))
        if sigma > 0.5 { input = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent) }
        let red = input.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0.45, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0.95, y: 0.15, z: 0.25, w: 0),
        ])
        return overlayContext.createCGImage(red, from: input.extent).map { UIImage(cgImage: $0) }
    }
}
