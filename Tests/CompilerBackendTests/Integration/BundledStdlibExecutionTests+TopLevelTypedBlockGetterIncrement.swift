import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testTopLevelTypedBlockGetterIncrementAtO2() throws {
        try compileAndRunKotlin(
            """
            var holder = ""

            var globalA: A = A(-1)
                get(): A {
                    holder += "getA"
                    return field
                }

            class A(val p: Int) {
                var prop = this
                operator fun inc(): A = A(p + 1)
            }

            fun box(): String {
                globalA = A(1)
                ++(globalA.prop)
                return if (holder == "getA" && globalA.prop.p == 2) "OK" else "FAIL:$holder"
            }

            fun main() { println(box()) }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU2390TypedGetterIncrementO2",
            optLevel: .O2
        )
    }
}
