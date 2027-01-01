#if canImport(Testing)
@testable import CompilerCore
import Testing
import RuntimeABI
@testable import CompilerTestSupport

struct KIRVerifierTests {
    private func makeModule(
        arena: KIRArena,
        interner: StringInterner,
        body: [KIRInstruction],
        isInlineOnly: Bool = false
    ) -> KIRModule {
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 9000),
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: body,
            isSuspend: false,
            isInline: false,
            isInlineOnly: isInlineOnly
        )
        let declID = arena.appendDecl(.function(function))
        return KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
    }

    @Test
    func testDuplicateLabelIsReported() {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = makeModule(arena: arena, interner: interner, body: [
            .label(1),
            .label(1),
            .returnUnit,
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .duplicateLabel })
    }

    @Test
    func testUndefinedJumpTargetIsReported() {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = makeModule(arena: arena, interner: interner, body: [
            .jump(77),
            .returnUnit,
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .undefinedJumpTarget })
    }

    @Test
    func testExternalLoopJumpMarkerIsAllowedOnlyInInlineOnlyFunctions() {
        let interner = StringInterner()
        let inlineArena = KIRArena()
        let externalTarget = KIRExternalLoopJump.marker(for: 77)
        let inlineModule = makeModule(
            arena: inlineArena,
            interner: interner,
            body: [.jump(externalTarget), .returnUnit],
            isInlineOnly: true
        )
        #expect(KIRVerifier.verify(module: inlineModule, symbols: nil, interner: interner).isEmpty)

        let ordinaryArena = KIRArena()
        let ordinaryModule = makeModule(
            arena: ordinaryArena,
            interner: interner,
            body: [.jump(externalTarget), .returnUnit]
        )
        let failures = KIRVerifier.verify(module: ordinaryModule, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .undefinedJumpTarget })
    }

    @Test(arguments: [false, true])
    func minimumJumpOperandRequiresALocalDefinition(inlineOnly: Bool) {
        let interner = StringInterner()
        let missing = makeModule(
            arena: KIRArena(), interner: interner, body: [.jump(.min), .returnUnit], isInlineOnly: inlineOnly
        )
        let failures = KIRVerifier.verify(module: missing, symbols: nil, interner: interner)
        #expect(failures.map(\.kind) == [.undefinedJumpTarget])
        let local = makeModule(
            arena: KIRArena(), interner: interner, body: [.jump(.min), .label(.min), .returnUnit],
            isInlineOnly: inlineOnly
        )
        #expect(KIRVerifier.verify(module: local, symbols: nil, interner: interner).isEmpty)
    }

    @Test
    func testUndefinedRegisterReadIsReported() {
        let interner = StringInterner()
        let arena = KIRArena()
        let neverDefined = arena.appendExpr(.temporary(7), type: nil)
        let module = makeModule(arena: arena, interner: interner, body: [
            .returnValue(neverDefined),
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .undefinedRegisterRead })
    }

    @Test
    func testInstructionLocationCountMismatchIsReported() {
        let interner = StringInterner()
        let arena = KIRArena()
        var function = KIRFunction(
            symbol: SymbolID(rawValue: 9001),
            name: interner.intern("main"),
            params: [],
            returnType: TypeID(rawValue: 0),
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        function.instructionLocations = []
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .instructionLocationCountMismatch })
    }

    @Test(arguments: [false, true])
    func testUnresolvableCalleeIsReported(shift: Bool) throws {
        let interner = StringInterner()
        if shift { _ = interner.intern("unrelated_module_name") }
        let arena = KIRArena()
        let registered = interner.resolve(KIRRuntimeFunction.unboxInt.name(in: interner))
        let unknown = registered + "_unresolvable"
        let intrinsic = try #require(RuntimeABISpec.compilerInternalNonThrowingCalleeNames.sorted().first)
        let builtin = try #require(RuntimeABISpec.compilerInternalBuiltinCalleeNames.sorted().first)
        let body = [registered, unknown, intrinsic, builtin].map {
            KIRInstruction.call(callee: interner.intern($0), arguments: [], result: nil, canThrow: false)
        } + [.returnUnit]
        let module = makeModule(arena: arena, interner: interner, body: body)
        #expect(KIRVerifier.verify(module: module, symbols: nil, interner: interner) == [.init(
            kind: .unresolvableCallee,
            message: "main: call to '\(unknown)' does not resolve to a module function, an external link name, or a runtime ABI function"
        )])
    }

    @Test
    func shortNameAndDefaultLookupPreserveArgumentDiagnosticOrder() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let declarations: [(String, SymbolKind)] = [
            ("knownFunction", .function), ("<init>", .constructor), ("notCallable", .property),
        ]
        for (name, kind) in declarations {
            _ = symbols.define(
                kind: kind, name: interner.intern(name), fqName: [interner.intern("pkg"), interner.intern(name)],
                declSite: nil, visibility: .public
            )
        }
        let arena = KIRArena()
        let lhs = arena.appendExpr(.temporary(7), type: nil)
        let rhs = arena.appendExpr(.temporary(8), type: nil)
        let module = makeModule(arena: arena, interner: interner, body: [
            .call(callee: interner.intern("knownFunction"), arguments: [lhs, rhs], result: nil, canThrow: false),
            .call(callee: interner.intern("<init>$default"), arguments: [rhs], result: nil, canThrow: false),
            .call(callee: interner.intern("notCallable$default"), arguments: [lhs], result: nil, canThrow: false),
            .call(callee: interner.intern("notCallable"), arguments: [], result: nil, canThrow: false),
        ])
        func readFailure(_ id: KIRExprID) -> KIRVerificationFailure {
            .init(kind: .undefinedRegisterRead, message: "main: expression \(id.rawValue) is read but never defined in this function")
        }
        func calleeFailure(_ name: String) -> KIRVerificationFailure {
            .init(kind: .unresolvableCallee, message: "main: call to '\(name)' does not resolve to a module function, an external link name, or a runtime ABI function")
        }
        #expect(KIRVerifier.verify(module: module, symbols: symbols, interner: interner) == [
            readFailure(lhs), readFailure(rhs), readFailure(rhs),
            readFailure(lhs), calleeFailure("notCallable$default"), calleeFailure("notCallable"),
        ])
    }

    @Test
    func testSyntheticAccessorAndDefaultStubCalleesAreResolvable() {
        let interner = StringInterner()
        let arena = KIRArena()
        let receiver = arena.appendExpr(.temporary(0), type: nil)
        let getterSymbol = SyntheticSymbolScheme.propertyGetterAccessorSymbol(
            for: SymbolID(rawValue: 42)
        )
        let stubSymbol = SyntheticSymbolScheme.defaultStubSymbol(
            for: SymbolID(rawValue: 43)
        )
        let module = makeModule(arena: arena, interner: interner, body: [
            .constValue(result: receiver, value: .intLiteral(0)),
            .call(
                symbol: getterSymbol,
                callee: interner.intern("get"),
                arguments: [receiver],
                result: nil,
                canThrow: false
            ),
            .call(
                symbol: stubSymbol,
                callee: interner.intern("indexOf$default"),
                arguments: [],
                result: nil,
                canThrow: false
            ),
            .returnUnit,
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.isEmpty, "unexpected failures: \(failures)")
    }

    @Test
    func testWellFormedFunctionProducesNoFailures() {
        let interner = StringInterner()
        let arena = KIRArena()
        let value = arena.appendExpr(.temporary(0), type: nil)
        let result = arena.appendExpr(.temporary(1), type: nil)
        let module = makeModule(arena: arena, interner: interner, body: [
            .constValue(result: value, value: .intLiteral(1)),
            .call(
                callee: KIRRuntimeFunction.unboxInt.name(in: interner),
                arguments: [value],
                result: result,
                canThrow: false
            ),
            .returnValue(result),
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.isEmpty, "unexpected failures: \(failures)")
    }

    @Test
    func testLoweringPhaseEmitsNoVerifierDiagnosticsForHelloWorld() throws {
        let source = """
        fun main() {
            println("hello")
        }
        """
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierSmoke", includeStdlib: true)
        try runToLowering(ctx)
        let kirDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-KIR-0003"
        }
        #expect(kirDiagnostics.isEmpty, "unexpected KIR verifier failures: \(kirDiagnostics)")
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func nestedBigArityFunctionTypedCallsDoNotReportUnresolvableCallee() throws {
        let source = """
        interface A
        object O : A

        typealias F<T> = (A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, A, T) -> String

        fun test(f: F<F<String>>): String =
            f(O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O) {
                _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, s ->
                s
            }

        fun box(): String {
            return test {
                _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, f ->
                f(O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, O, "OK")
            }
        }
        """
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierNestedBigArity", includeStdlib: true)
        try runToLowering(ctx)
        let kirDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-KIR-0003"
        }
        #expect(kirDiagnostics.isEmpty, "unexpected KIR verifier failures: \(kirDiagnostics)")
        let otherErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code != "KSWIFTK-KIR-0003"
        }
        #expect(otherErrors.isEmpty, "unexpected compiler errors: \(otherErrors)")
    }

    @Test
    func testWhenCastWithOnlyThrowingBranchesDoesNotReadUndefinedResult() throws {
        let source = """
        fun box(): String {
            when (1) {
                else -> throw Error()
            } as String
            return "OK"
        }

        fun lambdaCase() {
            val action = {
                when (1) {
                    else -> throw Error()
                } as String
            }
        }
        """
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierWhenCast", includeStdlib: true)
        try runToLowering(ctx)
        let kirDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-KIR-0003"
        }
        #expect(kirDiagnostics.isEmpty, "unexpected KIR verifier failures: \(kirDiagnostics)")
        let otherErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code != "KSWIFTK-KIR-0003"
        }
        #expect(otherErrors.isEmpty, "unexpected compiler errors: \(otherErrors)")
    }
}

extension KIRVerifierTests {
    @Test
    func leanLabelsShareVerifierBudgetAndDiagnosticOrder() {
        let interner = StringInterner()
        let arena = KIRArena()
        let read = arena.appendExpr(.temporary(7), type: nil)
        let body: [KIRInstruction] = [
            .label(1), .jumpIfEqual(lhs: read, rhs: read, target: 2), .label(1),
        ] + (100 ..< 125).map { .jump(Int32($0)) }
        var first = KIRFunction(
            symbol: SymbolID(rawValue: 9000), name: interner.intern("first"), params: [],
            returnType: TypeID(rawValue: 0), body: body, isSuspend: false, isInline: false
        )
        first.instructionLocations = []
        let second = KIRFunction(
            symbol: SymbolID(rawValue: 9001), name: interner.intern("second"), params: [],
            returnType: TypeID(rawValue: 0), body: [.jump(1000)], isSuspend: false, isInline: false
        )
        let decls = [arena.appendDecl(.function(first)), arena.appendDecl(.function(second))]
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: decls)], arena: arena)

        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        let readFailure = "first: expression \(read.rawValue) is read but never defined in this function"
        let expected: [KIRVerificationFailure] = [
            .init(kind: .instructionLocationCountMismatch, message: "first: instructionLocations has 0 entries for 28 instructions"),
            .init(kind: .undefinedJumpTarget, message: "first: jumpIfEqual to undefined label 2"),
            .init(kind: .undefinedRegisterRead, message: readFailure),
            .init(kind: .undefinedRegisterRead, message: readFailure),
            .init(kind: .duplicateLabel, message: "first: duplicate label 1"),
        ] + (100 ..< 115).map {
            .init(kind: .undefinedJumpTarget, message: "first: jump to undefined label \($0)")
        } + [.init(kind: .undefinedJumpTarget, message: "second: jump to undefined label 1000")]
        #expect(failures == expected)
    }

}
#endif
