import Foundation

extension LeanParser {
    private static let channelReceiveCallPlanScalarBinding: ChannelReceiveCallPlanScalar? = {
        ChannelReceiveCallPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func channelReceiveCallPlan(argumentCount: Int, usesThrownChannel: Bool) -> UInt8? {
        channelReceiveCallPlanScalarBinding?.call(ChannelReceiveCallPlanInput(
            argumentCount: UInt8(clamping: argumentCount),
            usesThrownChannel: usesThrownChannel ? 1 : 0
        ))?.flags
    }
}
