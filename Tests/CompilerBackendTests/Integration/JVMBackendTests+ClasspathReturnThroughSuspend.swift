#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinMembersDistinguishReturnOnlyJvmOverloads() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Calendar {
                val month: String get() = "November"
                @get:JvmName("getMonth")
                internal val monthNumber: Int get() = 11
                fun epoch(): Long = 20L
                @JvmName("epoch")
                internal fun oldEpoch(): Int = 19
                @JvmName("epoch")
                fun epochLabel(): String = "twenty"
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Calendar
            fun main() {
                val calendar = Calendar()
                println(calendar.month)
                println(calendar.epoch())
                println(calendar.epochLabel())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "November\n20\ntwenty\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func directlyCompiledSealedClassImportRetainsWhenExhaustiveness() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            sealed class Plan {
                object Free : Plan()
                object Paid : Plan()
            }
            """
            let (dependency, providerExit, providerDiagnostics) = try m22Build(
                root: root, sources: [("Provider.kt", provider)], name: "dependency.jar", classpath: [stdlib.path]
            )
            try #require(providerExit == 0, "\(providerDiagnostics.map(\.message))")
            let consumer = """
            import fixture.Plan
            fun render(plan: Plan): String = when (plan) {
                Plan.Free -> "free"
                Plan.Paid -> "paid"
            }
            fun main() { println(render(Plan.Paid)) }
            """
            let classpath = [dependency.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Consumer.kt", consumer)], classpath: classpath, mainClass: "ConsumerKt", expected: "paid\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedSuspendInterfaceKeepsGenericParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Reminder(val text: String)
            interface Scheduler {
                suspend fun reschedule(reminders: List<Reminder>?): Int
            }
            suspend fun invoke(scheduler: Scheduler): Int =
                scheduler.reschedule(listOf(Reminder("DroidKaigi"))) + scheduler.reschedule(null)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            class Impl : Scheduler {
                override suspend fun reschedule(reminders: List<Reminder>?): Int =
                    reminders?.first()?.text?.length ?: 1
            }
            suspend fun main() {
                val scheduler: Scheduler = Impl()
                println(invoke(scheduler))
                println(scheduler.reschedule(listOf(Reminder("hi"))))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "11\n2\n")
        }
    }
}
#endif
