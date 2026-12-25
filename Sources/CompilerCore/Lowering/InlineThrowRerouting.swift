/// Codegen's fallback for an unrouted throw is "store into the *current*
/// function's own out-parameter and return early". While a body compiles
/// standalone that fallback is correct; once the body is spliced into a
/// caller, "the current function" is the caller, so an unrouted throw would
/// silently escape the caller instead of reaching its enclosing try.
///
/// This matters because `appendThrowAwareInstructions` runs on the caller's
/// try body *before* inlining, when the call to the (later-inlined) function
/// is still a single opaque `.call`. If that call site was itself protected
/// by an enclosing try (`callerThrownResult != nil`), any unprotected throw
/// newly spliced into the caller by inlining must be redirected here so it
/// still reaches the caller's catch dispatch -- the pre-existing instructions
/// immediately following this splice point in the caller body.
enum InlineThrowRerouting {
    static func rerouteUnprotectedThrows(
        in instructions: [KIRInstruction],
        callerThrownResult: KIRExprID?,
        labels: inout InlineLabelAllocator,
        dispatchLabel: Int32? = nil
    ) -> (instructions: [KIRInstruction], throwDispatchLabel: Int32?) {
        guard let callerThrownResult else {
            return (instructions, nil)
        }
        let throwLabel = dispatchLabel ?? labels.allocateCallerLabel()
        return (
            rewriteUnprotectedThrows(
                in: instructions,
                thrownSlot: callerThrownResult,
                emitDispatchJumps: true,
                dispatchLabel: throwLabel
            ),
            throwLabel
        )
    }

    static func routeUnprotectedThrowsToSlot(
        in instructions: [KIRInstruction],
        thrownSlot: KIRExprID?
    ) -> [KIRInstruction] {
        guard let thrownSlot else {
            return instructions
        }
        return rewriteUnprotectedThrows(
            in: instructions,
            thrownSlot: thrownSlot,
            emitDispatchJumps: false,
            dispatchLabel: 0
        )
    }

    private static func rewriteUnprotectedThrows(
        in instructions: [KIRInstruction],
        thrownSlot: KIRExprID,
        emitDispatchJumps: Bool,
        dispatchLabel: Int32
    ) -> [KIRInstruction] {
        var result: [KIRInstruction] = []
        result.reserveCapacity(instructions.count)
        let actions = LeanInlineThrowRoutePlanner.planStreaming(kinds: instructions.lazy.map(routingKind))
        for (index, instruction) in instructions.enumerated() {
            guard actions.indices.contains(index), actions[index] != .pass,
                  let rerouted = callerRoute(
                      for: instruction,
                      thrownSlot: thrownSlot,
                      dispatchLabel: dispatchLabel,
                      emitDispatchJumps: emitDispatchJumps
                  )
            else {
                result.append(instruction)
                continue
            }
            result.append(contentsOf: rerouted)
        }
        return result
    }

    private static func routingKind(of instruction: KIRInstruction) -> LeanInlineThrowRoutePlanner.Kind {
        switch instruction {
        case .beginFinallyGuard:
            return .beginGuard
        case .endFinallyGuard:
            return .endGuard
        case let .call(_, _, _, _, _, thrownResult, _, _) where thrownResult == nil:
            return .callUnprotected
        case let .virtualCall(_, _, _, _, _, _, thrownResult, _) where thrownResult == nil:
            return .virtualUnprotected
        case .rethrow:
            return .rethrow
        default:
            return .other
        }
    }

    /// A call's own `canThrow` flag is not a reliable "can the callee ever
    /// throw" predicate for ordinary (non-synthetic) functions -- it defaults
    /// to `false` and is only ever explicitly set to `true` for synthetic
    /// native-bridge stub registrations. A regular Kotlin function that throws
    /// conditionally (e.g. `checkWindowSizeStep` inside
    /// `Sequence.chunked`/`windowed`'s bundled Kotlin-source body, whose
    /// `throw` sits inside a nested `if`) still compiles its call sites with
    /// `canThrow: false, thrownResult: nil`, since that function has no local
    /// try/catch of its own: codegen unconditionally checks every call's
    /// outThrown slot regardless of the KIR-level `canThrow` flag, and
    /// `thrownResult == nil` means "propagate implicitly via my own outThrown
    /// parameter" -- correct as long as the function compiles standalone.
    /// Once auto-inlining (KIRLoweringDriver's `hasLambdaParam` heuristic)
    /// splices this body into a caller with its own enclosing try/catch, "my
    /// own outThrown" becomes the *caller's* outThrown, silently skipping the
    /// caller's catch block. Rerouting on `thrownResult == nil` alone
    /// (regardless of `canThrow`) catches this; for a call that genuinely
    /// cannot throw, the added check is simply dead code (it never observes a
    /// thrown value), not a correctness risk.
    private static func callerRoute(
        for instruction: KIRInstruction,
        thrownSlot: KIRExprID,
        dispatchLabel: Int32,
        emitDispatchJumps: Bool
    ) -> [KIRInstruction]? {
        switch instruction {
        case let .call(symbol, callee, arguments, callResult, _, thrownResult, isSuperCall, qualifiedSuperType)
            where thrownResult == nil:
            var routed: [KIRInstruction] = [
                .call(
                    symbol: symbol,
                    callee: callee,
                    arguments: arguments,
                    result: callResult,
                    canThrow: true,
                    thrownResult: thrownSlot,
                    isSuperCall: isSuperCall,
                    qualifiedSuperType: qualifiedSuperType
                ),
            ]
            if emitDispatchJumps {
                routed.append(.jumpIfNotNull(value: thrownSlot, target: dispatchLabel))
            }
            return routed
        case let .virtualCall(symbol, callee, receiver, arguments, callResult, _, thrownResult, dispatch)
            where thrownResult == nil:
            var routed: [KIRInstruction] = [
                .virtualCall(
                    symbol: symbol,
                    callee: callee,
                    receiver: receiver,
                    arguments: arguments,
                    result: callResult,
                    canThrow: true,
                    thrownResult: thrownSlot,
                    dispatch: dispatch
                ),
            ]
            if emitDispatchJumps {
                routed.append(.jumpIfNotNull(value: thrownSlot, target: dispatchLabel))
            }
            return routed
        case let .rethrow(value):
            if emitDispatchJumps {
                return [
                    .copy(from: value, to: thrownSlot),
                    .jump(dispatchLabel),
                ]
            }
            return [.copy(from: value, to: thrownSlot)]
        default:
            return nil
        }
    }
}
