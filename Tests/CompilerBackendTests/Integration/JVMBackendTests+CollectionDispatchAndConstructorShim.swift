#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionMemberDispatchGaps() throws {
        let mode: EmitMode = .jvmClass
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib")
        try withWorkspace { root in
            let sequenceSource = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.kt"), encoding: .utf8)
            let sequenceExpected = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.out"), encoding: .utf8)
            let factorySource = try String(contentsOf: fixtures.appendingPathComponent("iteratorFactoryContracts.kt"), encoding: .utf8)
            let factoryExpected = try String(contentsOf: fixtures.appendingPathComponent("iteratorFactoryContracts.out"), encoding: .utf8)
            let ownLibrary = try ownStdlibLibrary().path
            let runtimes = [try m11Runtime(), ownLibrary]
            for (index, runtime) in runtimes.enumerated() {
                let name = index == 0 ? "sequence-official" : "sequence-own"
                try assertJVMAppOutput(root: root, sources: [("sequence.kt", sequenceSource)], name: name + (mode == .jvmJar ? ".jar" : "classes"), mode: .jvmClass, classpath: runtime.components(separatedBy: ":"), mainClass: "SequenceKt", expected: sequenceExpected, expectEmptyStderr: true)
                try assertJVMAppOutput(root: root, sources: [("factory.kt", factorySource)], name: name + "-factory-classes", mode: .jvmClass, classpath: runtime.components(separatedBy: ":"), mainClass: "FactoryKt", expected: factoryExpected, expectEmptyStderr: true)
            }
            // An official compiler must see the owned factory metadata, not
            // the stock declaration hidden on an additional compile classpath.
            try factorySource.write(to: root.appendingPathComponent("factory.kt"), atomically: true, encoding: .utf8)
            let consumer = root.appendingPathComponent("own-factory-consumer.jar")
            let compiled = try jvmTool("kotlinc", ["factory.kt", "-no-stdlib", "-no-reflect", "-classpath", ownLibrary, "-d", consumer.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + ownLibrary, "FactoryKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == factoryExpected)
            #expect(run.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu4286LowPriorityCtorShimCompilesAndRuns() throws {
        let source = """
        import kotlin.internal.LowPriorityInOverloadResolution

        class LocalDate(val year: Int, val month: Int, val day: Int)

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @LowPriorityInOverloadResolution
        @Deprecated("shim", ReplaceWith("LocalDate(year, month, day)"), level = DeprecationLevel.WARNING)
        fun LocalDate(year: Int, monthNumber: Int, dayOfMonth: Int): LocalDate =
            LocalDate(year = year, month = monthNumber, day = dayOfMonth)

        fun main() {
            println(LocalDate(2024, 1, 15).year)
            println(LocalDate(year = 2022, monthNumber = 6, dayOfMonth = 15).year)
        }
        """
        try assertJVMOutput(source, expected: "2024\n2022\n", mode: .jvmClass)
    }
}
#endif
