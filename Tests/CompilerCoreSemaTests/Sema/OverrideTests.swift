#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// KUU-655: an `override` inherits the *base* declaration's default
/// parameter values even when the override itself declares none of its own.
/// Before `OverrideDefaultArgumentInheritance`
/// (`Sources/CompilerCore/Sema/DataFlow/OverrideDefaultArgumentInheritance.swift`),
/// `MemberHeaderCollection` built every function's
/// `FunctionSignature.valueParameterHasDefaultValues` purely from that
/// function's own AST parameters, so an omitted-argument call through an
/// override was rejected with `KSWIFTK-SEMA-0002`.
@Suite
struct OverrideDefaultArgumentInheritanceTests {
    @Test
    func classOverrideAcceptsOmittedArgumentThroughBaseType() throws {
        let source = KotlinSourceFixtures.classOverrideInheritedDefaultArgument
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aFQName = [ctx.interner.intern("A"), ctx.interner.intern("f")]
        let bFQName = [ctx.interner.intern("B"), ctx.interner.intern("f")]
        let aF = try #require(sema.symbols.lookupAll(fqName: aFQName).first)
        let bF = try #require(sema.symbols.lookupAll(fqName: bFQName).first)

        let aSig = try #require(sema.symbols.functionSignature(for: aF))
        let bSig = try #require(sema.symbols.functionSignature(for: bF))
        #expect(aSig.valueParameterHasDefaultValues == [true], "Got: \(aSig.valueParameterHasDefaultValues)")
        #expect(
            bSig.valueParameterHasDefaultValues == aSig.valueParameterHasDefaultValues,
            "B.f should have inherited A.f's default-value flags, got: \(bSig.valueParameterHasDefaultValues)"
        )
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: bF) == aF,
            "B.f should link to A.f as its defaults-owning base"
        )
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: aF) == nil,
            "A.f owns its own defaults and should not carry an inheritance link"
        )
    }

    @Test
    func interfaceOverrideAcceptsOmittedArgument() throws {
        let source = KotlinSourceFixtures.interfaceOverrideInheritedDefaultArgument
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func threeLevelChainInheritsFromTopmostDeclaration() throws {
        let source = """
        open class A { open fun f(x: Int = 1) = "A$x" }
        open class B : A() { override fun f(x: Int) = "B$x" }
        class C : B() { override fun f(x: Int) = "C$x" }
        fun probe(): String = C().f()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aF = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("f")]).first)
        let bF = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("f")]).first)
        let cF = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("C"), ctx.interner.intern("f")]).first)
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: bF) == aF)
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: cF) == aF,
            "C.f must resolve through B.f (which has no defaults of its own) to A.f, not stop at B.f"
        )
    }

    @Test
    func byDelegationForwarderInheritsDefaults() throws {
        let source = """
        interface Greeter { fun greet(name: String = "World"): String }
        class GreeterImpl : Greeter {
            override fun greet(name: String) = "Hello, $name!"
        }
        class Wrapper(impl: Greeter) : Greeter by impl
        fun probe(): String = Wrapper(GreeterImpl()).greet()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-2950 / KT-36188: when an override inherits the same member through
    /// several supertypes, the *first declared* supertype's chain supplies the
    /// default — even when its declaration sits deeper than a later
    /// supertype's. `Impl : A2, B` resolves through `A2` to `A.foo` ("OK" on
    /// the JVM), not to `B.foo`.
    @Test
    func conflictingInheritedDefaultsPickFirstSupertypeChain() throws {
        let source = """
        interface A { fun foo(a: String = "OK"): String }
        interface A2 : A
        interface B { fun foo(a: String = "Fail"): String }
        class Impl : A2, B { override fun foo(a: String) = a }
        fun probe(): String = Impl().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("foo")]).first)
        let implFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl"), ctx.interner.intern("foo")]).first)
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: implFoo) == aFoo,
            "Impl.foo should inherit its default through the first-declared supertype A2 -> A"
        )
    }

    @Test
    func conflictingInheritedDefaultsFollowDeclarationOrder() throws {
        let source = """
        interface A { fun foo(a: String = "OK"): String }
        interface A2 : A
        interface B { fun foo(a: String = "Fail"): String }
        class Impl : B, A2 { override fun foo(a: String) = a }
        fun probe(): String = Impl().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let bFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("foo")]).first)
        let implFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl"), ctx.interner.intern("foo")]).first)
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: implFoo) == bFoo,
            "With B declared first, Impl.foo should inherit B.foo's default"
        )
    }

    @Test
    func conflictingInheritedDefaultsThroughIntermediateInterface() throws {
        let source = """
        interface A { fun foo(a: String = "OK"): String }
        interface A2 : A
        interface B { fun foo(a: String = "Fail"): String }
        interface C : A2, B
        class Impl : C { override fun foo(a: String) = a }
        fun probe(): String = Impl().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("foo")]).first)
        let implFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl"), ctx.interner.intern("foo")]).first)
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: implFoo) == aFoo)
    }

    @Test
    func conflictingInheritedDefaultsResolveThroughAbstractClass() throws {
        let source = """
        interface A { fun foo(a: String = "OK"): String }
        interface A2 : A
        interface B { fun foo(a: String = "Fail"): String }
        abstract class Impl : A2, B
        class Impl2 : Impl() { override fun foo(a: String) = a }
        fun probe(): String = Impl2().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("foo")]).first)
        let impl2Foo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl2"), ctx.interner.intern("foo")]).first)
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: impl2Foo) == aFoo)
    }

    @Test
    func conflictingInheritedDefaultsDescendThroughIntermediateOverride() throws {
        let source = """
        interface A { fun foo(a: String = "OK"): String }
        interface A2 : A { override fun foo(a: String) = a }
        interface B { fun foo(a: String = "Fail"): String }
        class Impl : A2, B { override fun foo(a: String) = a }
        fun probe(): String = Impl().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let aFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("A"), ctx.interner.intern("foo")]).first)
        let implFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl"), ctx.interner.intern("foo")]).first)
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: implFoo) == aFoo)
    }

    /// An overriding function must not redeclare default parameter values —
    /// kotlinc reports "an overriding function is not allowed to specify
    /// default values for its parameters" whether or not the overridden
    /// declaration has defaults of its own.
    @Test
    func overrideRedeclaringDefaultOverDefaultedBaseIsRejected() throws {
        let ctx = try semaContext(from: """
        open class A { open fun f(x: Int = 1): Int = x }
        class B : A() { override fun f(x: Int = 2): Int = x }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", in: ctx)
    }

    @Test
    func overrideIntroducingDefaultOverPlainBaseIsRejected() throws {
        let ctx = try semaContext(from: """
        open class A { open fun g(x: Int): Int = x }
        class B : A() { override fun g(x: Int = 2): Int = x }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", in: ctx)
    }

    @Test
    func interfaceImplementationRedeclaringDefaultIsRejected() throws {
        let ctx = try semaContext(from: """
        interface Greeter { fun greet(name: String = "World"): String }
        class GreeterImpl : Greeter {
            override fun greet(name: String = "Me") = "Hello, $name!"
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", in: ctx)
    }

    @Test
    func overrideWithOnlySomeParamsDefaultedIsRejected() throws {
        let ctx = try semaContext(from: """
        open class A { open fun f(a: Int, b: Int = 0): Int = a + b }
        class B : A() { override fun f(a: Int, b: Int = 9): Int = a - b }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", in: ctx)
    }

    @Test
    func nonOverrideFunctionWithDefaultsStillAccepted() throws {
        let ctx = try semaContext(from: """
        open class A { open fun f(x: Int = 1): Int = x }
        class B : A() { fun g(x: Int = 3): Int = x }
        """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", in: ctx)
    }

    @Test
    func inheritedDefaultFallsToLaterBranchWhenEarlierHasNone() throws {
        let source = """
        interface A { fun foo(a: String): String }
        interface A2 : A
        interface B { fun foo(a: String = "Fail"): String }
        class Impl : A2, B { override fun foo(a: String) = a }
        fun probe(): String = Impl().foo()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let bFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("foo")]).first)
        let implFoo = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Impl"), ctx.interner.intern("foo")]).first)
        #expect(
            sema.symbols.overrideDefaultsBaseSymbol(for: implFoo) == bFoo,
            "A.foo declares no default, so B.foo's applies"
        )
    }
}

@Suite
struct OverrideNothingTests {
    @Test
    func rejectsMismatchedOverrideAndAcceptsValidOverloads() throws {
        let source = """
        open class P { open fun f(x: Int) = 1 }
        class Mismatched : P() { override fun f(x: Long) = 2 }

        open class Overloaded {
            open fun f(x: Int) = 1
            open fun f(x: Long) = 2
        }
        class ValidOverload : Overloaded() { override fun f(x: Long) = 3 }

        open class GenericParent<T> { open fun g(x: T) = 1 }
        class SpecializedChild : GenericParent<Int>() { override fun g(x: Int) = 2 }
        """
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)

        let overrideNothingDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        }
        #expect(overrideNothingDiagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(overrideNothingDiagnostics.first?.message == "'f' overrides nothing.")
    }

    @Test
    func acceptsOverrideThroughTypeAliasedSupertypeArgument() throws {
        // The alias is retained in the supertype argument while the member
        // signature resolves it to the real nominal type.
        let source = """
        class Target

        open class Base<in T> {
            open fun complete(affected: T, failure: Any?) {}
        }

        private typealias Node = Target

        class Sub : Base<Node>() {
            override fun complete(affected: Node, failure: Any?) {}
        }
        """
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)

        let overrideNothingDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        }
        #expect(overrideNothingDiagnostics.isEmpty, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsOverrideWithNoInheritedNamesake() throws {
        let source = """
        class NoParent { override fun f() = 1 }

        open class EmptyParent
        class Child : EmptyParent() { override fun g() = 2 }

        class PropertyChild { override val x = 3 }
        """
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)

        let messages = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        }.map(\.message).sorted()
        #expect(
            messages == ["'f' overrides nothing.", "'g' overrides nothing.", "'x' overrides nothing."],
            "Got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func reportsOverrideNothingAtOverrideKeyword() throws {
        // kotlinc underlines the `override` modifier token, not the
        // declaration head (e.g. `abstract override` reports at the
        // `override` column).
        let source = """
        class A { override fun f() {} }
        abstract class B {
            abstract override fun g(): Int
        }
        class C { final override fun h() = 1 }
        class D { override val x = 3 }
        class E { protected override fun y() {} }
        """
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)

        let positions = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        }.compactMap { diagnostic -> (line: Int, column: Int)? in
            diagnostic.primaryRange.map {
                let location = ctx.sourceManager.lineColumn(of: $0.start)
                return (location.line, location.column)
            }
        }.sorted { ($0.line, $0.column) < ($1.line, $1.column) }
        #expect(
            positions.map(\.line) == [1, 3, 5, 6, 7],
            "Got: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            positions.map(\.column) == [11, 14, 17, 11, 21],
            "Got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func acceptsImplicitAnyOverrides() throws {
        let source = """
        class AnyOverrides {
            override fun toString() = "x"
            override fun equals(other: Any?) = false
            override fun hashCode() = 0
        }
        """
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)

        let overrideNothingDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error
                && $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING"
        }
        #expect(overrideNothingDiagnostics.isEmpty, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

/// An `override` of an `operator fun` inherits the `operator` modifier even
/// without repeating the keyword. Before `OverrideOperatorModifierInheritance`
/// (`Sources/CompilerCore/Sema/DataFlow/OverrideOperatorModifierInheritance.swift`),
/// `.operatorFunction` came only from the declaration's own modifiers, so
/// operator resolution dropped the override and `B() + 1` was rejected with
/// `KSWIFTK-SEMA-0002`.
@Suite
struct OverrideOperatorModifierInheritanceTests {
    @Test
    func overrideWithoutKeywordIsUsableAsOperator() throws {
        let source = """
        open class A { open operator fun plus(n: Int) = n }
        class B : A() { override fun plus(n: Int) = n * 2 }
        fun probe(): Int = B() + 1
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let bPlus = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("plus")]).first)
        #expect(sema.symbols.symbol(bPlus)?.flags.contains(.operatorFunction) == true)
    }

    @Test
    func modifierPropagatesThroughKeywordlessIntermediateOverrides() throws {
        let source = """
        interface I { operator fun contains(x: Int): Boolean }
        open class A : I { override fun contains(x: Int) = false }
        open class B : A() { override fun contains(x: Int) = x > 0 }
        class C : B() { override fun contains(x: Int) = x % 2 == 0 }
        fun probe(): Boolean = 4 in C() && 1 in B()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        for owner in ["A", "B", "C"] {
            let member = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern(owner), ctx.interner.intern("contains")]).first)
            #expect(sema.symbols.symbol(member)?.flags.contains(.operatorFunction) == true, "\(owner).contains should inherit operator")
        }
    }

    @Test
    func modifierPropagatesThroughGenericMethodParameters() throws {
        let source = """
        interface Element
        interface Token<T : Element>
        class Item : Element {
            companion object Key : Token<Item>
        }
        interface Context {
            operator fun <T : Element> get(key: Token<T>): T?
        }
        class Empty : Context {
            override fun <T : Element> get(key: Token<T>): T? = null
        }
        fun lookup(): Item? = Empty()[Item]
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let get = try #require(sema.symbols.lookupAll(
            fqName: [ctx.interner.intern("Empty"), ctx.interner.intern("get")]
        ).first)
        #expect(sema.symbols.symbol(get)?.flags.contains(.operatorFunction) == true)
    }

    @Test
    func nonOperatorOverrideStaysNonOperator() throws {
        let source = """
        open class A { open fun plus(n: Int) = n }
        class B : A() { override fun plus(n: Int) = n * 2 }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let bPlus = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("plus")]).first)
        #expect(sema.symbols.symbol(bPlus)?.flags.contains(.operatorFunction) == false)
    }
}
#endif
