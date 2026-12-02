import CoreGraphics
import Foundation
import ImageIO
import SensitiveContentAnalysis

/// The on-device nudity check a photo passes before it goes to the Filter Market (a look's two preview photos, a profile
/// photo; App Review Guideline 1.2). Apple's `SensitiveContentAnalysis` runs only on the device and only when the person
/// has Sensitive Content Warning (or Communication Safety) turned on; otherwise, and before the App ID has the capability,
/// nothing is checked and the server's reports and hiding stay the safeguard.
enum SensitivePhotoCheck {
    enum Verdict: Equatable { case clear, sensitive, unchecked }

    nonisolated static let message = "This photo can't go on the Filter Market. Choose another one."

    /// One verdict for several photos: any sensitive one stops them all; a photo that could not be checked (the policy is
    /// off, or the analysis failed) leaves the rest unchecked rather than clear.
    nonisolated static func verdict(policyEnabled: Bool, results: [Bool?]) -> Verdict {
        guard policyEnabled else { return .unchecked }
        if results.contains(true) { return .sensitive }
        return results.contains(where: { $0 == nil }) || results.isEmpty ? .unchecked : .clear
    }

    /// Checks encoded photos (JPEG) on the device.
    static func check(_ photos: [Data]) async -> Verdict {
        let analyzer = SCSensitivityAnalyzer()
        guard analyzer.analysisPolicy != .disabled else { return verdict(policyEnabled: false, results: []) }
        var results: [Bool?] = []
        for data in photos {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { results.append(nil); continue }
            results.append(try? await analyzer.analyzeImage(image).isSensitive)
        }
        return verdict(policyEnabled: true, results: results)
    }
}
