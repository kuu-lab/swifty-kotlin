import Testing

@Suite
struct LocalKClassCastNameTests {
    @Test
    func localKClassCastNamesAcrossFiles() throws {
        let entry = #"""
        package sample

        class Other

        fun inspect() {
            fun inner() {
                class Local
                val klass = Local::class
                println(klass.simpleName)
                println(klass.qualifiedName)
                val value: Any = Other()
                try {
                    val local = value as Local
                    println(local)
                } catch (e: ClassCastException) {
                    println(e.message!!.endsWith(".inner\$Local"))
                }

                val first = object {}
                val second = object {}
                println(first::class.simpleName)
                println(second::class.qualifiedName)
                try {
                    first as Other
                } catch (e: ClassCastException) {
                    println(e.message!!.substringBefore(" cannot be cast").endsWith(".inner$1"))
                }
                try {
                    second as Other
                } catch (e: ClassCastException) {
                    println(e.message!!.substringBefore(" cannot be cast").endsWith(".inner$2"))
                }
            }
            inner()
        }

        fun main() {
            inspect()
            elsewhere()
        }
        """#
        let otherFile = #"""
        package sample

        fun elsewhere() {
            class Local
            val klass = Local::class
            println(klass.simpleName)
            val value: Any = Other()
            try {
                val local = value as Local
                println(local)
            } catch (e: ClassCastException) {
                println(e.message!!.endsWith("sample.elsewhere\$Local"))
            }
        }
        """#
        try compileAndRunKotlinSources(
            [entry, otherFile],
            expectedOutput: "Local\nnull\ntrue\nnull\nnull\ntrue\ntrue\nLocal\ntrue\n",
            moduleName: "LocalKClassCastNames",
            allowDefaultStdlibLibrary: false
        )
    }
}
