import Foundation

// MARK: - CoroutineBuilderReturnPlan

extension LeanParser {
    enum CoroutineBuilderBodySource: UInt8 {
        case missing = 0
        case lambdaBody = 1
        case functionValue = 2
    }

    enum CoroutineBuilderReturnAction: UInt8 {
        case fallback = 0
        case body = 1
        case nullableBody = 2
        case deferred = 3
    }

    enum DeferredReturnAction: UInt8 {
        case fallback = 0
        case projectElement = 1
        case projectNullableAny = 2
    }

    private static let coroutineBuilderReturnBinding = CoroutineBuilderReturnPlanScalar(resolve: resolveFeatureSymbol)
    private static let deferredReturnBinding = DeferredReturnPlanScalar(resolve: resolveFeatureSymbol)

    static func coroutineBuilderReturnPlan(
        launcherName: String,
        isLambdaLiteral: Bool,
        hasLambdaBodyType: Bool,
        hasFunctionValueReturnType: Bool
    ) -> (bodySource: CoroutineBuilderBodySource, action: CoroutineBuilderReturnAction) {
        guard let result = coroutineBuilderReturnBinding?.call(CoroutineBuilderReturnPlanInput(
            isAsync: launcherName == "async" ? 1 : 0,
            isNullableTimeout: launcherName == "withTimeoutOrNull" ? 1 : 0,
            isLambdaLiteral: isLambdaLiteral ? 1 : 0,
            hasLambdaBodyType: hasLambdaBodyType ? 1 : 0,
            hasFunctionValueReturnType: hasFunctionValueReturnType ? 1 : 0
        )),
            let bodySource = CoroutineBuilderBodySource(rawValue: result.bodySource),
            let action = CoroutineBuilderReturnAction(rawValue: result.returnAction)
        else {
            preconditionFailure("Lean coroutine builder return planning is unavailable")
        }
        return (bodySource, action)
    }

    static func deferredReturnAction(
        parameterCount: Int, argumentCount: Int, hasElement: Bool
    ) -> DeferredReturnAction {
        guard let result = deferredReturnBinding?.call(DeferredReturnPlanInput(
            parameterCount: UInt64(parameterCount),
            argumentCount: UInt64(argumentCount),
            hasElement: hasElement ? 1 : 0
        )), let action = DeferredReturnAction(rawValue: result.action) else {
            preconditionFailure("Lean Deferred return planning is unavailable")
        }
        return action
    }
}

// MARK: - CoroutineCapturePrefix

extension LeanParser {
    static func leadingCoroutineCaptureCount(name: String, parameters: [KIRParameter]) -> Int {
        var words = name.utf8.map(UInt64.init)
        let nameByteCount = words.count
        words.reserveCapacity(nameByteCount + parameters.count)
        for parameter in parameters {
            words.append(UInt64(bitPattern: Int64(parameter.symbol.rawValue)))
        }
        let input = CoroutineCapturePrefixInput(
            words: words,
            nameByteCount: UInt64(nameByteCount),
            valueBase: UInt64(bitPattern: LambdaLowerer.valueParameterSymbolBase),
            captureBase: UInt64(bitPattern: LambdaLowerer.captureParameterSymbolBase),
            stride: UInt64(LambdaLowerer.lambdaParameterSymbolStride)
        )
        guard let result = runScan(input), result.count <= UInt64(parameters.count) else {
            preconditionFailure("Lean coroutine capture prefix is unavailable")
        }
        return Int(result.count)
    }
}

// MARK: - CoroutineLauncherBlockPlan

struct CoroutineLauncherBlockPlanArgument {
    let isSuspend: Bool
    let hasReceiver: Bool
    let parameterCount: UInt64
    let hasCallableValue: Bool
}

extension LeanParser {
    static func coroutineLauncherBlockPlan(
        qualifiedName: String,
        functionName: String,
        externalLinkName: String?,
        externalLinkLookupComplete: Bool,
        isSyntheticStub: Bool,
        hasBoundScope: Bool,
        receiverFirstMarker: Bool,
        arguments: [CoroutineLauncherBlockPlanArgument]
    ) -> CoroutineLauncherBlockPlanResult {
        let qualifiedNameBytes = qualifiedName.utf8.map(UInt64.init)
        let functionNameBytes = functionName.utf8.map(UInt64.init)
        let externalLinkBytes = (externalLinkName ?? "").utf8.map(UInt64.init)
        let candidateWords = arguments.flatMap { argument in
            [
                UInt64(argument.isSuspend ? 1 : 0),
                UInt64(argument.hasReceiver ? 1 : 0),
                argument.parameterCount,
                UInt64(argument.hasCallableValue ? 1 : 0),
            ]
        }
        let words = qualifiedNameBytes + functionNameBytes + externalLinkBytes + candidateWords
        let input = CoroutineLauncherBlockPlanInput(
            words: words,
            qualifiedNameByteCount: UInt64(qualifiedNameBytes.count),
            functionNameByteCount: UInt64(functionNameBytes.count),
            externalLinkByteCount: UInt64(externalLinkBytes.count),
            candidateCount: UInt64(arguments.count),
            isSyntheticStub: isSyntheticStub,
            hasBoundScope: hasBoundScope,
            receiverFirstMarker: receiverFirstMarker,
            externalLinkLookupComplete: externalLinkLookupComplete
        )
        guard let result = runScan(input) else {
            preconditionFailure("Lean coroutine launcher block plan is unavailable")
        }
        return result
    }
}

// MARK: - CoroutineStartRuntime

extension LeanParser {
    static func coroutineStartRuntimeSymbols(
        entry: String?, isAsync: Bool
    ) -> (zeroArg: String, withCont: String) {
        guard let plan = runScan(CoroutineStartRuntimeInput(
            entry: Array((entry ?? "").utf8),
            isAsync: isAsync
        )) else {
            preconditionFailure("Lean coroutine start runtime selection is unavailable")
        }
        switch plan.pairTag {
        case 0: return ("kk_kxmini_launch", "kk_kxmini_launch_with_cont")
        case 1: return ("kk_kxmini_launch_lazy", "kk_kxmini_launch_lazy_with_cont")
        case 2: return ("kk_kxmini_launch_undispatched", "kk_kxmini_launch_undispatched_with_cont")
        case 3: return ("kk_kxmini_async", "kk_kxmini_async_with_cont")
        case 4: return ("kk_kxmini_async_lazy", "kk_kxmini_async_lazy_with_cont")
        case 5: return ("kk_kxmini_async_undispatched", "kk_kxmini_async_undispatched_with_cont")
        case 6: return ("kk_kxmini_async_atomic", "kk_kxmini_async_atomic_with_cont")
        default: preconditionFailure("Invalid Lean coroutine start runtime pair \(plan.pairTag)")
        }
    }
}

// MARK: - FlowBuilderInference

enum FlowBuilderElementPlan: Equatable {
    case noEvidence
    case fixed(TypeID)
    case joinEmissions
}

extension LeanParser {
    private static let flowBuilderReceiver = FlowBuilderReceiverScalar(resolve: resolveFeatureSymbol)
    private static let flowBuilderElement = FlowBuilderElementScalar(resolve: resolveFeatureSymbol)

    static func shouldLookupFlowBuilderEmit(
        hasSession: Bool,
        hasReceiver: Bool,
        currentThis: SymbolID?,
        outerThis: SymbolID?
    ) -> Bool {
        let result = requireLeanResult(flowBuilderReceiver?.call(FlowBuilderReceiverInput(
            hasSession: hasSession,
            hasReceiver: hasReceiver,
            currentThis: currentThis.map { UInt32(bitPattern: $0.rawValue) },
            outerThis: outerThis.map { UInt32(bitPattern: $0.rawValue) }
        )))
        return result.lookupEmit
    }

    static func flowBuilderElementPlan(
        preferred: TypeID?,
        projection: TypeArg?,
        hasEmissions: Bool
    ) -> FlowBuilderElementPlan {
        let projectionKind: UInt8
        let projectedType: TypeID
        switch projection {
        case let .invariant(type): (projectionKind, projectedType) = (1, type)
        case let .in(type): (projectionKind, projectedType) = (2, type)
        case let .out(type): (projectionKind, projectedType) = (3, type)
        case .star: (projectionKind, projectedType) = (4, .invalid)
        case nil: (projectionKind, projectedType) = (0, .invalid)
        }
        let result = requireLeanResult(flowBuilderElement?.call(FlowBuilderElementInput(
            hasPreferred: preferred == nil ? 0 : 1,
            preferredType: UInt32(bitPattern: (preferred ?? .invalid).rawValue),
            projectionKind: projectionKind,
            projectedType: UInt32(bitPattern: projectedType.rawValue),
            hasEmissions: hasEmissions ? 1 : 0
        )))
        switch result.tag {
        case 0: return .noEvidence
        case 1: return .fixed(TypeID(rawValue: Int32(bitPattern: result.type)))
        case 2: return .joinEmissions
        default: return requireLeanResult(nil)
        }
    }
}

// MARK: - FlowCollectRouting

extension LeanParser {
    static func flowCollectRouting(_ input: FlowCollectRoutingInput) -> FlowCollectRoutingResult? {
        runWordBatch([input])?.first
    }
}

// MARK: - BroadcastChannelPropertyGetterDispatch

extension LeanParser {
    static func broadcastChannelPropertyGetterDispatch(
        _ input: BroadcastChannelPropertyGetterDispatchInput
    ) -> BroadcastChannelPropertyGetterDispatchResult? {
        runWordBatch([input])?.first
    }
}

// MARK: - ChannelReceiveCallPlan

extension LeanParser {
    private static let channelReceiveCallPlanScalarBinding: ChannelReceiveCallPlanScalar? = {
        ChannelReceiveCallPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func channelReceiveCallPlan(argumentCount: Int, usesThrownChannel: Bool) -> ChannelReceiveCallPlanResult? {
        channelReceiveCallPlanScalarBinding?.call(ChannelReceiveCallPlanInput(
            argumentCount: UInt8(clamping: argumentCount),
            usesThrownChannel: usesThrownChannel
        ))
    }
}

// MARK: - ChannelUpperBound

extension LeanParser {
    private enum ChannelBoundQuery: UInt8 {
        case readableCapture = 0
        case inspect = 1
        case declaredBounds = 2
        case matchesNominal = 3
    }

    private enum ChannelBoundNode: UInt32 {
        case nominal = 1
        case intersection = 2
        case parameter = 3
    }

    private struct ChannelBoundContext {
        let types: TypeSystem
        let channel: SymbolID
    }

    private typealias EmitChannelBoundWord = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias QueryChannelBound = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UInt32, UnsafeMutableRawPointer?, EmitChannelBoundWord?
    ) -> UInt32
    private typealias FindChannelUpperBound = @convention(c) (
        UnsafeMutableRawPointer, QueryChannelBound, UInt32
    ) -> UInt64

    private static let findChannelUpperBound = featureSymbol(
        "kswiftk_lean_parser_channel_upper_bound", as: FindChannelUpperBound.self
    )

    private static let queryChannelBound: QueryChannelBound = { state, operation, id, output, emit in
        let context = state.assumingMemoryBound(to: ChannelBoundContext.self).pointee
        let types = context.types
        let rawID = Int32(bitPattern: id)
        switch ChannelBoundQuery(rawValue: operation)! {
        case .readableCapture:
            return UInt32(bitPattern: types.capturedReadableUpperBound(of: TypeID(rawValue: rawID)).rawValue)
        case .inspect:
            let readable = types.makeNonNullable(TypeID(rawValue: rawID))
            let output = output!
            let emit = emit!
            switch types.kind(of: readable) {
            case let .classType(nominal):
                emit(output, ChannelBoundNode.nominal.rawValue)
                emit(output, UInt32(bitPattern: readable.rawValue))
                emit(output, UInt32(bitPattern: nominal.classSymbol.rawValue))
            case let .intersection(parts):
                emit(output, ChannelBoundNode.intersection.rawValue)
                for part in parts {
                    emit(output, UInt32(bitPattern: part.rawValue))
                }
            case let .typeParam(parameter):
                emit(output, ChannelBoundNode.parameter.rawValue)
                emit(output, UInt32(bitPattern: parameter.symbol.rawValue))
                if let capture = parameter.capture {
                    emit(output, UInt32(bitPattern: capture.upper.rawValue))
                }
            default:
                break
            }
        case .declaredBounds:
            let output = output!
            let emit = emit!
            for bound in types.declaredUpperBounds(for: SymbolID(rawValue: rawID)) {
                emit(output, UInt32(bitPattern: bound.rawValue))
            }
        case .matchesNominal:
            return types.isNominalSubtypeSymbol(SymbolID(rawValue: rawID), of: context.channel) ? 1 : 0
        }
        return 0
    }

    static func channelUpperBound(of root: TypeID, channel: SymbolID, types: TypeSystem) -> TypeID? {
        let find = requireLeanResult(findChannelUpperBound)
        var context = ChannelBoundContext(types: types, channel: channel)
        let result = withUnsafeMutablePointer(to: &context) { state in
            find(state, queryChannelBound, UInt32(bitPattern: root.rawValue))
        }
        if result == UInt64(UInt32.max) + 1 { return nil }
        let rawValue = requireLeanResult(UInt32(exactly: result))
        return TypeID(rawValue: Int32(bitPattern: rawValue))
    }
}
