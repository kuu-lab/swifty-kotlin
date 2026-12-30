@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ParserVarargInferenceTests {
    private func context(sources: [String]) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
        let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    private func context(source: String) -> CompilationContext {
        context(sources: [source])
    }

    @Test(arguments: [false, true])
    func inferredExtensionReturnTypeBeforeVarargCall(extensionFirst: Bool) throws {
        let declarations = """
        interface Parser<out T>
        class ParserState
        fun <T> parser(block: ParserState.() -> T): Parser<T> = null as Parser<T>
        fun charParser(char: Char): Parser<Char> = null as Parser<Char>
        fun <T, R> Parser<T>.map(transform: (T) -> R): Parser<R> = null as Parser<R>
        fun <T> ParserState.any(vararg parsers: Parser<T>): T = null as T
        fun <T> ParserState.any(list: List<Parser<T>>): T = null as T
        """
        let consumer = """
        fun specialCharacters(): Parser<String> = parser {
            any(charParser('"').string(), charParser('b').map { "backspace" })
        }
        """
        let stringExtension = "fun Parser<Char>.string() = map { it.toString() }"
        let source = declarations + "\n" + (extensionFirst
            ? stringExtension + "\n" + consumer
            : consumer + "\n" + stringExtension)
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { exprID, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  sema.bindings.callBinding(for: exprID) != nil
            else { return false }
            return ctx.interner.resolve(name) == "any"
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
    }

    @Test
    func inferredReturnDependenciesUseOnlyApplicableOverloads() throws {
        let ctx = context(source: """
        fun result(): Int = first("input")
        fun first(value: String) = second(value)
        fun second(value: String) = first(7)
        fun first(value: Int) = value
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inProgressGenericCandidateDoesNotCauseSpuriousCycle() throws {
        let ctx = context(source: """
        fun result(): Int = select("input")
        fun <T> select(value: T) = select(7)
        fun select(value: Int) = value
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func inferredReturnUsesDeclarationFileScope(providerFirst: Bool) throws {
        let consumer = """
        package consumer
        import provider.*
        fun result(): String = Box('x').string().value
        """
        let provider = """
        package provider
        class Box<out T>(val value: T)
        fun <T, R> Box<T>.map(transform: (T) -> R): Box<R> = Box(transform(value))
        private fun label(): String = "provider"
        fun Box<Char>.string() = map { label() }
        """
        let ctx = context(sources: providerFirst ? [provider, consumer] : [consumer, provider])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inferredExtensionReturnTypeStillRejectsIncompatibleParser() throws {
        let ctx = context(source: """
        class Parser<out T>(val value: T)
        fun <T> any(vararg parsers: Parser<T>): T = parsers[0].value
        fun result(): String = any(Parser('x').string(), Parser(7))
        fun Parser<Char>.string() = Parser(value.toString())
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469"
                && $0.message.contains("Return type mismatch")
        })
    }

    @Test
    func inferredExtensionReturnTypeAcceptsHomogeneousParsers() throws {
        let ctx = makeContextFromSources(["""
        class Parser<out T>(val value: T)
        fun <T> any(vararg parsers: Parser<T>): T = parsers[0].value
        fun result(): String = any(Parser('x').string(), Parser("seven"))
        fun Parser<Char>.string() = Parser(value.toString())
        """])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["\"valid\"", "7"])
    func inferredReturnPreservesGenericUpperBounds(argument: String) throws {
        let ctx = context(source: """
        fun result() = identity(\(argument))
        fun <T : CharSequence> identity(value: T) = value
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError == (argument == "7"), "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let identity = try #require(ctx.symbol("identity"))
        let signature = try #require(sema.symbols.functionSignature(for: identity))
        #expect(signature.typeParameterUpperBoundsList.count == 1)
        #expect(signature.typeParameterUpperBoundsList[0].count == 1)
    }

    @Test(arguments: ["fun value() = value()", "fun value() = other()\nfun other() = value()"])
    func recursiveInferredReturnTypesRequireAnnotation(source: String) throws {
        let ctx = context(source: source)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" })
    }

    @Test(arguments: [false, true])
    func forwardInferredNullableReturnPreservesNullability(nullable: Bool) throws {
        let ctx = context(source: """
        fun result(): String\(nullable ? "?" : "") = later()
        fun later() = value()
        fun value(): String? = null
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError == !nullable, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ParserStarConsumeInferenceTests {
    private func fixture() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Tests/SharedFixtures/Kotlin/parser_star_consume_two_stage_map.kt"),
            encoding: .utf8
        )
    }

    private func context(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(("fun println(value: Any?) {}\n" + source).utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func twoStageMapAcceptsStarProjectedParser() throws {
        let ctx = try context(fixture())
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let emptyLambdas = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            if case let .lambdaLiteral(_, body, _, _) = expression,
               case let .blockExpr(statements, trailing, _) = ast.arena.expr(body) {
                return statements.isEmpty && trailing == nil
            }
            return false
        }
        #expect(emptyLambdas.count == 1)
        for expression in emptyLambdas {
            let type = try #require(sema.bindings.exprType(for: expression))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a function type for the consume lambda")
                continue
            }
            #expect(function.params == [sema.types.nullableAnyType])
            #expect(function.returnType == sema.types.unitType)
        }
    }

    @Test(arguments: ["{ _: Any? -> }", "{ it -> val ignored: Any? = it }"])
    func nullableStarInputIsAccepted(lambda: String) throws {
        let source = try fixture().replacingOccurrences(of: "map { }", with: "map \(lambda)")
        let ctx = try context(source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nonNullableStarInputIsRejected() throws {
        let source = try fixture().replacingOccurrences(of: "map { }", with: "map { _: Any -> }")
        let ctx = try context(source)
        assertHasDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }
}

/// Regression coverage for KUU-4342: arrow-functions' `currying.kt` /
/// `partials.kt` shape — arity-N `curried()`/`uncurried()` overloads whose
/// bodies are N-deep nested lambda literals or N-deep `this(p1)(p2)...(pn)`
/// invoke chains — used to make `kswiftc` appear to hang (>420s, timeout
/// kill) where each overload alone took seconds.
///
/// Two independent exponential paths were involved:
///
/// - `parseLambdaBody` first probed the body as a block (which fully parsed
///   the nested-lambda subtree once) and then reparsed the same tokens as a
///   single expression, doubling the work at every lambda nesting level —
///   O(2^depth) parses. The block probe's winning expression parse is now
///   reused instead of reparsed.
/// - `inferCallExpr` pre-inferred a nameless call-spine callee, but only
///   kept that type for `inferCallableValueCall` when a nominal `invoke`
///   candidate existed. Function types expose none, so the fallback
///   re-inferred — and re-paid for — the whole callee chain at every level,
///   again O(2^depth).
@Suite
struct DeeplyNestedCallAndLambdaRegressionTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false,
            stdlibLibraryPath: nil, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    /// N-deep `{ pN: Int -> ... }` nesting: every lambda body is a single
    /// expression, which used to trigger the block-probe parse plus a full
    /// expression reparse at each level. Depth 20 is ~1M subtree parses
    /// under the old code (minutes in a debug build) and linear now; the
    /// loose bound only distinguishes "completed" from "exploded".
    @Test
    func deeplyNestedLambdaBodiesDoNotParseExponentially() throws {
        let depth = 20
        var body = "result"
        for level in stride(from: depth, through: 1, by: -1) {
            body = "{ p\(level): Int -> \(body) }"
        }
        let source = """
        fun nested(): Any = \(body)
        """
        let ctx = try context(source)
        let start = Date()
        try runFrontend(ctx)
        let elapsed = Date().timeIntervalSince(start)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
        #expect(elapsed < 30, "lambda body parsing exploded again: \(elapsed)s")
    }

    /// N-deep `this(p1)(p2)...(pn)` invoke chain on a function-typed
    /// receiver — the `uncurried()` shape. Each call-spine level used to
    /// infer its callee chain twice (once for candidate collection, once in
    /// the callable-value fallback), so depth 18 needed ~100s before the
    /// fix; the pre-inferred callee type is now reused and the whole chain
    /// is linear.
    @Test
    func deeplyNestedInvokeChainDoesNotInferExponentially() throws {
        let arity = 18
        let params = (1 ... arity).map { "P\($0)" }.joined(separator: ", ")
        let valueParams = (1 ... arity).map { "p\($0): P\($0)" }.joined(separator: ", ")
        let callChain = (1 ... arity).map { "(p\($0))" }.joined()
        let nestedType = (1 ... arity).reversed().reduce("R") { acc, i in
            "(P\(i)) -> \(acc)"
        }
        let source = """
        fun <\(params), R> (\(nestedType)).uncurriedForTest(): (\(params)) -> R =
            { \(valueParams) -> this\(callChain) }
        """
        let ctx = try context(source)
        let start = Date()
        try runSema(ctx)
        let elapsed = Date().timeIntervalSince(start)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
        #expect(elapsed < 30, "invoke-chain callee inference exploded again: \(elapsed)s")
    }
}

@Suite
struct SpeculativeStatementProbeDiagnosticsTests {
    // KUU-3161: a statement-group assignment probe parsed `do x -= 1` as a
    // compound-assign LHS and leaked "Expected 'while' after 'do' block" even
    // though the trailing `while (…)` was present.
    @Test
    func unbracedDoWhileWithCompoundAssignBody() throws {
        let source = """
        fun unbracedBody(start: Int): Int {
            var value = start
            do value -= 1 while (value > 0)
            return value
        }

        fun main() {
            val result = unbracedBody(3)
        }
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    // KUU-3162: a `get`/`set` call inside an object-literal property
    // initializer matched the accessor heuristic, and the speculative
    // truncated-prefix parse leaked "Expected expression"/branch diagnostics.
    @Test
    func objectLiteralInitializerWithGetSetCallsAndIfElse() throws {
        let source = """
        fun get(x: Int): Int = x * 10
        fun set(x: Int): Int = x + 100
        fun get(block: () -> Int): Int = block()
        infix fun Int.choose(other: Int): Int = this + other

        fun main() {
            val plain = object {
                val comparison = 2 > get() { 1 }
                val conditional = if (true) 1 else if (false) get() { 2 } else 3
                val infix = 1 choose get() { 2 }
                var raw = 3
                var value: Int
                    get() = get(raw)
                    set(v) { raw = set(v) }
            }
            val a = plain.comparison
            val b = plain.conditional
            val c = plain.infix
        }
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}
