#if canImport(Testing)
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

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
