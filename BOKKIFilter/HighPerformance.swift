import CameraLUTRender
import Foundation

/// The phones that compute the high-performance looks (Athens, Edinburgh, London, Marseille, Seville: formulas with no table)
/// pixel by pixel. The same phones as BOKKI CAM's `DeviceFeatureTable.gradesFormulaPerPixel` (iPhone 18 Pro and Pro Max):
/// on them the looks are listed, everywhere else they stay market-only bases (대표 2026-12-01).
enum HighPerformance {
    static let models: Set<String> = ["iPhone19,2", "iPhone19,3", "iPhone19,7"]

    static func grades(machine: String) -> Bool { models.contains(machine) }

    /// This phone's model identifier; the simulator reports the phone it imitates.
    static var machine: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// Before the looks are loaded: the engine lists these looks only where this is on.
    static func install() { CameraLUTHighPerformance.setEnabled(grades(machine: machine)) }
}
