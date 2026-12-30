@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedClassReferenceTests {
    @Test(arguments: ["Inner.Slot", "Outer.Inner.Slot", "sample.Outer.Inner.Slot"])
    func nestedInterfaceCompanionProperty(qualifier: String) throws {
        let ctx = try semaContext(
            from: """
        package sample
        class Outer {
            fun value(): Int = \(qualifier).VALUE
            class Inner {
                interface Slot {
                    companion object { val VALUE: Int = 42 }
                }
            }
        }
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let slot = try #require(ctx.symbol("sample.Outer.Inner.Slot"))
        let qualifiers = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .memberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == ctx.interner.intern("Slot") else { return nil }
            return id
        }
        #expect(qualifiers.count == 1)
        for qualifier in qualifiers {
            #expect(sema.bindings.identifierSymbol(for: qualifier) == slot)
            #expect(sema.bindings.callBinding(for: qualifier) == nil)
        }
    }

    @Test(arguments: ["", "private"])
    func nestedInterfaceRejectsConstruction(visibility: String) throws {
        let ctx = try semaContext(
            from: """
        class Outer {
            class Inner {
                \(visibility) interface Slot {
                    companion object { val VALUE: Int = 42 }
                }
            }
        }
        fun invalid() = Outer.Inner.Slot()
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
    }

    @Test func privateNestedInterfaceRemainsInaccessible() throws {
        let ctx = try semaContext(
            from: """
        class Outer {
            class Inner {
                private interface Slot {
                    companion object { val VALUE: Int = 42 }
                }
            }
        }
        fun invalid() = Outer.Inner.Slot.VALUE
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("Slot") && $0.message.contains("private") })
    }

    @Test(arguments: ["class", "interface"])
    func nestedInterfaceClassLiteralResolves(ownerKind: String) throws {
        let ctx = try semaContext(
            from: """
        package sample
        \(ownerKind) Owner { interface Entry }
        fun literal() = Owner.Entry::class
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        let target = try #require(sema.bindings.classRefTargetType(for: ref))
        let owner = try #require(resolveClassType(target, sema: sema))
        let symbol = try #require(sema.symbols.symbol(owner.classSymbol))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["sample", "Owner", "Entry"])
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test func nestedInterfaceCannotBeConstructed() throws {
        let ctx = try semaContext(
            from: """
        class Owner { interface Entry }
        fun construct() = Owner.Entry()
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
    }
    @Test(arguments: ["", "companion object", "companion object Named"], ["Outer", "sample.Outer"])
    func nestedClassifierIsNotABoundClassReference(companion: String, qualifier: String) throws {
        let source = """
        package sample
        class Outer { class Nested { class Deep }; \(companion) }
        fun main() {
            val nested = \(qualifier).Nested::class
            val deep = \(qualifier).Nested.Deep::class
            val instance = \(qualifier).Nested()::class
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let refs = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .callableRef(_, member, _) = ast.arena.expr(id),
                  member == KnownCompilerNames(interner: ctx.interner).className else { return nil }
            return id
        }
        #expect(refs.count == 3)
        for ref in refs {
            guard case let .callableRef(receiver?, _, _) = ast.arena.expr(ref),
                  case let .memberCall(_, name, _, _, _) = ast.arena.expr(receiver) else {
                Issue.record("Expected a qualified class reference")
                continue
            }
            let expectedPath = name == ctx.interner.intern("Deep")
                ? ["sample", "Outer", "Nested", "Deep"] : ["sample", "Outer", "Nested"]
            let symbol = try #require(sema.symbols.lookup(fqName: expectedPath.map(ctx.interner.intern)))
            let target = try #require(sema.bindings.classRefTargetType(for: ref))
            #expect(target == sema.types.make(.classType(ClassType(classSymbol: symbol))))
            #expect(sema.bindings.boundClassRefExprs.contains(ref) == ast.arena.isExplicitCall(receiver))
            if !ast.arena.isExplicitCall(receiver) {
                #expect(sema.bindings.identifierSymbol(for: receiver) == symbol)
                #expect(sema.bindings.callBinding(for: receiver) == nil)
            }
        }
    }

    @Test(arguments: ["class Nested(val value: Int)", "class Nested private constructor()"])
    func classLiteralDoesNotRequireAnAccessibleZeroArgumentConstructor(declaration: String) throws {
        let ctx = try semaContext(from: """
        class Outer { \(declaration); companion object }
        fun literal() = Outer.Nested::class
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func privateNestedClassifierRemainsInaccessible() throws {
        let ctx = try semaContext(
            from: """
        class Outer { private class Nested; companion object }
        fun literal() = Outer.Nested::class
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
    }
}

/// Members of named nested objects, companion objects, and enum-entry bodies
/// were skipped by the open/final/override walk: `extractDeclInfo` only
/// recursed into nested classes, `validateMissingOverride` only emitted
/// class-style hiding diagnostics for `.class` owners, and enum-entry
/// members never reached `validateMemberOverrides`. kotlinc rejects every
/// case below; kswiftc previously accepted them all (KUU-4161).
///
/// Known remaining gaps shared with top-level classes (tracked separately,
/// not entry-specific): hiding a *concrete* interface member without
/// `override` produces no diagnostic for any owner kind, and
/// `override`-on-nothing inside enum bodies is suppressed by the synthetic
/// `kotlin.Enum` shell's incomplete member index (KUU-4170).
@Suite
struct NestedContainerOverrideValidationTests {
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

    // MARK: - Nested named objects

    @Test
    func rejectsMissingOverrideInNestedObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        class C { object O : B() { fun f() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsOverrideOfNonexistentMemberInNestedObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        class C { object O : B() { override fun g() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVarInNestedObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open var x: Any = 1 }
        class C { object O : B() { override val x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInObjectNestedInObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        object Outer { object Inner : B() { fun f() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInDeeplyNestedObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        class A { class D { object O : B() { fun f() = 1 } } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func acceptsValidOverridesInNestedObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        class C {
            object O : B() {
                override var x: Any = 2
                override fun f(): String = "s"
            }
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    // MARK: - Companion objects

    @Test
    func rejectsMissingOverrideInCompanionObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        class C { companion object : B() { fun f() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInNamedCompanionObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        class C { companion object Named : B() { fun f() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInInterfaceCompanionObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        interface I { companion object : B() { fun f() = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVarInCompanionObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open var x: Any = 1 }
        class C { companion object : B() { override val x: Any = 1 } }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func acceptsValidOverridesInCompanionObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B {
            open var x: Any = 1
            open fun f(): Any = 1
        }
        class C {
            companion object : B() {
                override var x: Any = 2
                override fun f(): String = "s"
            }
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    // MARK: - Top-level objects

    @Test
    func rejectsMissingOverrideInTopLevelObject() throws {
        let diagnostics = try diagnosticsFor("""
        open class B { open fun f() = 0 }
        object Top : B() { fun f() = 1 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInTopLevelObjectImplementingInterface() throws {
        let diagnostics = try diagnosticsFor("""
        interface I { fun g(): Int }
        object Top : I { fun g() = 1 }
        """)
        // A matching concrete member hides the inherited declaration without
        // override; unlike an absent implementation, this is an override error.
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: diagnostics)
    }

    @Test(arguments: [
        ("object Top : I", true),
        ("object Top : I { override fun g() = 1 }", false),
    ])
    func distinguishesAbsentAbstractMemberFromExplicitOverride(source: String, isAbsent: Bool) throws {
        let ctx = makeContextFromSource(
            "interface I { fun g(): Int }\n" + source,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics
        if isAbsent {
            assertHasDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: diagnostics)
            assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
        } else {
            #expect(!diagnostics.hasError, "Unexpected diagnostics: \(diagnostics)")
        }
    }

    // MARK: - Enum entry bodies

    @Test
    func rejectsMissingOverrideInEnumEntryBody() throws {
        let diagnostics = try diagnosticsFor("""
        enum class E { A { fun h() = 1 }; open fun h() = 0 }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInEnumEntryBodyHidingEnumMember() throws {
        let diagnostics = try diagnosticsFor("""
        interface I { fun g(): Int }
        enum class E : I {
            A { fun g() = 1 }
            ; override fun g() = 2
        }
        """)
        // The entry body's `fun g()` hides the enum's own `g` member.
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsMissingOverrideInSecondEnumEntryBody() throws {
        let diagnostics = try diagnosticsFor("""
        enum class E {
            A
            B { fun h() = 1 }
            ; open fun h() = 0
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
    }

    @Test
    func rejectsValOverridingVarInEnumEntryBody() throws {
        let diagnostics = try diagnosticsFor("""
        enum class E {
            A { override val x: Any = 1 }
            ; open var x: Any = 2
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
    }

    @Test
    func rejectsVarTypeMismatchInEnumEntryBody() throws {
        let diagnostics = try diagnosticsFor("""
        enum class E {
            A { override var x: String = "s" }
            ; open var x: Any = 1
        }
        """)
        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }

    @Test
    func acceptsValidOverridesInEnumEntryBody() throws {
        let diagnostics = try diagnosticsFor("""
        enum class E {
            A {
                override fun h() = 1
                override fun toString() = "a"
            }
            ; open fun h() = 0
        }
        """)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-NOTHING", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-MUTABILITY", in: diagnostics)
        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-TYPE", in: diagnostics)
    }
}
