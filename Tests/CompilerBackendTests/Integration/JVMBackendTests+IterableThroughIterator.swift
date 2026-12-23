#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func iterableMapToInfersDestinationAndKeepsItsIdentity() throws {
        let own = try ownStdlibLibrary()
        let source = """
        data class Reminder(val id: String)
        fun main() {
            val reminders = listOf(Reminder("one"), Reminder("two"), Reminder("one"))
            val inferred = reminders.mapTo(mutableSetOf()) { it.id }
            println(inferred.joinToString())
            val destination = mutableListOf<CharSequence>("start")
            val returned = reminders.mapTo(destination) { it.id }
            println(returned === destination)
            println(returned.joinToString())
        }
        """
        try assertJVMOutput(source, expected: "one, two\ntrue\nstart, one, two, one\n", moduleName: "M22", inputName: "Main.kt", classpath: [own.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func iteratorCursorContractsUseRepositoryStdlib() throws {
        try repositoryStdlibRuntimeRegression(name: "iteratorForUsesCursor")
    }
}
#endif
