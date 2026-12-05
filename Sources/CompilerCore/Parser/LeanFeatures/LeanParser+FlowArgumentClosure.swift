import Foundation

extension LeanParser {
    static func flowArgumentClosure(_ input: FlowArgumentClosureScanInput, capacityBoost: Int) -> FlowArgumentClosureScanResult? {
        runScan(input, capacityBoost: capacityBoost)
    }
}
