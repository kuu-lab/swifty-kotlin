#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct AmbiguousSuperCallTests {
    private static let rejectSources = [
        """
        package superambiguity.original
        open class A2 { open fun f() = 1 }
        interface I2 { fun f() = 2 }
        class C3 : A2(), I2 { override fun f() = super.f() + 10 }
        fun main() { println(C3().f()) }
        """,
        """
        package superambiguity.interfaces
        interface A { fun f() = 1 }
        interface I { fun f() = 2 }
        class C : A, I { override fun f() = super.f() }
        """,
        """
        package superambiguity.reversed
        interface I { fun f() = 2 }
        open class A { open fun f() = 1 }
        class C : I, A() { override fun f() = super.f() }
        """,
        """
        package superambiguity.inherited
        open class Root { open fun f() = 1 }
        open class A : Root()
        interface I { fun f() = 2 }
        class C : A(), I { override fun f() = super.f() }
        """,
        """
        package superambiguity.overloads
        open class A { fun f(x: Int) = 1 }
        interface I { fun f(x: String) = 2 }
        class C : A(), I { fun g() = super.f(1) }
        """,
        """
        package superambiguity.arity
        open class A { fun f() = 1 }
        interface I { fun f(x: Int) = 2 }
        class C : A(), I { fun g() = super.f() }
        """,
        """
        package superambiguity.diamond
        interface Root { fun f() = 1 }
        interface A : Root
        interface I : Root
        class C : A, I { fun g() = super.f() }
        """,
        """
        package superambiguity.related
        interface A { fun f() = 1 }
        interface I : A { override fun f() = 2 }
        class C : A, I { override fun f() = super.f() }
        """,
        """
        package superambiguity.abstracts
        interface A { fun f(): Int }
        interface I { fun f(): Int }
        class C : A, I { override fun f() = super.f() }
        """,
        """
        package superambiguity.generic
        open class A<T> { open fun f(x: T) = 1 }
        interface I { fun f(x: Int) = 2 }
        class C : A<Int>(), I { override fun f(x: Int) = super.f(x) }
        """,
    ]
    private static let rejected = Result { try semaContext(from: rejectSources, expecting: [.error(atLeast: true)], includeStdlib: true) }

    @Test func rejectsEachAmbiguousSuperCallWithoutCascadingErrors() throws {
        let ctx = try Self.rejected.get()
        let errors = ctx.errorDiagnostics
        #expect(errors.count == Self.rejectSources.count, "Unexpected diagnostics: \(errors.map(\.message))")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0056" })
        #expect(errors.allSatisfy { $0.message.contains("super<Foo>") })
    }

    @Test func doesNotBindAmbiguousSuperCallsToAnImplementation() throws {
        let ctx = try Self.rejected.get()
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "f", in: ast, interner: ctx.interner).filter { id in
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(id) else { return false }
            return if case .superRef = ast.arena.expr(receiver) { true } else { false }
        }
        #expect(calls.count == Self.rejectSources.count)
        for call in calls {
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        }
    }

    @Test func acceptsQualifiedAndUnambiguousSuperCalls() throws {
        let source = """
        open class Base { open fun f() = 1; fun classOnly() = 3 }
        interface Default { fun f() = 2; fun interfaceOnly() = 4 }
        class Qualified : Base(), Default {
            override fun f() = super<Base>.f() + super<Default>.f()
            fun distinct() = super.classOnly() + super.interfaceOnly()
        }
        open class Derived : Base()
        interface DerivedDefault : Default
        class Inherited : Derived(), DerivedDefault {
            override fun f() = super<Derived>.f() + super<DerivedDefault>.f()
        }
        interface Abstract { fun f(): Int }
        class ConcreteClass : Base(), Abstract { override fun f() = super.f() }
        abstract class AbstractClass { abstract fun f(): Int }
        class ConcreteInterface : AbstractClass(), Default { override fun f() = super.f() }
        open class Overloaded { fun f(x: Int) = x; fun f(x: String) = x }
        class Single : Overloaded() { fun g() = super.f(1) }
        open class Generic<T> { open fun value(x: T): T = x }
        class GenericChild : Generic<Int>() {
            override fun value(x: Int) = super.value(x)
            fun qualified(x: Int) = super<Generic>.value(x)
        }
        interface Left
        interface Right
        class AnyChild : Left, Right { override fun toString() = super.toString() }
        fun ordinaryCall() = Qualified().f()
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected errors: \(ctx.diagnostics.diagnostics.map(\.message))")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owners = memberCallExprIDs(named: "f", in: ast, interner: ctx.interner).compactMap { call in
            guard let chosen = sema.bindings.callBinding(for: call)?.chosenCallee,
                  let owner = sema.symbols.parentSymbol(for: chosen),
                  let symbol = sema.symbols.symbol(owner)
            else { return String?.none }
            return ctx.interner.resolve(symbol.name)
        }
        #expect(owners.filter { $0 == "Base" }.count == 3)
        #expect(owners.filter { $0 == "Default" }.count == 3)
        #expect(owners.contains("Overloaded"))
        #expect(owners.contains("Qualified"))
    }

    @Test func concreteIteratorImplementationBeatsRuntimeBridge() throws {
        let source = """
        open class Base : Iterator<Int> {
            override fun hasNext(): Boolean = false
            override fun next(): Int = 7
        }
        class Child : Base(), MutableIterator<Int> {
            override fun next(): Int = super.next()
            override fun remove() {}
        }
        class Reversed : MutableIterator<Int>, Base() {
            override fun next(): Int = super.next()
            override fun remove() {}
        }
        class Qualified : Base(), MutableIterator<Int> {
            override fun next(): Int = super<Base>.next()
            override fun remove() {}
        }
        class BridgeOnly : Iterator<Int> {
            fun fallback(): Int = super.next()
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owners = memberCallExprIDs(named: "next", in: ast, interner: ctx.interner).compactMap { call in
            guard isUserSourceExpr(call, in: ctx),
                  case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                  case .superRef = ast.arena.expr(receiver),
                  let chosen = sema.bindings.callBinding(for: call)?.chosenCallee,
                  let owner = sema.symbols.parentSymbol(for: chosen),
                  let symbol = sema.symbols.symbol(owner)
            else { return String?.none }
            return ctx.interner.resolve(symbol.name)
        }
        #expect(owners.filter { $0 == "Base" }.count == 3)
        #expect(owners.filter { $0 == "Iterator" }.count == 1)
        let bridge = try #require(ctx.symbol("kotlin.collections.Iterator.next"))
        #expect(sema.symbols.symbol(bridge)?.flags.contains(.abstractType) == false)
    }

    @Test func concreteClassImplementationBeatsMutableSetBridges() throws {
        let source = """
        abstract class Base<E> : MutableSet<E> {
            override fun addAll(elements: Collection<E>): Boolean = true
            override fun retainAll(elements: Collection<E>): Boolean = true
            override fun removeAll(elements: Collection<E>): Boolean = true
            override fun containsAll(elements: Collection<E>): Boolean = false
        }
        class Builder<E> : Base<E>(), MutableSet<E> {
            fun addTo(elements: Collection<E>) = super.addAll(elements)
            fun retainFrom(elements: Collection<E>) = super.retainAll(elements)
            fun removeFrom(elements: Collection<E>) = super.removeAll(elements)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["addAll", "retainAll", "removeAll"] {
            let owners = memberCallExprIDs(named: name, in: ast, interner: ctx.interner).compactMap { call in
                guard isUserSourceExpr(call, in: ctx),
                      case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                      case .superRef = ast.arena.expr(receiver),
                      let chosen = sema.bindings.callBinding(for: call)?.chosenCallee,
                      let owner = sema.symbols.parentSymbol(for: chosen),
                      let symbol = sema.symbols.symbol(owner)
                else { return String?.none }
                return ctx.interner.resolve(symbol.name)
            }
            #expect(owners == ["Base"], "super.\(name) owners: \(owners)")
        }
    }

    @Test func concreteClassImplementationBeatsMutableListBridges() throws {
        let source = """
        abstract class Base<E> : MutableList<E> {
            override fun add(element: E): Boolean = true
            override fun remove(element: E): Boolean = true
            override fun removeAll(elements: Collection<E>): Boolean = true
            override fun retainAll(elements: Collection<E>): Boolean = true
        }
        abstract class Builder<E> : Base<E>(), MutableList<E> {
            fun addTo(element: E) = super.add(element)
            fun removeFrom(element: E) = super.remove(element)
            fun removeAllFrom(elements: Collection<E>) = super.removeAll(elements)
            fun retainFrom(elements: Collection<E>) = super.retainAll(elements)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["add", "remove", "removeAll", "retainAll"] {
            let owners = memberCallExprIDs(named: name, in: ast, interner: ctx.interner).compactMap { call in
                guard isUserSourceExpr(call, in: ctx),
                      case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                      case .superRef = ast.arena.expr(receiver),
                      let chosen = sema.bindings.callBinding(for: call)?.chosenCallee,
                      let owner = sema.symbols.parentSymbol(for: chosen),
                      let symbol = sema.symbols.symbol(owner)
                else { return String?.none }
                return ctx.interner.resolve(symbol.name)
            }
            #expect(owners == ["Base"], "super.\(name) owners: \(owners)")
        }
    }
}

// KUU-4132: supertype `()` validation gaps — non-expect classes without a
// primary constructor, `()` on interface supertypes, and (already covered
// by KUU-3945) `by` delegation on expect declarations.

private func semaContextWithoutStdlib(for source: String) throws -> CompilationContext {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
    let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
    _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
    try runSema(ctx)
    return ctx
}

@Suite
struct SupertypeConstructorCallValidationTests {

    // MARK: - non-expect class without a primary constructor (KUU-4132 case 1)

    @Test
    func classWithoutPrimaryConstructorRejectsSupertypeCall() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            open class Sup
            class NoPrimCall : Sup() {
                constructor(x: Int) : super()
            }
            """)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0474")
        #expect(diagnostics.count == 1, "expected one impossible-initialization diagnostic: \(ctx.diagnostics.diagnostics)")
        #expect(
            diagnostics.first?.message
                == "supertype initialization is impossible without a primary constructor."
        )
    }

    @Test
    func localClassWithoutPrimaryConstructorRejectsSupertypeCall() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            open class Sup
            fun f() {
                class Local : Sup() {
                    constructor(x: Int) : super()
                }
            }
            """)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0474")
        #expect(diagnostics.count == 1, "expected one impossible-initialization diagnostic: \(ctx.diagnostics.diagnostics)")
    }

    // The check is syntactic: kotlinc reports the diagnostic even when the
    // supertype name fails to resolve.
    @Test
    func unresolvedSupertypeStillRejectsCallWithoutPrimaryConstructor() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            class NoPrimCall : Bogus() {
                constructor(x: Int) : super()
            }
            """)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0474" },
            "unresolved supertype still has no primary constructor: \(ctx.diagnostics.diagnostics)"
        )
    }

    // A class with secondary constructors loses its implicit primary
    // constructor, so `()` is impossible on every `()` supertype entry —
    // including interface supertypes (kotlinc reports both diagnostics).
    @Test
    func secondaryConstructorClassRejectsInterfaceSupertypeCall() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            class A : IFoo() {
                constructor(x: Int)
            }
            """)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0474" }, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0481" }, "\(errors)")
    }

    // MARK: - legal forms stay accepted

    @Test
    func legalSupertypeCallFormsAreAccepted() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            open class Sup
            interface IFoo
            class WithImplicitPrimary : Sup()
            class WithExplicitPrimary() : Sup()
            class NoPrim : Sup {
                constructor(x: Int) : super()
            }
            class ImplementsI : IFoo
            object Obj : Sup()
            fun f() {
                class LocalImplicit : Sup()
                class LocalNoPrim : Sup {
                    constructor(x: Int) : super()
                }
            }
            """)
        let errors = ctx.errorDiagnostics
        #expect(
            !errors.contains { $0.code == "KSWIFTK-SEMA-0474" || $0.code == "KSWIFTK-SEMA-0481" || $0.code == "KSWIFTK-SEMA-0482" },
            "legal supertype forms must not emit constructor-call diagnostics: \(errors)"
        )
    }

    // MARK: - interface supertypes with `()` (KUU-4132 case 2)

    @Test
    func classImplementingInterfaceWithCallIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            class A : IFoo()
            """)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0481")
        #expect(diagnostics.count == 1, "expected one no-constructor diagnostic: \(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.message == "this type does not have a constructor.")
        // A class with an implicit primary constructor does not earn the
        // impossible-initialization diagnostic for an interface `()` entry.
        #expect(
            !ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0474" },
            "\(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func interfaceExtendingInterfaceWithCallIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            interface I : IFoo()
            """)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0482" }, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0481" }, "\(errors)")
        // Interfaces never have a primary constructor, but kotlinc reports
        // their `()` entries as "interfaces cannot initialize supertypes",
        // not "impossible without a primary constructor".
        #expect(
            !errors.contains { $0.code == "KSWIFTK-SEMA-0474" },
            "\(errors)"
        )
    }

    @Test
    func interfaceExtendingClassWithCallIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            open class Sup
            interface J : Sup()
            """)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0438" }, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0482" }, "\(errors)")
        // `Sup` is a class, so the no-constructor diagnostic does not apply.
        #expect(
            !errors.contains { $0.code == "KSWIFTK-SEMA-0481" },
            "\(errors)"
        )
    }

    // The "interfaces cannot initialize supertypes" check is syntactic:
    // kotlinc reports it even when the supertype name fails to resolve.
    @Test
    func interfaceWithCallOnUnresolvedSupertypeIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface I : Bogus()
            """)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0482" },
            "unresolved supertype still cannot be initialized: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func objectLiteralImplementingInterfaceWithCallIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            val o = object : IFoo() {}
            """)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0481")
        #expect(!diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let literal = try #require(ast.arena.decls.compactMap { declaration -> ObjectDecl? in
            guard case let .objectDecl(object) = declaration,
                  object.superTypeEntries.count == 1,
                  object.superTypeEntries[0].hasConstructorCallSyntax
            else { return nil }
            return object
        }.first)
        let entry = literal.superTypeEntries[0]
        #expect(diagnostics.allSatisfy { $0.primaryRange == (entry.range ?? literal.range) })

    }

    @Test
    func namedObjectImplementingInterfaceWithCallIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            object O : IFoo()
            """)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0481" },
            "\(ctx.diagnostics.diagnostics)"
        )
    }

    // `expect interface I : IFoo()` earns the interface-initialization and
    // expect diagnostics plus the no-constructor one — but never the
    // impossible-initialization diagnostic (kotlinc parity).
    @Test
    func expectInterfaceWithCallMatchesKotlincDiagnostics() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            expect interface IE : IFoo()
            """)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0482" }, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0481" }, "\(errors)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0475" }, "\(errors)")
        #expect(
            !errors.contains { $0.code == "KSWIFTK-SEMA-0474" },
            "\(errors)"
        )
    }

    // MARK: - legal interface forms stay accepted

    @Test
    func legalInterfaceSupertypeFormsAreAccepted() throws {
        let ctx = try semaContextWithoutStdlib(for: """
            interface IFoo
            interface IBar
            interface I : IFoo, IBar
            class C : IFoo
            fun g(): IFoo = object : IFoo {}
            """)
        let errors = ctx.errorDiagnostics
        #expect(
            !errors.contains { $0.code == "KSWIFTK-SEMA-0481" || $0.code == "KSWIFTK-SEMA-0482" },
            "legal interface forms must not emit constructor-call diagnostics: \(errors)"
        )
    }
}
#endif
