#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func stringCompanionFormatSnapshotsSpreadArraysBeforeLaterArguments(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val values = arrayOf<Any?>("first", "second")
                fun mutateAndReturn(): String {
                    values[0] = "mutated"
                    values[1] = "changed"
                    return "tail"
                }
                println(String.format("%s|%s|%s", *values, mutateAndReturn()))
                println(values.contentToString())
            }
            """, expected: "first|second|tail\n[mutated, changed]\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func stringCompanionFormatDoesNotCaptureUserFormatFunctions(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Box {
                companion object {
                    fun format(format: String, vararg args: Any?): String =
                        "companion-user:" + format + ":" + args.size
                }
            }

            fun format(format: String, vararg args: Any?): String =
                "top-level-user:" + format + ":" + args.size

            fun main() {
                println(Box.format("%s", "ignored"))
                println(format("%d", "ignored"))
                println(String.format("%s", "stdlib"))
            }
            """, expected: "companion-user:%s:1\ntop-level-user:%d:1\nstdlib\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kotlinStringInternUsesJDKMethod(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val builder = StringBuilder()
                builder.append("he")
                builder.append("llo")
                val a = builder.toString()
                println(a.intern() === "hello")
                println("already".intern() === "already")
            }
            """, expected: "true\ntrue\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kotlinStringInternCallableReferencesUseBundledRuntime(mode: EmitMode) throws {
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
            """)], name: mode == .jvmJar ? "app.jar" : "classes", mode: mode, classpath: [library.path])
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
