#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// KUU-1407: declarations and modifier combinations that Kotlin/JVM rejects
// must produce diagnostics instead of being silently accepted.

private func semaContextWithoutStdlib(
    from source: String,
    expecting expected: [ExpectedDiagnostic] = []
) throws -> CompilationContext {
    try CompilerTestSupport.semaContext(
        from: source,
        expecting: expected,
        includeStdlib: false,
        allowDefaultStdlibLibrary: false
    )
}

@Suite(.serialized)
struct DeclarationPositionValidationTests {

    @Test(arguments: ["field = 2", "field += 1", "field++"])
    func readOnlyBackingFieldMutationIsRejected(statement: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "class C { val x: Int = 0; get() { \(statement); return field } }", expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0014", in: ctx)
    }

    @Test
    func mutableBackingFieldMutationIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: "class C { var x: Int = 0; get() { field += 1; return field } }")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }

    @Test(arguments: [
        ("fun f(val x: Int) = x", "val"),
        ("fun f(var x: Int) = x", "var"),
        ("class C { fun f(val x: Int) = x }", "val"),
        ("fun outer() { fun f(var x: Int) = x }", "var"),
        ("val f = fun(val x: Int): Int = x", "val"),
    ])
    func propertyModifiersOnFunctionParametersAreRejected(source: String, modifier: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0444" }

        #expect(diagnostics.contains {
            $0.message == "'\(modifier)' on function parameter is prohibited."
        })
    }

    @Test
    func primaryConstructorPropertyParametersRemainAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(val x: Int, var y: Int)")
        assertNoDiagnostic("KSWIFTK-SEMA-0444", in: ctx)
    }

    @Test(arguments: [
        "class Box<T> { fun plus(other: Box<T>): Box<T> where T : Int = this }",
        "fun plain(value: Int): Int where T : Int = value",
    ])
    func whereClausesRequireFunctionTypeParameters(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0445" }

        #expect(diagnostics.count == 1, "Expected one where-clause diagnostic, got: \(diagnostics)")
        #expect(
            diagnostics.first?.message == "Type constraints are not allowed when no type parameters declared."
        )
        let expectedOffset = source.range(of: "where").map { source[..<$0.lowerBound].utf8.count }
        #expect(diagnostics.first?.primaryRange?.start.offset == expectedOffset)
    }

    @Test
    func genericFunctionWhereClauseRemainsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: "fun <T> id(value: T): T where T : Any = value")
        assertNoDiagnostic("KSWIFTK-SEMA-0445", in: ctx)
    }

    // MARK: - Declaration positions

    @Test func constValInsideClassIsRejected() throws {
        let ctx = try semaContext(from: """
            class C { const val x = 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0403", in: ctx)
    }

    @Test func initBlockInsideInterfaceIsRejected() throws {
        let ctx = try semaContext(from: """
            interface I { init { } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0408", in: ctx)
    }

    @Test func constructorInsideInterfaceIsRejected() throws {
        let ctx = try semaContext(from: """
            interface I { constructor(x: Int) }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0409", in: ctx)
    }

    @Test func multipleCompanionObjectsInClassAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                companion object { }
                companion object { }
            }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0435", in: ctx)
    }

    @Test func oneCompanionObjectInClassIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { companion object { } }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0435", in: ctx)
    }

    @Test func duplicateCompanionMemberReferencesStillResolve() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { companion object A; companion object B { val w = 1 } }
            val y = C.B.w
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0435", in: ctx)
        // kotlinc keeps the duplicate companion in scope — references to it
        // must not add unresolved-member noise on top of the SEMA-0435 error.
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test func secondCompanionInsideObjectReportsBothDiagnostics() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            object O { companion object A; companion object B }
            """, expecting: [.error(atLeast: true)])
        // kotlinc reports 'companion' not applicable for both, plus the
        // only-one-companion error for the second.
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0435", in: ctx)
        let notApplicableCount = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0401" && $0.message.contains("'companion'")
        }.count
        #expect(notApplicableCount == 2)
    }

    @Test func companionInsideObjectMemberStillResolves() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            object O { companion object C { val v = 1 } }
            val x = O.C.v
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test func companionInsideEnumEntryIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            enum class E { X { companion object C { val v = 1 } }, Y }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        // kotlinc reports only the modifier error — no companion-count error
        // for enum entries.
        assertNoDiagnostic("KSWIFTK-SEMA-0435", in: ctx)
    }

    @Test func namedNominalsInsideEnumEntryAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            enum class E {
                X {
                    class C
                    interface I
                    object N
                },
                Y
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc: 'Class'/'Interface' is prohibited here, named object 'N'
        // cannot be local — per declaration.
        let prohibited = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0451" }
        #expect(prohibited.count == 2)
        let cannotBeLocal = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0429" && $0.message.contains("named object 'N'")
        }
        #expect(cannotBeLocal.count == 1)
    }

    @Test func enumAndAnnotationClassesInsideEnumEntryAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            enum class E {
                X {
                    enum class E2 { A }
                    annotation class A2
                },
                Y
            }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0451", in: ctx)
    }

    @Test func enumEntryBodyFunctionsAndPropertiesAreAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            enum class E { X { val p = 1; fun f() = p }, Y }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0451", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test(arguments: [
        "class C<T, T> { }",
        "class C<T, T, T> { }",
        "fun <T, T> f() = 1",
        "interface I<K, K> {}",
        "typealias M<T, T> = T",
        "enum class E<T, T> { A }",
    ])
    func duplicateTypeParameterNamesAreRejected(_ source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0436", in: ctx)
    }

    @Test(arguments: [
        "class C<T> { }",
        "class C<T, U> { }",
        "fun <T, U> f() = 1",
        "interface I<K, V> {}",
        "typealias M<T, U> = T",
        "class Outer<T> { class Inner<T> { } }",
    ])
    func distinctTypeParameterNamesAreAccepted(_ source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source)
        assertNoDiagnostic("KSWIFTK-SEMA-0436", in: ctx)
    }

    @Test(arguments: [
        "companion fun f() = 1",
        "private companion fun f() = 1",
        "companion val x = 1",
        "companion class C {}",
        "companion typealias T = Int",
    ])
    func companionModifierWithoutObjectIsRejected(_ source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func companionAsFunctionNameIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: "fun companion() = 1")
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func dataInnerClassIsRejected() throws {
        let ctx = try semaContext(from: """
            class Outer { data inner class D(val x: Int) }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func topLevelInnerClassIsRejected() throws {
        let ctx = try semaContext(from: """
            inner class D(val x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func abstractFinalClassReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            abstract final class A
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        #expect(conflicts.contains { $0.message == "modifier 'abstract' is incompatible with 'final'." })
        #expect(conflicts.contains { $0.message == "modifier 'final' is incompatible with 'abstract'." })
    }

    @Test func sealedFinalClassReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            sealed final class S
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        #expect(conflicts.contains { $0.message == "modifier 'sealed' is incompatible with 'final'." })
        #expect(conflicts.contains { $0.message == "modifier 'final' is incompatible with 'sealed'." })
    }

    @Test func privateProtectedClassReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            private protected class C
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        // A conflicted `protected` suppresses the top-level applicability error.
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func privateInternalProtectedClassReportsEachModifierOnce() throws {
        let ctx = try semaContext(from: """
            private internal protected class D
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 3)
        #expect(conflicts.contains { $0.message == "modifier 'protected' is incompatible with 'private'." })
    }

    @Test func abstractFinalTopLevelFunctionReportsApplicabilityAndConflict() throws {
        let ctx = try semaContext(from: """
            abstract final fun f() {}
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc reports 'abstract' not applicable and 'final' incompatible
        // with 'abstract'; the conflict wins over 'final's applicability error.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 1)
        #expect(notApplicable.contains { $0.message.contains("'abstract'") })
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 1)
        #expect(conflicts.contains { $0.message == "modifier 'final' is incompatible with 'abstract'." })
    }

    @Test func finalOpenTopLevelFunctionReportsApplicabilityAndConflict() throws {
        let ctx = try semaContext(from: """
            final open fun g() {}
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 1)
        #expect(notApplicable.contains { $0.message.contains("'final'") })
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 1)
        #expect(conflicts.contains { $0.message == "modifier 'open' is incompatible with 'final'." })
    }

    @Test func dataInnerClassReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            data inner class D(val x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        // A conflicted `inner` suppresses the inside-file diagnostic.
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func abstractFinalMemberFunctionReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            abstract class AC {
                abstract final fun af(): Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
    }

    @Test func privateAbstractMemberFunctionReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            abstract class AC {
                private abstract fun pa(): Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        #expect(conflicts.contains { $0.message == "modifier 'private' is incompatible with 'abstract'." })
        #expect(conflicts.contains { $0.message == "modifier 'abstract' is incompatible with 'private'." })
    }

    @Test func abstractPrivateMemberFunctionReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            abstract class AC {
                abstract private fun ap(): Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        #expect(conflicts.contains { $0.message == "modifier 'abstract' is incompatible with 'private'." })
        #expect(conflicts.contains { $0.message == "modifier 'private' is incompatible with 'abstract'." })
    }

    @Test func privateAbstractMemberPropertyReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            abstract class AC {
                private abstract val pa: Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
    }

    @Test func privateAbstractNestedClassIsAccepted() throws {
        let ctx = try semaContext(from: """
            class Outer {
                private abstract class Module(val name: String)
            }
            private abstract class TopLevel
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func expectActualMemberFunctionReportsApplicabilityAndConflict() throws {
        let ctx = try semaContext(from: """
            class C {
                expect actual fun ea(): Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 1)
        #expect(notApplicable.contains { $0.message == "modifier 'expect' is not applicable to 'member function'." })
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 1)
        #expect(conflicts.contains { $0.message == "modifier 'actual' is incompatible with 'expect'." })
    }

    @Test func expectActualMemberPropertyReportsApplicabilityAndConflict() throws {
        let ctx = try semaContext(from: """
            class C {
                expect actual val ea: Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 1)
        #expect(notApplicable.contains { $0.message.contains("'expect'") })
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 1)
        #expect(conflicts.contains { $0.message == "modifier 'actual' is incompatible with 'expect'." })
    }

    @Test func expectActualTopLevelFunctionReportsBothDirections() throws {
        let ctx = try semaContext(from: """
            expect actual fun ea(): Int
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        #expect(conflicts.contains { $0.message == "modifier 'expect' is incompatible with 'actual'." })
        #expect(conflicts.contains { $0.message == "modifier 'actual' is incompatible with 'expect'." })
    }

    @Test func privateAbstractInterfaceFunctionKeepsBodilessDiagnostic() throws {
        let ctx = try semaContext(from: """
            interface I {
                private abstract fun pa()
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        assertHasDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
    }

    @Test func privateAbstractInterfacePropertyOmitsCannotBePrivate() throws {
        let ctx = try semaContext(from: """
            interface I {
                private abstract val pa: Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.count == 2)
        assertNoDiagnostic("KSWIFTK-SEMA-0428", in: ctx)
    }

    @Test func privateImplicitAbstractInterfacePropertyKeepsCannotBePrivate() throws {
        let ctx = try semaContext(from: """
            interface I {
                private val pa: Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0428", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func expectPrivateDeclarationsCannotBePrivate() throws {
        for source in [
            "expect private fun f()",
            "private expect fun f()",
            "expect private val v: Int",
            "expect private class C",
            "expect private object O",
            "expect private interface I",
            "expect private typealias T = Int",
        ] {
            let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
            let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0451" }
            #expect(diags.count == 1, "expected one cannot-be-private for \(source)")
            #expect(diags.first?.message == "'expect' declaration cannot be private.")
        }
    }

    @Test func expectFunctionWithBodyIsRejected() throws {
        for source in [
            "expect fun f() {}",
            "expect fun f() = 1",
            "class C { expect fun m() {} }",
        ] {
            let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
            let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0452" }
            #expect(diags.count == 1, "expected one cannot-have-a-body for \(source)")
            #expect(diags.first?.message == "'expect' declaration cannot have a body.")
        }
    }

    @Test func expectMembersOfExpectOwnerCannotHaveBodies() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            expect class E {
                fun m() {}
                private fun p() {}
                val v = 1
                val w by lazy { 2 }
            }
            """, expecting: [.error(atLeast: true)])
        let codes = ctx.diagnostics.diagnostics.map(\.code)
        #expect(codes.filter { $0 == "KSWIFTK-SEMA-0452" }.count == 2)
        #expect(codes.contains("KSWIFTK-SEMA-0451"))
        #expect(codes.contains("KSWIFTK-SEMA-0453"))
        #expect(codes.contains("KSWIFTK-SEMA-0454"))
    }

    @Test func expectPropertyInitializerAndDelegateAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            expect val v = 1
            expect val w by lazy { 2 }
            """, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0453"
                && $0.message == "'expect' property cannot have an initializer."
        })
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0454"
                && $0.message == "'expect' property cannot be delegated."
        })
    }

    @Test func expectAccessorBodyIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            expect val v: Int get() = 1
            """, expecting: [.error(atLeast: true)])
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0452" }
        #expect(diags.count == 1)
    }

    @Test func expectInitBlockIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            expect class E {
                init {}
            }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0452", in: ctx)
    }

    @Test func expectMemberInsideExpectClassIsNotApplicable() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            expect class E { expect fun m() }
            """, expecting: [.error(atLeast: true)])
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(diags.contains { $0.message == "modifier 'expect' is not applicable to 'member function'." })
    }

    @Test func expectNestedNominalsAreNotApplicable() throws {
        for source in [
            "class B { expect class N }",
            "class B { expect interface N }",
            "class B { expect object N }",
        ] {
            let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
            let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
            #expect(diags.contains { $0.message == "modifier 'expect' is not applicable to 'nested class'." },
                    "expected nested-class diagnostic for \(source)")
        }
    }

    // MARK: - expect delegation (KUU-3945)

    @Test(arguments: [
        "expect class E(d: I) : I by d",
        "expect object O : I by i",
        "expect enum class En : I by i { A }",
    ])
    func expectNominalDelegationIsRejected(declaration: String) throws {
        let source = "interface I\nval i = object : I {}\n\(declaration)"
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }
        #expect(diags.count == 1, "expected one delegation diagnostic for \(declaration)")
        #expect(
            diags.first?.message
                == "implementation by delegation in 'expect' classes is prohibited."
        )
        // kotlinc underlines the whole `I by d` specifier, not only `d`.
        let match = try #require(source.range(of: "I by", options: .backwards))
        #expect(diags.first?.primaryRange?.start.offset == source[..<match.lowerBound].utf8.count)
        // `I by` is 4 chars; the specifier ends one space + one delegate
        // identifier char later.
        #expect(diags.first?.primaryRange?.end.offset == source[..<match.upperBound].utf8.count + 2)
    }

    @Test func expectClassDelegationReportsEachEntry() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            interface J
            val i = object : I {}
            val j = object : J {}
            expect class E : I by i, J by j
            """, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }.count == 2)
    }

    @Test func nestedNominalsInsideExpectOwnerAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            val i = object : I {}
            expect class Outer {
                class Inner(d: I) : I by d
                object Obj : I by i
                companion object : I by i
            }
            """, expecting: [.error(atLeast: true)])
        // Members of an expect owner are implicitly expected.
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }.count == 3)
    }

    @Test func memberExpectNominalReportsDelegationAlongsideNotApplicable() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            val i = object : I {}
            class C {
                expect class D(d: I) : I by d
                expect object O : I by i
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc emits the delegation error even though `expect` itself is
        // not applicable to a nested class.
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }.count == 2)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func localExpectClassDelegationIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            fun f(i: I) { expect class L : I by i }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0460", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func nonExpectDelegationIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            val i = object : I {}
            class C : I by i
            object O : I by i
            fun g(): I = object : I by i {}
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0460", in: ctx)
    }

    // MARK: - interface delegation (KUU-3949)

    @Test func interfaceDelegationIsRejected() throws {
        let source = """
            interface I
            val i = object : I {}
            interface K : I by i
            """
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0461" }
        #expect(diags.count == 1)
        #expect(diags.first?.message == "delegation cannot be used in interfaces.")
        // kotlinc underlines only the delegated type `I`, not `by i`.
        let match = try #require(source.range(of: "I by", options: .backwards))
        #expect(diags.first?.primaryRange?.start.offset == source[..<match.lowerBound].utf8.count)
        #expect(diags.first?.primaryRange?.end.offset == source[..<match.lowerBound].utf8.count + 1)
    }

    @Test func expectInterfaceDelegationReportsBothErrors() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            val i = object : I {}
            expect interface J : I by i
            """, expecting: [.error(atLeast: true)])
        // kotlinc reports 'delegation cannot be used in interfaces.' and
        // 'implementation by delegation in 'expect' classes is prohibited.'
        // on the same specifier.
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0461" }.count == 1)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }.count == 1)
    }

    @Test func interfaceDelegationReportsEachEntry() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            interface J
            val i = object : I {}
            val j = object : J {}
            interface K : I by i, J by j
            """, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0461" }.count == 2)
    }

    @Test func nestedInterfaceInsideExpectOwnerReportsBothErrors() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            val i = object : I {}
            expect class Outer {
                interface J : I by i
            }
            """, expecting: [.error(atLeast: true)])
        // Members of an expect owner are implicitly expected.
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0461" }.count == 1)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0460" }.count == 1)
    }

    @Test func interfaceDelegationOutsideInterfacesIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I
            interface J
            val i = object : I {}
            interface K : I, J
            class C : I by i
            object O : I by i
            fun g(): I = object : I by i {}
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0461", in: ctx)
    }

    @Test func expectLocalFunctionWithoutBodyIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { expect fun g() }
            """)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0426" }
        #expect(diags.isEmpty)
    }

    @Test func privateLocalVariableIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { private val x = 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func internalLocalVariableIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { internal var y = 2 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func privateLocalFunctionIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { private fun g() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func localInterfaceIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { interface J { fun g() } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test func localFunInterfaceIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { fun interface Action { fun run(n: Int): Int }; }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test func localInterfaceReportsModifierDiagnostics() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { inner interface J; private interface K; data interface M }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'inner' is not applicable to 'interface'.",
            "modifier 'data' is not applicable to 'interface'.",
        ])
        let inside = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(inside.map(\.message) == [
            "modifier 'private' is not applicable inside 'function'."
        ])
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0429" }.count == 3)
    }

    @Test func localInterfaceSkipsLegalModifiers() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { open interface O; abstract interface A; sealed interface S }
            """, expecting: [.error(atLeast: true)])
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0429" }.count == 3)
    }

    @Test func localCompanionInterfaceIsDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { companion interface N }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'companion' is not applicable to 'interface'."
        ])
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    @Test func localEnumInterfaceIsDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() { enum interface E }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'enum' is not applicable to 'interface'."
        ])
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test func enumModifierOnNonClassDeclarationsParses() throws {
        // `enum interface` is a modifier on an interface, not an enum head —
        // it must not produce the "Expected enum name." parse error.
        let ctx = try semaContextWithoutStdlib(from: """
            enum interface E
            """, expecting: [.error(atLeast: true)])
        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: ctx)
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'enum' is not applicable to 'interface'."
        ])
    }

    @Test func openAbstractSealedInterfacesAreAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            open interface O
            abstract interface A
            sealed interface S
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func repeatedModifiersAreDiagnosedPerOccurrence() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            private private private class A
            data data class B(val x: Int)
            """, expecting: [.error(atLeast: true)])
        let repeated = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.map(\.message) == [
            "repeated 'private'.",
            "repeated 'private'.",
            "repeated 'data'.",
        ])
    }

    @Test func repeatedMemberAndCompanionModifiersAreDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                private private fun m() {}
                companion companion object B
            }
            """, expecting: [.error(atLeast: true)])
        let repeated = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.map(\.message) == [
            "repeated 'private'.",
            "repeated 'companion'.",
        ])
    }

    @Test func repeatedParameterModifierIsDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun g(private private x: Int) {}
            """, expecting: [.error(atLeast: true)])
        let repeated = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.map(\.message) == ["repeated 'private'."])
    }

    @Test func varargOnDeclarationIsModifierNotIdentifier() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                vararg vararg fun v(vararg xs: Int) {}
            }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'vararg' is not applicable to 'member function'."
        ])
        let repeated = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.map(\.message) == ["repeated 'vararg'."])
    }

    @Test func propertyModifierTargetsReportBackingFieldShape() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            data val hasInit = 1
            data val fieldlessGetter: Int get() = 1
            data val fieldGetter: Int get() = field
            data var mutableFieldless: Int get() = 1 set(v) {}
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'data' is not applicable to 'top level property with backing field'.",
            "modifier 'data' is not applicable to 'top level property without backing field or delegate'.",
            "modifier 'data' is not applicable to 'top level property with backing field'.",
            "modifier 'data' is not applicable to 'top level property with backing field'.",
        ])
    }

    @Test func propertyModifierTargetHonoursDelegateAndAbstract() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            abstract class C {
                data val delegated by d
                data val abstractMember: Int
            }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'data' is not applicable to 'member property with delegate'.",
            "modifier 'data' is not applicable to 'member property with backing field'.",
        ])
    }

    @Test func localEnumAndCompanionModifiersAreDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() {
                enum fun g() {}
                enum val x = 1
                companion fun h() {}
                companion val y = 2
            }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'enum' is not applicable to 'local function'.",
            "modifier 'enum' is not applicable to 'local variable'.",
            "modifier 'companion' is not applicable to 'local function'.",
            "modifier 'companion' is not applicable to 'local variable'.",
        ])
        assertNoDiagnostic("KSWIFTK-SEMA-0013", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    @Test func localRepeatedModifiersAreDiagnosed() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            fun f() {
                private private val a = 1
                data data var b = 2
                private private fun g() {}
            }
            """, expecting: [.error(atLeast: true)])
        let repeated = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.map(\.message) == [
            "repeated 'private'.",
            "repeated 'data'.",
            "repeated 'private'.",
        ])
    }

    @Test func untypedFieldGetterStaysFieldless() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            enum val untyped get() = field
            interface I { data val member: Int }
            """, expecting: [.error(atLeast: true)])
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'enum' is not applicable to 'top level property without backing field or delegate'.",
            "modifier 'data' is not applicable to 'member property without backing field or delegate'.",
        ])
    }

    @Test(arguments: ["; ", "\n", ";\n", ";\n;"])
    func topLevelFunInterfaceBeforeSeparatedFunctionsIsAccepted(separator: String) throws {
        let source = """
            fun interface Action { fun run(n: Int): Int }
            fun make(): (Int) -> Int = { it }\(separator)fun test(): Int = 1
            """
        let ctx = try semaContextWithoutStdlib(from: source)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let file = try #require(ast.files.first)
        #expect(file.scriptBody.isEmpty)
        let declarations = file.topLevelDecls.compactMap { ast.arena.decl($0) }
        let functions = declarations.compactMap { decl -> String? in
            guard case let .funDecl(function) = decl else { return nil }
            return ctx.interner.resolve(function.name)
        }
        #expect(functions == ["make", "test"])
        #expect(declarations.count { decl in
            guard case let .interfaceDecl(interface) = decl else { return false }
            return ctx.interner.resolve(interface.name) == "Action"
        } == 1)
    }

    @Test func localAnnotationClassIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { annotation class A(val x: Int) }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test func localObjectUsesStandaloneObjectName() throws {
        let ctx = try semaContext(from: """
            fun f() { inner object I1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc calls named objects 'standalone object' even when local.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'inner' is not applicable to 'standalone object'."
        ])
    }

    @Test func localObjectVisibilityIsPositional() throws {
        let ctx = try semaContext(from: """
            fun f() { private object P1; internal object I1; protected object R1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc: visibility on local objects is "not applicable inside
        // 'function'", not a kind conflict.
        let inside = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(inside.count == 3)
        #expect(inside.allSatisfy { $0.message.hasSuffix("inside 'function'.") })
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func publicLocalObjectReportsNoModifierDiagnostic() throws {
        let ctx = try semaContext(from: """
            fun f() { public object P1 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func localEnumReportsKindConflictsAsLocalClass() throws {
        let ctx = try semaContext(from: """
            fun f() { inner enum class E { A } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc: 'inner' and 'enum' to 'local class' — no positional
        // inside-function diagnostic for kind-invalid `inner`.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 2)
        #expect(notApplicable.allSatisfy { $0.message.hasSuffix("to 'local class'.") })
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func localEnumSuppressesModalityAndData() throws {
        let ctx = try semaContext(from: """
            fun f() { open enum class O { A }; abstract enum class B { C }; data enum class D { E } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc reports only 'enum to local class' for each; modality and
        // `data` modifiers are subsumed by the misplaced-enum error.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 3)
        #expect(notApplicable.allSatisfy { $0.message == "modifier 'enum' is not applicable to 'local class'." })
    }

    @Test func localAnnotationClassKeepsKindName() throws {
        let ctx = try semaContext(from: """
            fun f() { final annotation class F1; private annotation class P1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc: kind-forbidden modifiers report 'annotation class' (not
        // 'local class'), visibility is positional, 0429 still fires.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'final' is not applicable to 'annotation class'."
        ])
        let inside = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(inside.map(\.message) == [
            "modifier 'private' is not applicable inside 'function'."
        ])
        let local = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0429" }
        #expect(local.count == 2)
    }

    @Test func annotationEnumClassIsTreatedAsEnum() throws {
        let ctx = try semaContext(from: """
            fun f() { annotation enum class N { A } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // `annotation enum class` is an enum with an invalid modifier —
        // kotlinc reports 'annotation'/'enum' to 'local class' only.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 2)
        assertNoDiagnostic("KSWIFTK-SEMA-0429", in: ctx)
    }

    @Test func externalOnNominalReportsClass() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            external class C1
            external interface I1
            external enum class E1 { A }
            external object O1
            """, expecting: [.error(atLeast: true)])
        // kotlinc calls every nominal 'class' for the external check.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.count == 4)
        #expect(notApplicable.allSatisfy { $0.message == "modifier 'external' is not applicable to 'class'." })
    }

    @Test func externalInterfaceMemberReportsOnlyNotApplicable() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I1 {
                external fun f(): Int
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc reports only 'members of interfaces cannot be external';
        // the reserved-stdlib diagnostic must not double-report.
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0008", in: ctx)
    }

    @Test func externalAnnotationMemberReportsOnlyProhibitedMember() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            annotation class A {
                external fun f(): Int
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc reports only 'members are prohibited in annotation
        // classes.' for `external` members — the reserved-stdlib diagnostic
        // must not double-report.
        assertHasDiagnostic("KSWIFTK-SEMA-0419", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0008", in: ctx)
    }

    @Test func externalPropertyReportsGenericTargetWithoutExtras() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            external val e1: Int
            class C { external val e2: Int }
            interface I { external val e3: Int }
            object O { external val e4: Int }
            class WithInit {
                external val e5: Int
                init {}
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc names the generic 'property' target for `external` and does
        // not stack 'must be initialized' or interface-external diagnostics.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == Array(
            repeating: "modifier 'external' is not applicable to 'property'.",
            count: 5
        ))
        assertNoDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func externalNestedClassInInterfaceReportsOnlyNotApplicable() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            interface I {
                external class NC
                external object NO
            }
            """, expecting: [.error(atLeast: true)])
        // 'members of interfaces cannot be external' is function-only in
        // kotlinc; nominal members get the plain not-applicable error.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'external' is not applicable to 'class'.",
            "modifier 'external' is not applicable to 'class'.",
        ])
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func innerOnInterfaceAndEnumReportsKindOnly() throws {
        let ctx = try semaContext(from: """
            inner interface I2
            inner enum class E2 { A }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kind-invalid `inner` owns the diagnostic — no inside-file duplicate.
        let notApplicable = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(notApplicable.map(\.message) == [
            "modifier 'inner' is not applicable to 'interface'.",
            "modifier 'inner' is not applicable to 'enum class'.",
        ])
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func orphanActualIsRejected() throws {
        let ctx = try semaContext(from: """
            actual fun f(): Int = 1
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0410", in: ctx)
    }

    @Test func illegalOperatorNameIsRejected() throws {
        let ctx = try semaContext(from: """
            class C { operator fun notARealOp(): Int = 0 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0416", in: ctx)
    }

    @Test(arguments: [
        "class C { operator fun mod(a: Int) = 1 }",
        "class C { operator fun modAssign(a: Int) {} }",
        "class C { operator fun and(a: C) = 1 }",
        "class C { operator fun shl(a: Int) = 1 }",
        "class C { operator fun component() = 1 }",
        "class C { operator fun component1x() = 1 }",
    ])
    func nonConventionOperatorNamesAreRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0416", in: ctx)
    }

    // MARK: - operator modifier eligibility (KUU-3149)

    @Test(arguments: [
        // Arity: each convention name pins down a value-parameter count.
        "class C { operator fun plus(a: C, b: Int) = 1 }",
        "class C { operator fun minus() = 1 }",
        "class C { operator fun unaryPlus(a: Int) = 1 }",
        "class C { operator fun not(a: Int) = true }",
        "class C { operator fun inv(a: Int) = 1 }",
        "class C { operator fun component1(a: Int) = 1 }",
        "class C { operator fun iterator(a: Int): Iterator<Int> = TODO() }",
        "class C { operator fun next(a: Int) = 1 }",
        "class C { operator fun hasNext(a: Int) = true }",
        "class C { operator fun compareTo(a: C, b: C) = 0 }",
        "class C { operator fun contains() = true }",
        "class C { operator fun rangeTo(a: C, b: C) = 1 }",
        "class C { operator fun plusAssign(a: Int, b: Int) {} }",
        "class C { operator fun get() = 1 }",
        "class C { operator fun set(i: Int) {} }",
        "class C { operator fun getValue(a: Int) = 1 }",
        "class C { operator fun setValue(a: Int, b: Int) {} }",
        "class C { operator fun provideDelegate(a: Int) = 1 }",
        "class C { operator fun getValue(a: Int, b: Int, c: Int) = 1 }",
        "class C { operator fun setValue(a: Int, b: Int, c: Int, d: Int) {} }",
        // Parameter shape: defaults and varargs are rejected once arity fits.
        "class C { operator fun plus(a: Int = 0) = 1 }",
        "class C { operator fun plus(vararg a: Int) = a.size }",
        "class C { operator fun contains(a: Int = 0) = true }",
        "class C { operator fun getValue(a: Int, vararg b: Int) = 1 }",
        "class C { operator fun set(i: Int, v: Int = 0) {} }",
        "class C { operator fun set(i: Int, vararg v: Int) {} }",
        // Position: operator functions must be members or extensions.
        "operator fun plus(a: Int, b: Int) = 1",
        "operator fun invoke() {}",
        "operator fun unaryPlus() = 1",
        "operator fun get(i: Int) = i",
        "operator fun Int.equals(o: Any?): Boolean = true",
        // `equals` must be a member that can override `Any.equals`.
        "operator fun equals(o: Any?): Boolean = true",
        "class C { operator fun equals() = true }",
        "class C { operator fun equals(a: Int, b: Int) = true }",
        // Delegate accessors must not be suspend.
        "class C { suspend operator fun provideDelegate(a: Int, b: Int) = 1 }",
        // Members of local classes and anonymous objects are checked too.
        "fun f() { class L { operator fun unaryPlus(a: Int) = 1 } }",
        "fun make() = object { operator fun component1(a: Int) = 1 }",
    ])
    func operatorEligibilityViolationsAreRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
    }

    @Test(arguments: [
        "class C { operator fun plus(a: Int) = a }",
        "class C { operator fun unaryPlus() = 1 }",
        "class C { operator fun inc(a: Int): C = this }",
        "class C { operator fun invoke(a: Int, b: Int, c: Int) = 0 }",
        "class C { operator fun invoke(vararg a: Int) {} }",
        "class C { operator fun get(i: Int, j: Int) = i }",
        "class C { operator fun get(vararg i: Int) = i.size }",
        "class C { operator fun get(i: Int = 0) = i }",
        "class C { operator fun set(i: Int, v: Int) {} }",
        "class C { operator fun component0() = 1 }",
        "class C { operator fun component01() = 1 }",
        "class C { operator fun component15() = 1 }",
        "class C { operator fun inv() = 1 }",
        "class C { operator fun equals(other: Any?): Boolean = true }",
        "operator fun Int.plus(a: Int) = a",
        "operator fun Int.invoke() = 1",
        "interface I { operator fun unaryPlus(): Int }",
        "object O { operator fun not(): Boolean = true }",
        "class C { companion object { operator fun invoke() = 1 } }",
        "fun f() { class L { operator fun unaryPlus() = 1 } }",
        "fun make() = object { operator fun component1() = 1 }",
    ])
    func legalOperatorFunctionsAreAccepted(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source)
        assertNoDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0416", in: ctx)
    }

    // MARK: - collection-literals `of` operator (KUU-3837)

    @Test(arguments: [
        // `of` is legal only as a `companion object` member; every other
        // position reports the eligibility violation instead of an illegal
        // name.
        "operator fun of(vararg s: String) = s.size",
        "class C { operator fun of(vararg s: String): C = C() }",
        "object O { operator fun of(vararg s: String): O = O }",
        "enum class E { A; operator fun of(vararg s: String): E = A }",
        "fun f() { operator fun of(vararg s: String) = s.size }",
        "class C { companion object { fun ext() { operator fun of(vararg s: String) = s.size } } }",
    ])
    func operatorOfOutsideCompanionIsRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0439" }
        #expect(diagnostics.contains {
            $0.message == "'operator' modifier is not applicable: must be a member of companion."
        })
        assertNoDiagnostic("KSWIFTK-SEMA-0416", in: ctx)
    }

    @Test func companionOperatorOfWithoutVarargOverloadIsRejected() throws {
        // kotlinc requires at least one `of` overload in the companion to
        // carry a `vararg` parameter; the error lands on every overload.
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                companion object {
                    operator fun of(s: String): C = C()
                    operator fun of(a: Int, b: Int): C = C()
                }
            }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0455" }
        #expect(diagnostics.count == 2, "Expected one diagnostic per 'of' overload, got: \(diagnostics)")
        #expect(diagnostics.allSatisfy {
            $0.message == "one of the overloads of operator 'of' must have a single 'vararg' parameter."
        })
    }

    @Test(arguments: [
        "class C { companion object { operator fun of(vararg s: String): C = C() } }",
        "class C { companion object { operator fun of(s: String): C = C()\n operator fun of(vararg s: String): C = C() } }",
        "class C { companion object { operator fun of(first: String, vararg rest: String): C = C() } }",
        "interface I { companion object { operator fun of(vararg s: String): I = TODO() } }",
        "class C { companion object { fun of(s: String): C = C() } }",
    ])
    func companionOperatorOfIsAccepted(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source)
        assertNoDiagnostic("KSWIFTK-SEMA-0416", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0455", in: ctx)
    }

    // MARK: - infix function requirements (KUU-2996)

    @Test(arguments: [
        "infix fun f(a: Int) = a",
        "infix fun g() = 0",
        "infix fun Int.f(a: Int, b: Int) = a",
        "infix fun Int.j(vararg a: Int) = a.size",
        "class C { infix fun m(a: Int, b: Int) = a }",
        "class C { infix fun m() = 0 }",
        "class C { infix fun m(vararg a: Int) = a.size }",
        "interface I { infix fun m(a: Int, b: Int): Int }",
        "object O { infix fun m(a: Int, b: Int) = a }",
        "fun outer() { infix fun f(a: Int) = a }",
        "fun outer() { infix fun Int.f(a: Int, b: Int) = a }",
        "fun outer() { class L { infix fun m(a: Int, b: Int) = a } }",
        "fun make() = object { infix fun m(a: Int, b: Int) = a }",
    ])
    func infixRequirementViolationsAreRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0431", in: ctx)
    }

    @Test(arguments: [
        "infix fun Int.f(a: Int) = a",
        "infix fun Int.k(a: Int = 0) = a",
        "class C { infix fun m(a: Int) = a }",
        "class C { infix fun Int.m(a: Int) = a }",
        "interface I { infix fun m(a: Int): Int }",
        "abstract class A { abstract infix fun m(a: Int): Int }",
        "object O { infix fun m(a: Int) = a }",
        "fun outer() { infix fun Int.f(a: Int) = a }",
        "fun outer() { class L { infix fun m(a: Int) = a } }",
        "fun make() = object { infix fun m(a: Int) = a }",
    ])
    func infixFunctionsSatisfyingRequirementsAreAccepted(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source)
        assertNoDiagnostic("KSWIFTK-SEMA-0431", in: ctx)
    }

    // MARK: - vararg parameter requirements (KUU-2998)

    @Test(arguments: [
        "fun f(vararg a: Int, vararg b: Int) = a",
        "fun outer() { fun f(vararg a: Int, vararg b: Int) = a }",
        "val f = fun(vararg a: Int, vararg b: Int): Int { return a.size }",
        "class C(vararg a: Int, vararg b: Int)",
        "class C { constructor(vararg a: Int, vararg b: Int) }",
    ])
    func multipleVarargParametersAreRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0441" }
        #expect(diagnostics.count == 2, "Expected one diagnostic per vararg modifier, got: \(diagnostics)")

        let expectedOffsets = [source.range(of: "vararg")!, source.range(of: "vararg", options: .backwards)!]
            .map { source.distance(from: source.startIndex, to: $0.lowerBound) }
            .sorted()
        let actualOffsets = diagnostics.compactMap { $0.primaryRange?.start.offset }.sorted()
        #expect(actualOffsets == expectedOffsets)
    }

    // MARK: - Annotation classes

    @Test func annotationMemberWithInvalidTypeIsRejected() throws {
        let ctx = try semaContext(from: """
            class SB
            annotation class A(val x: SB)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0411", in: ctx)
    }

    @Test func annotationClassMembersAreRejected() throws {
        let ctx = try semaContext(from: """
            annotation class A(val x: Int) { fun f() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0419", in: ctx)
    }

    @Test func annotationNestedTypesAreAllowed() throws {
        let ctx = try semaContext(from: """
            annotation class Tag(val mode: Mode = Mode.FIRST) {
                enum class Mode { FIRST, SECOND }
                class Nested(val value: Int)
                interface Marker
                object Named { val value: Int = 2 }
                companion object { const val DEFAULT: Int = 3 }
            }
            """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "val value: Int = 1", "init {}", "constructor(value: Int) : this()", "typealias Value = String",
    ])
    func annotationInstanceMembersRemainRejected(member: String) throws {
        let ctx = try semaContext(from: "annotation class A { \(member) }", expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0419", in: ctx)
    }

    @Test func annotationNestedInnerClassIsRejected() throws {
        let ctx = try semaContext(from: "annotation class A { inner class Inner }", expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func annotationMemberDiagnosticsAnchorAtDeclarationKeywords() throws {
        let ctx = try semaContext(from: """
            annotation class A {
                fun b() {}
                val x = 1
                constructor()
                init {}
                typealias T = Int
            }
            annotation class B {
                private fun c() {}
                internal var y = 0
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc underlines the declaring keyword of each prohibited member
        // (`fun`/`val`/`var`/`constructor`/`init`/`typealias`), one diagnostic
        // per member in source order.
        let positions = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0419" }
            .compactMap { $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start) } }
            .map { "\($0.line):\($0.column)" }
        #expect(positions == ["2:5", "3:5", "4:5", "5:5", "6:5", "9:13", "10:14"])
    }

    @Test func annotationMembersStillGetOrdinaryMemberDiagnostics() throws {
        let ctx = try semaContext(from: """
            annotation class A {
                private fun a()
                protected fun b() {}
                internal var x = 0
                override fun toString() = ""
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc applies the ordinary member checks on top of 0419:
        // visibility and override modifiers are 'not applicable inside
        // annotation class'.
        let ranges = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0401" }
            .compactMap { $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start) } }
            .map { "\($0.line):\($0.column)" }
            .sorted()
        #expect(ranges == ["2:5", "3:5", "4:5", "5:5"])
    }

    @Test func annotationMemberPropertyRequiresInitialization() throws {
        let ctx = try semaContext(from: """
            annotation class A {
                val v1 = 1
                internal val v2: Int
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        // kotlinc underlines `val` for 'property must be initialized or be
        // abstract.' — even though sibling members are initialized, annotation
        // members cannot be assigned through init blocks or constructors.
        let positions = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0424" }
            .compactMap { $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start) } }
            .map { "\($0.line):\($0.column)" }
        #expect(positions == ["3:14"])
    }

    @Test func annotationVarParameterIsRejected() throws {
        let ctx = try semaContext(from: """
            annotation class A(var x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0427", in: ctx)
    }

    @Test func valPropertySetterReportsKotlincWording() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                val x: Int
                    get() = 1
                    set(v) {}
            }
            """, expecting: [.error(atLeast: true)])
        // kotlinc: "a 'val' property cannot have a setter." at `set`.
        let diagnostics = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0005" }
        #expect(diagnostics.map(\.message) == ["a 'val' property cannot have a setter."])
        #expect(diagnostics.first?.primaryRange.map {
            let pos = ctx.sourceManager.lineColumn(of: $0.start)
            return "\(pos.line):\(pos.column)"
        } == "4:9")
    }

    // MARK: - Functional interfaces

    @Test func funInterfaceWithTwoAbstractFunctionsIsRejected() throws {
        let ctx = try semaContext(from: """
            fun interface F { fun a(); fun b() }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0406", in: ctx)
    }

    @Test func funInterfaceWithZeroAbstractFunctionsIsRejected() throws {
        let ctx = try semaContext(from: """
            fun interface F { fun a() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0406", in: ctx)
    }

    @Test func funInterfaceWithOneAbstractFunctionIsAccepted() throws {
        let ctx = try semaContext(from: """
            fun interface F { fun run(): Int; fun helper() = 1 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0406", in: ctx)
    }

    // MARK: - Value classes

    @Test func valueClassVarParameterIsRejected() throws {
        let ctx = try semaContext(from: """
            @JvmInline value class V(var x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0423", in: ctx)
    }

    @Test func dataValueClassIsRejected() throws {
        let ctx = try semaContext(from: """
            @JvmInline data value class V(val x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func sealedValueClassIsRejected() throws {
        let ctx = try semaContext(from: """
            @JvmInline sealed value class V(val x: Int)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0420", in: ctx)
    }

    @Test func fullValueClassesAcceptAbstractEmptyConstructorHierarchy() throws {
        let ctx = try semaContext(
            from: """
                abstract value class Base {
                    abstract val first: String
                    fun fakeOverridden(): String = first
                }
                abstract value class Child() : Base()
                """,
            frontendFlags: ["full-value-classes"],
            includeStdlib: true
        )

        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0420" || $0.code == "KSWIFTK-SEMA-0070"
            },
            "FullValueClasses should accept abstract value classes without primary constructor properties"
        )
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func fullValueClassesKeepJvmInlineValueClassRestrictions() throws {
        let ctx = try semaContext(
            from: "@JvmInline abstract value class Empty()",
            expecting: [.error(atLeast: true)],
            frontendFlags: ["full-value-classes"],
            includeStdlib: true
        )

        assertHasDiagnostic("KSWIFTK-SEMA-0420", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0070", in: ctx)
    }

    @Test(arguments: ["public", "private", "internal", "protected"])
    func visibilityModifierOnValueParameterIsRejected(_ modifier: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(\(modifier) value: Int)", expecting: [.error(atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(diagnostics.map(\.message) == [
            "modifier '\(modifier)' is not applicable to 'value parameter'."
        ])
    }

    @Test
    func visibilityModifierOnConstructorPropertyParameterIsAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(private val value: Int, internal var count: Int)")

        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test(arguments: [
        "private", "data", "enum", "companion", "abstract", "expect",
        "operator", "infix", "suspend", "external", "const", "lateinit",
    ])
    func modifierOnFunctionValueParameterIsRejected(_ modifier: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "fun f(\(modifier) x: Int) = x", expecting: [.error(atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(diagnostics.map(\.message) == [
            "modifier '\(modifier)' is not applicable to 'value parameter'."
        ])
    }

    @Test(arguments: [
        "data", "sealed", "enum", "companion", "inner", "expect",
        "operator", "infix", "suspend", "inline", "annotation", "value", "tailrec",
    ])
    func parameterLevelModifierOnConstructorPropertyIsRejected(_ modifier: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(\(modifier) val x: Int)", expecting: [.error(atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(diagnostics.map(\.message) == [
            "modifier '\(modifier)' is not applicable to 'value parameter'."
        ])
    }

    @Test(arguments: [
        "open", "final", "override", "actual", "external",
        "private", "internal", "protected", "lateinit", "const", "vararg",
    ])
    func propertyLevelModifierOnConstructorPropertyIsAccepted(_ modifier: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(\(modifier) val x: Int)")

        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func abstractConstructorPropertyIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: "class C(abstract val x: Int)", expecting: [.error(atLeast: true)])

        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0450" }
        #expect(diagnostics.map(\.message) == [
            "property in primary constructor cannot be declared as abstract."
        ])
    }

    @Test func noinlineAndCrossinlineRequireInlineFunction() throws {
        let plain = try semaContextWithoutStdlib(from: """
            fun f(noinline x: () -> Unit) {}
            fun g(crossinline y: () -> Unit) {}
            class C(noinline val z: () -> Unit)
            """, expecting: [.error(atLeast: true)])
        let diagnostics = plain.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0449" }
        #expect(diagnostics.count == 3)

        let inline = try semaContextWithoutStdlib(from: """
            inline fun f(noinline x: () -> Unit) {}
            inline fun g(crossinline y: () -> Unit) {}
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0449", in: inline)
    }

    @Test func valVarOnSecondaryConstructorParameterIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C {
                constructor(val x: Int)
                constructor(var y: Int, z: Int)
            }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0444" }
        #expect(diagnostics.map(\.message) == [
            "'val' on secondary constructor parameter is prohibited.",
            "'var' on secondary constructor parameter is prohibited.",
        ])
    }

    // MARK: - Setter parameter modifiers

    @Test func setterParameterModifierIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(private v) { field = v } }
            class D { var d: Int = 0; set(data v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0400" }
        #expect(diagnostics.map(\.message) == [
            "modifier 'private' is not applicable to 'value parameter'.",
            "modifier 'data' is not applicable to 'value parameter'.",
        ])
    }

    @Test func setterParameterVarargIsRejectedInsideSetter() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(vararg v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0401" }
        #expect(diagnostics.map(\.message) == [
            "modifier 'vararg' is not applicable inside 'setter'.",
        ])
    }

    @Test func setterParameterNoinlineIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(noinline v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0449" }
        #expect(diagnostics.map(\.message) == [
            "modifier is only allowed for function parameters of an inline function.",
        ])
    }

    @Test func valVarOnSetterParameterIsAParseError() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(val v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }
        #expect(diagnostics.map(\.message) == [
            "Expected parameter name.",
            "Expected ')'.",
        ])
    }

    @Test func repeatedSetterParameterModifierIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(private private v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0400"
                    && $0.message == "modifier 'private' is not applicable to 'value parameter'."
            }
        )
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0448" && $0.message == "repeated 'private'."
            }
        )
    }

    @Test func setterParameterKeepsTrailingNameToken() throws {
        // `vararg` before the real name is a modifier, not the parameter name.
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(vararg v) { field = v } }
            """)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }
        #expect(diagnostics.isEmpty)
    }

    // MARK: - Parameter modifier conflicts

    @Test func parameterModifierConflictReplacesApplicability() throws {
        // kotlinc reports the second modifier of a conflicting pair as
        // `incompatible` even though neither modifier applies to a parameter.
        let ctx = try semaContextWithoutStdlib(from: "fun f(private protected x: Int) {}", expecting: [.error(atLeast: true)])
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0400"
                    && $0.message == "modifier 'private' is not applicable to 'value parameter'."
            }
        )
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0402"
                    && $0.message == "modifier 'protected' is incompatible with 'private'."
            }
        )
    }

    @Test func constructorPropertyParameterConflictsInBothDirections() throws {
        // Legal property-level modifiers still report conflicts on the
        // parameter tokens rather than the synthesized property.
        let ctx = try semaContextWithoutStdlib(from: "class C(private protected val x: Int)", expecting: [.error(atLeast: true)])
        let conflicts = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.map(\.message) == [
            "modifier 'private' is incompatible with 'protected'.",
            "modifier 'protected' is incompatible with 'private'.",
        ])
    }

    @Test func noinlineCrossinlineParameterPairConflicts() throws {
        let ctx = try semaContextWithoutStdlib(from: "fun f(noinline crossinline x: () -> Unit) {}", expecting: [.error(atLeast: true)])
        let diagnostics = ctx.diagnostics.diagnostics
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0449" }.count == 1)
        let conflicts = diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(conflicts.map(\.message) == [
            "modifier 'noinline' is incompatible with 'crossinline'.",
            "modifier 'crossinline' is incompatible with 'noinline'.",
        ])
    }

    @Test func setterParameterConflictPair() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            class C { var c: Int = 0; set(private protected v) { field = v } }
            """, expecting: [.error(atLeast: true)])
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0400"
                    && $0.message == "modifier 'private' is not applicable to 'value parameter'."
            }
        )
        #expect(
            ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0402"
                    && $0.message == "modifier 'protected' is incompatible with 'private'."
            }
        )
    }

    // MARK: - Modifier incompatibilities

    @Test func conflictingTopLevelFunctionVisibilityModifiersAreRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: "private public fun f() = 1", expecting: [.error(atLeast: true)])
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(errors.map(\.message) == [
            "modifier 'private' is incompatible with 'public'.",
            "modifier 'public' is incompatible with 'private'.",
        ])
    }

    @Test(arguments: [
        "private public", "private internal", "private protected",
        "public internal", "public protected", "internal protected",
    ])
    func conflictingMemberVisibilityModifierPairsAreRejected(pair: String) throws {
        let ctx = try semaContextWithoutStdlib(from: "class C { \(pair) fun f() {} }", expecting: [.error(atLeast: true)])
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        let modifiers = pair.split(separator: " ")
        #expect(errors.map(\.message) == [
            "modifier '\(modifiers[0])' is incompatible with '\(modifiers[1])'.",
            "modifier '\(modifiers[1])' is incompatible with '\(modifiers[0])'.",
        ], "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "class C private public constructor()",
        "class C { private public constructor() }",
    ])
    func conflictingConstructorVisibilityModifiersAreRejected(source: String) throws {
        let ctx = try semaContextWithoutStdlib(from: source, expecting: [.error(atLeast: true)])
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0402" }
        #expect(errors.map(\.message) == [
            "modifier 'private' is incompatible with 'public'.",
            "modifier 'public' is incompatible with 'private'.",
        ])
    }

    @Test func finalOpenFunctionIsRejected() throws {
        let ctx = try semaContext(from: """
            open class C { final open fun f() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func openEnumClassIsRejected() throws {
        let ctx = try semaContext(from: """
            open enum class E { A }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func sealedTopLevelFunctionIsRejected() throws {
        let ctx = try semaContext(from: """
            sealed fun f() {}
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func protectedInsideObjectIsRejected() throws {
        let ctx = try semaContext(from: """
            object O { protected fun f() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func protectedPropertyInsideObjectIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            object O { protected val value: Int get() = 1 }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func protectedOverrideMembersInAnonymousObjectAreAccepted() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            open class Base {
                protected open fun value(): Int = 1
                protected open val label: Int get() = 1
            }
            class Holder {
                val adapter = object : Base() {
                    protected override fun value(): Int = 2
                    protected override val label: Int get() = 2
                }
            }
            """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func publicProtectedPropertyInAnonymousObjectIsRejected() throws {
        let ctx = try semaContextWithoutStdlib(from: """
            open class Base
            class Holder {
                val adapter = object : Base() {
                    public protected val value: Int = 1
                }
            }
            """, expecting: [.error(atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
    }

    @Test func constructorInsideObjectIsRejected() throws {
        let ctx = try semaContext(from: """
            object O { constructor() }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0417", in: ctx)
    }

    @Test func companionInsideObjectIsRejected() throws {
        let ctx = try semaContext(from: """
            object O { companion object C }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    @Test func internalInsideInterfaceIsRejected() throws {
        let ctx = try semaContext(from: """
            interface I { internal fun f() {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
    }

    // MARK: - Enum / data / property constraints

    @Test func enumExtendingClassIsRejected() throws {
        let ctx = try semaContext(from: """
            open class B
            enum class E : B() { A }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0405", in: ctx)
    }

    // MARK: - Interface supertypes (KUU-3233)

    @Test func interfaceExtendingClassIsRejected() throws {
        let ctx = try semaContext(from: """
            open class Base
            interface J : Base
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0438", in: ctx)
    }

    @Test func interfaceExtendingEnumOrObjectIsRejected() throws {
        let enumCtx = try semaContext(from: """
            enum class E { A }
            interface J : E
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0438", in: enumCtx)

        let objectCtx = try semaContext(from: """
            object O
            interface J : O
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0438", in: objectCtx)
    }

    @Test func interfaceExtendingInterfaceIsAccepted() throws {
        let ctx = try semaContext(from: """
            interface I
            interface J : I
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0438", in: ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func emptyDataClassIsRejected() throws {
        let ctx = try semaContext(from: """
            data class D()
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0404", in: ctx)
    }

    @Test func uninitializedMemberPropertyIsRejected() throws {
        let ctx = try semaContext(from: """
            class C { val x: Int }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func computedVarWithEmptySetterIsAccepted() throws {
        let ctx = try semaContext(from: """
            class C {
                var value: Int
                    get() = 42
                    set(value) {}
            }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func computedVarWithDefaultSetterStillNeedsInitialization() throws {
        let ctx = try semaContext(from: """
            class C {
                var value: Int
                    get() = 42
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func computedVarWithPrivateSetterStillNeedsInitialization() throws {
        let ctx = try semaContext(from: """
            class C {
                var value: Int
                    get() = 42
                    private set
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func backingFieldInComputedGetterStillNeedsInitialization() throws {
        let ctx = try semaContext(from: """
            class C {
                var value: Int
                    get() = field
                    set(value) {}
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func backingFieldInCustomSetterStillNeedsInitialization() throws {
        let ctx = try semaContext(from: """
            class C {
                var value: Int
                    get() = 42
                    set(value) { field = value }
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func interfacePropertyWithBackingFieldReferenceIsRejected() throws {
        let ctx = try semaContext(from: """
            interface I {
                var value: Int
                    get() = field
                    set(value) {}
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func interfaceComputedPropertyReportsBackingFieldMessage() throws {
        // kotlinc phrases interface storage failures as a backing-field
        // prohibition, not a missing initializer.
        let ctx = try semaContext(from: """
            interface I {
                var a: Int get() = 1
                var b: Int set(v) {}
                val c: Int get() = field
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0424" }
        #expect(diags.count == 3, "diagnostics: \(diags.map(\.message))")
        for diag in diags {
            #expect(diag.message == "property in interface cannot have a backing field.")
        }
    }

    @Test func concreteAccessorPropertyReportsInitializedMessage() throws {
        // Accessor-bearing properties are concrete, so kotlinc reports plain
        // "must be initialized" without the abstract hint.
        let ctx = try semaContext(from: """
            class C {
                var a: Int get() = 1
                val b: Int get() = field
            }
            object O { var c: Int get() = 2 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0424" }
        #expect(diags.count == 3, "diagnostics: \(diags.map(\.message))")
        for diag in diags {
            #expect(diag.message == "property must be initialized.")
        }
    }

    @Test func bodilessMemberPropertyReportsAbstractHint() throws {
        let ctx = try semaContext(from: """
            class C { var x: Int }
            abstract class D { var y: Int }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0424" }
        #expect(diags.count == 2, "diagnostics: \(diags.map(\.message))")
        for diag in diags {
            #expect(diag.message == "property must be initialized or be abstract.")
        }
    }

    @Test func abstractMemberPropertyIsAccepted() throws {
        let ctx = try semaContext(from: """
            abstract class C { abstract val x: Int }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    @Test func bodilessMemberFunctionReportsMustBeAbstract() throws {
        // kotlinc phrases a bodiless member as 'without a body must be
        // abstract'; a top-level function 'must have a body'.
        let ctx = try semaContext(from: """
            class C { fun f() }
            object O { fun g() }
            class Outer { companion object { fun h() } }
            sealed class S { fun s() }
            fun tf()
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0009" }
        #expect(diags.count == 5, "diagnostics: \(diags.map(\.message))")
        #expect(diags.prefix(4).allSatisfy {
            $0.message.hasSuffix("without a body must be abstract.")
        }, "diagnostics: \(diags.map(\.message))")
        #expect(diags.last?.message == "function 'tf' must have a body.")
    }

    @Test func bodilessFunctionDiagnosticsAnchorAtFunKeyword() throws {
        // kotlinc underlines the `fun` keyword for bodiless diagnostics, not
        // the declaration head (leading modifiers).
        let ctx = try semaContext(from: """
            private fun t1()
            abstract class C {
                private fun m1()
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let positions = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0009" }
            .compactMap { $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start) } }
            .map { "\($0.line):\($0.column)" }
        #expect(positions == ["1:9", "3:13"], "diagnostics: \(positions)")
    }

    @Test func bodilessLocalFunctionInsideMemberAlsoReportsMustBeAbstract() throws {
        // kotlinc emits both 'without a body must be abstract' and 'must have
        // a body' for a local function lexically inside a class member.
        let ctx = try semaContext(from: """
            class C {
                fun outer() { fun inner() }
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0009", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0009" }
        #expect(diags.count == 1, "diagnostics: \(diags.map(\.message))")
        #expect(diags.first?.message == "function 'inner' without a body must be abstract.")
    }

    @Test func bodilessLocalFunctionInTopLevelReportsOnlyBody() throws {
        let ctx = try semaContext(from: """
            fun outer() { fun inner() }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0009", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
    }

    @Test func externalAndAbstractLocalFunctionsAreBodilessExempt() throws {
        // kotlinc emits no bodiless diagnostic for local `external`/`abstract`
        // functions (modifier-applicability diagnostics are a separate family).
        let ctx = try semaContext(from: """
            class C {
                fun outer() {
                    external fun x()
                    abstract fun a()
                }
            }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0009", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
    }

    @Test func expectLocalFunctionStillReportsMustBeAbstract() throws {
        // `expect` exempts 'must have a body' but not 'must be abstract'.
        let ctx = try semaContext(from: """
            class C {
                fun outer() { expect fun e() }
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
        let diags = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0009" }
        #expect(diags.count == 1, "diagnostics: \(diags.map(\.message))")
        #expect(diags.first?.message == "function 'e' without a body must be abstract.")
    }

    @Test func abstractLocalFunctionInNonAbstractClassIsRejected() throws {
        // kotlinc applies 'abstract member requires abstract owner' to local
        // `abstract fun` too, keyed on the enclosing class's abstractness.
        let ctx = try semaContext(from: """
            class C { fun m() { abstract fun c() } }
            object O { fun m() { abstract fun o() } }
            open class OC { fun m() { abstract fun oc() } }
            class Outer { class Inner { fun m() { abstract fun i() } } }
            fun tf() { class LC { fun m() { abstract fun lc() } } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-MODIFIER-CONFLICT"
        }
        #expect(diags.count == 5, "diagnostics: \(diags.map(\.message))")
        #expect(diags.map(\.message).sorted() == [
            "abstract function 'c' in non-abstract class 'C'.",
            "abstract function 'i' in non-abstract class 'Inner'.",
            "abstract function 'lc' in non-abstract class 'LC'.",
            "abstract function 'o' in non-abstract class 'O'.",
            "abstract function 'oc' in non-abstract class 'OC'.",
        ], "diagnostics: \(diags.map(\.message))")
    }

    @Test func externalLocalFunctionIsAcceptedLikeKotlinc() throws {
        // kotlinc accepts `external` on local functions with no diagnostic
        // at all (unlike other modifiers it never reaches not-applicable).
        let ctx = try semaContext(from: """
            fun outer() { external fun a(): Int }
            class C { fun m() { external fun b(): Int } }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0426", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0009", in: ctx)
    }

    @Test func abstractLocalFunctionInAbstractOwnerIsAccepted() throws {
        // Interfaces, enum classes and abstract classes may host abstract
        // members, so kotlinc exempts local `abstract fun` inside them — and
        // a top-level function has no enclosing class at all.
        let ctx = try semaContext(from: """
            abstract class A { fun m() { abstract fun a() } }
            interface I { fun m() { abstract fun i() } }
            enum class E { X; fun m() { abstract fun e() } }
            fun tf() { abstract fun t() }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-MODIFIER-CONFLICT", in: ctx)
    }

    @Test func bodiedExternalLocalFunctionIsRejected() throws {
        // kotlinc reports 'external declaration cannot have a body' on any
        // external function that carries one — local or not, class or not.
        let ctx = try semaContext(from: """
            fun outer() { external fun a() { } }
            class C { fun m() { external fun b() { } } }
            fun outer2() { external fun c(): Int }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-EXTERNAL"
        }
        #expect(diags.count == 2, "diagnostics: \(diags.map(\.message))")
        #expect(diags.allSatisfy {
            $0.message == "external declaration cannot have a body."
        }, "diagnostics: \(diags.map(\.message))")
    }

    @Test func bodiedAbstractLocalFunctionInsideClassIsRejected() throws {
        // kotlinc reports 'with a body cannot be abstract' on a local
        // `abstract fun` whenever a class encloses it — regardless of the
        // owner's abstractness — but never inside a top-level function.
        let ctx = try semaContext(from: """
            class C { fun m() { abstract fun c() { } } }
            abstract class A { fun m() { abstract fun a() { } } }
            interface I { fun m() { abstract fun i() { } } }
            fun tf() { abstract fun t() { } }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let diags = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-ABSTRACT"
        }
        #expect(diags.count == 3, "diagnostics: \(diags.map(\.message))")
        #expect(diags.map(\.message).sorted() == [
            "function 'a' with a body cannot be abstract.",
            "function 'c' with a body cannot be abstract.",
            "function 'i' with a body cannot be abstract.",
        ], "diagnostics: \(diags.map(\.message))")
    }

    @Test func initBlockInitializedPropertyIsAccepted() throws {
        let ctx = try semaContext(from: """
            class C { val x: Int
                init { x = 1 } }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0424", in: ctx)
    }

    // MARK: - Expressions

    @Test func nonThrowableCatchIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { try {} catch (e: String) {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0413", in: ctx)
    }

    @Test func throwableCatchIsAccepted() throws {
        let ctx = try semaContext(from: """
            fun f() { try {} catch (e: Exception) {} }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0413", in: ctx)
    }

    @Test func nonThrowableThrowIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { throw "oops" }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0414", in: ctx)
    }

    /// The messages used to embed the internal `Class#<symbol id>` debug form,
    /// which is meaningless to users and shifts whenever any stdlib symbol is
    /// added.
    @Test func nonThrowableDiagnosticsNameTheOffendingClass() throws {
        let ctx = try semaContext(from: """
            class Handled
            fun thrower() { throw Handled() }
            fun catcher() { try {} catch (e: Handled) {} }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let messages = ctx.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0413" || $0.code == "KSWIFTK-SEMA-0414" }
            .map(\.message)
        #expect(messages.count == 2, "\(messages)")
        #expect(messages.allSatisfy { $0.contains("'Handled'") && !$0.contains("Class#") }, "\(messages)")
    }

    @Test func throwableThrowIsAccepted() throws {
        let ctx = try semaContext(from: """
            fun f() { throw Exception() }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0414", in: ctx)
    }

    @Test func disjointIsCheckIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f(x: Int) = x is String
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0415", in: ctx)
    }

    @Test func genericStarIsCheckIsAccepted() throws {
        let ctx = try semaContext(from: """
            interface Flow<out T>
            class Impl<T>(val source: Flow<T>) : Flow<T>
            fun <T> f(source: Flow<T>) = source is Impl<*>
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0415", in: ctx)
    }

    @Test func constructorDelegationCycleIsRejected() throws {
        let ctx = try semaContext(from: """
            class C {
                constructor(x: Int) : this(x.toString())
                constructor(s: String) : this(s.length)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0412", in: ctx)
    }

    // MARK: - Valid constructs stay silent

    @Test func validDeclarationsAreAccepted() throws {
        let ctx = try semaContext(from: """
            class Outer { inner class In(val x: Int) }
            object O { const val K = 1 }
            annotation class A(val x: Int, val s: String, val k: kotlin.reflect.KClass<*>)
            fun interface FI { fun run(): Int }
            @JvmInline value class V(val x: Int)
            data class D(val x: Int)
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0401", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0402", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0403", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0404", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0406", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0411", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0420", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0423", in: ctx)
    }

    @Test func inlineTopLevelGetterOnlyPropertiesAreAccepted() throws {
        let ctx = try semaContext(from: """
            public inline val Short.highByte: Byte get() = 0
            inline val answer: Int get() = 42
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineTopLevelVarWithCustomAccessorsIsAccepted() throws {
        let ctx = try semaContext(from: """
            var backing = 1
            private inline var value: Int
                get() = backing + 10000
                set(v) { backing = v + 100 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineMemberVarWithCustomAccessorsIsAccepted() throws {
        let ctx = try semaContext(from: """
            class C {
                private var backing = 0
                private inline var value: Int
                    get() = backing
                    set(v) { backing = v }
            }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineExtensionVarWithCustomAccessorsIsAccepted() throws {
        let ctx = try semaContext(from: """
            inline var Int.value: Int
                get() = this + 1
                set(v) {}
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineOpenMemberPropertyIsRejected() throws {
        let ctx = try semaContext(from: """
            open class C {
                open inline val value: Int get() = 42
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineTopLevelPropertyWithInitializerIsRejected() throws {
        let ctx = try semaContext(from: """
            inline val answer: Int = 42
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineOverrideInFinalClassIsAccepted() throws {
        // KUU-4110: `override` in a final class is effectively final, so
        // kotlinc permits `inline` on its backing-field-less accessors.
        let ctx = try semaContext(from: """
            interface A { val zero: Int }
            class B : A { override inline val zero: Int get() = 0 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineOverrideInNonSubclassableOwnersIsAccepted() throws {
        // Objects, companion objects, enum entries, and anonymous object
        // literals cannot be subclassed, so their `override` members are
        // effectively final.
        let ctx = try semaContext(from: """
            interface A { val zero: Int }
            object O : A { override inline val zero: Int get() = 0 }
            class C { companion object : A { override inline val zero: Int get() = 0 } }
            enum class E : A { A2 { override inline val zero: Int get() = 0 } }
            val anon = object : A { override inline val zero: Int get() = 0 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineOverrideInSubclassableOwnersIsRejected() throws {
        // `override` without `final` stays virtual where the owner can be
        // subclassed: open/abstract/sealed classes and enum classes.
        for owner in ["open class", "abstract class", "sealed class", "enum class"] {
            let body = owner.hasPrefix("enum")
                ? "E1; override inline val zero: Int get() = 0"
                : "override inline val zero: Int get() = 0"
            let ctx = try semaContext(from: """
                interface A { val zero: Int }
                \(owner) B : A { \(body) }
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        }
    }

    @Test func inlineOpenInFinalClassIsAccepted() throws {
        // `open` has no effect on a final class (kotlinc warns but accepts),
        // so the member is effectively final and may be inlined.
        let ctx = try semaContext(from: """
            class C { open inline val value: Int get() = 42 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlinePrivateInterfacePropertyIsAccepted() throws {
        // Private interface members are effectively final.
        let ctx = try semaContext(from: """
            interface I { private inline val x: Int get() = 1 }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineInterfacePropertyIsRejected() throws {
        let ctx = try semaContext(from: """
            interface I { inline val x: Int get() = 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineMemberPropertyUsingFieldIsRejected() throws {
        // A resolved `field` reference inside an accessor materializes a
        // backing field, so `inline` remains inapplicable.
        let ctx = try semaContext(from: """
            class C { inline val x: Int get() = field }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineVarWithFieldAccessorIsRejected() throws {
        let ctx = try semaContext(from: """
            var backing = 0
            inline var value: Int
                get() = backing
                set(v) { field = v }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineGetterOnlyVarIsRejected() throws {
        // A `var` needs both accessors inlined; the implicit setter would
        // use the backing field.
        let ctx = try semaContext(from: """
            var backing = 0
            inline var value: Int get() = backing
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func inlineLocalVariableIsRejected() throws {
        let ctx = try semaContext(from: """
            fun f() { inline val x = 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func privateMembersOfAnonymousObjectsAreAccepted() throws {
        // Regression: object-literal member prefixes share the local
        // declaration parser — `private` there is legal.
        let ctx = try semaContext(from: """
            fun f(): Iterator<Int> {
                val it = object : Iterator<Int> {
                    private var index = 0
                    override fun hasNext(): Boolean = index < 1
                    override fun next(): Int = index
                }
                return it
            }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
    }

    @Test func lateinitLocalVarIsAccepted() throws {
        let ctx = try semaContext(from: """
            fun f() { lateinit var s: String; s = "x" }
            """, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0400", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0418", in: ctx)
    }
}
#endif
