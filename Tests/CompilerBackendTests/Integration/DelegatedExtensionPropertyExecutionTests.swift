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
}
