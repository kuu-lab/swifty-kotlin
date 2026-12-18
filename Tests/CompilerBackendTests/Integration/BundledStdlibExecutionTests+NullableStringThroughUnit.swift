@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testNullableStringPlusPrefersApplicableOperator(allowDefaultStdlibLibrary: Bool) throws {
        let sources = [
            """
            package stringplus.original
            operator fun String?.plus(p: String): String {
                return "" + this
            }
            fun test(a: String?, b: String): String {
                return a + b
            }
            fun box() = test("OK", " Fail")
            """,
            """
            package stringplus.minimal
            operator fun String?.plus(other: String): String = "CUSTOM"
            fun combine(left: String?, right: String): String = left + right
            fun box(): String = if (combine("O", "K") == "CUSTOM") "OK" else "FAIL"
            """,
            """
            package stringplus.control
            operator fun Int?.plus(other: String): String = "CUSTOM"
            fun combine(left: Int?, right: String): String = left + right
            fun box(): String = if (combine(1, "K") == "CUSTOM") "OK" else "FAIL"
            """,
            """
            package stringplus.concat
            fun box(): String = "O" + "K"
            """,
            """
            import stringplus.original.box as originalBox
            import stringplus.minimal.box as minimalBox
            import stringplus.control.box as controlBox
            import stringplus.concat.box as concatBox

            fun main() {
                println(originalBox())
                println(minimalBox())
                println(controlBox())
                println(concatBox())
            }
            """,
        ]

        do {
            let optLevel = TestOptimization.defaultLevel
            try compileAndRunKotlinSources(
                sources,
                expectedOutput: "OK\nOK\nOK\nOK\n",
                moduleName: "NullableStringPlusOverride",
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
                optLevel: optLevel
            )
        }
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testNullableUnitValues(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.typeOf

            class UnitReceiver { fun touch() {} }

            fun emptyUnit(): Unit? = null
            fun presentUnit(): Unit? = Unit
            fun main() {
                var unit: Unit? = null
                println(unit)
                println(emptyUnit())
                println(unit?.toString())
                println(unit ?: Unit)
                val erased: Any? = unit
                println(erased)
                unit = Unit
                println(unit)
                println(unit?.toString())
                println(presentUnit())
                val boxed: Any? = unit
                println(boxed)
                unit = null
                println(unit)
                val absent: UnitReceiver? = null
                val present: UnitReceiver? = UnitReceiver()
                println(absent?.touch())
                println(present?.touch())
                val callback: () -> Unit? = { null }
                println(callback())
                println(typeOf<Unit?>().isMarkedNullable)
                println(typeOf<Unit>().isMarkedNullable)
            }
            """,
            expectedOutput: "null\nnull\nnull\nkotlin.Unit\nnull\nkotlin.Unit\nkotlin.Unit\nkotlin.Unit\nkotlin.Unit\nnull\nnull\nkotlin.Unit\nnull\ntrue\nfalse\n",
            moduleName: "NullableUnit",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
