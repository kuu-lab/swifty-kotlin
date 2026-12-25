@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericFunctionValueOverloadResolutionTests {
    @Test
    func annotatedGenericSelectorKeepsViableWiderReceiverUntilLambdaRefinement() throws {
        let ctx = try semaContext(from: """
            open class Base
            class Child: Base()
            class Box<T>(val value:T)
            class Bag<T>(val value:T)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <R> Base.choose(value: (Int)->Box<R>): R = value(1).value
            fun <R> Child.choose(value: (Int)->Bag<R>): R = value(1).value
            fun check(x: Child): String = x.choose { Box("ok") }
            fun control(x: Child): Int = x.choose { Bag(2) }
            fun named(x: Child): String = x.choose(value = { Box("named") })
            fun safe(x: Child?): String? = x?.choose { Box("safe") }
            fun typed(x: Child, value: (Int) -> Box<String>): String = x.choose(value)

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <R> Base.same(value: (Int)->Box<R>): String = "base"
            fun <R> Child.same(value: (Int)->Box<R>): Int = 2
            fun sameControl(x: Child): Int = x.same { Box("ok") }
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Base", "Child", "Base", "Base", "Base", "Child"])
    }

    @Test
    func collectionReceiverOverloadsUseOrdinarySpecificityAndLambdaRefinement() throws {
        let ctx = try semaContext(from: """
            class Box<T>(val value:T)
            class Bag<T>(val value:T)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T,R> Iterable<T>.choose(value: (Int)->Box<R>): R = value(1).value
            fun <T,R> Collection<T>.choose(value: (Int)->Bag<R>): R = value(1).value
            fun check(x: Collection<Int>): String = x.choose { Box("ok") }
            fun control(x: Collection<Int>): Int = x.choose { Bag(2) }
            fun list(x: List<Int>): String = x.choose { Box("list") }
            fun iterable(x: Iterable<Int>): String = x.choose { Box("iterable") }
            fun <T> Iterable<T>.same(value: Int): String = "iterable"
            fun <T> Collection<T>.same(value: Int): Int = value
            fun sameCollection(x: Collection<Int>): Int = x.same(1)
            fun sameList(x: List<Int>): Int = x.same(2)
            fun sameIterable(x: Iterable<Int>): String = x.same(1)
            fun typed(x: Collection<Int>, value: (Int)->Box<String>): String = x.choose(value)
            fun safe(x: Collection<Int>?): String? = x?.choose { Box("safe") }
            fun named(x: Collection<Int>): String = x.choose(value={Box("named")})
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Iterable", "Collection", "Iterable", "Iterable", "Collection", "Collection", "Iterable", "Iterable", "Iterable", "Iterable"])
    }

    @Test
    func annotatedFixedSelectorKeepsUnrelatedResultsUntilRefinement() throws {
        let ctx = try semaContext(from: """
            open class Base
            class Child: Base()
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Base.choose(value: (Int)->String): String = value(1)
            fun Child.choose(value: (Int)->Int): Int = value(1)
            fun check(x: Child): String = x.choose { "ok" }
            fun control(x: Child): Int = x.choose { 2 }
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.choose(value: (Int)->String): String = value(1)
            fun <T> Collection<T>.choose(value: (Int)->Int): Int = value(1)
            fun collection(x: Collection<Int>): String = x.choose { "c" }
            fun list(x: List<Int>): Int = x.choose { 3 }
            fun safe(x: List<Int>?): String? = x?.choose { "safe" }
            fun named(x: Child): String = x.choose(value={ "named" })
            fun typed(x: Child, value: (Int)->String): String = x.choose(value)
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun Base.same(value: (Int)->Any): String = "base"
            fun Child.same(value: (Int)->Int): Int = value(1)
            fun related(x: Child): Int = x.same { 4 }
            """, includeStdlib: false)
        #expect(try selectedExtensionReceiverNames(ctx) == ["Base", "Child", "Iterable", "Collection", "Iterable", "Base", "Base", "Child"])
    }

    private func selectedExtensionReceiverNames(_ ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expr = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(expr) {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                let spelling = ctx.interner.resolve(name)
                return spelling == "choose" || spelling == "same" ? expr : nil
            default:
                return nil
            }
        }
        let owners = try calls.map { expr in
            let binding = try #require(sema.bindings.callBinding(for: expr))
            let receiver = try #require(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the selected extension receiver to be nominal")
                return ""
            }
            return ctx.interner.resolve(try #require(sema.symbols.symbol(owner.classSymbol)?.name))
        }
        return owners
    }

    @Test
    func functionTypeOverloadWinsWhenGenericValueOverloadInfersFunctionType() throws {
        let source = """
        fun <C : Any> choose(value: C): String = "value"
        fun <C : Any> choose(getValue: () -> C): String = "provider"

        fun main() {
            choose { "trailing" }
            choose({ "parenthesized" })
            choose("value")
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let chooseCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "choose"
            else {
                return nil
            }
            return exprID
        }
        #expect(chooseCalls.count == 3)

        for call in chooseCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            guard let parameter = signature.parameterTypes.first else {
                Issue.record("Expected choose overload to have one parameter")
                continue
            }
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else {
                Issue.record("Expected choose call expression")
                continue
            }
            let hasLambdaArgument = arguments.contains { argument in
                if case .lambdaLiteral = ast.arena.expr(argument.expr) {
                    return true
                }
                return false
            }
            if hasLambdaArgument {
                guard case .functionType = sema.types.kind(of: parameter) else {
                    Issue.record("Expected lambda calls to select the function-typed overload")
                    continue
                }
            } else {
                guard case .typeParam = sema.types.kind(of: parameter) else {
                    Issue.record("Expected value calls to select the generic value overload")
                    continue
                }
            }
        }
    }

    /// KUU-3960: inside `at(p: KProperty0<T>)`, the nested `at(p.get())`
    /// argument carries the enclosing rigid `T`. It must not be conflated
    /// with the candidate's own inference variable (`T <: KProperty0<V>`
    /// cannot self-bind to `V := KProperty0<V>`), so the nested call selects
    /// `at(v: T)` while the outer `at(prop)` keeps the KProperty0 overload —
    /// the pattern assertk relies on (`assertThat(getter: KProperty0<T>)`
    /// delegating to `assertThat(getter.get())`).
    @Test
    func nestedPropertyGetCallSelectsValueOverload() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.reflect.KProperty0

        var backing: Int = 1
        val prop: KProperty0<Int> = ::backing

        fun <T> at(v: T): T = v
        fun <T> at(p: KProperty0<T>): T = at(p.get())

        fun main() {
            val got: Int = at(prop)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let atCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "at"
            else {
                return nil
            }
            return exprID
        }
        #expect(atCalls.count == 2)

        var sawValueOverload = false
        var sawPropertyOverload = false
        for call in atCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.parameterTypes.first)
            switch sema.types.kind(of: parameter) {
            case .typeParam:
                sawValueOverload = true
            case .classType:
                sawPropertyOverload = true
            default:
                Issue.record("Unexpected selected parameter type: \(sema.types.renderType(parameter))")
            }
        }
        #expect(sawValueOverload, "at(p.get()) must select at(v: T)")
        #expect(sawPropertyOverload, "at(prop) must select at(p: KProperty0<T>)")
    }

    @Test
    func functionTypeOverloadsCanStillBeAmbiguous() throws {
        let source = """
        fun ambiguous(block: () -> Int): Int = 1
        fun ambiguous(block: () -> String): String = "string"
        fun main() { ambiguous { 42 } }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            let errors = ctx.errorDiagnostics
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1, "Expected ambiguity: \(errors)")
            #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0002" }, "Unexpected no-viable-overload cascade: \(errors)")
            let ast = try #require(ctx.ast)
            let ambiguousCall = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let exprID = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(exprID),
                      ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                      case let .nameRef(name, _) = ast.arena.expr(callee),
                      ctx.interner.resolve(name) == "ambiguous"
                else {
                    return nil
                }
                return exprID
            }.first)
            #expect(ctx.sema?.bindings.callBinding(for: ambiguousCall)?.chosenCallee == nil)
        }
    }
}

@Suite
struct GenericBoundOverloadConflictTests {
    @Test
    func distinctDirectUpperBoundsPermitOverloads() throws {
        let ctx = try semaContext(
            from: """
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // KUU-3961: the assertk Iterable/Sequence shape. `Assert<T>` receivers
        // collapse to the same JVM-erased signature, but the bounds differ, so
        // non-JVM emission must keep them distinct.
        """
        class Assert<T>
        fun <E, T : Iterable<E>> Assert<T>.atLeast(t: Int) {}
        fun <E, T : Sequence<E>> Assert<T>.atLeast(t: Int) {}
        """,
        // A type parameter occurring inside a type argument also carries its
        // bounds into the signature.
        "fun <T : CharSequence> f(value: List<T>) = 1; fun <U : Number> f(value: List<U>) = 2",
    ])
    func distinctNestedUpperBoundsPermitOverloads(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func identicalNestedUpperBoundsStillConflictOnNative() throws {
        let ctx = try semaContext(
            from: """
        class Assert<T>
        fun <E, T : Iterable<E>> Assert<T>.atLeast(t: Int) {}
        fun <E, T : Iterable<E>> Assert<T>.atLeast(t: Int) {}
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" },
                "Expected a conflicting declaration: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T : Number> f(value: T) = 1; fun <U : Number> f(value: U) = 2",
        // Bounds of type parameters that never occur in the signature do not
        // participate: `f(Int)` and `f(Int)` stay a source-level conflict.
        "fun <T : CharSequence> f(value: Int) = 1; fun <U : Number> f(value: Int) = 2",
        "interface A; interface B; fun <T> f(value: T) where T : A, T : B = 1; fun <U> f(value: U) where U : B, U : A = 2",
        "fun <T> f(value: T) = 1; fun <U : Any?> f(value: U) = 2",
    ])
    func matchingOrErasedBoundsStillConflict(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" },
                "Expected a conflicting declaration: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct GenericBranchUpperBoundReturnTests {
    @Test
    func branchExpressionsUseSharedGenericUpperBoundAsReturnType() throws {
        let source = """
        class R<V, E>(val isOk: Boolean, val value: V, val error: E)

        fun <V : U, E : U, U> R<V, E>.mergeIf(): U =
            if (isOk) value else error

        fun <V : U, E : U, U> R<V, E>.mergeWhen(): U =
            when { isOk -> value; else -> error }

        fun <V : U, E : U, U> R<V, E>.mergeValue(): U = value
        fun <V : U, E : U, U> R<V, E>.mergeError(): U = error
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["mergeIf", "mergeWhen"] {
            let declaration = try #require(ast.files
                .flatMap(\.topLevelDecls)
                .compactMap { ast.arena.decl($0) }
                .compactMap { decl -> FunDecl? in
                    guard case let .funDecl(function) = decl,
                          ctx.interner.resolve(function.name) == name
                    else { return nil }
                    return function
                }
                .first)
            guard case let .expr(bodyExpr, _) = declaration.body else {
                Issue.record("Expected an expression body for \(name)")
                continue
            }
            let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(sema.bindings.exprType(for: bodyExpr) == signature.returnType)
        }
    }

    @Test
    func branchJoinStillRejectsUnboundedOrIncompatibleResults() throws {
        let source = """
        class R<V, E>(val isOk: Boolean, val value: V, val error: E)

        fun <V, E, U> R<V, E>.unbounded(): U = if (isOk) value else error
        fun <V : U, E : U, U> R<V, E>.narrowResult(): V =
            if (isOk) value else error
        fun <V : U, E : U, U> R<V, E>.unrelatedResult(): String =
            when { isOk -> value; else -> error }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: false)
        let typeErrors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469"
        }
        #expect(typeErrors.count >= 3, "Expected all incompatible returns to fail, got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct GenericNullableStringUpperBoundOperatorTests {

    @Test
    func nullableStringUpperBoundResolvesBinaryAndNamedPlus() throws {
        TestStdlibCache.shared.prepare()

        let ctx = try semaContext(from: """
            fun <T : String?> concat5(value: T): String = value + "!!"
            fun <T : String?> concatNamed(value: T): String = value.plus("!!")
            fun <T : String> concat4(value: T): String = value + "!!"
            fun <T : Int?> invalid(value: T): String = value + "!!"
            fun <T : Number?> unrefinedMember(value: T): Int = value.toInt()
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 2, "Expected only the unrelated operator and unrefined member to fail: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0002" }, "\(errors)")

        let sema = try #require(ctx.sema)
        let stdlibPlus = sema.symbols.allSymbols().filter { symbol in
            symbol.kind == .function
                && symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "plus"]
                && sema.symbols.functionSignature(for: symbol.id)?.receiverType
                    == sema.types.makeNullable(sema.types.stringType)
        }
        #expect(!stdlibPlus.isEmpty, "Expected the bundled String?.plus declaration to be loaded")
        let stdlibPlusIDs = Set(stdlibPlus.map(\.id))
        #expect(
            sema.bindings.callBindings.values.contains { stdlibPlusIDs.contains($0.chosenCallee) },
            "Expected a generic String? upper-bound call to bind to the bundled String?.plus"
        )
    }

    @Test
    func genericNullableStringPlusKeepsMoreSpecificUserOperator() throws {
        let ctx = try semaContext(from: """
        operator fun String?.plus(other: String): String = "CUSTOM"
        fun <T : String?> combine(value: T): String = value + "!!"
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let userPlus = try #require(sema.symbols.allSymbols().first { symbol in
            symbol.kind == .function
                && symbol.name == ctx.interner.intern("plus")
                && sema.symbols.sourceFileID(for: symbol.id).map(ctx.sourceManager.origin(of:)) == .user
        })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == userPlus.id })
    }
}

@Suite
struct GenericPrimitiveUpperBoundOperatorTests {

    @Test
    func multiplicationUsesConcretePrimitiveUpperBound() throws {
        let ctx = try semaContext(from: """
        fun <T : Double> f(v: T) = v * v
        fun use(value: Double): Double = f(value)
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let function = try #require(sema.symbols.lookupAll(
            fqName: [ctx.interner.intern("f")]
        ).first { sema.symbols.functionSignature(for: $0) != nil })
        #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.doubleType)
    }
    @Test(arguments: [
        "fun <T : Double?> f(v: T): Double = v!! * v!!",
        "fun <T : Double?> f(v: T): Double = if (v != null) v * v else 0.0",
    ])
    func nonNullEvidenceAllowsNullablePrimitiveUpperBounds(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T : Double?> f(v: T) = v * v",
        "fun <T : Number?> f(v: T) = v!! * v!!",
        "fun <T : Any?> f(v: T) = v!! * v!!",
    ])
    func nonNullEvidenceDoesNotInventNumericBounds(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "fun <T : Double?, U : T?> f(v: U): Double = v!! * v!!",
        "fun <T : Double?, U : T?> f(v: U): Double = if (v != null) v * v else 0.0",
    ])
    func nonNullEvidenceTraversesNullableTypeParameterBounds(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T : Double?, U : T?> f(v: U) = v * v",
        "fun <T : Number?, U : T?> f(v: U) = v!! * v!!",
    ])
    func nullableTypeParameterBoundsStillRequireNumericEvidence(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

}
