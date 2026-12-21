#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendPropertyDelegateEdgeCasesTests {

    @Test
    func testCodegenTrailingLambdaDelegatesAcrossPropertyScopes() throws {
        let source = """
        import kotlin.reflect.KProperty
        class MyLazy<T>(private val initializer: () -> T) {
            private var cached: Any? = null
            private var done: Boolean = false
            operator fun getValue(thisRef: Any?, property: KProperty<*>): T {
                if (!done) { cached = initializer(); done = true }
                @Suppress("UNCHECKED_CAST")
                return cached as T
            }
        }
        fun <T> myLazy(initializer: () -> T): MyLazy<T> = MyLazy(initializer)
        var evaluations = 0
        val top: String by MyLazy { val value = "top"; value }
        val evaluated: Int by myLazy { evaluations = evaluations + 1; evaluations }
        val parenthesizedCtor: String by MyLazy({ "parenthesized-ctor" })
        val parenthesizedFactory: String by myLazy({ "parenthesized-factory" })
        class Box(val prefix: String) {
            val member: String by myLazy { val value = prefix; value + "-member" }
        }
        fun local(prefix: String): String {
            val value: String by myLazy { val localValue = prefix; localValue + "-local" }
            return value
        }
        fun main() {
            println(top)
            println(evaluated)
            println(evaluated)
            println(evaluations)
            println(Box("member").member)
            println(local("capture"))
            println(parenthesizedCtor)
            println(parenthesizedFactory)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "TrailingLambdaDelegatesAcrossScopes",
            expected:
                """
                top
                1
                1
                1
                member-member
                capture-local
                parenthesized-ctor
                parenthesized-factory
                """ + "\n"
        )
    }

    @Test
    func testCallableReferencesInConditionalLazyDelegates() throws {
        let source = """
        fun foo(): Int = 1
        fun bar(): Int = 2
        class Test(b: Boolean) {
            val test_1 by lazy { val a = if (b) { ::foo } else { ::bar }; a }
            val test_2 by lazy { val a = if (b) ::foo else ::bar; a }
            val test_3 by lazy { val a = when { b -> { ::foo } else -> { ::bar } }; a }
        }
        fun main() {
            println(Test(true).test_1())
            println(Test(false).test_1())
            println(Test(true).test_2())
            println(Test(false).test_2())
            println(Test(true).test_3())
            println(Test(false).test_3())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CallableReferencesInConditionalLazyDelegates",
            expected: "1\n2\n1\n2\n1\n2\n"
        )
    }

    @Test
    func testCodegenCompilesLazyDelegateCapturedByNestedLambda() throws {
        let source = """
        fun main() {
            val value by lazy { 42 }
            val read = { value }
            println(read())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "LazyDelegateCapturedByNestedLambda",
            expected:
                """
                42
                """ + "\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testCodegenLocalCustomDelegateReturnsUnboxedInt() throws {
        let source = """
        class IntProp {
            operator fun getValue(thisRef: Any?, property: Any?): Int = 42
        }
        fun main() {
            val x by IntProp()
            println(x)
            println(x + 1)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "LocalDelegateInt",
            expected:
                """
                42
                43
                """ + "\n"
        )
    }

    @Test
    func testCodegenLocalCustomDelegateReturnsString() throws {
        let source = """
        class StringProp {
            operator fun getValue(thisRef: Any?, property: Any?): String = "hello"
        }
        fun main() {
            val x by StringProp()
            println(x)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "LocalDelegateString",
            expected:
                """
                hello
                """ + "\n"
        )
    }
}
#endif
