#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendArrayEdgeCasesTests {

    @Test func testReifiedInlineGenericArraySortBoxesPrimitiveElements() throws {
        let source = """
        inline fun <reified T : Comparable<T>> sortThree(x: T, y: T, z: T): Triple<T, T, T> {
            val a = arrayOf(x, y, z)
            a.sort()
            return Triple(a[0], a[1], a[2])
        }

        fun <T : Comparable<T>> sortThreeRegular(x: T, y: T, z: T): Triple<T, T, T> {
            val a = arrayOf(x, y, z)
            a.sort()
            return Triple(a[0], a[1], a[2])
        }

        fun main() {
            println(sortThree(77444, -12, 0))
            println(sortThree("z", "a", "m"))
            println(sortThreeRegular(77444, -12, 0))
            val direct = arrayOf(77444, -12, 0)
            direct.sort()
            println(direct.toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ReifiedInlineGenericArraySort",
            expected: "(-12, 0, 77444)\n(a, m, z)\n(-12, 0, 77444)\n[-12, 0, 77444]\n"
        )
    }
}

@Suite
struct CodegenBackendGenericVarargBoxingTests {
    @Test
    func genericIdentityDoesNotReexecuteBoundedValueClassInitializerWithoutStdlib() throws {
        try assertKotlinOutput(
            """
            annotation class JvmInline
            @JvmInline
            value class IC<T: Int>(val i: T) {
                init { counter += i }
            }
            var counter = 0
            fun <T> id(t: T) = t

            fun main() {
                val ic = IC(42)
                counter = 0
                id(ic)
                if (counter != 0) {
                    val failure: Any? = null
                    failure!!
                }
            }
            """,
            moduleName: "KUU3409GenericValueClassInitWithoutStdlib",
            expected: "",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }

    @Test
    func boundedGenericValueClassInitializerControlWithoutIdentityCall() throws {
        try assertKotlinOutput(
            """
            annotation class JvmInline
            @JvmInline
            value class IC<T: Int>(val i: T) {
                init { counter += i }
            }
            var counter = 0

            fun main() {
                val ic = IC(42)
                if (counter != 42) {
                    val failure: Any? = null
                    failure!!
                }
                counter = 0
            }
            """,
            moduleName: "KUU3409GenericValueClassInitControlWithoutIdentity",
            expected: "",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }

    @Test
    func primitiveAndBoundedValueClassValuesAreBoxedIntoGenericVararg() throws {
        try assertKotlinOutput(
            """
            fun <T> anyVararg(vararg x: T): Boolean = x[0] == 123f
            fun boxingNullablePrimitiveToAny(x: Float?) = x !== null && anyVararg(x)
            fun boxingPrimitiveToAny(x: Float) = anyVararg(x)
            value class InlineFloat(val value: Float)
            fun <T : InlineFloat> valueClassAnyVararg(vararg x: T): Boolean = x[0].value == 123f
            fun boxingInlineClassToAny(x: InlineFloat) = valueClassAnyVararg(x)

            fun main() {
                println(boxingPrimitiveToAny(123f))
                println(boxingNullablePrimitiveToAny(123f))
                println(boxingNullablePrimitiveToAny(null))
                println(boxingInlineClassToAny(InlineFloat(123f)))
            }
            """,
            moduleName: "KUU2922GenericVarargBoxing",
            expected: "true\ntrue\nfalse\ntrue\n"
        )
    }
}
#endif
