#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct ObjectLiteralInterfaceDelegationTests {
    @Test func anonymousObjectDelegationPreservesAndBindsTheDelegate() throws {
        let ctx = try semaContext(from: """
        interface Greeter { fun greet(): String }
        class Impl : Greeter { override fun greet() = "hi" }
        fun main() {
            val o = object : Greeter by Impl() {}
            println(o.greet())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expr else { return nil }
            return declID
        }.first)
        guard case let .objectDecl(decl)? = ast.arena.decl(declID) else {
            Issue.record("Expected an anonymous object declaration")
            return
        }
        let delegateExpr = try #require(decl.superTypeEntries.first?.delegateExpression)
        let owner = try #require(sema.bindings.declSymbols[declID])
        let interface = try #require(sema.symbols.delegatedInterfaces(forClass: owner).first)
        #expect(sema.symbols.classDelegationExpr(forClass: owner, interface: interface) == delegateExpr)
        #expect(sema.bindings.exprType(for: delegateExpr) != nil)
        #expect(sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner).count == 1)
        let field = try #require(sema.symbols.classDelegationField(forClass: owner, interface: interface))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        #expect(layout.fieldOffsets[field] == layout.objectHeaderWords)
        #expect(layout.instanceFieldCount == 1)
    }

    @Test func capturingOuterLocalsDoesNotMakeDelegatedAbstractMembersMissing() throws {
        let ctx = try semaContext(from: """
        interface A { fun foo(): Int }
        class B1 : A { override fun foo() = 10 }
        class B2(val z: Int) : A { override fun foo() = z }
        fun f1(b: B1): Int {
            val o = object : A by b { }
            return o.foo()
        }
        fun f2(b: B2): Int {
            val o = object : A by B2(b.z) { }
            return o.foo()
        }
        fun f3(b: B2, mult: Int): Int {
            val o = object : A by B2(mult * b.z) { }
            return o.foo()
        }
        fun f4(b: B1, x: Int, y: Int, z: Int): Int {
            val o = object : A by b {
                fun bar() = x + y + z
            }
            return o.foo()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: ctx)
    }

    @Test func inheritedGenericMembersAndExplicitOverridesAreBound() throws {
        let ctx = try semaContext(from: """
        interface Parent<T> { fun read(): T; var value: T }
        interface Child<T> : Parent<T>
        class Impl : Child<Int> {
            override fun read(): Int = value
            override var value: Int = 7
        }
        fun make(delegate: Child<Int>) {
            val o = object : Child<Int> by delegate {
                override fun read(): Int = value + 1
            }
            val value: Int = o.value
            o.value = value + o.read()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expr else { return nil }
            return declID
        }.first)
        let owner = try #require(sema.bindings.declSymbols[declID])
        #expect(sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner).isEmpty)
        let property = try #require(sema.symbols.classDelegationForwardingPropertySymbols(forClass: owner).first)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
    }

    @Test func delegationDoesNotHideMissingMembersOrInvalidDelegates() throws {
        let ctx = makeContextFromSource("""
        interface Greeter { fun greet(): String }
        interface Other { fun missing(): Int; val missingValue: Int }
        class Impl : Greeter { override fun greet() = "hi" }
        open class Base
        fun check() {
            val partial = object : Greeter by Impl(), Other {}
            val wrongType = object : Greeter by 1 {}
            val wrongSupertype = object : Base by Base() {}
        }
        """, includeStdlib: true)
        try runSema(ctx)
        let abstractErrors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ABSTRACT" }
        #expect(abstractErrors.count == 2, "Got: \(abstractErrors)")
        #expect(abstractErrors.allSatisfy { $0.message.contains("missing") })
        assertHasDiagnostic("KSWIFTK-SEMA-DELEGATE", in: ctx)
        assertHasDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test func sameArityOverloadsRetainAllForwardersWhenNotOverridden() throws {
        let ctx = try semaContext(from: """
        interface Parent<T> { fun echo(value: T): T; fun echo(value: String): String }
        interface Child<T> : Parent<T>
        class Impl : Child<Int> {
            override fun echo(value: Int): Int = value
            override fun echo(value: String): String = value
        }
        fun main() {
            val o = object : Child<Int> by Impl() {}
            val number: Int = o.echo(1)
            val text: String = o.echo("x")
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expr else { return nil }
            return declID
        }.first)
        let owner = try #require(sema.bindings.declSymbols[declID])
        let methods = sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner)
        #expect(methods.count == 2)
        let parameters = methods.compactMap { sema.symbols.functionSignature(for: $0)?.parameterTypes }
        #expect(parameters.contains([sema.types.stringType]))
        #expect(parameters.contains([sema.types.intType]))
    }

    @Test func sameArityOverloadsOmitForwarderForLocallyOverriddenMethod() throws {
        let ctx = try semaContext(from: """
        interface Parent<T> { fun echo(value: T): T; fun echo(value: String): String }
        interface Child<T> : Parent<T>
        class Impl : Child<Int> {
            override fun echo(value: Int): Int = value
            override fun echo(value: String): String = value
        }
        fun main() {
            val o = object : Child<Int> by Impl() {
                override fun echo(value: Int): Int = value + 1
            }
            val number: Int = o.echo(1)
            val text: String = o.echo("x")
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expr else { return nil }
            return declID
        }.first)
        let owner = try #require(sema.bindings.declSymbols[declID])
        let methods = sema.symbols.classDelegationForwardingMethodSymbols(forClass: owner)
        #expect(methods.count == 1)
        let parameters = methods.compactMap { sema.symbols.functionSignature(for: $0)?.parameterTypes }
        #expect(parameters.contains([sema.types.stringType]))
        #expect(!parameters.contains([sema.types.intType]))
    }

    @Test func comparisonInDelegateDoesNotConsumeOtherSupertypesOrMembers() throws {
        let ctx = try semaContext(from: """
        interface Left { fun left(): Int }
        interface Right { fun right(): Int }
        class L : Left { override fun left(): Int = 8 }
        class R : Right { override fun right(): Int = 20 }
        fun main(): Int {
            val offset = 2
            val o = object : Left by (if (offset < 3) L() else L()), Right by R() {
                fun marker(): Int = 6
            }
            return o.left() + o.right() + o.marker()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let declID = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, declID, _) = expr else { return nil }
            return declID
        }.first)
        guard case let .objectDecl(decl)? = ast.arena.decl(declID) else {
            Issue.record("Expected an anonymous object declaration")
            return
        }
        #expect(decl.superTypeEntries.compactMap(\.delegateExpression).count == 2)
        #expect(decl.memberFunctions.count == 1)
    }
}

/// Anonymous object declarations (`object : A() { ... }`) are bound lazily
/// during type checking, so the open/final/override walk over
/// `topLevelDecls` never reached them and their members received no override
/// validation at all. kotlinc rejects every case below; kswiftc previously
/// accepted them all. Validation now runs as a deferred pass once member
/// symbols and types are published.
@Suite
struct ObjectLiteralOverrideValidationTests {
    private func diagnosticsFor(_ source: String) throws -> [Diagnostic] {
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [inputPath],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx.diagnostics.diagnostics
    }

    @Test
    func rejectsOverrideOfNonexistentMember() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override var y: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsOverrideOfNonexistentFunction() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open fun f() = 1 }
        val o = object : A() { override fun g() = 2 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVar() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override val x: Any = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsVarTypeMismatch() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        val o = object : A() { override var x: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsMemberHidingInheritedMember() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        val o = object : A() { var x: Any = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func acceptsValidOverrides() throws {
        let diagnostics = try diagnosticsFor("""
        open class A {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        val o = object : A() {
            override var x: Any = 2
            override fun f(): String = "s"
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsOverrideInsideNestedObjectLiteral() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        val outer = object {
            val inner = object : A() { override var y: String = "s" }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsOverrideInsideLocalObjectLiteral() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun make() = object : A() { override var y: String = "s" }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    // Local classes declared inside function bodies bind through
    // `.localNominalDecl` expressions, which the OFO walk also missed.

    @Test
    func rejectsOverrideOfNonexistentMemberInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override var y: String = "s" } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsVarTypeMismatchInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override var x: String = "s" } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVarInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { override val x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsMemberHidingInheritedMemberInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun f() { class L : A() { var x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func acceptsValidOverridesInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        fun f() {
            class L : A() {
                override var x: Any = 2
                override fun f(): String = "s"
            }
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func rejectsOverrideInLocalClassNestedInLocalClass() throws {
        let diagnostics = try diagnosticsFor("""
        open class A { open var x: Any = 1 }
        fun f() {
            class Outer {
                class Inner : A() { override var y: String = "s" }
            }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    // KUU-4300: the object literal's `declBySymbolCache` reverse map was built
    // with `Dictionary(uniqueKeysWithValues:)`, which trapped whenever
    // `bindings.declSymbols` bound two decls to one symbol deduplicated by
    // `SymbolTable.define` (e.g. a repeated `class Dup`). An `override` member
    // without an explicit visibility modifier forces the cache build during
    // implicit-visibility resolution, so the whole sema pass crashed instead
    // of reporting the redeclaration.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupSymbol() throws {
        let diagnostics = try diagnosticsFor("""
        interface I { fun f() }
        class Dup {}
        class Dup {}
        fun make() {
            val o = object : I { override fun f() {} }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }

    // Same dedup-symbol trap on the property path: an `override var` with no
    // explicit visibility forces both the implicit setter visibility and the
    // implicit member visibility lookups, each of which builds the reverse
    // declBySymbol map.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupSymbolForProperty() throws {
        let diagnostics = try diagnosticsFor("""
        interface I { var x: Int }
        class Dup {}
        class Dup {}
        fun make() {
            val o = object : I { override var x: Int = 1 }
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }

    // KUU-4336: the same trap triggered by same-kind *property* redeclarations
    // (`val Symbol` twice binds two decls to one symbol) with the anonymous
    // object literal in a top-level property initializer instead of a function
    // body. kswiftc --emit library used to trap with
    // `Duplicate values for key: 'SymbolID(...)'` instead of reporting
    // SEMA-0001.
    @Test
    func reportsRedeclarationInsteadOfTrappingOnDedupPropertySymbol() throws {
        let diagnostics = try diagnosticsFor("""
        val Symbol = 1
        val Symbol = 2
        interface I { fun f() }
        val o = object : I { override fun f() {} }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-0001", in: diagnostics)
    }
}

/// KUU-4517: an object literal's supertype constructor arguments are checked
/// inside the object's own header scope, where the superclass's companion
/// object is the innermost implicit receiver. An unqualified `this` there
/// binds to the companion — `object : Base(this)` passes `Base.Companion`,
/// not the enclosing extension receiver — and companion members resolve
/// without a qualifier, matching kotlinc's overload choice.
@Suite
struct ObjectLiteralSuperDelegationReceiverTests {
    private func classSymbol(
        named name: String,
        in ctx: CompilationContext
    ) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        let matches = sema.symbols.lookupAll(fqName: [ctx.interner.intern(name)])
        return try #require(matches.first {
            sema.symbols.symbol($0)?.kind == .class
        })
    }

    private func thisExprIDs(
        in ast: ASTModule,
        path: String,
        ctx: CompilationContext
    ) -> [ExprID] {
        allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            if case .thisRef(label: nil, _) = expr { return true }
            return false
        }
    }

    @Test
    func unqualifiedThisPrefersSuperclassCompanionOverExtensionReceiver() throws {
        let source = """
        open class OverloadedReceiver(val selected: String) {
            constructor(value: OverloadedReceiver) : this("extension")
            constructor(value: Companion) : this("companion")
            companion object
        }
        fun OverloadedReceiver.chooseReceiver(): String =
            object : OverloadedReceiver(this) {}.selected
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisExpr = try #require(thisExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx).first)
        let base = try classSymbol(named: "OverloadedReceiver", in: ctx)
        let companion = try #require(sema.symbols.companionObjectSymbol(for: base))
        #expect(sema.bindings.identifierSymbol(for: thisExpr) == companion)
    }

    @Test
    func unqualifiedCompanionMemberResolvesInSuperConstructorArgument() throws {
        let source = """
        open class Base(val s: String) {
            companion object { val TAG = "companion" }
        }
        fun Base.make(): String = object : Base(TAG) {}.s
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tagName = ctx.interner.intern("TAG")
        let tagExpr = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return name == tagName
        }.first)
        let base = try classSymbol(named: "Base", in: ctx)
        let companion = try #require(sema.symbols.companionObjectSymbol(for: base))
        let bound = try #require(sema.bindings.identifierSymbol(for: tagExpr))
        #expect(sema.symbols.parentSymbol(for: bound) == companion)
    }

    @Test
    func unqualifiedThisFallsBackToExtensionReceiverWithoutCompanion() throws {
        let source = """
        open class AnyReceiver(val value: Any?)
        open class Marker
        fun Marker.probe(): Any? = object : AnyReceiver(this) {}.value
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let thisExpr = try #require(thisExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx).first)
        let marker = try classSymbol(named: "Marker", in: ctx)
        let thisType = try #require(sema.bindings.exprType(for: thisExpr))
        #expect(TypeCheckHelpers().nominalSymbol(of: thisType, types: sema.types) == marker)
    }

    @Test
    func namedObjectSuperDelegationSeesSuperclassCompanionMembers() throws {
        let source = """
        open class Base(val s: String) {
            companion object { val TAG = "companion" }
        }
        object Impl : Base(TAG)
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let tagName = ctx.interner.intern("TAG")
        let tagExpr = try #require(allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return name == tagName
        }.first)
        let base = try classSymbol(named: "Base", in: ctx)
        let companion = try #require(sema.symbols.companionObjectSymbol(for: base))
        let bound = try #require(sema.bindings.identifierSymbol(for: tagExpr))
        #expect(sema.symbols.parentSymbol(for: bound) == companion)
    }
}
#endif
