#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct KIRLabelRelocationLeanTests {
    private func relocate(
        _ instructions: [KIRInstruction], existingMaxLabelID: Int32?
    ) -> [KIRInstruction] {
        KIRLabelRelocation.relocatingLabels(of: instructions, existingMaxLabelID: existingMaxLabelID)
    }

    private func labelIDs(in instructions: [KIRInstruction]) -> [Int32] {
        instructions.compactMap { instruction in
            if case let .label(id) = instruction { return id }
            return nil
        }
    }

    @Test
    func labelExtractionAndEmitContextInitializersPreserveBoundarySemantics() {
        let value = KIRExprID(rawValue: 0)
        let cases: [(KIRInstruction, Int32?)] = [
            (.label(12), 12),
            (.jump(13), 13),
            (.jump(KIRExternalLoopJump.marker(for: 14)), nil),
            (.jumpIfEqual(lhs: value, rhs: value, target: 15), 15),
            (.jumpIfNotNull(value: value, target: 16), 16),
            (.beginNonLocalReturnScope(value: value, target: 17), 17),
            (.returnValue(value), nil),
            (.label(Int32.min), Int32.min),
        ]
        for (instruction, expected) in cases {
            #expect(KIRLabelRelocation.maxLabelID(of: instruction) == expected)
            #expect(KIRLabelRelocation.labelIDs(of: instruction) == (expected.map { [$0] } ?? []))
        }
        // Preserve the existing aggregate sentinel behavior, not Swift's
        // optional maximum of a nonempty sequence.
        #expect(KIRLabelRelocation.maxLabelID(in: [.label(Int32.min)]) == nil)
        #expect(KIRLabelRelocation.maxLabelID(in: [.label(Int32.min), .label(-1)]) == -1)
        #expect(KIRLabelRelocation.maxLabelID(in: [.jump(KIRExternalLoopJump.marker(for: 14))]) == nil)
        let explicit = KIRLoweringEmitContext([.label(12), .jump(13)])
        let literal: KIRLoweringEmitContext = [.label(12), .jump(13)]
        let emptyLiteral: KIRLoweringEmitContext = []
        for context in [explicit, literal] {
            #expect(context.instructions == [.label(12), .jump(13)])
            #expect(context.instructionLocations == [nil, nil])
            #expect(context.currentSourceRange == nil)
            #expect(context.maxLabelID == 13)
        }
        for context in [KIRLoweringEmitContext(), KIRLoweringEmitContext([]), emptyLiteral] {
            #expect(context.instructions.isEmpty)
            #expect(context.instructionLocations.isEmpty)
            #expect(context.currentSourceRange == nil)
            #expect(context.maxLabelID == nil)
        }
    }

    @Test
    func everyTargetKindRoundTripsThroughTheRelocationRows() {
        let value = KIRExprID(rawValue: 0)
        let body: [KIRInstruction] = [
            .label(10000),
            .constValue(result: value, value: .intLiteral(1)),
            .jumpIfEqual(lhs: value, rhs: value, target: 10000),
            .jump(KIRExternalLoopJump.marker(for: 10000)),
        ]
        #expect(relocate(body, existingMaxLabelID: 10000) == [
            .label(10001),
            body[1],
            .jumpIfEqual(lhs: value, rhs: value, target: 10001),
            .jump(KIRExternalLoopJump.marker(for: 10001)),
        ])
    }

    @Test
    func externalLoopResolutionOnlyRewritesDefinedNegativeJumps() {
        let value = KIRExprID(rawValue: 0)
        let unchanged: [KIRInstruction] = [
            .label(Int32.min), .jump(0), .jump(Int32.max),
            .jumpIfEqual(lhs: value, rhs: value, target: Int32.min),
            .jumpIfNotNull(value: value, target: -12),
            .beginNonLocalReturnScope(value: value, target: -12),
        ]
        #expect(KIRExternalLoopJump.resolvingTargets(in: []) == [])
        #expect(KIRExternalLoopJump.resolvingTargets(in: unchanged) == unchanged)

        let mixed: [KIRInstruction] = [
            .jump(-12), .jump(-77), .label(12), .jump(-12), .label(12),
            .label(-77), .jump(-Int32.max), .label(Int32.max),
        ] + unchanged
        let expected: [KIRInstruction] = [
            .jump(12), .jump(-77), .label(12), .jump(12), .label(12),
            .label(-77), .jump(Int32.max), .label(Int32.max),
        ] + unchanged
        #expect(KIRExternalLoopJump.resolvingTargets(in: mixed) == expected)
        #expect(KIRExternalLoopJump.resolvingTargets(in: expected) == expected)
        #expect(KIRExternalLoopJump.resolvingTargets(in: [.jump(-77), .label(-77)]) == [.jump(-77), .label(-77)])
    }

    @Test
    func boundaryAtExistingMaxTriggersAndOneAbovePassesThrough() {
        let body: [KIRInstruction] = [.label(10000), .jump(10000)]
        let triggered = relocate(body, existingMaxLabelID: 10000)
        #expect(triggered[0] == .label(10001))
        #expect(triggered[1] == .jump(10001))

        let clear = relocate(body, existingMaxLabelID: 9999)
        #expect(clear == body)

        #expect(relocate(body, existingMaxLabelID: nil) == body)
        #expect(relocate([], existingMaxLabelID: 3) == [])
    }

    @Test
    func loweredTopLevelInitializersHaveDistinctLabels() throws {
        let ctx = try kirContext(from: """
            val a = if (1 > 2) 1 else 2
            val b = when {
                a > 1 -> 10
                else -> 20
            }
            fun main() {
                val c = a + b
            }
            """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let main = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name) == "main" else { return nil }
            return function
        }.first)
        let labels = labelIDs(in: main.body)
        #expect(labels.count == Set(labels).count, "lowered main must not duplicate labels: \(labels)")
    }

    @Test
    func nestedInlineBreakContinueLowersWithConsistentLabels() throws {
        let source = """
        inline fun run(block: () -> Unit) { block() }
        inline fun repeat(times: Int, action: (Int) -> Unit) {
            var index = 0
            while (index < times) {
                action(index)
                index++
            }
        }

        fun caller() {
            var total = 0
            outer@ while (total < 100) {
                repeat(3) {
                    run {
                        if (total > 50) break@outer
                        if (total % 2 == 0) {
                            total++
                            return@repeat
                        }
                        total += 2
                    }
                }
                total += 10
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .kirDump, includeStdlib: false)
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let module = try #require(ctx.kir)
            let caller = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      ctx.interner.resolve(function.name) == "caller" else { return nil }
                return function
            }.first)
            let labels = labelIDs(in: caller.body)
            #expect(labels.count == Set(labels).count, "lowered caller must not duplicate labels: \(labels)")
            let defined = Set(labels)
            for instruction in caller.body {
                switch instruction {
                case let .jump(target):
                    if let external = KIRExternalLoopJump.label(for: target) {
                        #expect(!defined.contains(external),
                                "external marker target \(external) must not alias a local label after lowering")
                    } else {
                        #expect(defined.contains(target), "jump target \(target) must be defined")
                    }
                case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                    #expect(defined.contains(target), "conditional jump target \(target) must be defined")
                default:
                    break
                }
            }
            let failures = KIRVerifier.verify(module: module, symbols: nil, interner: ctx.interner)
            #expect(failures.isEmpty, "\(failures.map(\.message))")
        }
    }

}
#endif
