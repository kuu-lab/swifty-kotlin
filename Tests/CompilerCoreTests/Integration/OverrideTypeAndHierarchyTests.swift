@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InterfaceDiamondSemaTests {
    @Test
    func subinterfaceOverrideSatisfiesDirectParentDiamond() throws {
        let source = """
        interface BK { fun foo(): String = "10" }
        interface KTrait: BK { override fun foo() = "30" }
        class A : BK, KTrait {}

        interface KLeft : KTrait
        interface KRight : KTrait
        interface KJoined : KLeft, KRight
        class SharedPaths : BK, KJoined {}

        open class Implementation : BK { override fun foo() = "implemented" }
        open class Intermediate : Implementation()
        class Covered : Intermediate(), BK

        interface Base { fun bar(): String = "base" }
        interface Left: Base { override fun bar() = "left" }
        interface Right: Base { override fun bar() = "right" }
        class Diamond: Left, Right {}

        fun main() { println(A().foo()) }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let diamondConflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(diamondConflicts.count == 1)
        #expect(diamondConflicts.first?.message.contains("class 'Diamond'") == true)

        let unexpectedErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code != "KSWIFTK-SEMA-0171"
        }
        #expect(unexpectedErrors.isEmpty, "Unexpected diagnostics: \(unexpectedErrors)")
    }

    @Test
    func mixedAbstractAndConcreteInterfaceMethodsRequireOverride() throws {
        let source = """
        interface I1 { fun g(): Int }
        interface I2 { fun g(): Int = 2 }
        class E : I1, I2
        class F : I1, I2 { override fun g() = 3 }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(conflicts.count == 1)
        #expect(conflicts.first?.message == "class 'E' must override 'g' because it inherits multiple interface methods for it.")
    }

    @Test
    func pureAbstractInterfaceCollisionStaysOnAbstractMemberPath() throws {
        let source = """
        interface I1 { fun g(): Int }
        interface I3 { fun g(): Int }
        class E : I1, I3
        abstract class AC : I1, I3
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
            let abstractErrors = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-ABSTRACT"
            }
            #expect(abstractErrors.count == 1)
        }
    }

    @Test
    func abstractClassObjectAndInterfaceAlsoRequireDiamondOverride() throws {
        let source = """
        interface I1 { fun g(): Int }
        interface I2 { fun g(): Int = 2 }
        object O : I1, I2
        abstract class AC : I1, I2
        interface J : I1, I2
        interface Resolved : I1, I2 { override fun g(): Int }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(conflicts.map(\.message).sorted() == [
            "class 'AC' must override 'g' because it inherits multiple interface methods for it.",
            "interface 'J' must override 'g' because it inherits multiple interface methods for it.",
            "object 'O' must override 'g' because it inherits multiple interface methods for it.",
        ])
    }

    @Test
    func nestedObjectDiamondUsesEnclosingQualifiedName() throws {
        let source = """
        interface I1 { fun g(): Int }
        interface I2 { fun g(): Int = 2 }
        class Outer { object Inner : I1, I2 }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(conflicts.count == 1)
        #expect(conflicts.first?.message == "object 'Outer.Inner' must override 'g' because it inherits multiple interface methods for it.")
    }

    @Test
    func diamondWithSameNamedExtensionOverloadsInCommonAncestor() throws {
        // KUU-3959 / KUU-4011: every path reaches the same declarations, so
        // overloads that differ only by receiver must not count as conflicts.
        let source = """
        class Entities
        interface Tag {
            operator fun Entities.unaryPlus() {}
            operator fun String.unaryPlus() {}
        }
        interface A : Tag
        interface B : Tag
        interface C : A, B
        fun main() { println("ok") }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
    }

    @Test
    func diamondWithMixedAbstractConcreteExtensionOverloads() throws {
        // KUU-3959: one abstract + one concrete overload on different receivers.
        let source = """
        interface T {
            operator fun String.unaryPlus()
            operator fun Int.unaryPlus() {}
        }
        interface A : T
        interface B : T
        interface C : A, B
        fun main() { println("ok") }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
    }

    @Test
    func threeWayDiamondWithExtensionOverloads() throws {
        // KUU-4081: three paths converging on the same overloaded ancestors.
        let source = """
        interface T {
            operator fun String.unaryPlus() {}
            operator fun Int.unaryPlus() {}
        }
        interface A : T
        interface B : T
        interface C : T
        interface D : A, B, C
        fun main() { println("ok") }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
    }

    @Test
    func extensionMembersWithDifferentReceiversAcrossInterfacesDoNotConflict() throws {
        let source = """
        interface T1 { fun String.m() {} }
        interface T2 { fun Int.m() {} }
        class C : T1, T2
        fun main() { println("ok") }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
    }

    @Test
    func sameExtensionSignatureAcrossInterfacesStillConflicts() throws {
        // Same receiver + same signature from two unrelated interfaces is a
        // real conflict — the dispatch key fix must not hide it.
        let source = """
        interface T1 { fun String.m() {} }
        interface T2 { fun String.m() {} }
        class C : T1, T2
        class OK : T1, T2 { override fun String.m() {} }
        fun main() { println("ok") }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(conflicts.count == 1)
        #expect(conflicts.first?.message == "class 'C' must override 'm' because it inherits multiple interface methods for it.")
    }

    @Test
    func privateMembersDoNotParticipateInDiamondConflicts() throws {
        // KUU-4494: private members are not inherited, so a private
        // declaration in a sibling interface or superclass must not count
        // as a competing implementation (kt2477 / KT-2477 semantics).
        let source = """
        interface A { val c: String get() = "OK" }
        interface B { private val c: String get() = "FAIL" }
        open class C { private val c: String = "FAIL" }
        class D : C(), A, B { val b = c }

        interface P { private fun foo(): String = "FAIL" }
        interface Q { private fun foo(): String = "FAIL" }
        class E : P, Q
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0171" }))
    }

    @Test
    func localClassAndAnonymousObjectRequireDiamondOverride() throws {
        let source = """
        interface I1 { fun g(): Int }
        interface I2 { fun g(): Int = 2 }
        fun f() {
            class LC : I1, I2
            val o = object : I1, I2 { }
            class LOK : I1, I2 { override fun g() = 1 }
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0171", atLeast: true)], includeStdlib: true)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0171"
        }
        #expect(conflicts.map(\.message).sorted() == [
            "class '<anonymous>' must override 'g' because it inherits multiple interface methods for it.",
            "class 'LC' must override 'g' because it inherits multiple interface methods for it.",
        ])
    }
}

#if canImport(Testing)
@Suite struct OpenFinalOverrideGenericReturnTests {

    @Test func testOpenFinalOverrideGenericReturnSema() throws {
        let sources: [String] = [
            // testWidenedGenericListOverrideIsRejected
            """
            package sample0
                    open class ListProvider<T> {
                        open fun items(): List<T> = emptyList()
                    }
                    class Widened : ListProvider<String>() {
                        override fun items(): List<Any> = emptyList()
                    }

            """,

            // testCovariantGenericListOverrideIsAccepted
            """
            package sample1
                    open class ListProvider<T> {
                        open fun items(): List<T> = emptyList()
                    }
                    class Narrowed : ListProvider<Number>() {
                        override fun items(): List<Int> = emptyList()
                    }

            """,

            // testWidenedTypeParameterReturnOverrideIsRejected
            """
            package sample2
                    open class ValueHolder<T> {
                        open fun value(): T = throw RuntimeException()
                    }
                    class Widened : ValueHolder<String>() {
                        override fun value(): Any = "x"
                    }

            """,

            // testGenericInterfaceOverrideWithSameTypeParameterIsAccepted
            """
            package sample3
                    interface Seq<out T> {
                        operator fun iterator(): Iterator<T>
                    }
                    class MySeq<T>(val it: Iterator<T>) : Seq<T> {
                        override fun iterator(): Iterator<T> = it
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: true)

        // testWidenedGenericListOverrideIsRejected

        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)

                    assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-RETURN", in: sampleDiags)

        }
        // testCovariantGenericListOverrideIsAccepted

        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)

                    assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-RETURN", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
        // testWidenedTypeParameterReturnOverrideIsRejected

        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)

                    assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE-RETURN", in: sampleDiags)

        }
        // testGenericInterfaceOverrideWithSameTypeParameterIsAccepted

        do {
            let sample3Path = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)

                    assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE-RETURN", in: sampleDiags)
                    #expect(!sampleDiags.hasError)

        }
    }

}

/// KUU-3684: an extension property can never implement a non-extension
/// interface member, so a same-named interface member must not demand
/// `override` on the extension.
@Suite struct ExtensionPropertyOverrideMatchTests {
    @Test func privateExtensionPropertyIgnoresSameNamedInterfaceMember() throws {
        let source = """
        interface Named {
            val length: Int
        }
        class Box(val size: Int)
        class C : Named {
            private val Box.length: Int
                get() = size
            override val length: Int get() = 2
        }
        """
        let context = try semaContext(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
    }

    @Test func nonExtensionPropertyIgnoresSameNamedInterfaceExtensionMember() throws {
        let source = """
        class Box(val size: Int)
        interface Named {
            val Box.length: Int
        }
        class C : Named {
            override val Box.length: Int get() = 2
            val length: Int get() = 1
        }
        """
        let context = try semaContext(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
    }

    @Test func extensionPropertyStillRequiresOverrideForInterfaceExtensionMember() throws {
        let source = """
        class Box(val size: Int)
        interface Named {
            val Box.length: Int
        }
        class C : Named {
            val Box.length: Int get() = 2
        }
        """
        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE", atLeast: true)], includeStdlib: false)

        assertHasDiagnostic("KSWIFTK-SEMA-OVERRIDE", in: context)
    }
}
#endif
