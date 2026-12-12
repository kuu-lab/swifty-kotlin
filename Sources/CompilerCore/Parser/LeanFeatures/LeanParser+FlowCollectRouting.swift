import Foundation

extension LeanParser {
    static func flowCollectRouting(_ input: FlowCollectRoutingInput) -> FlowCollectRoutingResult? {
        runWordBatch([input])?.first
    }
}
