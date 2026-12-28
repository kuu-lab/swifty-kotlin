@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

private struct TestFailure: Error {
    let message: String

    init(_ message: String) { self.message = message }
}

@Suite
struct TypeParameterCastErasureTests {
    private let source = """
        interface I1
        interface I2
        open class C
        class CI1I2 : C(), I1, I2

        fun <R : C> Any?.checked() where R : I1, R : I2 = this as R
        fun <R : C> Any?.safeCast() where R : I1, R : I2 = this as? R
        fun <R : C> Any?.nullableTarget() where R : I1, R : I2 = this as R?
        fun <S : C> Any?.singleBound() = this as S
        fun <U : C, T : U> Any?.transitiveBound() = this as T
        fun <T> Any?.unbounded() = this as T
        fun <T : Any> Any?.anyBound() = this as T
        """

    private func context() throws -> CompilationContext {
        let ctx = contextWithoutStdlib(source)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError)
        return ctx
    }

    private func contextWithoutStdlib(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func body(named name: String, in ctx: CompilationContext) throws -> [KIRInstruction] {
        try findKIRFunctionBody(named: name, in: try #require(ctx.kir), interner: ctx.interner)
    }

    private func castToken(
        named name: String, in ctx: CompilationContext,
        runtime: KIRRuntimeFunction
    ) throws -> Int64 {
        let calls = kirCalls(to: runtime, in: try body(named: name, in: ctx), interner: ctx.interner)
        #expect(calls.count == 1)
        let tokenExpr = try #require(calls.first?.arguments.last)
        guard case let .intLiteral(value) = try #require(ctx.kir).arena.expr(tokenExpr)
        else { throw TestFailure("expected literal runtime type token for \(name)") }
        return value
    }

    private func containsNullAssert(in body: [KIRInstruction]) -> Bool {
        body.contains { instruction in
            if case .nullAssert = instruction { return true }
            return false
        }
    }

    private func nominalCToken(ctx: CompilationContext, nullable: Bool) throws -> Int64 {
        let sema = try #require(ctx.sema)
        let cSymbol = try #require(ctx.symbol("C"))
        return RuntimeTypeCheckToken.encode(
            base: RuntimeTypeCheckToken.nominalBase,
            nullable: nullable,
            payload: RuntimeTypeCheckToken.stableNominalTypeID(symbol: cSymbol, sema: sema, interner: ctx.interner)
        )
    }

    @Test
    func checkedCastOnMultiBoundParameterChecksFirstUpperBound() throws {
        let ctx = try context()
        let token = try castToken(named: "checked", in: ctx, runtime: .opCast)
        #expect(token == (try nominalCToken(ctx: ctx, nullable: false)))
    }

    @Test
    func safeCastOnMultiBoundParameterChecksFirstUpperBound() throws {
        let ctx = try context()
        let token = try castToken(named: "safeCast", in: ctx, runtime: .opSafeCast)
        #expect(token == (try nominalCToken(ctx: ctx, nullable: false)))
    }

    @Test
    func checkedCastToNullableParameterTargetUsesNullableToken() throws {
        let ctx = try context()
        let token = try castToken(named: "nullableTarget", in: ctx, runtime: .opCast)
        #expect(token == (try nominalCToken(ctx: ctx, nullable: true)))
    }

    @Test
    func singleBoundParameterChecksTheBound() throws {
        let ctx = try context()
        let token = try castToken(named: "singleBound", in: ctx, runtime: .opCast)
        #expect(token == (try nominalCToken(ctx: ctx, nullable: false)))
    }

    @Test
    func transitiveParameterBoundResolvesToRuntimeCheckableBound() throws {
        let ctx = try context()
        let token = try castToken(named: "transitiveBound", in: ctx, runtime: .opCast)
        #expect(token == (try nominalCToken(ctx: ctx, nullable: false)))
    }

    @Test
    func unboundedParameterKeepsErasureCopy() throws {
        let ctx = try context()
        let fnBody = try body(named: "unbounded", in: ctx)
        #expect(!containsNullAssert(in: fnBody))
    }

    /// KUU-3534: a null-to-non-null cast is a NullPointerException, matching
    /// Kotlin/JVM — the erased cast helper's ClassCastException is for
    /// delegated property boundaries, not `as` casts.
    @Test
    func anyBoundParameterUsesNullAssertion() throws {
        let ctx = try context()
        let fnBody = try body(named: "anyBound", in: ctx)
        #expect(containsNullAssert(in: fnBody))
    }

    @Test(arguments: [false, true], [false, true])
    func uncheckedCastKeepsDirectAndDefinitelyNonNullTargetsDistinct(dnn: Bool, isSafe: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let symbol = defineSemanticSymbol(
            in: fixture, kind: .typeParameter, fqName: ["probe", "T"]
        )
        let parameter = fixture.types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nullable)))
        let target = dnn ? fixture.types.make(.intersection([parameter, fixture.types.anyType])) : parameter
        if dnn {
            #expect(kirDefinitelyNotNullTypeParameter(of: target, sema: fixture.sema) == parameter)
        }
        let typeRef = fixture.astArena.appendTypeRef(
            .named(path: [fixture.interner.intern("T")], args: [], nullable: false)
        )
        let operand = appendTypedExpr(.nullLiteral(range), type: fixture.types.nullableAnyType, fixture: fixture)
        let resultType = isSafe ? fixture.types.nullableAnyType : target
        let cast = appendTypedExpr(
            .asCast(expr: operand, type: typeRef, isSafe: isSafe, range: range),
            type: resultType, fixture: fixture
        )
        fixture.bindings.bindCastTargetType(cast, type: target)
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.exprLowerer.lowerAsCastExpr(
            exprToCast: operand, typeRefID: typeRef, isSafe: isSafe,
            exprID: cast, boundType: resultType,
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, propertyConstantInitializers: [:],
            instructions: &instructions
        )
        let last = try #require(instructions.last)
        if dnn, !isSafe {
            guard case let .nullAssert(_, actualResult) = last else {
                Issue.record("A checked definitely-non-null cast must assert nullability")
                return
            }
            #expect(actualResult == result)
        } else {
            guard case let .copy(_, actualResult) = last else {
                Issue.record("A nullable or safe erased cast must keep its value")
                return
            }
            #expect(actualResult == result)
        }
        #expect(fixture.kirArena.exprType(result) == resultType)
    }

    @Test
    func definitelyNotNullArgumentUsesNullAssertion() throws {
        let source = """
            interface Param<T : Any>
            fun <T> queryParam(param: Param<T & Any>): T = null as T
            fun <T> queryNullable(param: Param<T & Any>): T? = null as T?
            """
        let ctx = contextWithoutStdlib(source)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError)

        let fnBody = try body(named: "queryParam", in: ctx)
        #expect(containsNullAssert(in: fnBody))
    }

    @Test
    func definitelyNotNullArgumentDoesNotRejectNullableCastTarget() throws {
        let source = """
            interface Param<T : Any>
            fun <T> queryNullable(param: Param<T & Any>): T? = null as T?
            """
        let ctx = contextWithoutStdlib(source)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError)

        let fnBody = try body(named: "queryNullable", in: ctx)
        #expect(!containsNullAssert(in: fnBody))
    }
}

@Suite
struct FunctionTypeIsCheckLoweringTests {
    @Test(arguments: [false, true], ["is", "!is", "when-is", "when-!is"])
    func testKnownFunctionChecksOnlyCheckNullability(nullableTarget: Bool, context: String) throws {
        let target = nullableTarget ? "((Int) -> Int)?" : "(Int) -> Int"
        let expression: String
        switch context {
        case "when-is": expression = "when (x) { is \(target) -> true; else -> false }"
        case "when-!is": expression = "when (x) { !is \(target) -> true; else -> false }"
        default: expression = "x \(context) \(target)"
        }
        let ctx = try kirContext(from: "fun check(x: ((Int) -> Int)?): Boolean = \(expression)", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        let calls = kirCalls(to: .opIs, in: body, interner: ctx.interner)
        #expect(calls.count == 1)
        let token = try #require(calls.first?.arguments.last)
        let expected = RuntimeTypeCheckToken.encode(base: RuntimeTypeCheckToken.anyBase, nullable: nullableTarget)
        #expect(module.arena.expr(token) == .intLiteral(expected))
    }

    @Test
    func nonNullableReifiedTokenUsesCapturedValueOrOneTypedSymbolRef() {
        let fixture = makeKIRDirectLoweringFixture()
        let tokenSymbol = SymbolID(rawValue: 301)
        let intType = fixture.types.make(.primitive(.int, .nonNull))
        #expect(intType == fixture.types.intType)
        var instructions: [KIRInstruction] = []
        func lowerToken() -> KIRExprID {
            fixture.driver.exprLowerer.lowerReifiedTypeCheckTokenExpr(
                tokenSymbol: tokenSymbol, nullable: false, sema: fixture.sema,
                interner: fixture.interner, arena: fixture.kirArena, instructions: &instructions
            )
        }
        let raw = lowerToken()
        #expect(fixture.kirArena.exprType(raw) == intType)
        #expect(instructions == [.constValue(result: raw, value: .symbolRef(tokenSymbol))])
        let captured = fixture.kirArena.appendTemporary(type: intType)
        fixture.driver.ctx.setLocalValue(captured, for: tokenSymbol)
        instructions.removeAll()
        #expect(lowerToken() == captured)
        #expect(instructions.isEmpty)
    }

    @Test
    func testUnknownFunctionSignatureRetainsItsRuntimeToken() {
        let fixture = makeKIRDirectLoweringFixture()
        let target = fixture.types.make(.functionType(FunctionType(
            receiver: nil,
            params: [fixture.types.intType],
            returnType: fixture.types.intType,
            isSuspend: false,
            nullability: .nonNull
        )))
        #expect(fixture.driver.exprLowerer.runtimeIsCheckTargetType(
            subjectType: fixture.types.anyType,
            targetType: target,
            sema: fixture.sema
        ) == target)
    }

    @Test
    func testErasedSuspendFunctionCheckUsesSuspendAndArityToken() throws {
        let ctx = try kirContext(from: """
        @Suppress("CANNOT_CHECK_FOR_ERASED")
        fun check(value: Any): Boolean = value is suspend () -> Int
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, Comment(rawValue: "\(ctx.diagnostics.diagnostics)"))

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        let calls = kirCalls(to: .opIs, in: body, interner: ctx.interner)
        #expect(calls.count == 1)
        let token = try #require(calls.first?.arguments.last)
        let expected = RuntimeTypeCheckToken.encode(
            base: RuntimeTypeCheckToken.functionBase,
            nullable: false,
            payload: 0x100
        )
        #expect(module.arena.expr(token) == .intLiteral(expected))
    }

    @Test
    func testSuspendFunctionInterfaceCheckEncodesSuspendFlagAndArity() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.SuspendFunction0
        fun check(value: Any): Boolean = value is SuspendFunction0<*>
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, Comment(rawValue: "\(ctx.diagnostics.diagnostics)"))
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        let calls = kirCalls(to: .opIs, in: body, interner: ctx.interner)
        #expect(calls.count == 1)
        let token = try #require(calls.first?.arguments.last)
        let expected = RuntimeTypeCheckToken.encode(
            base: RuntimeTypeCheckToken.functionBase,
            nullable: false,
            payload: 0x100
        )
        #expect(module.arena.expr(token) == .intLiteral(expected))
    }
}

@Suite
struct ComparableCharComponentDispatchTests {
    private func makeMinimalComparableContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }

    private func acceptedLocalNames(_ context: CompilationContext) throws -> Set<String> {
        let sema = try #require(context.sema)
        return Set(sema.bindings.nonEscapingComparableCharLocals.compactMap { symbol in
            sema.symbols.name(of: symbol).map(context.interner.resolve)
        })
    }

    private func installComparableCompareToBinding(_ context: CompilationContext) throws -> SymbolID {
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let comparableSymbol = try #require(sema.types.comparableInterfaceSymbol)
        let comparableInfo = try #require(sema.symbols.symbol(comparableSymbol))
        let compareToName = context.interner.intern("compareTo")
        let callee = sema.symbols.define(
            kind: .function,
            name: compareToName,
            fqName: comparableInfo.fqName + [compareToName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .operatorFunction]
        )
        sema.symbols.setParentSymbol(comparableSymbol, for: callee)
        sema.symbols.setExternalLinkName("__kk_comparable_compareTo", for: callee)
        let receiverType = sema.types.make(.classType(ClassType(
            classSymbol: comparableSymbol,
            args: [.invariant(sema.types.charType)]
        )))
        sema.symbols.setFunctionSignature(FunctionSignature(
            receiverType: receiverType,
            parameterTypes: [sema.types.charType],
            returnType: sema.types.intType
        ), for: callee)

        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, args, _) = ast.arena.expr(exprID),
                  name == compareToName,
                  args.count == 1
            else { continue }
            sema.bindings.bindCall(exprID, binding: CallBinding(
                chosenCallee: callee,
                substitutedTypeArguments: [],
                parameterMapping: [0: 0]
            ))
            sema.bindings.bindExprType(exprID, type: sema.types.intType)
        }
        return callee
    }

    @Test
    func chainsCyclesAndIsolatedCandidatesUseComponentWideEscape() throws {
        let context = makeMinimalComparableContext("""
        fun probe() {
            val chainA: Comparable<Char> = 'a'
            val chainB = chainA
            val chainC = chainB
            chainA.compareTo('a')
            chainB.compareTo('a')
            chainC.compareTo('a')

            var cycleA: Comparable<Char> = 'a'
            var cycleB: Comparable<Char> = cycleA
            var cycleC: Comparable<Char> = cycleB
            cycleB = cycleC
            cycleC = cycleB
            cycleA.compareTo('a')

            val isolated: Comparable<Char> = 'z'
            isolated.compareTo('a')

            val captureA: Comparable<Char> = 'a'
            val captureB = captureA
            val captureC = captureB
            captureA.compareTo('a')
            val captureLambda = { captureC }
        }
        """)
        try runSema(context)
        // `compareTo` itself is bundled-source-backed; the no-stdlib probe uses the
        // synthetic Comparable shell and therefore leaves those calls unresolved.
        let accepted = try acceptedLocalNames(context)
        #expect(accepted == Set([
            "chainA", "chainB", "chainC",
            "cycleA", "cycleB", "cycleC",
            "isolated",
        ]))
        #expect(!accepted.contains("captureA"))
        #expect(!accepted.contains("captureB"))
        #expect(!accepted.contains("captureC"))
    }

    @Test
    func capturedChainTailKeepsGenericCompareToWhileCleanChainCanSpecialize() throws {
        let context = makeMinimalComparableContext("""
        fun probe() {
            val acceptedA: Comparable<Char> = 'a'
            val acceptedB = acceptedA
            acceptedB.compareTo('a')

            val capturedA: Comparable<Char> = 'a'
            val capturedB = capturedA
            val capturedC = capturedB
            capturedC.compareTo('a')
            val captureLambda = { capturedC }
        }
        """)
        try runSema(context)
        let accepted = try acceptedLocalNames(context)
        #expect(accepted.isSuperset(of: ["acceptedA", "acceptedB"]))
        #expect(accepted.isDisjoint(with: ["capturedA", "capturedB", "capturedC"]))
        let genericCompare = try installComparableCompareToBinding(context)
        try BuildKIRPhase().run(context)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let probe = try findKIRFunction(named: "probe", in: module, interner: context.interner)
        let externalName = try #require(sema.symbols.externalLinkName(for: genericCompare))
        let genericCalls = probe.body.filter { instruction in
            switch instruction {
            case let .call(symbol, callee, _, _, _, _, _, _),
                 let .virtualCall(symbol, callee, _, _, _, _, _, _):
                return symbol == genericCompare || context.interner.resolve(callee) == externalName
            default:
                return false
            }
        }
        #expect(genericCalls.count == 1, "The captured chain uses the resolved Comparable declaration")
        #expect(kirCalls(in: probe.body).contains { call in
            call.symbol == nil && call.arguments.count == 2
                && call.arguments.last.flatMap(module.arena.exprType) == sema.types.charType
                && call.result.flatMap(module.arena.exprType) == sema.types.intType
        }, "The clean chain compares the raw Char without a generic declaration call")
    }
}

@Suite
struct AutoCloseableCloseFinallyKIRTests {
    @Test
    func testAutoCloseableUseLowersThroughSourceBackedCloseFinally() throws {
        let source = """
        class Resource : AutoCloseable {
            override fun close() {}
        }

        fun main() {
            Resource().use { "body" }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AutoCloseable.use source to compile: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        _ = try #require(ctx.sema)
        let closeFinally = try #require(ctx.symbol("kotlin.closeFinally"))
        let closeFinallyCalls = kirCalls(to: closeFinally, in: body)
        #expect(closeFinallyCalls.count == 1, "Expected one source-backed closeFinally call in main KIR")
        #expect(closeFinallyCalls.first?.arguments.count == 2)
        #expect(closeFinallyCalls.first?.canThrow == true)
    }
}
