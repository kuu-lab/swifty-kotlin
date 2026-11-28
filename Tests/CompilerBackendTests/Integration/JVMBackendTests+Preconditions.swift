#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmAssertResolvesAndHonorsJvmAndCompileTimePolicies() throws {
        try withWorkspace { root in
            let source = """
                var conditionCalls = 0
                var messageCalls = 0
                fun condition(): Boolean { conditionCalls++; return false }
                fun message(): Any { messageCalls++; return "assert detail" }
                fun main() {
                    var caught = false
                    try { assert(condition()) { message() } }
                    catch (failure: AssertionError) {
                        caught = true
                        println(failure.message)
                    }
                    println("$conditionCalls:$messageCalls:$caught")
                }
                """
            func compileJar(_ name: String, runtimeFlags: [String]) throws -> URL {
                let result = try compile(source, root: root, mode: .jvmJar, runtimeFlags: runtimeFlags)
                let errors = result.1.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" }
                try #require(result.0 == 0, "\(name): \(errors)")
                return root.appendingPathComponent("hello.jar")
            }

            let defaultJar = try compileJar("default", runtimeFlags: [])
            let disabled = try java(["-cp", defaultJar.path, "HelloKt"])
            #expect(disabled.exitCode == 0)
            #expect(disabled.stdout == "1:0:false\n")
            #expect(disabled.stderr.isEmpty)
            let enabled = try java(["-ea", "-cp", defaultJar.path, "HelloKt"])
            #expect(enabled.exitCode == 0)
            #expect(enabled.stdout == "assert detail\n1:1:true\n")
            #expect(enabled.stderr.isEmpty)

            let explicitJvmJar = try compileJar("explicit-jvm", runtimeFlags: ["assertions=jvm"])
            let explicitJvmDisabled = try java(["-cp", explicitJvmJar.path, "HelloKt"])
            #expect(explicitJvmDisabled.exitCode == 0)
            #expect(explicitJvmDisabled.stdout == "0:0:false\n")
            #expect(explicitJvmDisabled.stderr.isEmpty)
            let explicitJvmEnabled = try java(["-ea", "-cp", explicitJvmJar.path, "HelloKt"])
            #expect(explicitJvmEnabled.exitCode == 0)
            #expect(explicitJvmEnabled.stdout == "assert detail\n1:1:true\n")
            #expect(explicitJvmEnabled.stderr.isEmpty)

            let alwaysDisabledJar = try compileJar("always-disabled", runtimeFlags: ["assertions=always-disable"])
            let forcedDisabled = try java(["-ea", "-cp", alwaysDisabledJar.path, "HelloKt"])
            #expect(forcedDisabled.exitCode == 0)
            #expect(forcedDisabled.stdout == "0:0:false\n")
            #expect(forcedDisabled.stderr.isEmpty)

            let alwaysEnabledJar = try compileJar("always-enabled", runtimeFlags: ["assertions=always-enable"])
            let forcedEnabled = try java(["-cp", alwaysEnabledJar.path, "HelloKt"])
            #expect(forcedEnabled.exitCode == 0)
            #expect(forcedEnabled.stdout == "assert detail\n1:1:true\n")
            #expect(forcedEnabled.stderr.isEmpty)
        }
    }

    @Test
    func jvmAssertFullyQualifiedCallsRespectAssertionModes() throws {
        try withWorkspace { root in
            let source = """
                var conditionCalls = 0
                fun condition(): Boolean { conditionCalls++; return true }
                fun main() {
                    assert(condition())
                    kotlin.assert(condition())
                    println(conditionCalls)
                }
                """

            func run(runtimeFlags: [String], assertionsEnabled: Bool, expected: String) throws {
                let result = try compile(source, root: root, mode: .jvmJar, runtimeFlags: runtimeFlags)
                let errors = result.1.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" }
                try #require(result.0 == 0, "\(errors)")
                let options = (assertionsEnabled ? ["-ea"] : []) + ["-jar", root.appendingPathComponent("hello.jar").path]
                let execution = try java(options)
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }

            try run(runtimeFlags: [], assertionsEnabled: false, expected: "2\n")
            try run(runtimeFlags: ["assertions=jvm"], assertionsEnabled: false, expected: "0\n")
            try run(runtimeFlags: ["assertions=jvm"], assertionsEnabled: true, expected: "2\n")
            try run(runtimeFlags: ["assertions=always-disable"], assertionsEnabled: true, expected: "0\n")
        }
    }

    @Test
    func jvmAssertFunctionReferenceRunsWithBundledRuntime() throws {
        try withWorkspace { root in
            let source = """
                fun main() {
                    val verify: (Boolean) -> Unit = ::assert
                    verify(false)
                    println("ok")
                }
                """
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            let errors = result.1.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" }
            try #require(result.0 == 0, "\(errors)")
            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "ok\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibCheckNotNullVariantsAreAvailableAndCatchable(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        let archive = try ZipArchive(data: Data(contentsOf: library))
        let entry = try #require(archive.entries.first { $0.name == "kotlin/PreconditionsKt.class" })
        var reader = JVMClassReader(bytes: Array(try archive.contents(of: entry)))
        let owner = try reader.read()
        #expect(owner.methods.contains { $0.name == "checkNotNull" && $0.descriptor == "(Ljava/lang/Object;)Ljava/lang/Object;" })
        #expect(owner.methods.contains { $0.name == "checkNotNull" && $0.descriptor == "(Ljava/lang/Object;Lkotlin/jvm/functions/Function0;)Ljava/lang/Object;" })

        let source = """
            var messages = 0
            fun message(): Any { messages++; return "lazy null check" }
            fun main() {
                val value: String? = "value"
                println(checkNotNull(value).length)
                println(checkNotNull(value) { message() }.length)
                println(messages)
                try { checkNotNull(null as String?) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { checkNotNull(null as String?) { message() } }
                catch (failure: IllegalStateException) { println(failure.message) }
                println(messages)
            }
            """
        try withWorkspace { root in
            try runRuntimeParity(source,
                                 expected: "5\n5\n0\nRequired value was null.\nlazy null check\n1\n",
                                 mode: mode,
                                 root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibCheckAndErrorPreserveEvaluationAndFailures(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        let archive = try ZipArchive(data: Data(contentsOf: library))
        let entry = try #require(archive.entries.first { $0.name == "kotlin/PreconditionsKt.class" })
        var reader = JVMClassReader(bytes: Array(try archive.contents(of: entry)))
        let owner = try reader.read()
        #expect(owner.methods.contains { $0.name == "error" && $0.descriptor == "(Ljava/lang/Object;)Ljava/lang/Void;" })
        #expect(owner.methods.contains { $0.name == "check" && $0.descriptor == "(Z)V" })
        #expect(owner.methods.contains { $0.name == "check" && $0.descriptor == "(ZLkotlin/jvm/functions/Function0;)V" })
        try withWorkspace { root in
            let result = try compile("""
            var conditions = 0
            var messages = 0
            var strings = 0
            fun condition(value: Boolean): Boolean { conditions++; return value }
            class Message(val value: String) {
                override fun toString(): String { strings++; return value }
            }
            fun message(): Any { messages++; return Message("callback") }
            fun main() {
                check(condition(true))
                check(condition(true)) { messages++; Message("unused") }
                println(conditions)
                println(messages)
                println(strings)
                try { check(condition(false)) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { check(condition(false)) { messages++; Message("detail") } }
                catch (failure: IllegalStateException) { println(failure.message) }
                println(conditions)
                println(messages)
                println(strings)
                val callback: () -> Any = { message() }
                check(true, callback)
                try { check(value = false, lazyMessage = callback) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { error(Message("error detail")) }
                catch (failure: IllegalStateException) { println(failure.message) }
                println(messages)
                println(strings)
            }
            """, root: root, mode: mode, classpath: [library.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", artifact.path + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "2\n0\n0\nCheck failed.\ndetail\n4\n1\n1\ncallback\nerror detail\n2\n3\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bundledJvmRequireAndTodoAreAvailableAndCatchable(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let result = try compile("""
            fun checked(value: String?): Int {
                requireNotNull(value)
                return value.length
            }
            fun main() {
                require(true)
                println(checked("ok"))
                try { require(false) }
                catch (failure: IllegalArgumentException) { println(failure.message) }
                try { require(false) { "lazy requirement" } }
                catch (failure: IllegalArgumentException) { println(failure.message) }
                try { requireNotNull(null as String?) }
                catch (failure: IllegalArgumentException) { println(failure.message) }
                try { requireNotNull(null as String?) { "lazy null requirement" } }
                catch (failure: IllegalArgumentException) { println(failure.message) }
                try { TODO() }
                catch (failure: NotImplementedError) { println("caught") }
                try { TODO("later") }
                catch (failure: Error) { println(failure.message) }
            }
            """, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", artifact.path + ":" + runtime, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "2\nFailed requirement.\nlazy requirement\nRequired value was null.\nlazy null requirement\ncaught\nAn operation is not implemented: later\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibCheckAndErrorPreserveSmartCastsAndNonLocalReturns(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile("""
            class Checked { constructor(value: Int) { check(value == 11) } }
            fun checked(value: String?): Int { check(value != null); return value.length }
            fun checkedType(value: Any?): Int { check(value is String) { "type" }; return value.length }
            fun recovered(value: String?): Int { val text = value ?: error("missing"); return text.length }
            fun returned(): Int { check(false) { return 41 }; return 0 }
            fun shorted(): Int { check(true) { return 99 }; return 7 }
            fun finalized(): Int {
                try { check(false) { return 43 } }
                finally { println("finally") }
                return 0
            }
            fun main() {
                Checked(11)
                println(checked("abc"))
                println(checkedType("text"))
                println(recovered("ok"))
                try { recovered(null) }
                catch (failure: IllegalStateException) { println(failure.message) }
                println(returned())
                println(shorted())
                println(finalized())
                try { check(false) { return@check "local" } }
                catch (failure: IllegalStateException) { println(failure.message) }
                val failure: (Any) -> Nothing = ::error
                try { failure("reference") }
                catch (error: IllegalStateException) { println(error.message) }
            }
            """, root: root, mode: mode, classpath: [library.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", artifact.path + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "3\n4\n2\nmissing\n41\n7\nfinally\n43\nlocal\nreference\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [
        "fun main() { error(null) }",
        "fun main() { check(false) { null } }",
        "fun main() { val value: Boolean? = true; check(value) }",
        "fun invalid(): Int { val callback: () -> Any = { return 1 }; check(false, callback); return 0 }; fun main() { println(invalid()) }",
    ])
    func ownStdlibCheckAndErrorRejectNullableInputsAndEscapingReturns(source: String) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar, classpath: [library.path])
            #expect(result.0 != 0)
            #expect(!result.1.isEmpty)
        }
    }
}
#endif
