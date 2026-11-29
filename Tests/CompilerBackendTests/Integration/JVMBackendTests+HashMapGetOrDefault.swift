#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func hashMapGetOrDefaultResolvesOnConcreteReceiver(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            import java.util.HashMap as JavaHashMap

            fun main() {
                val hm: kotlin.collections.HashMap<String, Int> = JavaHashMap()
                hm.put("present", 10)
                println(hm.getOrDefault("present", -1))
                println(hm.getOrDefault("missing", -1))

                val nullable: kotlin.collections.HashMap<String, Int?> = JavaHashMap()
                nullable.put("present", null)
                println(nullable.getOrDefault("present", 9))
                println(nullable.getOrDefault("missing", 9))
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let run = try java(["-cp", app.0.path, "MainKt"])
            #expect(run.stdout == "10\n-1\nnull\n9\n")
            #expect(run.stderr.isEmpty)
        }
    }
}
#endif
