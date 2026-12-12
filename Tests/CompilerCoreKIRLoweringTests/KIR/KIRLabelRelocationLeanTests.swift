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
    func sparseSharedLabelsRelocateConsistently() {
        let value = KIRExprID(rawValue: 0)
        let body: [KIRInstruction] = [
            .label(10000),
            .jump(10000),
            .jumpIfEqual(lhs: value, rhs: value, target: 10007),
            .label(10007),
            .jump(20000),
            .constValue(result: value, value: .intLiteral(1)),
        ]
        let relocated = relocate(body, existingMaxLabelID: 10007)
        #expect(relocated.count == body.count)
        #expect(relocated[0] == .label(10008))
        #expect(relocated[1] == .jump(10008))
        #expect(relocated[2] == .jumpIfEqual(lhs: value, rhs: value, target: 10009))
        #expect(relocated[3] == .label(10009))
        #expect(relocated[4] == .jump(10010))
        #expect(relocated[5] == body[5])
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
    func externalMarkersRelocateOnlyWithLocalDefinitions() {
        let body: [KIRInstruction] = [
            .jump(KIRExternalLoopJump.marker(for: 5)),
            .label(5),
            .jump(KIRExternalLoopJump.marker(for: 7)),
        ]
        let relocated = relocate(body, existingMaxLabelID: 5)
        #expect(relocated[0] == .jump(KIRExternalLoopJump.marker(for: 6)))
        #expect(relocated[1] == .label(6))
        #expect(relocated[2] == .jump(KIRExternalLoopJump.marker(for: 7)))

        let externalOnly: [KIRInstruction] = [.jump(KIRExternalLoopJump.marker(for: 5))]
        #expect(relocate(externalOnly, existingMaxLabelID: 10000) == externalOnly)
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

    @Test("Generated relocation scan resolves through the typed dispatch and rejects malformed rows")
    func directGeneratedScan() {
        let relocated = LeanParser.runScan(KIRLabelRelocationScanInput(
            rows: [0, 5, 1, UInt64(UInt32(bitPattern: -5))], hasExistingMax: true, existingMax: 5
        ))
        #expect(relocated != nil)
        #expect(relocated?.valid == true)
        #expect(relocated?.targets == [6, UInt64(UInt32(bitPattern: -6))])

        let malformed = LeanParser.runScan(KIRLabelRelocationScanInput(
            rows: [0], hasExistingMax: false, existingMax: 0
        ))
        #expect(malformed != nil)
        #expect(malformed?.valid == false)

        let unknownKind = LeanParser.runScan(KIRLabelRelocationScanInput(
            rows: [9, 5], hasExistingMax: false, existingMax: 0
        ))
        #expect(unknownKind != nil)
        #expect(unknownKind?.valid == false)
    }
}
#endif
