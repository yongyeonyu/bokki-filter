import SwiftUI

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// Files on their way to the share sheet. `temporary` ones are deleted when it closes, and `note` is shown then.
/// The sheet itself is presented from UIKit by `Presenter.share`, as a popover at the save button on an iPad.
struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
    var temporary = false
    var note: String?
}
