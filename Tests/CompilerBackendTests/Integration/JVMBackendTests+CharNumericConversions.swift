#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func charNumericConversionsResolveOnJvmSurface() throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val high = Char(0xD800)
                val max = Char(0xFFFF)

                println(high.toByte())
                println(high.toShort())
                println(high.toInt())
                println(high.toLong())
                println(high.code.toUInt())
                println(high.code.toULong())
                println(max.code)
                println(max.code.toUInt())
                println(max.code.toULong())
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: "app.jar",
                mode: .jvmJar,
                classpath: [library.path]
            )
            let conversions = ["toByte", "toShort", "toInt", "toLong"]
            let unresolvedConversions = app.2.filter { diagnostic in
                diagnostic.code == "KSWIFTK-SEMA-0024"
                    && conversions.contains { diagnostic.message.contains("'\($0)'") }
            }
            #expect(unresolvedConversions.isEmpty)
            for conversion in ["toByte", "toShort", "toLong"] {
                #expect(app.2.contains { diagnostic in
                    diagnostic.code == "KSWIFTK-SEMA-DEPRECATED"
                        && diagnostic.message.contains("'kotlin.\(conversion)'")
                })
            }
        }
    }
}
#endif
