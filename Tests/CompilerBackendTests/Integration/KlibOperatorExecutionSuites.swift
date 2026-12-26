@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibIncDecExecutionTests {
    @Test
    func executesSourceAndLatestNativeKlibIncrementDecrement() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/IncDec")
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let source = directory.appendingPathComponent("main.kt")
        try """
        import klibincdec.*

        fun main() {
            println(byteInc(127))
            println(byteDec(-128))
            println(byteInc(5))
            println(shortInc(32767))
            println(shortDec(-32768))
            println(ubyteInc(255u))
            println(ubyteDec(0u))
            println(ushortInc(65535u))
            println(ushortDec(0u))
            println(charInc('\\uFFFF').code)
            println(intInc(Int.MAX_VALUE))
            println(doubleInc(1.5))
            println(doubleDec(-0.5))
            println(floatInc(2.25f))
            println(floatDec(0.5f))
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        let expected = """
        -128
        127
        6
        -32768
        32767
        0
        255
        0
        65535
        0
        -2147483648
        2.5
        -1.5
        3.25
        -0.5

        """
        for useKlib in [false, true] {
            let mode = useKlib ? "klib" : "source"
            let output = directory.appendingPathComponent(mode).path
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "KlibIncDec_\(mode)",
                inputs: useKlib ? [source.path] : [fixture.appendingPathComponent("IncDec.kt").path, source.path],
                outputPath: output, emit: .executable,
                searchPaths: useKlib ? [fixture.appendingPathComponent("incdec.klib").path] : [],
                target: defaultTargetTriple(), optLevel: .O0
            ))
            try assertCompilationSucceeded(result, context: "klib inc/dec \(mode) O\(0)")
            let unsupported = result.diagnostics.filter {
                ["KSWIFTK-LIB-0003", "KSWIFTK-LIB-0004", "KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
            }
            try #require(unsupported.isEmpty, "\(mode) O\(0): \(unsupported.map { $0.code + ": " + $0.message }.joined(separator: ", "))")
            let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
            #expect(run.exitCode == 0, "\(mode): \(run.stderr)")
            #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected, "\(mode) O\(0)")
        }
    }
}

@Suite
struct KlibTypeOperatorExecutionTests {
    @Test
    func plansEverySerializedTypeOperator() {
        let cases: [(KlibTypeOperator, LeanBindings.Runtime.KlibTypeOp.Action, Bool, Bool, Bool)] = [
            (.cast, .checkedCast, false, false, true),
            (.implicitCast, .copy, false, false, false),
            (.implicitNotNull, .nullAssert, false, false, false),
            (.implicitCoercionToUnit, .unit, false, false, false),
            (.implicitIntegerCoercion, .copy, false, false, false),
            (.safeCast, .safeCast, false, false, false),
            (.is, .typeTest, true, false, false),
            (.notIs, .typeTest, true, true, false),
            (.samConversion, .copy, false, false, false),
            (.implicitDynamicCast, .copy, false, false, false),
            (.reinterpretCast, .copy, false, false, false),
        ]
        for (op, action, useSubject, negate, canThrow) in cases {
            let plan = LeanParser.klibTypeOpPlan(op)
            #expect(plan.action == action, "\(op)")
            #expect(plan.usesSubjectType == useSubject, "\(op)")
            #expect(plan.negatesResult == negate, "\(op)")
            #expect(plan.runtimeCallCanThrow == canThrow, "\(op)")
        }
    }

    @Test
    func executesSerializedTypeOperators() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/TypeOperators")
        let library = fixtures.appendingPathComponent("type-operators.klib").path
        let source = fixtures.appendingPathComponent("TypeOperatorsConsumer.kt").path
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let output = directory.appendingPathComponent("consumer").path

        var options = makeTestOptions(
            moduleName: "KlibTypeOperatorConsumer", inputs: [source], outputPath: output,
            emit: .executable, optLevel: .O0
        )
        options.searchPaths = [library]
        let ctx = CompilationContext(
            options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(ctx)
        try assertNoDiagnosticErrors(ctx)
        #expect(!ctx.diagnostics.diagnostics.contains {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        })
        try assertImportedTypeOperators(in: ctx)

        try LoweringPhase().run(ctx)
        try CodegenPhase().run(ctx)
        try LinkPhase().run(ctx)
        try assertNoDiagnosticErrors(ctx)
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
        operand
        true
        operand
        false
        operand
        false
        operand
        false
        operand
        true
        operand
        checked
        operand
        ClassCastException
        operand
        NullPointerException
        operand
        true
        operand
        safe
        operand
        true
        operand
        true
        operand
        asserted
        operand
        NullPointerException
        operand
        operand
        copied
        miss

        """)
    }

    private func assertImportedTypeOperators(in ctx: CompilationContext) throws {
        let kir = try #require(ctx.kir)
        func body(_ name: String) throws -> [KIRInstruction] {
            let target = ctx.interner.intern(name)
            return try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration, function.name == target else { return nil }
                return function
            }.first, "Imported KLIB function \(name)").body
        }

        let runtimeCalls: [(name: String, callee: String, token: Int64, canThrow: Bool)] = [
            ("erasedIs", "kk_op_is", RuntimeTypeCheckToken.stringBase, false),
            ("typedIs", "kk_op_is", RuntimeTypeCheckToken.anyBase, false),
            ("notIs", "kk_op_is", RuntimeTypeCheckToken.stringBase, false),
            ("cast", "kk_op_cast", RuntimeTypeCheckToken.stringBase, true),
            ("castNullable", "kk_op_cast", RuntimeTypeCheckToken.encode(base: RuntimeTypeCheckToken.stringBase, nullable: true), true),
            ("safeCast", "kk_op_safe_cast", RuntimeTypeCheckToken.stringBase, false),
            ("erasedSafeCast", "kk_op_safe_cast", RuntimeTypeCheckToken.stringBase, false),
        ]
        for check in runtimeCalls {
            let instructions = try body(check.name)
            let callee = ctx.interner.intern(check.callee)
            let calls = instructions.compactMap { instruction -> ([KIRExprID], KIRExprID?, Bool)? in
                guard case let .call(_, name, arguments, result, canThrow, _, _, _) = instruction,
                      name == callee else { return nil }
                return (arguments, result, canThrow)
            }
            try #require(calls.count == 1, "\(check.name) has \(calls.count) runtime calls")
            let (arguments, result, canThrow) = calls[0]
            try #require(arguments.count == 2, "\(check.name)")
            #expect(kir.arena.expr(arguments[1]) == .intLiteral(check.token), "\(check.name)")
            #expect(canThrow == check.canThrow, "\(check.name)")
            let negatesResult = instructions.contains { instruction in
                guard case let .binary(.equal, lhs, rhs, _) = instruction else { return false }
                return lhs == result && kir.arena.expr(rhs) == .boolLiteral(false)
            }
            #expect(negatesResult == (check.name == "notIs"), "\(check.name)")
        }

        let nullAssert = try body("assertNotNull")
        #expect(nullAssert.contains { if case .nullAssert = $0 { true } else { false } })
        let discard = try body("discard")
        #expect(discard.contains { if case .constValue(_, .unit) = $0 { true } else { false } })
        let smartCast = try body("smartCast")
        #expect(smartCast.contains { instruction in
            guard case let .copy(from, to) = instruction else { return false }
            return kir.arena.exprTypes[from] == ctx.sema?.types.nullableAnyType
                && kir.arena.exprTypes[to] == ctx.sema?.types.stringType
        })
    }
}
