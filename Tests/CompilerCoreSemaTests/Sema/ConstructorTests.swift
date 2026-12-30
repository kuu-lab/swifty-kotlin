@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstructorClassOptInTests {
    @Test(arguments: [
        (false, "WARNING", 3, DiagnosticSeverity.warning, false),
        (false, "ERROR", 3, DiagnosticSeverity.error, true),
        (true, "WARNING", 0, DiagnosticSeverity.warning, false),
        (true, "ERROR", 0, DiagnosticSeverity.error, false),
    ])
    func constructorsInheritTheirClassMarkerWithoutDuplicateDiagnostics(
        optedIn: Bool,
        level: String,
        expectedCount: Int,
        expectedSeverity: DiagnosticSeverity,
        expectedHasError: Bool
    ) throws {
        TestStdlibCache.shared.prepare()
        let context = try semaContext(from: """
        @RequiresOptIn(level = RequiresOptIn.Level.\(level))
        annotation class ConstructorMarker
        @ConstructorMarker class ExperimentalBox {
            constructor()
            @ConstructorMarker constructor(value: Int)
        }
        @ConstructorMarker class PrimaryBox(val value: Int)
        \(optedIn ? "@OptIn(ConstructorMarker::class)" : "")
        fun caller() { ExperimentalBox(); ExperimentalBox(7); PrimaryBox(9) }
        """, expecting: expectedCount == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ConstructorMarker")
        }
        #expect(diagnostics.count == expectedCount, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == expectedSeverity })
        #expect(context.diagnostics.hasError == expectedHasError)
    }
}

@Suite
struct ConstructorDelegationCompatibilityTests {
    @Test
    func delegationTargetFollowsBindingReplacementAndWorkerCopies() {
        let table = BindingTable()
        let source = SymbolID(rawValue: 1)
        let other = SymbolID(rawValue: 2)
        let first = SymbolID(rawValue: 3)
        let second = SymbolID(rawValue: 4)
        func binding(_ target: SymbolID, mapping: [Int: Int] = [:]) -> CallBinding {
            CallBinding(chosenCallee: target, substitutedTypeArguments: [], parameterMapping: mapping)
        }
        #expect(table.constructorDelegationTargets.isEmpty)
        #expect(table.constructorDelegationTarget(for: source) == nil)
        #expect(table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))

        table.bindConstructorDelegationCall(source, binding: binding(first))
        table.bindConstructorDelegationCall(source, binding: binding(second, mapping: [0: 1]))
        // A present binding retains even the invalid sentinel as a value.
        table.bindConstructorDelegationCall(other, binding: binding(.invalid))
        #expect(table.constructorDelegationTargets == [source: second, other: .invalid])
        #expect(table.constructorDelegationTarget(for: source) == second)
        #expect(table.constructorDelegationTarget(for: other) == SymbolID.invalid)
        #expect(table.constructorDelegationCallBinding(for: source)?.parameterMapping == [0: 1])
        #expect(!table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))

        let worker = table.makeSemaWorkerBindings()
        #expect(worker.constructorDelegationTargets == table.constructorDelegationTargets)
        worker.bindConstructorDelegationCall(source, binding: binding(first))
        #expect(worker.constructorDelegationTarget(for: source) == first)
        #expect(worker.constructorDelegationTarget(for: other) == SymbolID.invalid)
        #expect(worker.constructorDelegationCallBinding(for: source)?.parameterMapping.isEmpty == true)
        #expect(table.constructorDelegationTarget(for: source) == second)
        #expect(table.constructorDelegationCallBinding(for: source)?.parameterMapping == [0: 1])
        #expect(!worker.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
    }

    @Test
    func semaPreservesConstructorSymbolsTypesAndDiagnosticRanges() throws {
        let ctx = try semaContext(from: """
            package delegationparity

            open class Parent(val n: Int)
            annotation class Marker(val n: Int)
            class Cycle {
                constructor(n: Int) : this(n.toString())
                constructor(s: String) : this(s.length)
            }
            class Mixed : Parent {
                constructor(n: Int) : super(n)
                constructor(s: String) : this(s.length)
                constructor(b: Boolean) : super(if (b) 1 else 0)
            }
            class InvalidSuper : Marker {
                constructor(n: Int) : super(n)
                constructor(s: String) : this(s.length)
                constructor(b: Boolean) : super(if (b) 1 else 0)
            }
            class Explicit(val n: Int) {
                constructor(s: String) : this(s.length)
            }
            class Omitted {
                constructor(n: Int)
                constructor(s: String) : this(s.length)
            }
            """, expecting: [
                .error("KSWIFTK-SEMA-0412", count: 2),
                .error("KSWIFTK-SEMA-0021", count: 2),
                .error("KSWIFTK-SEMA-FINAL", containing: "Marker"),
            ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classes: [ClassDecl] = ast.sortedFiles.flatMap(\.topLevelDecls).compactMap {
            guard case let .classDecl(decl) = ast.arena.decl($0) else { return nil }
            return decl
        }
        let cycle = try #require(classes.first { $0.name == ctx.interner.intern("Cycle") })
        let mixed = try #require(classes.first { $0.name == ctx.interner.intern("Mixed") })
        let invalidSuper = try #require(classes.first { $0.name == ctx.interner.intern("InvalidSuper") })
        let packageName = ctx.interner.intern("delegationparity")
        let mixedSymbol = try #require(sema.symbols.lookup(fqName: [packageName, mixed.name]))
        let parentSymbol = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern("Parent")]))

        let constructors = mixed.secondaryConstructors
        let parameterTypes = [sema.types.intType, sema.types.stringType, sema.types.booleanType]
        let targetOwners = [parentSymbol, mixedSymbol, parentSymbol]
        try #require(constructors.count == parameterTypes.count)
        for (index, constructor) in constructors.enumerated() {
            let symbol = try #require(sema.symbols.symbols(atDeclSite: constructor.range).first {
                sema.symbols.symbol($0)?.kind == .constructor
            })
            #expect(sema.symbols.parentSymbol(for: symbol) == mixedSymbol)
            #expect(sema.symbols.functionSignature(for: symbol)?.parameterTypes == [parameterTypes[index]])
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: symbol))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == targetOwners[index])
            let argument = try #require(constructor.delegationCall?.args.first)
            #expect(sema.bindings.exprType(for: argument.expr) == sema.types.intType)
        }

        let cycleRanges = cycle.secondaryConstructors.map { $0.delegationCall?.range }
        let superclassRanges = invalidSuper.secondaryConstructors.compactMap { constructor -> SourceRange? in
            guard constructor.delegationCall?.kind == .super_ else { return nil }
            return constructor.delegationCall?.range
        }
        let delegationDiagnostics = ctx.errorDiagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0412" || $0.code == "KSWIFTK-SEMA-0021"
        }
        #expect(delegationDiagnostics.map(\.code) == [
            "KSWIFTK-SEMA-0412", "KSWIFTK-SEMA-0412", "KSWIFTK-SEMA-0021", "KSWIFTK-SEMA-0021",
        ])
        #expect(delegationDiagnostics.map(\.primaryRange) == cycleRanges + superclassRanges.map(Optional.some))
    }
}

@Suite
struct ConstructorDelegationNamedVarargArrayTests {
    @Test
    func acceptsNamedVarargArraysInObjectSuperCalls() throws {
        let source = """
        open class Base(vararg val xs: Int)
        object Named : Base(xs = intArrayOf(5, 6))
        fun anonymous() = object : Base(xs = intArrayOf(7, 8)) {}
        """
        TestStdlibCache.shared.prepare()
        _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: [source], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ConstructorLambdaExpectedTypeTests {
    @Test
    func localSuperclassLambdaCapturesOuterParameter() throws {
        let source = """
        open class Base(val transform: (Int) -> Int)
        fun make(offset: Int) {
            class Local : Base({ it + offset })
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.constructorDelegationTargets.isEmpty)
        let localClass = try #require(sema.symbols.symbols(ofKind: .class).first {
            sema.symbols.symbol($0).map { $0.name == ctx.interner.intern("Local") } ?? false
        })
        let captures = sema.bindings.objectLiteralCaptureSymbols(for: localClass)
        #expect(captures.contains {
            sema.symbols.symbol($0).map { $0.name == ctx.interner.intern("offset") } ?? false
        })
    }

    @Test(arguments: [
        """
        class Holder<T>(val action: (T) -> Unit)
        class Host {
            fun <T> accept(value: T, holder: Holder<T>) {}
        }
        fun sample() {
            Host().accept("", Holder { value -> Unit })
        }
        """,
        """
        class Holder<T>(val action: (T) -> Unit)
        fun <T> accept(value: T, holder: Holder<T>) {}
        fun sample() {
            accept("", Holder { value -> println(value) })
        }
        """,
    ])
    func unannotatedLambdaConstructorInfersFromOuterGenericArgument(source: String) throws {
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        """
        open class Base(val transform: (Int) -> Int)
        object Derived : Base({ it + 1 })
        """,
        """
        open class Base(val transform: (Int) -> Int)
        class Derived(offset: Int) : Base({ it + offset })
        """,
        """
        open class Base<T>(val label: String = "base", val transform: (T) -> T)
        object Derived : Base<String>(transform = { it + "!" })
        """,
        """
        open class Base<T>(val transform: (T) -> T)
        class Derived : Base<Int> {
            constructor(offset: Int) : super({ it + offset })
        }
        """,
        """
        class Derived<T>(val transform: (T) -> T) {
            constructor(marker: Int) : this(transform = { it })
        }
        """,
        """
        class Derived<T>(val actions: MutableList<(T) -> Unit>, val transform: (T) -> T) {
            constructor(marker: Int) : this(transform = { it }, actions = mutableListOf())
        }
        """,
        """
        open class Base<T>(val actions: MutableList<(T) -> Unit>, val transform: (T) -> T)
        class Derived<U> : Base<U> {
            constructor(marker: Int) : super(transform = { it }, actions = mutableListOf())
        }
        """,
        """
        open class Base<A, B>(val seed: A, val transform: (B) -> A)
        class Derived<T>(seed: T) : Base<T, Int>(seed, { seed })
        """,
        """
        open class Base<T>(val label: String = "base", val transform: (T) -> T)
        fun make(offset: Int) = object : Base<Int>(transform = { it + offset }) {}
        """,
        """
        open class Base<T>(val transform: (T) -> Int)
        object Derived : Base<String?>({ if (it == null) 0 else it.length })
        """,
        """
        open class Base {
            constructor(transform: (Int) -> Int, marker: Int)
            constructor(transform: (String) -> String, marker: String)
        }
        object Derived : Base({ it + 1 }, 7)
        """,
        """
        open class Base(val first: (Int) -> Int, val second: (String) -> String)
        object Derived : Base(second = { it + "!" }, first = { it + 1 })
        """,
        """
        class Entry(val value: Int)
        open class Base(val transform: (Entry) -> Entry?)
        object Derived : Base({ null })
        """,
        """
        open class Base(val transform: (Int) -> Int)
        class Container { object Named : Base({ it + 1 }) }
        enum class Mode { FIRST, SECOND }
        """,
        """
        open class Base(val transform: (Int) -> Int)
        fun transform(value: Int): Int = value + 1
        fun transform(value: String): String = value + "!"
        object Derived : Base(::transform)
        """,
    ])
    func propagatesConstructorParameterTypes(source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Constructor arguments should type-check: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.constructorDelegationTargets.isEmpty)

        if source.contains("class Derived<U> : Base<U>") {
            let derived = try #require(ctx.symbol("Derived"))
            let base = try #require(ctx.symbol("Base"))
            let delegation = try #require(sema.bindings.constructorDelegationTargets.first {
                sema.symbols.parentSymbol(for: $0.key) == derived
                    && sema.symbols.parentSymbol(for: $0.value) == base
            })
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: delegation.key))
            #expect(binding.chosenCallee == delegation.value)
            #expect(binding.parameterMapping == [0: 1, 1: 0])
        }
    }

    @Test(arguments: [
        """
        open class Base(val transform: (Int) -> Int)
        object Derived : Base({ it.length })
        """,
        """
        open class Base(val transform: (Int) -> Int)
        class Derived : Base({ it + "wrong" })
        """,
        """
        open class Base<T>(val transform: (T) -> T)
        class Derived : Base<Int> {
            constructor(marker: Int) : super({ value: String -> value })
        }
        """,
        """
        open class Base<T>(val transform: (T) -> T)
        fun make() = object : Base<String>({ it - 1 }) {}
        """,
        """
        open class Base {
            constructor(transform: (Int) -> Int)
            constructor(transform: (String) -> String)
        }
        object Derived : Base({ it })
        """,
    ])
    func rejectsInvalidOrAmbiguousLambdaArguments(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Invalid constructor lambda must be rejected")
    }
}

@Suite
struct ConstructorNameCallTests {
    private func check(_ source: String) throws -> CompilationContext {
        let input = "/virtual/constructor-name.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test(arguments: [
        "fun main() { constructor() }",
        "fun main() { @Suppress(\"x\") constructor() }",
        "fun main() { val x = 1; constructor() }",
        "fun main() {\nconstructor()\n}",
        "class C { fun f() { constructor() } }",
        "class C { init { constructor() } }",
        "class C { constructor() { constructor() } }",
        "fun main() { if (true) { constructor() } }",
        "fun main() { val f = { constructor() } }",
        "fun main() { fun local() { constructor() }; local() }",
    ])
    func unresolvedConstructorNameIsRejected(source: String) throws {
        let context = try check(source)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("constructor")
        }, "\(source): \(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun constructor(): Int = 7\nfun main() { constructor(); constructor() }",
        "fun main() { fun constructor(): Int = 7\nconstructor() }",
        "fun main() { val constructor: () -> Int = { 7 }; constructor() }",
        "class C { fun constructor(): Int = 7; fun f() { constructor() } }",
        "class C(val x: Int) { constructor() : this(7); fun f() { constructor() } }\nfun constructor() {}",
        "fun `constructor`(): Int = 7\nfun main() { `constructor`() }",
    ])
    func declaredConstructorNameIsAccepted(source: String) throws {
        let context = try check(source)
        #expect(!context.diagnostics.hasError, "\(source): \(context.diagnostics.diagnostics)")
    }

    @Test(arguments: ["", "@Suppress(\"x\") "])
    func constructorCallsAndFollowingStatementsRemainInFunctionBody(prefix: String) throws {
        let (ast, context) = try buildASTModule(from: """
        fun constructor(): Int = 7
        fun main() { \(prefix)constructor(); constructor(); 42 }
        """, includeStdlib: false)
        let main = try #require(firstFunDecl(named: "main", in: ast, interner: context.interner))
        guard case let .block(expressions, _) = main.body else {
            Issue.record("Expected main block")
            return
        }
        #expect(expressions.count == 3)
        for expression in expressions.prefix(2) {
            guard case let .call(callee, _, _, _) = ast.arena.expr(expression),
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else {
                Issue.record("Expected a constructor name call")
                continue
            }
            #expect(context.interner.resolve(name) == "constructor")
        }
        if !prefix.isEmpty, let first = expressions.first {
            #expect(ast.arena.expressionAnnotations(for: first).map(\.name) == ["Suppress"])
        }
    }
}

@Suite
struct ConstructorThisReceiverResolutionTests {
    @Test
    func anonymousObjectSuperArgumentSelectsCompanionReceiver() throws {
        let source = """
        fun WithCompanion.test() {
            object : WithCompanion(this) {}
        }
        open class WithCompanion(a: WithCompanion.Companion) {
            companion object
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisIndex = ast.arena.exprs.enumerated().first { entry in
            guard case let .thisRef(label, _) = entry.element else { return false }
            return label == nil
        }?.offset
        let thisExpr = try #require(thisIndex.map { ExprID(rawValue: Int32($0)) })
        let withCompanion = try #require(ctx.symbol("WithCompanion"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: withCompanion))
        let selectedType = try #require(sema.bindings.exprType(for: thisExpr))

        #expect(sema.bindings.identifierSymbol(for: thisExpr) == companion)
        guard case let .classType(classType) = sema.types.kind(of: selectedType) else {
            Issue.record("Expected the contextual `this` type to be the Companion object.")
            return
        }
        #expect(classType.classSymbol == companion)
    }
}

#if canImport(Testing)

extension ConstructorThisReceiverResolutionTests {
    @Test
    func compatibleExtensionReceiverWinsBeforeItsCompanion() throws {
        let ctx = try semaContext(from: """
        interface Input
        open class Target(input: Input)
        class Preferred : Input {
            companion object : Input
        }
        fun Preferred.test() {
            object : Target(this) {}
        }
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisIndex = try #require(ast.arena.exprs.firstIndex { expression in
            if case .thisRef(label: nil, _) = expression { return true }
            return false
        })
        let type = try #require(sema.bindings.exprType(for: ExprID(rawValue: Int32(thisIndex))))
        let preferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Preferred")]))

        if case let .classType(receiver) = sema.types.kind(of: type) {
            #expect(receiver.classSymbol == preferred)
        } else {
            Issue.record("Expected the extension receiver type for the constructor argument.")
        }
    }

}
#endif
