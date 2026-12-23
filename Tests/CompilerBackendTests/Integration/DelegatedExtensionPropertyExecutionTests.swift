import Testing

@Suite(.serialized)
struct DelegatedExtensionPropertyExecutionTests {

    @Test func testCustomPropertyReferenceDelegateOperators() throws {
        let source = """
        var x: String
            get() = throw Exception("x's getter should not be called")
            set(_) { throw Exception("x's setter should not be called") }

        var y: String by ::x
        var storage = "Fail"
        operator fun Any.getValue(thisRef: Any?, property: Any?): String = storage
        operator fun Any.setValue(thisRef: Any?, property: Any?, value: String) { storage = value }

        fun box(): String {
            y = "OK"
            return y
        }

        fun main() {
            println(box())
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "OK\n",
            moduleName: "KUU2132CustomPropertyReferenceDelegate"
        )
    }

    @Test func testSameNamedExtensionDelegatesHaveSeparateStorage() throws {
        let source = """
        open class C
        object O : C()
        object K : C()

        class Delegate(private val value: String) {
            operator fun getValue(thisRef: C, property: Any): String = value
        }

        val O.prop by Delegate("O")
        val K.prop by Delegate("K")

        fun main() {
            print(O.prop + K.prop)
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "OK",
            moduleName: "KUU2132SameNamedExtensionDelegates"
        )
    }

    @Test func testDelegatedExtensionPropertyCanUsePropertyReferenceAsDelegate() throws {
        let source = """
        val x: String.() -> String = { this }
        val String.y: String.() -> String
            get() = { this + this@y }

        val String.c: String.() -> String by String::y
        val String.d: (String) -> String by String::y

        fun main() {
            val a: (String) -> String by ::x
            val b: String.() -> String by ::x
            print(a("1") + "2".b() + "4".c("3") + "6".d("5"))
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "123456",
            moduleName: "KUU2132DelegatedByExtensionPropertyReference"
        )
    }

    @Test func testMemberExtensionDelegateCanUseMutablePropertyReference() throws {
        let source = """
        class A { var x: String = "Fail" }

        class C {
            var A.y: String by A::x

            fun setAndRead(a: A): String {
                a.y = "OK"
                return a.y
            }
        }

        fun main() {
            print(C().setAndRead(A()))
        }
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "OK",
            moduleName: "KUU2132MemberExtensionPropertyReference"
        )
    }
}
