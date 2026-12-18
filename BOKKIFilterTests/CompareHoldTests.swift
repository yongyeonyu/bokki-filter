import CameraLUTRender
import Foundation
import SwiftUI
import Testing
@testable import BOKKIFilter

/// Holding the picture shows it as it came; nothing under the picture may change size, or the picture's frame jumps.
@MainActor
struct CompareHoldTests {
    @Test func switchingFromOriginalKeepsTheControlHeight() throws {
        let model = EditorModel(defaults: try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)")))
        model.looks = FilterEngine.loadLooks()
        model.facts = "4032 × 3024"
        for width: CGFloat in [280, 362, 600] {
            for type in [DynamicTypeSize.large, .xxLarge] {
                var heights: [CGFloat] = []
                for id in ["original", "shotguide-summer_platform", "shotguide-golden_years_film", "original"] {
                    model.selected = id
                    #expect(model.selectedLook?.id == id)
                    let sign = LookSign(model: model).frame(width: width).dynamicTypeSize(type)
                    let host = UIHostingController(rootView: sign)
                    heights.append(host.sizeThatFits(in: CGSize(width: width, height: 1200)).height)
                }
                #expect(Set(heights).count == 1, "\(width) \(type) \(heights)")
            }
        }
    }

    @Test func theSignKeepsItsSizeWhileThePictureIsHeld() throws {
        let model = EditorModel(defaults: try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)")))
        let look = FilterLook(id: "shotguide-prague_film", name: "Prague", group: "Cinematic", cube: nil)
        model.looks = [look]
        model.selected = look.id
        func size() -> CGSize {
            let host = UIHostingController(rootView: LookSign(model: model).frame(width: 362))
            return host.sizeThatFits(in: CGSize(width: 362, height: 1000))
        }
        let shown = size()
        model.comparing = true
        let held = size()
        #expect(shown == held, "\(shown) vs \(held)")
        #expect(shown.height > 0)
    }
}
