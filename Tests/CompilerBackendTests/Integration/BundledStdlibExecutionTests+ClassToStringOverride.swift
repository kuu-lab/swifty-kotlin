import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testValueClassSynthesizedToString() throws {
        try compileAndRunKotlin(
            try diffCaseSource("value_class_synthesized_to_string.kt", file: #filePath),
            expectedOutput:
                """
                VC(v=5)
                VC(v=5)
                custom5
                WS(s=abc)
                [VC(v=1), VC(v=2)]
                template=VC(v=6)
                VC(v=7)
                VC(v=7)
                Meters(v=1.5)
                Maybe(v=null)
                Maybe(v=9)
                Nested(n=8)
                Holder(value=VC(v=10))
                true
                5
                """ + "\n",
            moduleName: "KUU1254ValueClassToString",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test(arguments: [true, false])
    func testInheritedToStringVirtualCallUsesFlatStringABI(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            """
            open class Base {
                final override fun toString(): String = "OK"
                final override fun hashCode(): Int = 42
                final override fun equals(other: Any?): Boolean = false
            }
            data class DataClass(val field: String) : Base()

            abstract class Root {
                final override fun toString(): String = "ROOT"
            }
            abstract class Mid : Root()
            data class DeepChild(val field: String) : Mid()

            open class OpenBase {
                override fun toString(): String = "open-base"
            }
            data class OpenChild(val field: String) : OpenBase()

            class Plain : Base()

            fun main() {
                val d = DataClass("x")
                println(d.toString())
                println(d.hashCode())
                println(d.equals(d))
                println(DeepChild("x").toString())
                println(OpenChild("x").toString())
                println(Plain().toString())
            }
            """,
            expectedOutput: "OK\n42\nfalse\nROOT\nOpenChild(field=x)\nOK\n",
            moduleName: "KUU3230InheritedToString",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func testInheritedToStringVtableSlotUsesFlatABI(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            """
            object K : Code("K")
            open class Code(val x: String) { override fun toString() = x }
            class O { companion object: Code("O") }
            class Sub(val y: String) : Code(y)
            fun box() = O.toString() + K.toString()
            fun main() {
                println(box())
                println(K.toString())
                println(Sub("S").toString())
                println(Code("C").toString())
                val c: Code = Sub("P")
                println(c.toString())
            }
            """,
            expectedOutput: "OK\nK\nS\nC\nP\n",
            moduleName: "KUU3197ObjectSuperCtor",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
