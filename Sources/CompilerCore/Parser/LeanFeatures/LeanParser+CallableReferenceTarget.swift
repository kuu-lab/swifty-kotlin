extension LeanParser {
    enum CallableReferenceContext: UInt8 {
        case unconstrained = 0
        case returnOnly = 1
        case function = 2
        case functionWithRelaxedReturn = 3
        case invalid = 4
    }

    enum CallableReferenceProbe: UInt8 {
        case returnOnly = 0
        case exactFunction = 1
        case relaxedReturn = 2
    }

    enum CallableReferenceMatch: UInt8 {
        case none = 0
        case directConcrete = 1
        case directGeneric = 2
        case adapterConcrete = 3
        case adapterGeneric = 4
    }

    private typealias ReadCallableContext = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias ProbeCallableBinding = @convention(c) (UnsafeRawPointer, UInt8, UInt32) -> UInt8
    private typealias CheckUnmatchedCallable = @convention(c) (UnsafeRawPointer, UInt32) -> UInt8
    private typealias ChooseCallableTarget = @convention(c) (
        UnsafePointer<UInt32>?, Int, UnsafeRawPointer,
        ReadCallableContext, ProbeCallableBinding, CheckUnmatchedCallable
    ) -> UInt64

    private static let chooseCallableTargetEntry = featureSymbol(
        "kswiftk_lean_parser_choose_callable_reference_target", as: ChooseCallableTarget.self
    )

    private static let callableTargetSignBit: UInt32 = 1 << 31

    private static func callableTargetSymbol(_ encoded: UInt32) -> SymbolID {
        SymbolID(rawValue: Int32(bitPattern: encoded ^ callableTargetSignBit))
    }

    private struct CallableTargetQueries {
        let expectedContext: () -> CallableReferenceContext
        let probe: (CallableReferenceProbe, SymbolID) -> CallableReferenceMatch
        let allowsUnmatched: (SymbolID) -> Bool
    }

    static func chooseCallableReferenceTarget(
        candidates: [SymbolID],
        expectedContext: @escaping () -> CallableReferenceContext,
        probe: @escaping (CallableReferenceProbe, SymbolID) -> CallableReferenceMatch,
        allowsUnmatched: @escaping (SymbolID) -> Bool
    ) -> SymbolID? {
        guard let choose = chooseCallableTargetEntry else {
            preconditionFailure("Lean callable reference target selection is unavailable")
        }
        let encodedCandidates = candidates.map { UInt32(bitPattern: $0.rawValue) ^ callableTargetSignBit }
        let queries = CallableTargetQueries(
            expectedContext: expectedContext, probe: probe, allowsUnmatched: allowsUnmatched
        )
        let result = encodedCandidates.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: queries) { pointer in
                choose(
                    buffer.baseAddress, buffer.count, UnsafeRawPointer(pointer),
                    { context in
                        context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.expectedContext().rawValue
                    },
                    { context, code, candidate in
                        guard let probe = CallableReferenceProbe(rawValue: code) else {
                            preconditionFailure("Lean requested an invalid callable reference probe")
                        }
                        return context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.probe(probe, LeanParser.callableTargetSymbol(candidate)).rawValue
                    },
                    { context, candidate in
                        context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.allowsUnmatched(LeanParser.callableTargetSymbol(candidate)) ? 1 : 0
                    }
                )
            }
        }
        guard result != 0 else { return nil }
        guard let encoded = UInt32(exactly: result - 1) else {
            preconditionFailure("Lean callable reference target selection failed")
        }
        return callableTargetSymbol(encoded)
    }
}
