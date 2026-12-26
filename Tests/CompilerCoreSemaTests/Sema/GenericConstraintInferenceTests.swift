import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite("Method type parameter bounds")
struct MethodTypeParameterBoundsTests {
    @Test func mergesSignatureAndSymbolTableBoundsInBinderOrder() {
        let types = TypeSystem()
        let table = SymbolTable()
        types.symbolTable = table
        let binders = (0..<4).map { SymbolID(rawValue: Int32($0)) }
        let first = TypeID(rawValue: 100)
        let second = TypeID(rawValue: 101)
        let third = TypeID(rawValue: 102)
        table.setTypeParameterUpperBounds([first], for: binders[0])
        table.setTypeParameterUpperBounds([third, second, .invalid], for: binders[1])
        table.setTypeParameterUpperBounds([second, first], for: binders[2])
        let signature = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: binders,
            typeParameterUpperBoundsList: [[third], [second, first, second]],
            classTypeParameterCount: 1
        )
        let bounds = methodTypeParameterBounds(signature, types: types)
        #expect(bounds == [[second, first, second, third, .invalid], [second, first], [types.nullableAnyType]])
    }

    @Test func handlesMissingSymbolTableAndClassOnlySignatures() {
        let types = TypeSystem()
        let method = SymbolID(rawValue: 0)
        let bound = TypeID(rawValue: 100)
        let withoutTable = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method, SymbolID(rawValue: 1)],
            typeParameterUpperBounds: [bound]
        )
        #expect(methodTypeParameterBounds(withoutTable, types: types) == [[bound], [types.nullableAnyType]])
        let onlyClass = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method],
            typeParameterUpperBoundsList: [[bound]],
            classTypeParameterCount: 1
        )
        #expect(methodTypeParameterBounds(onlyClass, types: types).isEmpty)
    }

}

@Suite
struct DependentBoundInferenceTests {
    @Test func nullableDestinationConstrainsDependentTypeParameterBeforeLambda() throws {
        let ctx = try semaContext(from: """
        interface Box<T>
        class BoxImpl<T> : Box<T>
        fun <R, M : Box<R>> foldLike(destination: M, initialValue: R, operation: (R) -> R): M = destination
        fun main() {
            val nullable: Box<Int?> = BoxImpl()
            foldLike(nullable, 7) { accumulator -> (accumulator ?: 50) + 1 }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let foldLike = try #require(ctx.symbol("foldLike"))
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == foldLike })
        let inferredValueType = try #require(binding.substitutedTypeArguments.first)
        #expect(inferredValueType == sema.types.makeNullable(sema.types.intType))
    }

    @Test func upperOnlyOwnerDoesNotWidenDependentLambdaInput() throws {
        let ctx = try semaContext(from: """
        interface Source<out T>
        interface Sink<in T>
        class SString : Source<String>
        class SAny : Source<Any>
        fun choose(value: String): Source<String> = SString()
        fun choose(value: Any): Source<Any> = SAny()
        fun <R, M : Source<R>> build(sink: Sink<M>, seed: R, make: (R) -> M): M = make(seed)
        fun main(sink: Sink<Source<Any>>) {
            val result: Source<String> = build(sink, "seed") { choose(it) }
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let build = try #require(ctx.symbol("build"))
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == build })
        let inferredValueType = try #require(binding.substitutedTypeArguments.first)
        #expect(inferredValueType == sema.types.stringType)
    }
}

@Suite
struct DiscardedDependentTypeArgumentTests {
    @Test
    func acceptsExplicitDependentTypeArgumentsWhenResultIsDiscarded() throws {
        let ctx = try semaContext(from: """
        fun <U : Any, T : U> dependent(value: Any?): T = value as T
        fun main() {
            try { dependent<Any, String>(null); "NO_THROW" }
            catch (e: NullPointerException) { "NPE" }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func stillRejectsExplicitDependentTypeArgumentsThatViolateBounds() throws {
        let ctx = try semaContext(from: """
        fun <U : Any, T : U> dependent(value: Any?): T = value as T
        fun main() { dependent<String, Any>(null) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected the invalid dependent bound to be rejected.")
    }
}

@Suite
struct MultipleBoundCovariantMemberResolutionTests {
    @Test func covariantReturnSelectionUsesEveryTypeParameterBound() throws {
        let ctx = try semaContext(from: """
        interface A {
            fun foo(): Any?
            fun bar(): String
        }
        interface B { fun foo(): String }
        class Both : A, B {
            override fun foo() = "OK"
            override fun bar() = "ok"
        }
        fun <T> useAB(x: T): String where T : A, T : B =
            if (x.foo().length != 2 || x.foo() != "OK" || x.bar() != "ok") "FAIL" else "OK"
        fun <T> useBA(x: T): String where T : B, T : A =
            if (x.foo().length != 2 || x.foo() != "OK" || x.bar() != "ok") "FAIL" else "OK"
        fun <T : B> useOneBound(x: T): String = x.foo()

        interface StringChoice { fun choose(value: String?): String }
        interface IntChoice { fun choose(value: Int?): Int }
        fun <T> ambiguousChoice(x: T): Any? where T : StringChoice, T : IntChoice = x.choose(null)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Expected only the intentionally ambiguous overload, got: \(errors)")
        #expect(
            errors.first?.code == "KSWIFTK-SEMA-0003",
            "Expected ambiguous overload diagnostic, got: \(errors)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fooCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .memberCall(_, name, _, _, _) = expr,
                  name == ctx.interner.intern("foo")
            else {
                return nil
            }
            return exprID
        }
        #expect(fooCalls.count == 5)
        for call in fooCalls {
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee != nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
    }
}

@Suite("Sema.MangledTypeParameterIdentity")
struct MangledTypeParameterIdentityTests {
    @Test
    func canonicalizationPreservesRequiredSpellings() {
        let examples = [
            ("", ""),
            ("T", "T"),
            ("T-", "T-"),
            ("T0", "T0"),
            ("T1/T2/T1", "T0/T1/T0"),
            ("T-2,T2,T-2", "T0,T1,T0"),
            ("T01,T1,T01", "T0,T1,T0"),
            ("T00000000000000000000001/T1", "T0/T1"),
            ("name9T12xT12", "name9T0xT0"),
            ("plain9name", "plain9name"),
            ("TT7", "TT0"),
            ("abcT7defT7ghi", "abcT0defT0ghi"),
            ("T9,T-3,T01,T9", "T0,T1,T2,T0"),
            ("T-0,T0,T-00", "T0,T1,T2"),
            ("xT1yT2zT1", "xT0yT1zT0"),
            ("αT7βT7", "αT0βT0"),
            ("e\u{301}T-2éT-2型T９", "e\u{301}T0éT0型T９"),
            ("RLkotlinx.coroutines.CancellableContinuation<T22804>;", "RLkotlinx.coroutines.CancellableContinuation<T0>;"),
        ]
        for (input, expected) in examples {
            #expect(Array(canonicalizeMangledTypeParameterIDs(input).utf8) == Array(expected.utf8), "\(input)")
        }
    }

    @Test
    func longSignatureCanGrowBeyondScanSlack() {
        let firstIDs = (10 ..< 22).map { "T\($0)," }.joined()
        let canonicalFirstIDs = (0 ..< 12).map { "T\($0)," }.joined()
        let signature = "L型;<" + firstIDs + String(repeating: "T9,", count: 2_048) + "T-1>"
        let expected = "L型;<" + canonicalFirstIDs + String(repeating: "T12,", count: 2_048) + "T13>"

        #expect(Array(canonicalizeMangledTypeParameterIDs(signature).utf8) == Array(expected.utf8))
    }

    @Test
    func canonicalizationIsOrderPreservingAndIdempotent() {
        let input = "prefixT9middleT-3tailT01endT9suffix"
        let once = canonicalizeMangledTypeParameterIDs(input)
        #expect(once == "prefixT0middleT1tailT2endT0suffix")
        #expect(canonicalizeMangledTypeParameterIDs(once) == once)
    }

    @Test
    func rebasedLibrarySignaturesMatchAndDistinctOverloadsDoNot() {
        let metadata = "F2<RLkotlinx.coroutines.CancellableContinuation<T22804>;,T22813,F3<Lkotlin.Throwable;,T22813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let imported = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022813,F3<Lkotlin.Throwable;,T-1022813,Lkotlin.coroutines.CoroutineContext;,U>,U>"
        let other = "F2<RLkotlinx.coroutines.CancellableContinuation<T-1022804>;,T-1022804,Q<F1<Lkotlin.Throwable;,U>>,U>"
        #expect(canonicalizeMangledTypeParameterIDs(metadata) == canonicalizeMangledTypeParameterIDs(imported))
        #expect(canonicalizeMangledTypeParameterIDs(imported) != canonicalizeMangledTypeParameterIDs(other))
    }
}


@Suite
struct GenericCallConstraintSelectionTests {}

extension GenericCallConstraintSelectionTests {

    @Test func memberExtensionReceiverInfersOuterAndInnerTypeArguments() throws {
        let context = try semaContext(from: """
        interface Outcome<out V, out E>
        interface Scope<E> {
            fun <V> Outcome<V, E>.bind(): V
        }
        fun <V, E> binding(block: Scope<E>.() -> V): Outcome<V, E> = null as Outcome<V, E>
        fun parse(): Outcome<Int, String> = null as Outcome<Int, String>
        fun inferred() = binding { parse().bind() + 1 }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let inferred = try #require(sema.symbols.lookup(fqName: [context.interner.intern("inferred")]))
        let signature = try #require(sema.symbols.functionSignature(for: inferred))
        let outcome = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Outcome")]))
        let expected = sema.types.make(.classType(ClassType(
            classSymbol: outcome,
            args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)]
        )))
        #expect(signature.returnType == expected)
    }
}

#if canImport(Testing)
extension GenericCallConstraintSelectionTests {

    @Test
    func memberFunctionTypeArgumentsSkipClassParametersAndLeaveUnderscoreOpen() throws {
        let fixture = ExplicitTypeArgumentFixture()
        let classParameter = fixture.typeParameter("C", "T")
        let firstFunctionParameter = fixture.typeParameter("C", "use", "R")
        let secondFunctionParameter = fixture.typeParameter("C", "use", "S")
        let candidate = fixture.define(.function, ["C", "use"])
        let classParameterType = fixture.typeParamType(classParameter)
        let firstType = fixture.typeParamType(firstFunctionParameter)
        let secondType = fixture.typeParamType(secondFunctionParameter)
        let parameterType = fixture.sema.types.make(.functionType(FunctionType(
            params: [classParameterType, firstType, secondType], returnType: firstType
        )))
        let signature = FunctionSignature(
            parameterTypes: [parameterType],
            returnType: fixture.sema.types.unitType,
            typeParameterSymbols: [classParameter, firstFunctionParameter, secondFunctionParameter],
            classTypeParameterCount: 1
        )

        let result = fixture.callChecker.applyExplicitTypeArgs(
            to: parameterType,
            signature: signature,
            candidate: candidate,
            explicitTypeArgs: [fixture.sema.types.stringType, .invalid, fixture.sema.types.intType],
            sema: fixture.sema
        )

        let expected = fixture.sema.types.make(.functionType(FunctionType(
            params: [classParameterType, fixture.sema.types.stringType, secondType],
            returnType: fixture.sema.types.stringType
        )))
        #expect(result == expected)
    }

    @Test
    func innerConstructorTypeArgumentsSkipCapturedEnclosingParameters() throws {
        let fixture = ExplicitTypeArgumentFixture()
        let outerParameter = fixture.typeParameter("Outer", "T")
        let firstInnerParameter = fixture.typeParameter("Outer", "Inner", "A")
        let secondInnerParameter = fixture.typeParameter("Outer", "Inner", "B")
        let outer = fixture.define(.class, ["Outer"])
        let inner = fixture.define(.class, ["Outer", "Inner"], flags: [.innerClass])
        fixture.sema.symbols.setParentSymbol(outer, for: inner)
        fixture.sema.types.setNominalTypeParameterSymbols([outerParameter], for: outer)
        fixture.sema.types.setNominalTypeParameterSymbols([firstInnerParameter, secondInnerParameter], for: inner)
        let constructor = fixture.define(.constructor, ["Outer", "Inner", "init"])
        fixture.sema.symbols.setParentSymbol(inner, for: constructor)
        let firstType = fixture.typeParamType(firstInnerParameter)
        let secondType = fixture.typeParamType(secondInnerParameter)
        let parameterType = fixture.sema.types.make(.functionType(FunctionType(
            params: [firstType, secondType], returnType: firstType
        )))
        let signature = FunctionSignature(
            parameterTypes: [parameterType],
            returnType: fixture.sema.types.unitType,
            typeParameterSymbols: [outerParameter, firstInnerParameter, secondInnerParameter],
            classTypeParameterCount: 3
        )

        let result = fixture.callChecker.applyExplicitTypeArgs(
            to: parameterType,
            signature: signature,
            candidate: constructor,
            explicitTypeArgs: [fixture.sema.types.stringType, .invalid, fixture.sema.types.intType],
            sema: fixture.sema
        )

        let expected = fixture.sema.types.make(.functionType(FunctionType(
            params: [fixture.sema.types.stringType, secondType],
            returnType: fixture.sema.types.stringType
        )))
        #expect(result == expected)
    }

    @Test
    func productionSemaTypesLambdasThroughConstructorAndMemberExplicitArguments() throws {
        let ctx = try semaContext(from: """
        class Box<A, B>(val block: (A) -> A, val other: B)
        class Carrier<C> {
            fun <R> use(block: (R) -> R): R = use(block)
        }
        fun sample(carrier: Carrier<String>) {
            val box = Box<Int, _>(ctor@{ constructorValue -> constructorValue }, 0)
            val member = carrier.use<Int>(member@{ memberValue -> memberValue })
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for label in ["ctor", "member"] {
            let functionType = try #require(lambdaFunctionType(label: label, ast: ast, sema: sema, interner: ctx.interner))
            #expect(functionType.params == [sema.types.intType], Comment(rawValue: label))
            #expect(functionType.returnType == sema.types.intType, Comment(rawValue: label))
        }
    }

    private func lambdaFunctionType(
        label: String,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> FunctionType? {
        let expectedLabel = interner.intern(label)
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .lambdaLiteral(_, _, lambdaLabel?, _) = expr,
                  lambdaLabel == expectedLabel,
                  let type = sema.bindings.exprType(for: exprID),
                  case let .functionType(functionType) = sema.types.kind(of: type)
            else { continue }
            return functionType
        }
        return nil
    }
}

private struct ExplicitTypeArgumentFixture {
    let interner = StringInterner()
    let sema: SemaModule
    let callChecker: CallTypeChecker

    init() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()
        let sema = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let ast = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0)
        let driver = TypeCheckDriver(
            ast: ast,
            sema: sema,
            solver: ConstraintSolver(),
            resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(),
            interner: interner,
            diagnostics: diagnostics
        )
        self.sema = sema
        callChecker = CallTypeChecker(driver: driver)
    }

    func define(_ kind: SymbolKind, _ components: [String], flags: SymbolFlags = []) -> SymbolID {
        sema.symbols.define(
            kind: kind,
            name: interner.intern(components.last ?? ""),
            fqName: components.map { interner.intern($0) },
            declSite: nil,
            visibility: .public,
            flags: flags
        )
    }

    func typeParameter(_ components: String...) -> SymbolID {
        define(.typeParameter, components)
    }

    func typeParamType(_ symbol: SymbolID) -> TypeID {
        sema.types.make(.typeParam(TypeParamType(symbol: symbol)))
    }
}
#endif

#if canImport(Testing)
extension GenericCallConstraintSelectionTests {
    @Test
    func overloadRefinesNestedSelectorToTheExpectedElementType() throws {
        let context = try semaContext(from: """
        class KeySelector<T>(val select: (T) -> Int)
        fun <T> selectorBy(key: (T) -> Int): KeySelector<T> = KeySelector(key)
        fun pick(value: Int, key: KeySelector<in Int>): Int = value
        fun pick(value: Int): Int = 0
        fun pick(value: Int, limit: String): Int = 1
        fun main(): Int = pick(3, selectorBy { -it })
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let selector = try #require(nameRefCallExprID(named: "selectorBy", in: ast, interner: context.interner))
        let pick = try #require(nameRefCallExprID(named: "pick", in: ast, interner: context.interner))
        let chosen = try #require(sema.bindings.callBinding(for: pick)?.chosenCallee)
        let parameters = try #require(sema.symbols.functionSignature(for: chosen)?.parameterTypes)
        let result = try #require(sema.bindings.exprType(for: selector))
        #expect(sema.bindings.callBinding(for: selector)?.substitutedTypeArguments == [sema.types.intType])
        #expect(parameters.count == 2)
        let key = try #require(parameters.last)
        #expect(sema.types.isSubtype(result, key))
    }

}
#endif
