import Testing

extension CodegenBackendArrayListConstructorTests {
    @Test
    func userArrayListClassKeepsItsConstructor() throws {
        try assertKotlinOutput(
            """
            class ArrayList(val value: Int)
            fun main() {
                println(ArrayList(7).value)
            }
            """,
            moduleName: "UserArrayListConstructorName",
            expected: "7\n"
        )
    }
}
