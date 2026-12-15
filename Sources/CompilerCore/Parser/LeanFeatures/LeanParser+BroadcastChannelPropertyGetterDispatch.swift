import Foundation

extension LeanParser {
    static func broadcastChannelPropertyGetterDispatch(
        _ input: BroadcastChannelPropertyGetterDispatchInput
    ) -> BroadcastChannelPropertyGetterDispatchResult? {
        runWordBatch([input])?.first
    }
}
