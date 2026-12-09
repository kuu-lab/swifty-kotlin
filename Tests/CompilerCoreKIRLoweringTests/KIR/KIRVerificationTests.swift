#if canImport(Testing)
@testable import CompilerCore
import Testing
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

    @Test
    func testUnresolvableCalleeIsReported() {
        let interner = StringInterner()
        let arena = KIRArena()
        let unknownRuntimeName = interner.intern(
            interner.resolve(KIRRuntimeFunction.unboxInt.name(in: interner)) + "_unresolvable"
        )
        let module = makeModule(arena: arena, interner: interner, body: [
            .call(
                callee: unknownRuntimeName,
                arguments: [],
                result: nil,
                canThrow: false
            ),
            .returnUnit,
        ])
        let failures = KIRVerifier.verify(module: module, symbols: nil, interner: interner)
        #expect(failures.contains { $0.kind == .unresolvableCallee })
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
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierSmoke")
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
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierNestedBigArity")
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
        let ctx = makeContextFromSource(source, moduleName: "KIRVerifierWhenCast")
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
    func leanLabelsMatchSwiftForForwardBranchesDuplicatesAndInlineMarkers() throws {
        let value = KIRExprID(rawValue: 0)
        let marker = KIRExternalLoopJump.marker(for: 9)
        let body: [KIRInstruction] = [
            .jump(9),
            .label(2),
            .jumpIfEqual(lhs: value, rhs: value, target: marker),
            .label(2),
            .beginNonLocalReturnScope(value: value, target: 100),
            .jumpIfNotNull(value: value, target: 20),
            .jump(marker),
            .label(9),
            .jump(0),
            .jump(Int32.max),
            .label(Int32.max),
        ]

        for inlineOnly in [false, true] {
            let expected = inlineOnly ? [2, 3, 5, 8] : [2, 3, 5, 6, 8]
            for limit in [0, 2, 20] {
                let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(
                    in: body, inlineOnly: inlineOnly, limit: limit
                ))
                let swift = LeanKIRLabelVerifier.fallbackFailureIndices(in: body, inlineOnly: inlineOnly, limit: limit)
                #expect(lean == swift)
                #expect(lean == Array(expected.prefix(limit)))
            }
        }

        let malformed: [KIRInstruction] = [.jump(Int32.min)]
        let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(in: malformed, inlineOnly: true, limit: 20))
        #expect(lean == [0])
        #expect(lean == LeanKIRLabelVerifier.fallbackFailureIndices(in: malformed, inlineOnly: true, limit: 20))
    }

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

    @Test
    func leanLabelsMatchSwiftOnLoweredKIR() throws {
        let ctx = try loweringContext(from: """
            fun choose(n: Int): Int {
                while (n < 0) return 1
                return if (n == 0) 2 else 3
            }
            """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let function = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration, ctx.interner.resolve(function.name) == "choose" else {
                return nil
            }
            return function
        }.first)
        #expect(function.body.contains { instruction in
            if case .label = instruction { return true }
            return false
        })
        #expect(function.body.contains { instruction in
            switch instruction {
            case .jump, .jumpIfEqual, .jumpIfNotNull: true
            default: false
            }
        })
        let lean = try #require(LeanKIRLabelVerifier.leanFailureIndices(
            in: function.body, inlineOnly: function.isInlineOnly, limit: 20
        ))
        let swift = LeanKIRLabelVerifier.fallbackFailureIndices(in: function.body, inlineOnly: function.isInlineOnly, limit: 20)
        #expect(lean.isEmpty)
        #expect(lean == swift)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // header: not inline-only, budget 4; one jump (kind 1) to undefined label 9 -> failure
        let input = KIRLabelVerificationInput(words: [0, 4, 0, 1, 9])
        let result = LeanParser.runScan(input)
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.failures == [0])
        // malformed row width -> invalid
        let malformed = LeanParser.runScan(KIRLabelVerificationInput(words: [0, 4, 0]))
        #expect(malformed?.valid == 0)
    }

}
private extension LeanKIRLabelVerifier {
    static func fallbackFailureIndices(in body: [KIRInstruction], inlineOnly: Bool, limit: Int) -> [Int] {
        guard limit > 0 else { return [] }
        let defined = Set(body.compactMap { instruction -> Int32? in
            if case let .label(id) = instruction { return id }
            return nil
        })
        var seen: Set<Int32> = []
        var failures: [Int] = []
        for (index, instruction) in body.enumerated() {
            switch instruction {
            case let .label(id):
                if !seen.insert(id).inserted { failures.append(index) }
            case let .jump(target):
                let external = inlineOnly && target != Int32.min && KIRExternalLoopJump.label(for: target) != nil
                if !external, !defined.contains(target) { failures.append(index) }
            case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                if !defined.contains(target) { failures.append(index) }
            default:
                break
            }
            if failures.count == limit { break }
        }
        return failures
    }
}

@Suite struct KIRBoundIdentityTests {
    @Test func itableAndVtableChooseTheMatchingBound() throws {
        let ctx = makeBoundIdentityContext("""
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        open class Base : Bounded {
            override fun <T : CharSequence> echo(value: T): T = value
            override fun <T : Number> echo(value: T): T = value
        }
        class Child : Base() {
            override fun <E : Number> echo(value: E): E = value
        }
        class Wrapped(base: Bounded) : Bounded by base
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        func owner(_ name: String) throws -> SymbolID {
            try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }
        func methods(_ name: String) -> [SymbolID] {
            sema.symbols.lookupAll(fqName: [name, "echo"].map(ctx.interner.intern))
        }
        let base = try owner("Base")
        let child = try owner("Child")
        let childMethod = try #require(methods("Child").first)
        let childSignature = try #require(sema.symbols.functionSignature(for: childMethod))
        let childLayout = try #require(sema.symbols.nominalLayout(for: child))
        for method in methods("Bounded") {
            let signature = try #require(sema.symbols.functionSignature(for: method))
            let target = try #require(kirFindOverrideMethod(for: method, in: base, sema: sema, interner: ctx.interner))
            let targetSignature = try #require(sema.symbols.functionSignature(for: target))
            #expect(methodUpperBoundsMatch(source: signature, target: targetSignature,
                                          sourceOwner: try owner("Bounded"), targetOwner: base, types: sema.types))
            let numberBound = methodUpperBoundsMatch(source: signature, target: childSignature,
                                                    sourceOwner: try owner("Bounded"), targetOwner: child, types: sema.types)
            #expect(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner) == (numberBound ? childMethod : target))
            #expect((childLayout.vtableSlots[target] == childLayout.vtableSlots[childMethod]) == numberBound)
        }
        let wrapped = try owner("Wrapped")
        for forwarder in sema.symbols.classDelegationForwardingMethodSymbols(forClass: wrapped) {
            let info = try #require(sema.symbols.classDelegationForwardingMethodInfo(for: forwarder))
            let signature = try #require(sema.symbols.functionSignature(for: info.interfaceMethodSymbol))
            let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwarder })
            let targets = kirCalls(in: function.body).compactMap(\.symbol).filter {
                sema.symbols.symbol($0)?.name == ctx.interner.intern("echo") && $0 != forwarder
            }
            #expect(!targets.isEmpty)
            for target in targets {
                let targetOwner = try #require(sema.symbols.parentSymbol(for: target))
                guard sema.symbols.classDelegationForwardingMethodInfo(for: target) == nil else { continue }
                let targetSignature = try #require(sema.symbols.functionSignature(for: target))
                #expect(methodUpperBoundsMatch(source: signature, target: targetSignature,
                                              sourceOwner: try owner("Bounded"), targetOwner: targetOwner, types: sema.types))
            }
        }
    }

    @Test func inheritedImplementationUsesTheConcreteInterfaceArguments() throws {
        let ctx = makeBoundIdentityContext("""
        interface Generic<A> { fun <T : A> echo(value: T): T }
        open class Base<B> { open fun <T : B> echo(value: T): T = value }
        class Child : Base<Number>(), Generic<Number>
        class Wrapped(base: Generic<Number>) : Generic<Number> by base
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let method = try #require(ctx.symbol("Generic.echo"))
        let implementation = try #require(ctx.symbol("Base.echo"))
        let child = try #require(ctx.symbol("Child"))
        #expect(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner) == implementation)
        let wrapped = try #require(ctx.symbol("Wrapped"))
        let forwarder = try #require(sema.symbols.classDelegationForwardingMethodSymbols(forClass: wrapped).first)
        let module = try #require(ctx.kir)
        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwarder })
        #expect(kirCalls(in: function.body).contains { $0.symbol == implementation },
                "Expected \(implementation), got: \(kirCalls(in: function.body).compactMap(\.symbol)); body: \(function.body)")
    }

    @Test func methodBindersDoNotMatchDifferentParameterShapes() throws {
        let ctx = makeBoundIdentityContext("""
        class Box<T>
        interface Input {
            fun <T : Number> echo(value: T): T
            fun <T : Number> echo(value: Box<T>): Box<T>
            fun <T : CharSequence> echo(value: T): T
        }
        open class Base : Input {
            override fun <T : Number> echo(value: T): T = value
            override fun <T : Number> echo(value: Box<T>): Box<T> = value
            override fun <T : CharSequence> echo(value: T): T = value
        }
        class Child : Base() {
            override fun <E : Number> echo(value: Box<E>): Box<E> = value
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Child"))
        let override = try #require(ctx.symbol("Child.echo"))
        let layout = try #require(sema.symbols.nominalLayout(for: child))
        let baseMethods = sema.symbols.lookupAll(fqName: ["Base", "echo"].map(ctx.interner.intern))
        for base in baseMethods {
            let signature = try #require(sema.symbols.functionSignature(for: base))
            let isBox: Bool = if case .classType = sema.types.kind(of: signature.parameterTypes[0]) { true } else { false }
            #expect((layout.vtableSlots[base] == layout.vtableSlots[override]) == isBox)
        }
        for method in sema.symbols.lookupAll(fqName: ["Input", "echo"].map(ctx.interner.intern)) {
            let signature = try #require(sema.symbols.functionSignature(for: method))
            let isBox: Bool = if case .classType = sema.types.kind(of: signature.parameterTypes[0]) { true } else { false }
            let target = try #require(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner))
            #expect((target == override) == isBox)
        }
    }


    @Test func methodBinderAlignmentPreservesDeclarationVariance() throws {
        let ctx = makeBoundIdentityContext("""
        class Payload<out T>
        interface Variant { fun <T : Number> read(value: Payload<out T>): Int }
        open class Base : Variant {
            override fun <T : Number> read(value: Payload<out T>): Int = 1
        }
        class Child : Base() {
            override fun <E : Number> read(value: Payload<E>): Int = 2
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Child"))
        let baseMethod = try #require(ctx.symbol("Base.read"))
        let override = try #require(ctx.symbol("Child.read"))
        let interface = try #require(ctx.symbol("Variant.read"))
        let layout = try #require(sema.symbols.nominalLayout(for: child))
        #expect(layout.vtableSlots[baseMethod] == layout.vtableSlots[override])
        #expect(kirFindOverrideMethod(for: interface, in: child, sema: sema, interner: ctx.interner) == override)
    }


    @Test func upperBoundIdentityPreservesDeclarationVariance() throws {
        let ctx = makeBoundIdentityContext("""
        interface Payload<out A>
        interface Variant { fun <T : Payload<out Number>> echo(value: T): T }
        class Impl : Variant {
            override fun <E : Payload<Number>> echo(value: E): E = value
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let impl = try #require(ctx.symbol("Impl"))
        let method = try #require(ctx.symbol("Variant.echo"))
        let override = try #require(ctx.symbol("Impl.echo"))
        #expect(kirFindOverrideMethod(for: method, in: impl, sema: sema, interner: ctx.interner) == override)
    }

    @Test func rigidTypeParameterDoesNotStealConcreteInterfaceSlot() throws {
        let ctx = makeBoundIdentityContext("""
        interface A<T> { fun foo(t: T): Int }
        interface B { fun foo(t: Int): Int = 2 }
        class C<T> : A<T>, B {
            override fun foo(t: T): Int = 1
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bFoo = try #require(ctx.symbol("B.foo"))
        let c = try #require(ctx.symbol("C"))
        let cFoo = try #require(ctx.symbol("C.foo"))
        #expect(kirFindOverrideMethod(for: bFoo, in: c, sema: sema, interner: ctx.interner) == bFoo)
        let aFoo = try #require(ctx.symbol("A.foo"))
        #expect(kirFindOverrideMethod(for: aFoo, in: c, sema: sema, interner: ctx.interner) == cFoo)
    }

    @Test func objectLiteralCapturedTypeParameterDoesNotStealInterfaceSlot() throws {
        let ctx = makeBoundIdentityContext("""
        interface A<T> { fun foo(t: T): Int }
        interface B { fun foo(t: Int): Int = 2 }
        inline fun <reified T> makeB(): B = object : A<T>, B {
            override fun foo(t: T): Int = 1
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let objectSymbol = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.flags.contains(.objectLiteralSynthetic)
        }?.id)
        let objectFoo = try #require(sema.symbols.allSymbols().first {
            $0.kind == .function
                && $0.name == ctx.interner.intern("foo")
                && sema.symbols.parentSymbol(for: $0.id) == objectSymbol
        }?.id)
        let aFoo = try #require(ctx.symbol("A.foo"))
        let bFoo = try #require(ctx.symbol("B.foo"))
        #expect(kirFindOverrideMethod(for: aFoo, in: objectSymbol, sema: sema, interner: ctx.interner) == objectFoo)
        #expect(kirFindOverrideMethod(for: bFoo, in: objectSymbol, sema: sema, interner: ctx.interner) == bFoo)
    }

}
#endif
