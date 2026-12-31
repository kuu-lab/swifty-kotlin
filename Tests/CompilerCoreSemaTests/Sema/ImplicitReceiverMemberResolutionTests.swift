#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct ImplicitReceiverMemberScopeFallbackTests {
    @Test func outerExtensionGroupingPreservesFirstReceiverAndDuplicateSymbols() {
        let a = TypeID(rawValue: 42)
        let b = TypeID(rawValue: 7)
        let c = TypeID(rawValue: 19)
        let one = SymbolID(rawValue: 11)
        let two = SymbolID(rawValue: 12)
        let three = SymbolID(rawValue: 13)
        #expect(CallTypeChecker.groupOuterExtensionCandidates([]).isEmpty)
        let groups = CallTypeChecker.groupOuterExtensionCandidates([
            (one, a), (two, b), (three, a), (one, c),
            (one, a), (one, b), (three, c),
        ])
        #expect(groups.map(\.receiverType) == [a, b, c])
        #expect(groups.map(\.symbols) == [[one, three, one], [two, one], [one, three]])
    }

    private func makeIsolatedContext(_ source: String) -> CompilationContext {
        makeIsolatedContext([source])
    }

    private func makeIsolatedContext(_ sources: [String]) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    @Test(arguments: [
        "fun S.read(n: Int): String",
        "fun read(s: S, n: Int): String",
    ])
    func requireFallsThroughToBundledTopLevelOverload(declaration: String) throws {
        let source = """
        interface S { fun require(n: Long) }
        \(declaration) {
            require(n >= 0) { "neg: $n" }
            return "a"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "require", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "require"])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    @Test(arguments: ["require", "acquire"])
    func inapplicableMemberDoesNotHideTopLevelFunction(memberName: String) throws {
        let ctx = makeIsolatedContext("""
        interface S { fun \(memberName)(n: Long) }
        fun require(value: Boolean, message: () -> String) {}
        fun S.read(n: Int): String {
            require(n >= 0) { "neg: $n" }
            return "a"
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "require", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["require"])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    @Test func fallbackContextualizesImplicitLambdaParameter() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun convert(n: Long, block: (Long) -> Long): Long }
        fun convert(value: Boolean, block: (String) -> String): String = block("ok")
        fun S.read(): String = convert(true) { it }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "convert", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["convert"])
        let lambda = try #require(firstExprID(in: ast) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        })
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected contextual function type")
            return
        }
        #expect(function.params == [sema.types.stringType])
        #expect(function.returnType == sema.types.stringType)
    }

    @Test func inapplicableClassMemberDoesNotHideOuterScopeFunction() throws {
        let ctx = makeIsolatedContext("""
        fun require(value: Boolean, message: () -> String) {}
        class S {
            fun require(n: Long) {}
            fun read(n: Int): String {
                require(n >= 0) { "neg: $n" }
                return "a"
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "require", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["require"])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    @Test func applicableMemberKeepsPrecedenceOverMoreSpecificTopLevelFunction() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun pick(value: Any): Int }
        fun pick(value: String): String = value
        fun S.read(): Int = pick("ok")
        fun S.readName(value: String): Int = pick(value)

        class Inner
        class Outer {
            fun regular(n: Int): Int = n
            fun Inner.extensionMember(n: Int): Int = n
        }
        fun <R> withOuter(block: Outer.() -> R): R = Outer().block()
        fun <R> withInner(block: Inner.() -> R): R = Inner().block()
        fun outerRegular(): Int = withOuter { withInner { regular(1) } }
        fun outerExtension(): Int = withOuter { withInner { extensionMember(2) } }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .call(target, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(target) else { return false }
            return ctx.interner.resolve(name) == "pick"
        }
        #expect(calls.count == 2)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["S", "pick"])
            #expect(sema.bindings.implicitReceiverMemberNames[call] != nil)
        }
        let outerClass = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Outer")]))
        let innerClass = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Inner")]))
        let outerType = sema.types.make(.classType(ClassType(classSymbol: outerClass, args: [], nullability: .nonNull)))
        let innerType = sema.types.make(.classType(ClassType(classSymbol: innerClass, args: [], nullability: .nonNull)))
        var expectedCalls: [(SymbolID, [TypeID])] = []
        for name in ["regular", "extensionMember"] {
            let ref = try #require(nameRefCallExprID(named: name, in: ast, interner: ctx.interner))
            let callee = try #require(sema.bindings.callBinding(for: ref)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName.map { ctx.interner.resolve($0) } == ["Outer", name])
            let outerReceiver = try #require(sema.bindings.implicitReceiverOuterReceiver(for: ref))
            #expect(sema.bindings.captureSymbolsByExpr.values.contains { $0.contains(outerReceiver) })
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            if name == "regular" {
                #expect(sema.bindings.implicitReceiverMemberNames[ref] == ctx.interner.intern(name))
                #expect(sema.symbols.memberExtensionOwnerSymbol(for: callee) == nil)
                #expect(signature.receiverType == outerType)
                expectedCalls.append((callee, [outerType, sema.types.intType]))
            } else {
                // The active Inner receiver is not the member's Outer owner.
                // The selected member extension has an independent dispatch receiver.
                #expect(sema.symbols.memberExtensionOwnerSymbol(for: callee) == outerClass)
                #expect(signature.receiverType == innerType)
                expectedCalls.append((callee, [outerType, innerType, sema.types.intType]))
            }
            #expect(sema.bindings.exprType(for: ref) == sema.types.intType)
        }
        try BuildKIRPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for (callee, expectedTypes) in expectedCalls {
            // Select the nested receiver lambdas by their typed parameter
            // contract, not generated names or reflection adapter calls.
            let actual = findAllKIRFunctions(in: kir).flatMap { function -> [[TypeID?]] in
                guard function.params.contains(where: { $0.type == outerType }),
                      function.params.contains(where: { $0.type == innerType })
                else { return [] }
                return function.body.compactMap { instruction -> [TypeID?]? in
                    let arguments: [KIRExprID]
                    switch instruction {
                    case let .call(symbol, _, args, _, _, _, _, _) where symbol == callee:
                        arguments = args
                    case let .virtualCall(symbol, _, receiver, args, _, _, _, _) where symbol == callee:
                        arguments = [receiver] + args
                    default: return nil
                    }
                    for (argument, receiverType) in zip(arguments, expectedTypes.dropLast()) {
                        guard case let .symbolRef(symbol)? = kir.arena.expr(argument) else {
                            Issue.record("Expected implicit receiver argument to be a lambda parameter")
                            continue
                        }
                        #expect(function.params.contains { $0.symbol == symbol && $0.type == receiverType })
                    }
                    return arguments.map { kir.arena.exprType($0) }
                }
            }
            #expect(actual == [expectedTypes.map(Optional.some)])
        }
    }

    @Test func conditionalIntegerArgumentRetainsMemberContext() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun pick(value: Long): Int }
        fun pick(value: Int): String = "outer"
        fun S.read(): Int = pick(if (true) 1 else 2)
        class A
        class B
        class GroupOwner {
            fun A.groupPick(value: Int): Int = value
            fun A.groupPick(value: Boolean): String = "A"
            fun B.groupPick(value: Boolean): Int = 1
            fun A.readA(): String = groupPick(true)
            fun B.readB(): Int = groupPick(true)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["S", "pick"])

        let groupOwner = try #require(ctx.symbol("GroupOwner"))
        let a = try #require(ctx.symbol("A"))
        let b = try #require(ctx.symbol("B"))
        let groupCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("groupPick")
        }
        #expect(groupCalls.count == 2)
        var receiverSymbols = Set<SymbolID>()
        for binding in groupCalls {
            #expect(sema.symbols.memberExtensionOwnerSymbol(for: binding.chosenCallee) == groupOwner)
            #expect(binding.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes == [sema.types.booleanType])
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal member extension receiver")
                continue
            }
            receiverSymbols.insert(receiverClass.classSymbol)
            if receiverClass.classSymbol == a {
                #expect(signature.returnType == sema.types.stringType)
            } else {
                #expect(receiverClass.classSymbol == b)
                #expect(signature.returnType == sema.types.intType)
            }
        }
        #expect(receiverSymbols == Set([a, b]))
    }

    @Test func nestedCallRetainsMemberExpectedReceiverType() throws {
        let ctx = makeIsolatedContext("""
        class Text(val length: Int)
        class Box<T>
        fun <T> wrap(block: T.() -> Int): Box<T> = Box<T>()
        class S(val length: Int) { fun pick(box: Box<Text>): Int = 7 }
        fun pick(box: Int): Int = 0
        fun S.read(): Int = pick(wrap { length })
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["S", "pick"])
        let length = try lambdaLengthExpr(in: ast)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: length) == nil)
        let property = try #require(sema.bindings.identifierSymbol(for: length))
        #expect(sema.symbols.symbol(property)?.fqName.map { ctx.interner.resolve($0) } == ["Text", "length"])
        #expect(sema.bindings.implicitReceiverMemberNames[length] == ctx.interner.intern("length"))
        #expect(sema.bindings.exprType(for: length) == sema.types.intType)
    }

    private func lambdaLengthExpr(in ast: ASTModule) throws -> ExprID {
        let lambda = try #require(firstExprID(in: ast) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        })
        let lambdaBody: ExprID? = if case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(lambda) { body } else { nil }
        let body = try #require(lambdaBody)
        if case let .blockExpr(statements, trailing, _) = ast.arena.expr(body) {
            return try #require(trailing ?? statements.last)
        }
        return body
    }

    @Test func samMemberKeepsPrecedence() throws {
        let ctx = makeIsolatedContext("""
        fun interface Action { fun run(n: Int): Int }
        interface S { fun choose(block: Action): Int }
        fun choose(block: (Int) -> Int): String = "outer"
        fun S.read(): Int = choose { n -> n }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["S", "choose"])
    }

    @Test func samFunctionValueDoesNotSelectTopLevelFunction() throws {
        let ctx = makeIsolatedContext("""
        fun interface Action { fun run(n: Int): Int }
        interface S { fun choose(block: Action): Int }
        fun choose(block: (Int) -> Int): String = "outer"
        fun S.read(action: (Int) -> Int): Int = choose(action)
        """)
        try runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let topLevel = try #require(ctx.symbol("choose"))
        let chosen = sema.bindings.callBinding(for: call)?.chosenCallee
        #expect(chosen != topLevel)
        if let chosen {
            #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["S", "choose"])
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        } else {
            // KUU-1972 tracks the existing function-value SAM conversion gap.
            // Until conversion succeeds, keep the member's error rather than
            // incorrectly resolving the same-name top-level function.
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }

    @Test func fallbackLambdaDoesNotRetainInapplicableMemberReceiver() throws {
        let ctx = makeIsolatedContext("""
        class A
        class Text(val length: Int)
        class S(val length: Int) {
            fun convert(n: Long, block: A.() -> Int): Int = 0
        }
        fun convert(value: Boolean, block: Text.() -> Int): Int = Text(2).block()
        fun S.read(): Int = convert(true) { length }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let length = try lambdaLengthExpr(in: ast)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: length) == nil)
        let symbol = try #require(sema.bindings.identifierSymbols[length])
        #expect(sema.symbols.symbol(symbol)?.fqName.map { ctx.interner.resolve($0) } == ["Text", "length"])
    }

    @Test func ambiguousMemberOverloadsDoNotFallThrough() throws {
        let ctx = makeIsolatedContext("""
        interface S {
            fun pick(value: String?, other: Any?): Int
            fun pick(value: Any?, other: String?): Int
        }
        fun pick(value: Any?, other: Any?): String = "outer"
        fun S.read() { pick(null, null) }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0003"], "\(ctx.diagnostics.diagnostics)")
    }

    @Test func incompatibleExpectedReturnTypeDoesNotSelectTopLevelFunction() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun pick(value: Any): Int }
        fun pick(value: String): String = value
        fun S.read(): String = pick("ok")
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An applicable member must keep precedence despite its return type")
    }

    @Test(arguments: ["import lib.pick", "import lib.*"])
    func inapplicableMemberFallsThroughToImportedFunction(imports: String) throws {
        let ctx = makeIsolatedContext([
            "package lib; fun pick(value: Boolean): String = \"outer\"",
            """
            package app
            \(imports)
            interface S { fun pick(value: Long): Int }
            fun S.read(): String = pick(true)
            """,
        ])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["lib", "pick"])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    /// KUU-3758: kotlinc 2.4.20 resolves `pick(true)` to the top-level
    /// `pick(Boolean)` here — overload resolution picks the first scope tier
    /// containing an *applicable* candidate, so the inapplicable local
    /// `pick(Long)` does not hide the outer overload (same tower rule the
    /// implicit-member fallbacks above encode).
    @Test func inapplicableLocalFunctionDoesNotHideTopLevelFunction() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun pick(value: Long): Int }
        fun pick(value: Boolean): String = "outer"
        fun S.read() {
            fun pick(value: Long): Int = 7
            pick(true)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "pick", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["pick"])
        #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
    }

    @Test func inapplicableTopLevelFunctionStillRejectsCall() throws {
        let ctx = makeIsolatedContext("""
        interface S { fun pick(value: Long): Int }
        fun pick(value: String): String = value
        fun S.read() { pick(true) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }

    /// KUU-4331: excluding the other-file file-private `pick(Boolean)` must
    /// not let the argument-inapplicable implicit member `S.pick(Long)` bind
    /// silently — the call stays unresolved like kotlinc's no-viable-overload.
    @Test func filePrivateTopLevelFunctionRemainsUnavailable() throws {
        let ctx = makeIsolatedContext([
            "package lib; interface S { fun pick(value: Long): Int }; private fun pick(value: Boolean): Int = 7",
            "package lib; fun S.read() { pick(true) }",
        ])
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0023" })
    }
}

/// KUU-4504: an unqualified member property read/write or callable-property
/// invoke inside a nullable implicit-receiver scope is unsafe — kotlinc
/// reports "only safe (?.) or non-null asserted (!!.) calls are allowed".
/// Such a member also loses to a same-named member on a non-null outer
/// receiver, and `Any` members stay reachable on the nullable receiver.
@Suite struct ImplicitReceiverNullableMemberPropertyTests {
    private func makeContext(_ source: String) -> (ctx: CompilationContext, path: String) {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return (ctx, path)
    }

    @Test func nullableImplicitReceiverRejectsMemberPropertyRead() throws {
        let (ctx, _) = makeContext("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun viaNullableMemberProp(s: String?): Int = scopeOf(s) { length }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" })
    }

    @Test func nullableImplicitReceiverRejectsMemberPropertyWrites() throws {
        let (ctx, _) = makeContext("""
        class Box { var n: Int = 0; val ro: Int = 0 }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun writeVar(b: Box?): Unit = scopeOf(b) { n = 1 }
        fun compoundVar(b: Box?): Unit = scopeOf(b) { n += 1 }
        fun writeVal(b: Box?): Unit = scopeOf(b) { ro = 1 }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        // kotlinc reports UNSAFE_CALL on all three writes plus a second
        // val-reassignment error on `ro = 1`.
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0026" }.count == 3, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0014" }, "\(errors)")
    }

    @Test func nullableImplicitReceiverDoesNotOfferCallablePropertyInvoke() throws {
        let (ctx, path) = makeContext("""
        class Handler { val run: () -> Int = { 1 } }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun viaNullableCallableProperty(h: Handler?): Int = scopeOf(h) { run() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "expected an unsafe-call rejection")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("Handler.run"))
        let runCalleeIDs = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return ctx.interner.resolve(name) == "run"
        }
        // `run()` may fall through to a scope candidate (`kotlin.run`), but it
        // must never invoke the property through the nullable receiver.
        for callee in runCalleeIDs {
            #expect(sema.bindings.implicitReceiverMemberNames[callee] != ctx.interner.intern("run"))
            #expect(sema.bindings.identifierSymbol(for: callee) != property)
        }
    }

    /// A member on a nullable receiver is unsafe, so a same-named member on
    /// a non-null outer receiver still resolves — the unsafe inner member
    /// does not shadow it.
    @Test func nullableImplicitReceiverMemberYieldsToOuterSafeMember() throws {
        let (ctx, path) = makeContext("""
        class Outer { val length: Int = 99 }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun outerShadow(s: String?, o: Outer): Int = scopeOf(o) { scopeOf(s) { length } }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let outer = try #require(ctx.symbol("Outer.length"))
        let lengthRefIDs = allExprIDs(in: ast, path: path, ctx: ctx) { exprID, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return ctx.interner.resolve(name) == "length"
                && sema.bindings.exprType(for: exprID) != nil
        }
        #expect(lengthRefIDs.count == 1)
        let ref = try #require(lengthRefIDs.first)
        #expect(sema.bindings.identifierSymbol(for: ref) == outer)
    }

    /// The same precedence applies to callable properties: the unsafe inner
    /// `h.run` is skipped and the safe outer `o.run` is invoked.
    @Test func nullableImplicitReceiverCallablePropertyYieldsToOuterSafeMember() throws {
        let (ctx, path) = makeContext("""
        class Handler { val run: () -> Int = { 1 } }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun outerCallable(h: Handler?, o: Handler): Int = scopeOf(o) { scopeOf(h) { run() } }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let runCallIDs = allExprIDs(in: ast, path: path, ctx: ctx) { exprID, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _)? = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == "run"
                && sema.bindings.exprType(for: exprID) != nil
        }
        let call = try #require(runCallIDs.first)
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        guard case let .localValue(target) = binding.target else {
            Issue.record("Expected the callable property invoke target")
            return
        }
        // `run` resolves to the member through the outer non-null receiver.
        #expect(sema.symbols.symbol(target)?.name == ctx.interner.intern("run"))
    }

    /// `Any` members are callable on a nullable receiver: `toString` /
    /// `hashCode` / `equals` are declared on `Any?` and must keep resolving.
    @Test func nullableImplicitReceiverAnyMembersRemainCallable() throws {
        let (ctx, _) = makeContext("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun viaToString(s: String?): String = scopeOf(s) { toString() }
        fun viaHashCode(s: String?): Boolean = scopeOf(s) { hashCode() == hashCode() }
        fun viaEquals(s: String?): Boolean = scopeOf(s) { equals("x") }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}
#endif
