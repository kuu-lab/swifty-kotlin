#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledNonGenericTypeOfKeepsItsClassifier() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.KClass
            import kotlin.reflect.typeOf

            class Session

            fun main() {
                val model = typeOf<Session>()
                val text = typeOf<String>()
                println((model.classifier as KClass<*>).qualifiedName)
                println(model.isMarkedNullable)
                println(text.classifier == String::class)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "Session\nfalse\ntrue\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        "regex_split_limit",
        "kuu_635_regex_split_limit",
        "regex_split_validation_boundaries"
    ], JVMSequenceAuditLane.allCases)
    func regexSplitLimitsPreserveValidationMessages(name: String, lane: JVMSequenceAuditLane) throws {
        try runSequenceAuditFixture(name, lane: lane)
    }
}

extension JVMBackendTests {
    @Test
    func arrayRequireNoNullsMatchesRuntimeParity() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_require_no_nulls.kt"),
            encoding: .utf8
        )

        try runRuntimeParity(source, expected: "[1, 2]\nnull rejected\n", mode: .jvmClass)
        
    }
}
#endif
