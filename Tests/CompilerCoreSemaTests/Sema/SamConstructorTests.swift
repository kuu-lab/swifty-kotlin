#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct SamConstructorFactoryResolutionTests {
    private func context(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: true, stdlibLibraryPath: CompilerOptions.defaultStdlibLibraryPath,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func sourceLambdas(in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[0]))
        return ast.arena.exprs.enumerated().compactMap { index, expr in
            let id = ExprID(rawValue: Int32(index))
            guard case .lambdaLiteral = expr, ast.arena.exprRange(id)?.start.file == file else { return nil }
            return id
        }
    }

    @Test
    func functionTypeFactoryProvidesLambdaContext() throws {
        let ctx = context("""
        fun interface Operation<T> { fun apply(value: T): Int }
        object CharOperation : Operation<Char> { override fun apply(value: Char): Int = value.code }
        fun Operation(block: (String) -> Int): Operation<Char> = CharOperation
        fun main() { println(Operation { it.length }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Expected the String factory context: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let factory = try #require(sema.symbols.allSymbols().first {
            $0.kind == .function && ctx.interner.resolve($0.name) == "Operation"
        })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory.id })
        let lambdas = try sourceLambdas(in: ctx)
        #expect(lambdas.count == 1)
        for id in lambdas {
            #expect(!sema.bindings.isSamConversion(id))
            let type = try #require(sema.bindings.exprType(for: id))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a function-typed factory argument")
                continue
            }
            #expect(function.params == [sema.types.stringType])
        }
    }

    @Test(arguments: [
        "fun Operation(value: Int): Operation = Operation { it.code }",
        "fun Operation(block: (String, String) -> Int): Operation = Operation { it.code }",
        "fun Operation(value: Int, block: (String) -> Int): Operation = Operation { it.code }",
    ])
    func incompatibleFactoryFallsBackToSam(factory: String) throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        \(factory)
        fun main() { println(Operation { it.code }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Expected raw SAM fallback: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let lambda = try #require(try sourceLambdas(in: ctx).last)
        #expect(sema.bindings.isSamConversion(lambda))
    }

    @Test
    func applicableFactoryStillRejectsWrongLambdaResult() throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): String }
        object CharOperation : Operation { override fun apply(value: Char): String = "sam" }
        fun Operation(block: (String) -> Int): Operation = CharOperation
        fun main() { println(Operation { "wrong" }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A wrong factory result must not fall back to a valid String-returning SAM")
    }

    @Test
    func multipleFactoriesRemainAmbiguous() throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        fun Operation(block: (String) -> Int): Operation = CharOperation
        fun Operation(block: (Int) -> Int): Operation = CharOperation
        fun main() { println(Operation { 1 }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0003" },
                "Competing function contexts must remain ambiguous: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func callableReferenceSelectsFactory() throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        fun Operation(block: (String) -> Int): Operation = CharOperation
        fun length(value: String): Int = value.length
        fun main() { println(Operation(::length).apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Callable references must also select the factory: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "Operation<Char> { it.code }",
        "Operation { c: Char -> c.code }",
    ])
    func explicitTypesExcludeIncompatibleFactory(expression: String) throws {
        let ctx = context("""
        fun interface Operation<T> { fun apply(value: T): Int }
        object CharOperation : Operation<Char> { override fun apply(value: Char): Int = value.code }
        fun Operation(block: (String) -> Int): Operation<Char> = CharOperation
        fun main() { println(\(expression).apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Explicit types must permit SAM fallback: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.samConversionExprs.isEmpty)
    }

    @Test(arguments: ["Operation { it.length }", "Operation(block = { it.length })"])
    func defaultAndNamedFactoryArgumentsProvideContext(expression: String) throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        fun Operation(value: Int = 0, block: (String) -> Int): Operation = CharOperation
        fun main() { println(\(expression).apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Factory argument mapping must preserve String context: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericFactoryReturnIsInferredAfterSelection() throws {
        let ctx = context("""
        fun interface Operation<T> { fun apply(value: T): Int }
        object CharOperation : Operation<Char> { override fun apply(value: Char): Int = value.code }
        fun <R> Operation(block: (String) -> R): Operation<Char> = CharOperation
        fun main() { println(Operation { it.length }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Generic factory must remain applicable before result inference: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nonCallableFactoryDoesNotDisplaceSam() throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = 11 }
        fun Operation(block: Any): Operation = CharOperation
        fun main() { println(Operation { 42 }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.samConversionExprs.isEmpty)
    }

    @Test(arguments: [
        ("Operation { it.length }", "StringOperation"),
        ("Operation { s: String -> s.length }", "StringOperation"),
        ("Operation { c: Char -> c.code }", "Operation"),
    ])
    func samTypedFactoryAndRawConstructorUseTheirOwnContexts(expression: String, expectedSymbolName: String) throws {
        let ctx = context("""
        fun interface StringOperation { fun apply(value: String): Int }
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        fun Operation(block: StringOperation): Operation = CharOperation
        fun main() { println(\(expression).apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "SAM-typed factories must retain applicability boundaries: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let lambda = try #require(try sourceLambdas(in: ctx).last)
        #expect(sema.bindings.isSamConversion(lambda))
        let type = try #require(sema.bindings.samInterfaceType(for: lambda) ?? sema.bindings.exprType(for: lambda))
        guard case let .classType(sam) = sema.types.kind(of: type) else {
            Issue.record("Expected the selected SAM context")
            return
        }
        let symbol = try #require(sema.symbols.symbol(sam.classSymbol))
        #expect(ctx.interner.resolve(symbol.name) == expectedSymbolName)
    }

    @Test
    func rawSamDoesNotDiscardExtraArguments() throws {
        let ctx = context("""
        fun interface Operation { fun apply(value: Char): Int }
        fun main() { println(Operation(1) { it.code }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A synthetic SAM constructor accepts only its callable argument")
    }

    @Test
    func samFactoryTypeBoundsExcludeAnnotatedLambda() throws {
        let ctx = context("""
        fun interface Block<T> { fun run(value: T): Int }
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = 11 }
        fun <T : Number> Operation(block: Block<T>): Operation = CharOperation
        fun main() { println(Operation { c: Char -> c.code }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "An annotation violating factory bounds must permit raw SAM fallback: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["42", "\"ok\""])
    func annotatedFactoriesRetainReturnTypeRefinement(body: String) throws {
        let ctx = context("""
        import kotlin.OptIn
        import kotlin.OverloadResolutionByLambdaReturnType
        import kotlin.experimental.ExperimentalTypeInference
        import kotlin.jvm.JvmName
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        @OptIn(ExperimentalTypeInference::class)
        @OverloadResolutionByLambdaReturnType
        @JvmName("intOperation")
        fun Operation(block: (String) -> Int): Operation = CharOperation
        @JvmName("stringOperation")
        fun Operation(block: (String) -> String): Operation = CharOperation
        fun main() { println(Operation { \(body) }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Factory selection must preserve annotated return refinement: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let expectedReturn = body == "42" ? sema.types.intType : sema.types.stringType
        let factory = try #require(sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)
        }.first { ctx.interner.resolve($0.name) == "Operation" })
        let signature = try #require(sema.symbols.functionSignature(for: factory.id))
        guard case let .functionType(function) = sema.types.kind(of: signature.parameterTypes[0]) else {
            Issue.record("Expected the chosen function-type factory")
            return
        }
        #expect(function.returnType == expectedReturn)
    }

    @Test
    func moreSpecificFactoryProvidesItsInputContext() throws {
        let ctx = context("""
        import kotlin.jvm.JvmName
        fun interface Operation { fun apply(value: Char): Int }
        object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
        @JvmName("stringOperation")
        fun Operation(block: (String) -> Int): Operation = CharOperation
        @JvmName("anyOperation")
        fun Operation(block: (Any) -> Int): Operation = CharOperation
        fun main() { println(Operation { 1 }.apply('a')) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "A dominant factory must provide context before body inference: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let lambda = try #require(try sourceLambdas(in: ctx).last)
        let type = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(function) = sema.types.kind(of: type) else {
            Issue.record("Expected the factory function argument")
            return
        }
        #expect(function.params == [sema.types.anyType])
    }
}

@Suite
struct ContractIntrinsicResolutionTests {
    @Test
    func normalContractOverloadsUseTheirResolvedDeclarations() throws {
        let source = """
        package kuu2457

        open class Foo(open val x: Boolean)
        class Bar : Foo(false) { val y = "OK" }

        fun contract(value: Foo) = value
        fun contract(value: String) = value
        fun contract(value: String, suffix: Boolean) = value

        fun box(): String {
            val temp = if (true) contract(Bar()) else Bar()
            val oneArgumentResult: String = contract("OK")
            val twoArgumentResult: String = contract("OK", false)
            return (temp as Bar).y + if (oneArgumentResult == twoArgumentResult) "" else "FAIL"
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { $0.code + ": " + $0.message })")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let contractName = ctx.interner.intern("contract")
        let userContractSymbols = Set(sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("kuu2457"), contractName,
        ]))
        let userContractCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == contractName,
                  let binding = sema.bindings.callBinding(for: exprID),
                  userContractSymbols.contains(binding.chosenCallee)
            else {
                return nil
            }
            return exprID
        }
        #expect(userContractCalls.count == 3)
        #expect(userContractCalls.allSatisfy {
            sema.bindings.stdlibSpecialCallKind(for: $0) == nil
        })
    }

    @Test
    func trueContractIntrinsicKeepsEffectAnalysisAndCompilerOnlyLowering() throws {
        let source = """
        import kotlin.contracts.*

        @OptIn(ExperimentalContracts::class)
        fun isText(value: Any?): Boolean {
            contract { returns(true) implies (value is String) }
            return value is String
        }

        fun probe(value: Any?) {
            if (isText(value)) println(value.length)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { $0.code + ": " + $0.message })")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let intrinsicCalls = sema.bindings.stdlibSpecialCallKinds.keys.filter { exprID in
            guard let range = ast.arena.exprRange(exprID) else { return false }
            return ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
                && sema.bindings.stdlibSpecialCallKind(for: exprID) == .contract
        }
        let intrinsicCall = try #require(intrinsicCalls.first)
        let intrinsicCallee = try #require(sema.bindings.callBinding(for: intrinsicCall)?.chosenCallee)
        #expect(sema.symbols.symbol(intrinsicCallee)?.fqName.map(ctx.interner.resolve) == [
            "kotlin", "contracts", "contract",
        ])
    }
}

/// Generic SAM constructor type arguments can be inferred from the lambda body's result.
@Suite
struct SamConstructorReturnTypeInferenceTests {

    // Keep the API and consumers in separate files, matching the public reproduction.
    private static let sources: [String] = [
        """
        package parser.base

        fun interface Parser<out T> {
            fun parse(source: String): ParserResult<T>
        }
        """,
        """
        package parser.base

        sealed interface ParserResult<out T> {
            data class Success<out T>(val value: T, val remaining: String) : ParserResult<T>
            object Failure : ParserResult<Nothing> {
                override fun toString(): String = "Failure"
            }
        }
        """,
        """
        package parser.intconsumer

        import parser.base.*

        fun requireIntParser(parser: Parser<Int>) {}

        fun main() {
            val parser = Parser { _: String -> ParserResult.Success(3, "") }
            requireIntParser(parser)
            println(parser.parse(""))
        }
        """,
        """
        package parser.stringconsumer

        import parser.base.*

        fun requireStringParser(parser: Parser<String>) {}

        fun main() {
            val parser = Parser { _: String -> ParserResult.Success("ok", "") }
            requireStringParser(parser)
            println(parser.parse(""))
        }
        """,
        """
        package parser.typedconsumer

        import parser.base.*

        fun main() {
            val parser: Parser<Int> = Parser { _: String -> ParserResult.Success(3, "") }
            println(parser.parse(""))
        }
        """,
        """
        package parser.invalidconsumer

        import parser.base.*

        fun main() {
            println(Parser { _: String -> "not a ParserResult" }.parse(""))
        }
        """,
    ]

    private static let _sharedLock = NSLock()
    private static nonisolated(unsafe) var _shared: (ctx: CompilationContext, paths: [String])?

    private func shared() throws -> (ctx: CompilationContext, paths: [String]) {
        Self._sharedLock.lock()
        defer { Self._sharedLock.unlock() }
        if let cached = Self._shared { return cached }
        var result: (ctx: CompilationContext, paths: [String])?
        try withTemporaryFiles(contents: Self.sources) { paths in
            TestStdlibCache.shared.prepare()
            let stdlibLibrary = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let ctx = makeCompilationContext(
                inputs: paths,
                includeStdlib: true,
                stdlibLibraryPath: stdlibLibrary,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            result = (ctx, paths)
        }
        let pair = try #require(result)
        Self._shared = pair
        return pair
    }

    private func parserType(in path: String, ctx: CompilationContext) -> TypeID? {
        guard let ast = ctx.ast,
              let sema = ctx.sema,
              let fileID = ctx.sourceManager.fileID(forPath: path)
        else {
            return nil
        }
        for (index, expr) in ast.arena.exprs.enumerated() {
            let exprID = ExprID(rawValue: Int32(index))
            guard ast.arena.exprRange(exprID)?.start.file == fileID,
                  case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "Parser"
            else {
                continue
            }
            return sema.bindings.exprType(for: exprID)
        }
        return nil
    }

    private func expectParserType(_ type: TypeID, equals expected: TypeID, in ctx: CompilationContext) {
        guard let sema = ctx.sema,
              case let .classType(parserType) = sema.types.kind(of: type)
        else {
            Issue.record("Expected an inferred Parser class type")
            return
        }
        #expect(parserType.args == [.invariant(expected)])
    }

    @Test
    func testUntypedIntSamConstructorInfersFromGenericResult() throws {
        let (ctx, paths) = try shared()
        let errors = diagnosticsForPath(paths[2], in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected Parser<Int> from ParserResult.Success(3, ...), got: \(errors)")
        let type = try #require(parserType(in: paths[2], ctx: ctx))
        let sema = try #require(ctx.sema)
        expectParserType(type, equals: sema.types.intType, in: ctx)
    }

    @Test
    func testUntypedStringSamConstructorInfersFromGenericResult() throws {
        let (ctx, paths) = try shared()
        let errors = diagnosticsForPath(paths[3], in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected Parser<String> from ParserResult.Success(\"ok\", ...), got: \(errors)")
        let type = try #require(parserType(in: paths[3], ctx: ctx))
        let sema = try #require(ctx.sema)
        expectParserType(type, equals: sema.types.stringType, in: ctx)
    }

    @Test
    func testTypedSamConstructorStillCompiles() throws {
        let (ctx, paths) = try shared()
        let errors = diagnosticsForPath(paths[4], in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "The explicitly typed Parser<Int> control should still compile, got: \(errors)")
        let type = try #require(parserType(in: paths[4], ctx: ctx))
        let sema = try #require(ctx.sema)
        expectParserType(type, equals: sema.types.intType, in: ctx)
    }

    @Test
    func testIncompatibleSamLambdaResultIsRejected() throws {
        let (ctx, paths) = try shared()
        let errors = diagnosticsForPath(paths[5], in: ctx).filter { $0.severity == .error }
        #expect(!errors.isEmpty, "A String lambda result must not satisfy ParserResult<T>")
    }
}

@Suite
struct SamLambdaUnitCoercionTests {
    @Test
    func nullableFunctionCompareAndSetInsideDisposableHandle() throws {
        let source = """
        import kotlinx.atomicfu.*
        import kotlinx.coroutines.*

        class C {
            private val closeHandler = atomic<((Throwable?) -> Unit)?>(null)
            fun reg(handler: (Throwable?) -> Unit): DisposableHandle {
                if (!closeHandler.compareAndSet(null, handler)) throw Error()
                return DisposableHandle { closeHandler.compareAndSet(handler, null) }
            }
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "AtomicRef inside a Unit SAM should type-check: \(errors)")
    }

    @Test(arguments: [
        "Action { true }",
        "Action { 42 }",
        "Action { result() }",
        "consume { result() }",
    ])
    func unitSamDiscardsBodyValue(expression: String) throws {
        let source = """
        fun interface Action { fun run() }
        fun result(): Boolean = true
        fun consume(action: Action): Action = action
        fun make(): Action = \(expression)
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unit SAM should discard the body's value: \(errors)")
    }

    @Test(arguments: [
        "IntAction { true }",
        "IntAction { result() }",
        "consume { true }",
    ])
    func nonUnitSamRejectsWrongBodyType(expression: String) throws {
        let source = """
        fun interface IntAction { fun run(): Int }
        fun result(): Boolean = true
        fun consume(action: IntAction): IntAction = action
        fun make(): IntAction = \(expression)
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func unitSamStillChecksCompareAndSetArguments() throws {
        let source = """
        import kotlinx.coroutines.DisposableHandle
        class AtomicRef<T>(var value: T) {
            fun compareAndSet(expect: T, update: T): Boolean = true
        }
        fun reg(handler: (Throwable?) -> Unit): DisposableHandle {
            val ref = AtomicRef<((Throwable?) -> Unit)?>(null)
            return DisposableHandle { ref.compareAndSet(handler, 42) }
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct SamTypeAliasConstructorTests {
    private func context(_ source: String) throws -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["/sam-typealias-constructor.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "/sam-typealias-constructor.kt", contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func fixedAndGenericFunInterfaceAliasesAreSamConstructors() throws {
        let ctx = try context("""
        fun interface KRunnable { fun invoke(): String }
        fun interface KConsumer<T> { fun accept(value: T): T }
        typealias KRunnableAlias = KRunnable
        typealias StringConsumer = KConsumer<String>
        typealias ConsumerAlias<T> = KConsumer<T>

        fun runnable(): String = KRunnableAlias { "OK" }.invoke()
        fun consumer(): String = StringConsumer { it }.accept("OK")
        fun explicitConsumerAlias(): String = ConsumerAlias<String> { it }.accept("OK")
        fun inferredConsumerAlias(): String = ConsumerAlias { value: String -> value }.accept("OK")
        """)

        #expect(!ctx.diagnostics.hasError, "Expected fun-interface aliases to provide SAM context: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
