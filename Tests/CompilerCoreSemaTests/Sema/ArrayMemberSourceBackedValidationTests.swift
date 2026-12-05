#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayMemberSourceBackedValidationTests {
    private func runSemaOn(_ source: String, includeStdlib: Bool = true) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: includeStdlib)
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    @Test func mismatchedCopyIntoDestinationIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = arrayOf("x", "y")
            a.copyInto(dst)
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func copyIntoPrimitiveDestinationIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = IntArray(2)
            a.copyInto(dst)
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedCopyOfSizeIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            println(a.copyOf("x"))
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedCopyOfRangeBoundsAreRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            println(a.copyOfRange("x", 1))
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedContainsElementIsRejected() {
        for decl in ["arrayOf(1, 2)", "intArrayOf(1, 2)"] {
            let ctx = runSemaOn("""
            fun main() {
                val a = \(decl)
                println(a.contains("x"))
            }
            """)
            #expect(ctx.diagnostics.hasError, "\(decl) diagnostics: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func validCallsStillCompile() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = arrayOf(0, 0)
            a.copyInto(dst)
            println(a.copyOf(4))
            println(a.copyOfRange(0, 1))
            println(a.contains(2))
            println(a.contains(9))
            val star: Array<*> = arrayOf(1)
            val anyDst: Array<Any?> = arrayOf("x", "y")
            star.copyInto(anyDst)
            val ia = intArrayOf(1, 2)
            println(ia.contains(2))
            val idst = IntArray(2)
            ia.copyInto(idst)
        }
        """)
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test func fallbackCopyOfAndRangePreserveGenericAndPrimitiveArrayTypes() {
        let ctx = runSemaOn("""
        fun verify(strings: Array<String>, numbers: IntArray) {
            val genericCopy: Array<String> = strings.copyOf()
            val genericRange: Array<String> = strings.copyOfRange(0, 1)
            val primitiveCopy: IntArray = numbers.copyOf()
            val primitiveRange: IntArray = numbers.copyOfRange(0, 1)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func fallbackRejectsCopyOfSizeTypeMismatchWithoutBundledExtensions() {
        let ctx = runSemaOn("""
        fun verify(strings: Array<String>) {
            strings.copyOf("x")
        }
        """, includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func fallbackRejectsCopyOfRangeBoundTypeMismatchWithoutBundledExtensions() {
        let ctx = runSemaOn("""
        fun verify(strings: Array<String>) {
            strings.copyOfRange("x", 1)
        }
        """, includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func userDefinedCopyOfExtensionWinsOverArrayFallback() {
        let ctx = runSemaOn("""
        fun Array<String>.copyOf(label: String): String = label
        fun verify(strings: Array<String>): String = strings.copyOf("user")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
