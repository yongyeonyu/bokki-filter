import SwiftUI
import Testing
import UIKit
@testable import BOKKIFilter

/// A filling picture takes the room it is offered, whatever its own shape.
@MainActor
struct FilledImageTests {
    private static func picture(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test(arguments: [CGSize(width: 1800, height: 600), CGSize(width: 600, height: 1800), CGSize(width: 40, height: 40)])
    func aPictureOfAnyShapeStaysInsideItsRoom(_ size: CGSize) {
        let host = UIHostingController(rootView: FilledImage(image: Self.picture(size)).frame(height: 340))
        let taken = host.sizeThatFits(in: CGSize(width: 402, height: 874))
        #expect(taken.width == 402)
        #expect(taken.height == 340)
    }
}
