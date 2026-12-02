import Foundation
import Testing
@testable import BOKKIFilter

/// The on-device check before a photo goes to the Filter Market: what stops an upload and what lets it through unchecked.
struct SensitivePhotoCheckTests {
    @Test func anySensitivePhotoStopsThemAll() {
        #expect(SensitivePhotoCheck.verdict(policyEnabled: true, results: [false, true]) == .sensitive)
        #expect(SensitivePhotoCheck.verdict(policyEnabled: true, results: [true, nil]) == .sensitive)
    }

    @Test func onlyEveryPhotoCheckedIsClear() {
        #expect(SensitivePhotoCheck.verdict(policyEnabled: true, results: [false, false]) == .clear)
        #expect(SensitivePhotoCheck.verdict(policyEnabled: true, results: [false, nil]) == .unchecked)
        #expect(SensitivePhotoCheck.verdict(policyEnabled: true, results: []) == .unchecked)
    }

    @Test func withThePolicyOffNothingIsChecked() {
        #expect(SensitivePhotoCheck.verdict(policyEnabled: false, results: [true]) == .unchecked)
    }

    @Test func aPhotoThatCantBeCheckedDoesNotStopTheUpload() async {
        // On the simulator (and before the App ID has the capability) the policy is off or the analysis fails: unchecked.
        #expect(await SensitivePhotoCheck.check([Data([0, 1, 2])]) != .sensitive)
    }

    @Test func theMessageSaysWhatToDo() {
        #expect(SensitivePhotoCheck.message.contains("Choose another"))
    }
}
