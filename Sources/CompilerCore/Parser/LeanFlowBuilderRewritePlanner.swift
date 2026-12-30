import Foundation
import RuntimeABI

enum LeanFlowBuilderRewritePlanner {
    enum Callee: UInt64 {
        case other = 0
        case flow = 1
        case channelFlow = 2
        case callbackFlow = 3
        case channelFlowBridge = 4
        case callbackFlowBridge = 5
    }

    enum ExternalLink: UInt64 {
        case none = 0
        case sourceBacked = 1
        case channelFlowBridge = 2
        case callbackFlowBridge = 3
        case other = 4
    }

    enum Bridge: UInt64 {
        case none = 0
        case flow = 1
        case channelFlow = 2
        case callbackFlow = 3

        var runtimeCallee: String? {
            switch self {
            case .none: nil
            case .flow: "kk_flow_create"
            case .channelFlow: "kk_channel_flow_create"
            case .callbackFlow: "kk_callback_flow_create"
            }
        }
    }

    struct Input {
        let callee: Callee
        let hasSymbol: Bool
        let symbolResolved: Bool
        let symbolSynthetic: Bool
        let symbolSourceBacked: Bool
        let externalLink: ExternalLink
        let argumentCount: Int
        let hasResult: Bool
    }

    struct Decision {
        let bridge: Bridge
        let appendEnvironmentArgument: Bool
        let trackResultAsFlow: Bool
    }

    static func input(
        callee: InternedString,
        symbol: SymbolID?,
        argumentCount: Int,
        hasResult: Bool,
        names: FlowLoweringNames,
        ctx: KIRContext
    ) -> Input? {
        let calleeKind: Callee = if callee == names.flow {
            .flow
        } else if callee == names.kkFlowCreate, argumentCount == 1 {
            .flow
        } else if callee == ctx.interner.intern("channelFlow") {
            .channelFlow
        } else if callee == ctx.interner.intern("callbackFlow") {
            .callbackFlow
        } else if callee == ctx.interner.intern("kk_channel_flow_create") {
            .channelFlowBridge
        } else if callee == ctx.interner.intern("kk_callback_flow_create") {
            .callbackFlowBridge
        } else {
            .other
        }
        guard calleeKind != .other else { return nil }

        let symbolRecord = symbol.flatMap { ctx.sema?.symbols.symbol($0) }
        let externalLinkName = symbol.flatMap { ctx.sema?.symbols.externalLinkName(for: $0) }
        // An ordinary selected call (e.g. through an import alias) already
        // carries the runtime link instead of the source spelling. Reuse
        // the cold-builder plan only for its actual synthetic declaration
        // and callable contract, not an arbitrary one-word runtime call.
        if callee == names.kkFlowCreate {
            guard let symbol, let sema = ctx.sema,
                  let symbolRecord, symbolRecord.kind == .function,
                  symbolRecord.flags.contains(.synthetic),
                  let externalLinkName,
                  externalLinkName == ctx.interner.resolve(callee),
                  let signature = sema.symbols.functionSignature(for: symbol),
                  signature.receiverType == nil, !signature.isSuspend,
                  signature.parameterTypes.count == 1,
                  case let .functionType(callback) = sema.types.kind(of: signature.parameterTypes[0]),
                  callback.inputCount == 0, callback.isSuspend,
                  callback.nullability == .nonNull, callback.returnType == sema.types.unitType,
                  let abi = RuntimeABISpec.byName[externalLinkName],
                  !abi.isThrowing, abi.returnType == .intptr,
                  abi.parameters.map(\.type) == [.intptr, .intptr]
            else { return nil }
        }
        let externalLink: ExternalLink
        switch externalLinkName {
        case "kk_channel_flow_create": externalLink = .channelFlowBridge
        case "kk_callback_flow_create": externalLink = .callbackFlowBridge
        case let link? where CallLowerer.isSourceBackedLinkName(link): externalLink = .sourceBacked
        case nil: externalLink = .none
        default: externalLink = .other
        }

        let symbolSourceBacked = symbol.flatMap { ctx.sema?.symbols.isSourceBackedSymbol($0) } ?? false
        return Input(
            callee: calleeKind,
            hasSymbol: symbol != nil,
            symbolResolved: symbolRecord != nil,
            symbolSynthetic: symbolRecord?.flags.contains(.synthetic) ?? false,
            symbolSourceBacked: symbolSourceBacked,
            externalLink: externalLink,
            argumentCount: argumentCount,
            hasResult: hasResult
        )
    }

    static func authoritativeDecision(_ input: Input) -> Decision {
        guard let argumentCount = UInt64(exactly: input.argumentCount),
              let result = LeanParser.flowBuilderRewriteDecision(
                  FlowBuilderRewritePlanInput(
                      callee: input.callee.rawValue,
                      hasSymbol: input.hasSymbol ? 1 : 0,
                      symbolResolved: input.symbolResolved ? 1 : 0,
                      symbolSynthetic: input.symbolSynthetic ? 1 : 0,
                      symbolSourceBacked: input.symbolSourceBacked ? 1 : 0,
                      externalLink: input.externalLink.rawValue,
                      argumentCount: argumentCount,
                      hasResult: input.hasResult ? 1 : 0
                  )
              ),
              let bridge = Bridge(rawValue: result.bridge),
              let appendEnvironmentArgument = Self.bool(result.appendEnvironmentArgument),
              let trackResultAsFlow = Self.bool(result.trackResultAsFlow)
        else {
            preconditionFailure("LeanFlowBuilderRewritePlanner did not return a valid result")
        }
        precondition(appendEnvironmentArgument == (bridge != .none))
        precondition(!trackResultAsFlow || (bridge != .none && input.hasResult))
        return Decision(
            bridge: bridge,
            appendEnvironmentArgument: appendEnvironmentArgument,
            trackResultAsFlow: trackResultAsFlow
        )
    }

    private static func bool(_ value: UInt64) -> Bool? {
        switch value {
        case 0: false
        case 1: true
        default: nil
        }
    }
}
