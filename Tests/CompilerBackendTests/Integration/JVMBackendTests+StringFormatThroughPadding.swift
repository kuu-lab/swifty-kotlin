#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func kotlinStringInternCallableReferencesUseBundledRuntime() throws {
        let mode: EmitMode = .jvmClass
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let app = try m22Build(root: root, sources: [("hello.kt", """
            fun main() {
                val builder = StringBuilder()
                builder.append("he")
                builder.append("llo")
                val value = builder.toString()
                val unbound = String::intern
                println((unbound as kotlin.reflect.KFunction<*>).call(value) === "hello")
                val bound = value::intern
                println((bound as kotlin.reflect.KFunction<*>).call() === "hello")
            }
            """)], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let execution = try java(["-cp", app.0.path + ":" + library.path, "HelloKt"])
            #expect(execution.stdout == "true\ntrue\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        "string_api_contract_negative_pad",
        "string_padding_validation_boundaries"
    ], JVMSequenceAuditLane.allCases)
    func stringPaddingRejectsNegativeLengths(name: String, lane: JVMSequenceAuditLane) throws {
        try runSequenceAuditFixture(name, lane: lane)
    }
}
#endif
