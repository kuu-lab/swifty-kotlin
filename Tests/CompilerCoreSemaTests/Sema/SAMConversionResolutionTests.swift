#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache

@Suite
struct FunctionValueSamLeanTests {

    @Test func semaKeepsExistingSamAndSpreadArgumentsUnconverted() throws {
        let ctx = try semaContext(from: """
        fun interface Action : () -> Int
        fun take(vararg actions: Action) {}
        fun call(others: Array<Action>) {
            val action = object : Action {
                override fun invoke(): Int = 42
            }
            take(action, *others)
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        _ = try #require(sema.bindings.callBinding(for: id))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        #expect(arguments.map(\.isSpread) == [false, true])
        for argument in arguments {
            #expect(!sema.bindings.isSamConversion(argument.expr))
            #expect(sema.bindings.samInterfaceType(for: argument.expr) == nil)
        }
    }

    @Test func semaBindsLambdaToSubstitutedSamAndPreservesItsFunctionShape() throws {
        let ctx = try semaContext(from: """
        fun interface Action<T> { fun run(value: T): T }
        fun <T> take(action: Action<T>, value: T): T = action.run(value)
        fun call(): Int = take({ it }, 4)
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(nameRefCallExprID(named: "take", in: ast, interner: ctx.interner))
        guard case let .call(_, _, arguments, _) = ast.arena.expr(id) else {
            Issue.record("Expected a resolved ordinary call")
            return
        }
        let lambda = try #require(arguments.first?.expr)
        #expect(sema.bindings.isSamConversion(lambda))
        let interfaceType = try #require(sema.bindings.samInterfaceType(for: lambda))
        #expect(sema.bindings.exprType(for: lambda) == interfaceType)
        let underlying = try #require(sema.bindings.samUnderlyingFunctionType(for: lambda))
        guard case let .classType(interface) = sema.types.kind(of: interfaceType),
              case let .functionType(function) = sema.types.kind(of: underlying)
        else {
            Issue.record("Expected a nominal SAM type and a function type")
            return
        }
        #expect(interface.args == [.invariant(sema.types.intType)])
        #expect(function.params == [sema.types.intType])
        #expect(function.returnType == sema.types.intType)
    }
}

@Suite
struct EffectiveSAMLeanTests {
    @Test
    func genericDiamondSelectsTheMoreSpecificOwner() throws {
        let ctx = try semaContext(from: """
        interface Root<T> { fun run(value: T): T }
        interface Left : Root<Int> { override fun run(value: Int): Int }
        interface Right : Root<Int>
        fun interface Diamond : Right, Left
        fun create(): Diamond = Diamond { value -> value }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let diamond = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Diamond")]))
        let left = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Left")]))
        let method = try #require(TypeCheckHelpers().effectiveSamAbstractMethod(
            for: diamond, symbols: sema.symbols, types: sema.types
        ))
        #expect(sema.symbols.parentSymbol(for: method) == left)
    }

    @Test
    func concreteMembersCoverInheritedFunctionAndProperty() throws {
        _ = try semaContext(from: """
        interface Base {
            val value: Int
            fun fallback(): Int
            fun run(): Int
        }
        fun interface Covered : Base {
            override val value: Int get() = 7
            override fun fallback(): Int = 9
        }
        fun create(): Covered = Covered { 42 }
        """, includeStdlib: false)
    }

    @Test
    func inheritedAbstractPropertyPreventsSAMConversion() throws {
        _ = try semaContext(from: """
        interface Base {
            val value: Int
            fun run(): Int
        }
        fun interface Rejected : Base
        """, expecting: [.error("KSWIFTK-SEMA-0406")], includeStdlib: false)
    }

    @Test
    func distinctRequirementsAndZeroRequirementsAreRejected() throws {
        _ = try semaContext(from: """
        interface Base { fun run(): Int }
        interface Overload { fun run(value: Int): Int }
        fun interface Multiple : Base, Overload
        fun interface Empty : Base { override fun run(): Int = 0 }
        """, expecting: [.error("KSWIFTK-SEMA-0406", count: 2)], includeStdlib: false)
    }

}

extension SamConstructorFactoryResolutionTests {

    @Test(arguments: [("Any", false), ("String", true)])
    func leanFactorySpecificityAndAmbiguity(otherType: String, ambiguous: Bool) throws {
        let ctx = try semaContext(from: """
        fun interface Operation { fun apply(value: Char): Int }
        object OperationImpl : Operation { override fun apply(value: Char): Int = 1 }
        fun Operation(block: (Int) -> Int): Operation = OperationImpl
        fun Operation(block: (\(otherType)) -> Int): Operation = OperationImpl
        fun test(): Int = Operation { 1 }.apply('a')
        """, expecting: ambiguous ? [.error("KSWIFTK-SEMA-0003")] : [], includeStdlib: false)
        guard !ambiguous else { return }

        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.bindings.callBindings.values.first { binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return ctx.interner.resolve(symbol.name) == "Operation"
        })
        let signature = try #require(sema.symbols.functionSignature(for: chosen.chosenCallee))
        let parameterType = try #require(signature.parameterTypes.first)
        guard case let .functionType(function) = sema.types.kind(of: parameterType) else {
            Issue.record("Expected the selected factory's function parameter")
            return
        }
        #expect(function.params == [sema.types.anyType])
    }

    @Test
    func leanFactoryAmbiguityRefinesByLambdaResult() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin

            import kotlin.reflect.KClass

            annotation class OptIn(vararg val markerClass: KClass<out Annotation>)
            annotation class OverloadResolutionByLambdaReturnType
            """,
            """
            package kotlin.experimental

            annotation class ExperimentalTypeInference
            """,
            """
            import kotlin.OptIn
            import kotlin.OverloadResolutionByLambdaReturnType
            import kotlin.experimental.ExperimentalTypeInference

            fun interface Operation { fun apply(value: Char): Int }
            object OperationImpl : Operation { override fun apply(value: Char): Int = 1 }

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Operation(block: (String) -> Int): Operation = OperationImpl
            fun Operation(block: (String) -> String): Operation = OperationImpl

            fun test(): Int = Operation { "matched" }.apply('a')
            """,
        ], bundledStdlibFiles: ["kotlin/Annotation.kt"])
        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.bindings.callBindings.values.first { binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
            return ctx.interner.resolve(symbol.name) == "Operation"
        })
        let signature = try #require(sema.symbols.functionSignature(for: chosen.chosenCallee))
        let parameterType = try #require(signature.parameterTypes.first)
        guard case let .functionType(function) = sema.types.kind(of: parameterType) else {
            Issue.record("Expected the selected factory's function parameter")
            return
        }
        #expect(function.returnType == sema.types.stringType)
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

#endif
