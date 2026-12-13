#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct DelegatedPropertyExtensionGetValueTests {
    @Test(arguments: [false, true])
    func reportedBoxCasesResolveGetValue(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }

        let sources = [
            """
            package kuu2133.memberProperty
            open class A {
                val a: String.() -> String = { this }
                val b: (String) -> String by this::a
            }
            class B {
                val b: (String) -> String by A()::a
            }
            class C : A() {
                val c: (String) -> String by ::a
            }
            fun box(): String = A().b("O") + B().b("K") + C().c("")
            """,
            """
            package kuu2133.extensionProperty
            val x: String.() -> String = { this }
            val String.y: String.() -> String
                get() = { this + this@y }
            val String.c: String.() -> String by String::y
            val String.d: (String) -> String by String::y
            fun box(): String = "2".c("1") + "4".d("3")
            """,
            """
            package kuu2133.finalProperty
            val impl = 123
            operator fun Any?.getValue(thisRef: Any?, property: Any?) =
                if (this == 123 && thisRef == null) "OK" else "Failed"
            val value: String by impl
            fun box(): String = value
            """,
            """
            package kuu2133.enumBound
            import kotlin.properties.ReadWriteProperty
            import kotlin.reflect.KProperty
            enum class Enumeration { OK }
            inline fun <reified T : Enum<T>> delegate() = object : ReadWriteProperty<Any?, T?> {
                override fun getValue(thisRef: Any?, property: KProperty<*>): T? = Enumeration.OK as T?
                override fun setValue(thisRef: Any?, property: KProperty<*>, value: T?) {}
            }
            class Klass {
                var enumeration: Enumeration? by delegate()
            }
            fun box(): String = Klass().enumeration.toString()
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let hasErrors = ctx.diagnostics.hasError
        #expect(!hasErrors, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let enumerationProperty = try #require(ctx.symbol("kuu2133.enumBound.Klass.enumeration"))
        let readWriteProperty = try #require(ctx.symbol("kotlin.properties.ReadWriteProperty"))
        let getValue = try #require(sema.symbols.delegateGetValueSymbol(for: enumerationProperty))
        let setValue = try #require(sema.symbols.delegateSetValueSymbol(for: enumerationProperty))
        let getValueOwner = try #require(sema.symbols.parentSymbol(for: getValue))
        let setValueOwner = try #require(sema.symbols.parentSymbol(for: setValue))
        #expect(getValueOwner == readWriteProperty || sema.types.isNominalSubtypeSymbol(getValueOwner, of: readWriteProperty))
        #expect(setValueOwner == readWriteProperty || sema.types.isNominalSubtypeSymbol(setValueOwner, of: readWriteProperty))
    }

    // KUU-3206: an extension getValue/setValue declared *after* the delegated
    // property still resolves. Its expression body leaves the header return
    // type as the `Any` placeholder until inference runs on demand; the
    // convention's expected-type probe must not reject it early.
    @Test(arguments: [false, true])
    func forwardDeclaredExtensionGetValueResolves(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }

        let source = """
        package kuu3206.forwardDeclared

        class C {
            val impl = 123
            val s: String by impl
            var t: String by impl
        }
        operator fun Any?.getValue(thisRef: Any?, property: Any?) = "OK"
        operator fun Any?.setValue(thisRef: Any?, property: Any?, value: String) {}

        fun local(): String {
            val impl = 7
            val s: String by impl
            return s
        }

        fun box(): String = C().s + C().t + local()
        """

        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let anyGetValue = try #require(ctx.symbol("kuu3206.forwardDeclared.getValue"))
        let anySetValue = try #require(ctx.symbol("kuu3206.forwardDeclared.setValue"))

        let classChildren = sema.symbols.children(ofFQName: [
            interner.intern("kuu3206"), interner.intern("forwardDeclared"), interner.intern("C"),
        ])
        func memberProperty(named name: String) -> SymbolID? {
            classChildren.first {
                sema.symbols.symbol($0)?.kind == .property
                    && sema.symbols.symbol($0)?.name == interner.intern(name)
            }
        }

        let s = try #require(memberProperty(named: "s"), "Missing property C.s")
        #expect(sema.symbols.delegateGetValueSymbol(for: s) == anyGetValue)

        let t = try #require(memberProperty(named: "t"), "Missing property C.t")
        #expect(sema.symbols.delegateGetValueSymbol(for: t) == anyGetValue)
        #expect(sema.symbols.delegateSetValueSymbol(for: t) == anySetValue)

        let sType = try #require(sema.symbols.propertyType(for: s))
        #expect(sema.types.isSubtype(sType, sema.types.stringType))
    }
}

@Suite struct DelegatedCollectionArgumentInferenceTests {
    @Test(arguments: ["listOf(\"one\")", "listOf(\"one\", 2)", "emptyList()", "listOf<Any>(\"one\")"])
    func nestedFactoriesUseTheDelegatedElementType(argument: String) throws {
        let ctx = makeContextFromSource("""
        object Values : MutableList<Any> by mutableListOf()
        fun check() { Values.containsAll(\(argument)) }
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let methods = sema.symbols.lookupAll(fqName: ["Values", "containsAll"].map(ctx.interner.intern))
        let signatures = methods.compactMap { symbol -> String? in
            guard let signature = sema.symbols.functionSignature(for: symbol) else { return nil }
            return "\(symbol): class=\(signature.classTypeParameterCount) params=\(signature.parameterTypes.map(sema.types.renderType)) binders=\(signature.typeParameterSymbols)"
        }
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics); forwarders=\(signatures)")
        let signature = try #require(methods.compactMap(sema.symbols.functionSignature(for:)).first)
        let parameter = try #require(signature.parameterTypes.first)
        guard case let .classType(collection) = sema.types.kind(of: parameter),
              let argument = collection.args.first else {
            Issue.record("Expected a concrete Collection<Any> argument")
            return
        }
        switch argument {
        case let .invariant(type), let .out(type), let .in(type):
            #expect(type == sema.types.anyType)
        case .star:
            Issue.record("Delegation must preserve the concrete element type")
        }
    }
    @Test
    func covariantStarChecksRetainKnownIterableElements() throws {
        let ctx = makeContextFromSource("""
        fun <T> Iterable<T>.probe(): T? {
            if (this is Collection<*>) {
                if (this.size == 1) {
                    return if (this is List<*>) this[0] as T else this.iterator().next()
                }
            }
            return null
        }
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func delegatedListCanOverrideItsConcreteIterator() throws {
        let ctx = makeContextFromSource("""
        class ArrayView(delegate: List<Int>) : List<Int> by delegate {
            override fun iterator(): Iterator<Int> = listOf(8, 9).iterator()
        }
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func userDeclaredGenericDelegationKeepsItsOwnBinder() throws {
        let ctx = makeContextFromSource("""
        interface Sink<T> { fun accept(value: T): T }
        class Strings : Sink<String> { override fun accept(value: String): String = value }
        class Forward<T>(target: Sink<T>) : Sink<T> by target
        fun check(): String = Forward(Strings()).accept("one")
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite struct DelegationBoundIdentityTests {
    @Test func originalReproducerAcceptsConcreteAndInterfaceCalls() throws {
        let ctx = makeBoundIdentityContext("""
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        class BoundedImpl : Bounded {
            override fun <T : CharSequence> echo(value: T): T = value
            override fun <T : Number> echo(value: T): T = value
        }
        class BoundedDelegate(base: Bounded) : Bounded by base
        fun main() {
            val concrete = BoundedDelegate(BoundedImpl())
            val control: Bounded = concrete
            val text: String = concrete.echo("text")
            val number: Int = concrete.echo(7)
            val controlText: String = control.echo("control")
            val controlNumber: Int = control.echo(9)
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func distinctMethodBoundsKeepBothForwarders() throws {
        let ctx = makeBoundIdentityContext("""
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        class Wrapped(base: Bounded) : Bounded by base
        class Explicit(base: Bounded) : Bounded by base {
            override fun <E : Number> echo(value: E): E = value
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for (name, count) in [("Wrapped", 2), ("Explicit", 1)] {
            let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner).count == count)
        }
    }

    @Test func boundsAreSpecializedAndComparedAsUnorderedSets() throws {
        let ctx = makeBoundIdentityContext("""
        class Payload<out T>
        interface Variant { fun <T : Number> read(value: Payload<out T>): Int }
        class Covariant(base: Variant) : Variant by base {
            override fun <E : Number> read(value: Payload<E>): Int = 1
        }
        interface BoundPayload<out A>
        interface BoundVariant { fun <T : BoundPayload<out Number>> read(value: T): T }
        class CovariantBound(base: BoundVariant) : BoundVariant by base {
            override fun <E : BoundPayload<Number>> read(value: E): E = value
        }
        interface First
        interface Second
        interface Generic<A> {
            fun <T : A> read(value: T): T
        }
        class Specialized(base: Generic<First>) : Generic<First> by base {
            override fun <E : First> read(value: E): E = value
        }
        interface Multiple {
            fun <T> read(value: T): T where T : First, T : Second
        }
        class Reordered(base: Multiple) : Multiple by base {
            override fun <E> read(value: E): E where E : Second, E : First = value
        }
        interface Unbounded { fun <T> read(value: T): T }
        class ExplicitAny(base: Unbounded) : Unbounded by base {
            override fun <E : Any?> read(value: E): E = value
        }
        interface ExplicitBound { fun <T : Any?> read(value: T): T }
        class ImplicitAny(base: ExplicitBound) : ExplicitBound by base {
            override fun <E> read(value: E): E = value
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in ["Specialized", "Reordered", "ExplicitAny", "ImplicitAny", "Covariant", "CovariantBound"] {
            let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner).isEmpty, "\(name)")
        }
    }

    @Test func unrelatedArgumentsCannotSatisfyEitherBound() throws {
        let ctx = makeBoundIdentityContext("""
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        class Wrapped(base: Bounded) : Bounded by base
        fun rejected(base: Bounded) {
            Wrapped(base).echo(true)
            base.echo(true)
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-BOUND" || $0.code == "KSWIFTK-SEMA-0002"
        }.count == 2)
    }
}

@Suite
struct LazyOfDelegateTypeInferenceTests {

    @Test
    func infersValueTypeFromLazyOfForLocalDelegate() throws {
        let ctx = try semaContext(from: """
            fun main() {
                val l by lazyOf(7)
                println(l)
            }
            """, includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.allSatisfy { $0.severity != .error })
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let mainBody = try #require(ast.files.lazy.compactMap { file -> [ExprID]? in
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .funDecl(function) = decl,
                      ctx.interner.resolve(function.name) == "main",
                      case let .block(statements, _) = function.body
                else { continue }
                return statements
            }
            return nil
        }.first)

        let declaration = try #require(mainBody.first { exprID in
            guard case let .localDecl(name, _, _, _, isDelegated, _, _) = ast.arena.expr(exprID) else {
                return false
            }
            return ctx.interner.resolve(name) == "l" && isDelegated
        })
        let symbol = try #require(sema.bindings.identifierSymbol(for: declaration))
        #expect(sema.symbols.propertyType(for: symbol) == sema.types.intType)
    }
}

@Suite
struct MultilinePropertyDelegateTests {
    @Test(arguments: [false, true])
    func delegateOnFollowingLineInitializesTheProperty(useStdlibArtifact: Bool) throws {
        if useStdlibArtifact {
            TestStdlibCache.shared.prepare()
        }

        let source = """
        import kotlin.properties.Delegates

        object Store {
            var value: String
                by Delegates.observable("OK") { _, _, _ -> }
        }

        object PrivateSetterStore {
            var value: String by Delegates.observable("OK") { _, _, _ -> }
            private set
        }

        class ProtectedSetterStore {
            var value: String
                by Delegates.observable("OK") { _, _, _ -> }
            protected set
        }

        object EmptyStore {
            var value: String
        }

        fun box(): String = Store.value
        """

        let ctx = try kirContext(
            from: source,
            expecting: [.anySeverity("KSWIFTK-SEMA-0424", atLeast: true)],
            emit: useStdlibArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useStdlibArtifact
        )

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0424" }.count == 1, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0424" }, "\(errors)")

        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let store = try #require(firstObjectDecl(named: "Store", in: ast, interner: interner))
        let storePropertyID = try #require(store.memberProperties.first)
        guard case let .propertyDecl(storeProperty)? = ast.arena.decl(storePropertyID) else {
            Issue.record("Expected Store.value to be a property declaration")
            return
        }
        #expect(interner.resolve(storeProperty.name) == "value")
        #expect(storeProperty.initializer == nil)
        #expect(storeProperty.delegateExpression != nil)

        let privateSetterStore = try #require(
            firstObjectDecl(named: "PrivateSetterStore", in: ast, interner: interner)
        )
        let privatePropertyID = try #require(privateSetterStore.memberProperties.first)
        guard case let .propertyDecl(privateProperty)? = ast.arena.decl(privatePropertyID) else {
            Issue.record("Expected PrivateSetterStore.value to be a property declaration")
            return
        }
        #expect(privateProperty.delegateExpression != nil)
        #expect(privateProperty.setter?.visibility == .private)

        let protectedSetterStore = try #require(
            firstClassDecl(named: "ProtectedSetterStore", in: ast, interner: interner)
        )
        let protectedPropertyID = try #require(protectedSetterStore.memberProperties.first)
        guard case let .propertyDecl(protectedProperty)? = ast.arena.decl(protectedPropertyID) else {
            Issue.record("Expected ProtectedSetterStore.value to be a property declaration")
            return
        }
        #expect(protectedProperty.delegateExpression != nil)
        #expect(protectedProperty.setter?.visibility == .protected)

        let emptyStore = try #require(firstObjectDecl(named: "EmptyStore", in: ast, interner: interner))
        let emptyPropertyID = try #require(emptyStore.memberProperties.first)
        guard case let .propertyDecl(emptyProperty)? = ast.arena.decl(emptyPropertyID) else {
            Issue.record("Expected EmptyStore.value to be a property declaration")
            return
        }
        #expect(emptyProperty.delegateExpression == nil)
    }
}
#endif
