import Testing
@testable import BOKKIFilter

/// What VoiceOver hears of the big picture, and the actions that stand in for the hold and the swipe.
struct PictureAccessibilityTests {
    @Test func thePictureSaysWhatItIsAndItsLook() {
        #expect(PictureSurface.pictureLabel(isVideo: false, lookName: nil) == "Photo")
        #expect(PictureSurface.pictureLabel(isVideo: true, lookName: nil) == "Video")
        #expect(PictureSurface.pictureLabel(isVideo: false, lookName: "") == "Photo")
        #expect(PictureSurface.pictureLabel(isVideo: false, lookName: "Seoul") == "Photo, Seoul")
        #expect(PictureSurface.pictureLabel(isVideo: true, lookName: "Tokyo") == "Video, Tokyo")
    }

    @Test func theStepActionsNameWhatTheSwipeTurns() {
        let batch = PictureSurface.stepActionNames(batch: true)
        #expect(batch.next == "Next item")
        #expect(batch.previous == "Previous item")
        let single = PictureSurface.stepActionNames(batch: false)
        #expect(single.next == "Next look")
        #expect(single.previous == "Previous look")
    }
}
