import Foundation

extension LeanParser {
    /// Runs the typed String.format scan. Four output words per vararg flag
    /// plus the fixed response header cover the largest legal evaluation plan.
    static func jvmStringFormat(_ input: JVMStringFormatInput) -> JVMStringFormatResult? {
        runScan(input, capacityBoost: input.spreadFlags.count * 4 + 8)
    }
}
