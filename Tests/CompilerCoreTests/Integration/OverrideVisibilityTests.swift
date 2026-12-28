import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct OverrideVisibilityComparisonTests {
    @Test
    func acceptedOverridesKeepTheirSymbolsAndTypes() throws {
        let ctx = try semaContext(from: """
        open class Base {
            protected open fun value(): Any = 0
            open var count: Int = 0
                internal set
        }
        class Child : Base() {
            public override fun value() = 1
            override var count: Int = 2
        }
        """, includeStdlib: false)

        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol("Child.value"))
        let property = try #require(ctx.symbol("Child.count"))
        #expect(sema.symbols.symbol(function)?.visibility == .public)
        #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.intType)
        #expect(sema.symbols.symbol(property)?.visibility == .public)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        #expect(sema.symbols.propertySetterVisibility(for: property) == .internal)
    }
}
#if canImport(Testing)
/// KUU-4153: member-level `override` visibility uses kotlinc's
/// `Visibilities.compare` partial order — `private` is narrower than every
/// visibility and `public` wider than every visibility, while `protected`
/// and `internal` are unordered relative to each other. There is no
/// exemption for `internal` narrowing inside the same module: a strictly
/// narrower override reports `cannot weaken access privilege`
/// (`CANNOT_WEAKEN_ACCESS_PRIVILEGE`, KSWIFTK-SEMA-0478) and an unordered
/// pairing reports `cannot change access privilege`
/// (`CANNOT_CHANGE_ACCESS_PRIVILEGE`, KSWIFTK-SEMA-0479), naming the member
/// itself rather than `accessor`.
///
/// KUU-4155: `private` and `override` are an incompatible modifier pair —
/// kotlinc reports `modifier 'private' is incompatible with 'override'` and
/// the reverse (`KSWIFTK-SEMA-0402`) on functions, properties, and even
/// declarations where `override` is not applicable at all.
@Suite struct OverrideMemberVisibilityTests {
    private static let weakenCode = "KSWIFTK-SEMA-0478"
    private static let changeCode = "KSWIFTK-SEMA-0479"
    private static let pairCode = "KSWIFTK-SEMA-0402"

    private static let weakenCases: [String] = [
        // The ticket reproducer: `internal` narrows `public`, same module.
        """
        open class B { open fun f() = 0 }
        class C : B() { internal override fun f() = 1 }
        """,
        // `private` narrows every visibility.
        """
        open class B { open fun f() = 0 }
        class C : B() { private override fun f() = 1 }
        """,
        """
        open class B { protected open fun f() = 0 }
        class C : B() { private override fun f() = 1 }
        """,
        """
        open class B { internal open fun f() = 0 }
        class C : B() { private override fun f() = 1 }
        """,
        // `protected` narrows `public`.
        """
        open class B { open fun f() = 0 }
        class C : B() { protected override fun f() = 1 }
        """,
        // Interface members are implicitly public; `internal` narrows it.
        """
        interface I { fun f() }
        class C : I { internal override fun f() = 1 }
        """,
    ]

    private static let changeCases: [String] = [
        // `protected` and `internal` are unordered: `protected` child of an
        // `internal` base is a change, not a weakening.
        """
        open class B { internal open fun f() = 0 }
        class C : B() { protected override fun f() = 1 }
        """,
        // The reverse direction is equally unordered.
        """
        open class B { protected open fun f() = 0 }
        class C : B() { internal override fun f() = 1 }
        """,
    ]

    private static let acceptCases: [String] = [
        // Widening is always legal.
        """
        open class B { protected open fun f() = 0 }
        class C : B() { public override fun f() = 1 }
        """,
        """
        open class B { internal open fun f() = 0 }
        class C : B() { public override fun f() = 1 }
        """,
        // Equal visibilities are legal.
        """
        open class B { internal open fun f() = 0 }
        class C : B() { internal override fun f() = 1 }
        """,
        """
        open class B { protected open fun f() = 0 }
        class C : B() { protected override fun f() = 1 }
        """,
        // No visibility modifier keeps the inherited one.
        """
        open class B { open fun f() = 0 }
        class C : B() { override fun f() = 1 }
        """,
    ]

    private func diagnose(_ source: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            diagnostics = ctx.diagnostics.diagnostics
        }
        return diagnostics
    }

    @Test(arguments: weakenCases)
    func testWeakenedOverrideVisibilityIsRejected(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == Self.weakenCode
                && $0.message.hasPrefix("cannot weaken access privilege")
        }, "expected \(Self.weakenCode) in \(diagnostics)")
    }

    @Test(arguments: changeCases)
    func testChangedOverrideVisibilityIsRejected(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == Self.changeCode
                && $0.message.hasPrefix("cannot change access privilege")
        }, "expected \(Self.changeCode) in \(diagnostics)")
    }

    /// The member-level diagnostics name the member and its declaring
    /// supertype, matching kotlinc's message shape.
    @Test func testMemberVisibilityDiagnosticsMatchKotlincMessages() throws {
        let weaken = try diagnose("""
        open class B { open fun f() = 0; open var w: Int = 0 }
        class C : B() {
            internal override fun f() = 1
            override var w: Int = 1
                private set
        }
        """)
        #expect(weaken.contains {
            $0.code == Self.weakenCode
                && $0.message == "cannot weaken access privilege internal for 'f' in 'B'."
        }, "expected weaken diagnostic in \(weaken)")
        #expect(weaken.filter { $0.code == Self.weakenCode }.count == 2)
        #expect(weaken.contains { $0.code == Self.weakenCode
            && $0.message == "cannot weaken access privilege private for 'accessor' in 'B'." })

        let change = try diagnose("""
        open class B { internal open fun f() = 0; protected open var w: Int = 0 }
        class C : B() {
            protected override fun f() = 1
            override var w: Int = 1
                internal set
        }
        """)
        #expect(change.contains {
            $0.code == Self.changeCode
                && $0.message == "cannot change access privilege protected for 'f' in 'B'."
        }, "expected change diagnostic in \(change)")
        #expect(change.filter { $0.code == Self.changeCode }.count == 2)
        #expect(change.contains { $0.code == Self.changeCode
            && $0.message == "cannot change access privilege internal for 'accessor' in 'B'." })
    }

    @Test(arguments: acceptCases)
    func testLegalOverrideVisibilityIsAccepted(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(!diagnostics.contains {
            $0.code == Self.weakenCode || $0.code == Self.changeCode
        }, "unexpected override visibility diagnostic in \(diagnostics)")
        #expect(!diagnostics.contains { $0.severity == .error },
                "expected no errors in \(diagnostics)")
    }

    /// KUU-4159: an `override` member that spells no visibility modifier
    /// inherits the overridden member's effective visibility, so use-site
    /// access control applies that inherited visibility rather than the
    /// default `public` the header collection stored.
    private static let implicitProtectedUseSiteCases: [String] = [
        // The ticket reproducer: an implicit-visibility `override` of a
        // `protected` member stays `protected` at use sites — kotlinc
        // reports `cannot access 'fun f(): Int': it is protected in 'C'`.
        """
        open class B { protected open fun f() = 0 }
        class C : B() { override fun f() = 1 }
        fun use(c: C) { c.f() }
        """,
        // Properties behave the same through the implicit getter.
        """
        open class B { protected open val v: Int = 0 }
        class C : B() { override val v: Int = 1 }
        fun read(c: C) = c.v
        """,
        // The inheritance is transitive through unmodified overrides.
        """
        open class A { protected open fun f() = 0 }
        open class B : A() { override fun f() = 1 }
        class C : B() { override fun f() = 2 }
        fun use(c: C) { c.f() }
        """,
        // Body-nested declarations resolve the inherited visibility as the
        // member symbol is registered, so same-body use sites see it too —
        // a local class...
        """
        open class B { protected open fun f() = 0 }
        fun use() {
            class C : B() { override fun f() = 1 }
            C().f()
        }
        """,
        // ...and an anonymous object literal alike.
        """
        open class B { protected open fun f() = 0 }
        fun use() {
            val o = object : B() { override fun f() = 1 }
            o.f()
        }
        """,
    ]

    private static let implicitVisibilityAcceptedCases: [String] = [
        // An explicit modifier still wins over the inherited visibility.
        """
        open class B { protected open fun f() = 0 }
        class C : B() { public override fun f() = 1 }
        fun use(c: C) { c.f() }
        """,
        // A public base keeps the implicit override public.
        """
        open class B { open fun f() = 0 }
        class C : B() { override fun f() = 1 }
        fun use(c: C) { c.f() }
        """,
        // An `internal` base member's implicit override is `internal`, which
        // a same-module use site may still reach.
        """
        open class B { internal open fun f() = 0 }
        class C : B() { override fun f() = 1 }
        fun use(c: C) { c.f() }
        """,
        // Inherited `protected` stays reachable from subclass receivers.
        """
        open class B { protected open fun f() = 0 }
        open class C : B() { override fun f() = 1 }
        class D : C() { fun call(d: D) = d.f() }
        """,
    ]

    @Test(arguments: implicitProtectedUseSiteCases)
    func testImplicitOverrideVisibilityIsEnforcedAtUseSites(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0041"
                && $0.message.hasPrefix("Cannot access")
                && $0.message.hasSuffix("it is protected.")
        }, "expected protected use-site diagnostic in \(diagnostics)")
    }

    @Test(arguments: implicitVisibilityAcceptedCases)
    func testImplicitOverrideVisibilityAcceptsLegalAccesses(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(!diagnostics.contains { $0.severity == .error },
                "expected no errors in \(diagnostics)")
    }

    /// KUU-4285: `bindings.declSymbols` is many-to-one — two files declaring
    /// the same nominal FQ name share a single symbol — so the SymbolID →
    /// DeclID reverse map built for implicit override visibility must
    /// tolerate duplicate values instead of trapping in
    /// `Dictionary(uniqueKeysWithValues:)`.
    @Test func testImplicitOverrideVisibilityToleratesSharedDeclSymbols() throws {
        let ctx = try semaContext(
            from: [
            """
            package sample.kmp
            interface Marker
            interface Worker {
                fun work()
            }
            """,
            """
            package sample.kmp
            interface Marker
            fun make(): Worker {
                return object : Worker {
                    override fun work() {}
                }
            }
            """,
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)],
            includeStdlib: false
        )
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        // The duplicated `Marker` interface is what puts two DeclIDs on
        // one SymbolID; the duplicate-declaration diagnostic is expected,
        // everything else must stay clean.
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0001" },
                "Expected the duplicate Marker declaration diagnostic: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0001" },
                "Unexpected diagnostics: \(errors)")
    }

    /// KUU-4155: `private` and `override` are incompatible in both
    /// directions — functions, properties, and top-level declarations where
    /// `override` is not even applicable.
    @Test(arguments: [
        """
        open class B { open fun f() = 0 }
        class C : B() { private override fun f() = 1 }
        """,
        """
        open class B { open var w: Int = 0 }
        class C : B() { private override var w: Int = 1 }
        """,
        // Even a top-level function, where `override` is never applicable,
        // reports the pair rather than a "not applicable" diagnostic.
        """
        private override fun f() = 0
        """,
    ])
    func testPrivateOverrideReportsIncompatibleModifierPair(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == Self.pairCode
                && $0.message == "modifier 'private' is incompatible with 'override'."
        }, "expected private×override pair diagnostic in \(diagnostics)")
        #expect(diagnostics.contains {
            $0.code == Self.pairCode
                && $0.message == "modifier 'override' is incompatible with 'private'."
        }, "expected override×private pair diagnostic in \(diagnostics)")
    }
}

@Suite struct PrivateInterfaceMethodOverrideTests {
    @Test func privateInterfaceMethodIsNotInheritedBySameNamedClassMethod() throws {
        let privateInterfaceSource = """
        interface A {
            private fun foo(): Int = 1
            fun bar(): Int = foo()
        }

        class B : A {
            private fun foo(): Int = 2
        }
        """
        let context = try semaContext(from: privateInterfaceSource, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
    }

    @Test func publicInterfaceMethodStillRequiresOverride() throws {
        let publicInterfaceSource = """
        interface A {
            fun foo(): Int
        }

        class B : A {
            fun foo(): Int = 2
        }
        """
        let context = try semaContext(from: publicInterfaceSource, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE", atLeast: true)], includeStdlib: false)

        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: context)
    }
}

/// KUU-4119: an accessor's explicit visibility must fit the property's
/// visibility. kotlinc 2.4.20 rejects a getter whose visibility differs from
/// the property's at all (`GETTER_VISIBILITY_DIFFERS_FROM_PROPERTY_VISIBILITY`)
/// and a setter that is more permissive
/// (`SETTER_VISIBILITY_INCONSISTENT_WITH_PROPERTY_VISIBILITY`). `protected`
/// and `internal` are unordered relative to each other, so both directions of
/// that pairing are rejected. `private set`-style narrowing is legal for
/// setters only.
@Suite struct AccessorVisibilityTests {
    private static let getterMismatchCode = "KSWIFTK-SEMA-0476"
    private static let setterMismatchCode = "KSWIFTK-SEMA-0477"

    private func diagnose(_ source: String) throws -> [Diagnostic] {
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            diagnostics = ctx.diagnostics.diagnostics
        }
        return diagnostics
    }

    @Test(arguments: [
        // private property: every mismatched getter visibility is rejected.
        "private var x: Int = 0\n    public get() = field",
        "private var x: Int = 0\n    internal get() = field",
        // internal property: wider and narrower getters are both rejected.
        "internal var x: Int = 0\n    public get() = field",
        "internal var x: Int = 0\n    private get() = field",
        // public property: narrower getters are still rejected.
        "var x: Int = 0\n    private get() = field",
        // `val` properties reject a mismatched getter the same way.
        "private val x: Int\n    public get() = 0",
        // Member properties follow the same rule.
        "open class C {\n    private var x: Int = 0\n        protected get() = field\n}",
        "open class C {\n    protected var x: Int = 0\n        internal get() = field\n}",
        "open class C {\n    protected val x: Int\n        private get() = 1\n}",
        "open class C {\n    var x: Int = 0\n        protected get() = field\n}",
        // Interface properties are implicitly public.
        "interface I {\n    val x: Int\n        private get() = 1\n}",
        // An `override` that repeats the inherited visibility on the getter
        // still differs once the declared visibility is narrower.
        "open class B { protected open val x: Int = 0 }\n"
            + "class C : B() {\n    override val x: Int\n        public get() = 1\n}",
    ])
    func testMismatchedGetterVisibilityIsRejected(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == Self.getterMismatchCode
                && $0.message == "getter visibility must be the same as property visibility."
        }, "expected \(Self.getterMismatchCode) in \(diagnostics)")
    }

    @Test(arguments: [
        // private property: any wider setter visibility is rejected.
        "private var x: Int = 0\n    public set(value) { field = value }",
        "private var x: Int = 0\n    internal set(value) { field = value }",
        "open class C {\n    private var x: Int = 0\n        protected set\n}",
        // `protected`/`internal` are unordered: both directions are rejected.
        "open class C {\n    protected var x: Int = 0\n        internal set\n}",
        "open class C {\n    internal var x: Int = 0\n        protected set\n}",
        // internal property: a wider setter is rejected.
        "internal var x: Int = 0\n    public set(value) { field = value }",
        // An `override` of a protected property keeps that visibility, so an
        // `internal` setter is unordered with it and rejected.
        "open class B { protected open var x: Int = 0 }\n"
            + "class C : B() {\n    override var x: Int = 1\n        internal set\n}",
    ])
    func testMorePermissiveSetterVisibilityIsRejected(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(diagnostics.contains {
            $0.code == Self.setterMismatchCode
                && $0.message == "setter visibility cannot be more permissive than property visibility."
        }, "expected \(Self.setterMismatchCode) in \(diagnostics)")
    }

    @Test func testBothAccessorsReportTheirOwnDiagnostic() throws {
        let diagnostics = try diagnose("""
        private var x: Int = 0
            public get() = field
            public set(value) { field = value }
        """)
        #expect(diagnostics.contains { $0.code == Self.getterMismatchCode },
                "expected \(Self.getterMismatchCode) in \(diagnostics)")
        #expect(diagnostics.contains { $0.code == Self.setterMismatchCode },
                "expected \(Self.setterMismatchCode) in \(diagnostics)")
    }

    @Test(arguments: [
        // Narrower setter visibility is legal on any property visibility.
        "var x: Int = 0\n    private set",
        "var x: Int = 0\n    internal set",
        "internal var x: Int = 0\n    private set",
        "open class C {\n    var x: Int = 0\n        protected set\n}",
        "open class C {\n    protected var x: Int = 0\n        private set\n}",
        // Accessors spelling the property's own visibility are legal.
        "private var x: Int = 0\n    private get() = field\n    private set(value) { field = value }",
        "var x: Int = 0\n    public get() = field",
        "private val x: Int\n    private get() = 0",
        "open class C {\n    protected var x: Int = 0\n        protected set\n}",
        "internal var x: Int = 0\n    internal set(value) { field = value }",
        // Unmodified accessors inherit the property visibility.
        "var x: Int = 0\n    get() = field\n    set(value) { field = value }",
        "val x: Int\n    get() = 1",
        // An `override` without a visibility modifier inherits the overridden
        // member's visibility, so matching accessors stay legal.
        "open class B { protected open val x: Int = 0 }\n"
            + "class C : B() {\n    override val x: Int\n        protected get() = 1\n}",
        "open class B { protected open var x: Int = 0 }\n"
            + "class C : B() {\n    override var x: Int = 1\n        protected set\n}",
        "open class B { internal open var x: Int = 0 }\n"
            + "class C : B() {\n    override var x: Int = 1\n        internal set\n}",
    ])
    func testLegalAccessorVisibilityIsAccepted(source: String) throws {
        let diagnostics = try diagnose(source)
        #expect(!diagnostics.contains {
            $0.code == Self.getterMismatchCode || $0.code == Self.setterMismatchCode
        }, "unexpected accessor visibility diagnostic in \(diagnostics)")
        #expect(!diagnostics.contains { $0.severity == .error },
                "expected no errors in \(diagnostics)")
    }
}
#endif
