#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaCharacterUppercaseDispatchesCharAndCodePoint(mode: EmitMode) throws {
        try assertJVM("""
        fun main() {
            println(Character.toUpperCase('é'))
            println(Character.toUpperCase(0x10428))
        }
        """, "É\n66560\n", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func javaLangStaticMembersAndQualifiedArrayListConstructor(mode: EmitMode) throws {
        try assertJVM("""
        fun main() {
            println(System.getProperty("java.specification.version") != null)
            println(java.lang.System.getProperty("KSWIFTK_KUU2895_MISSING", "fallback"))
            println(Math.max(3, 4))
            println(Math.max(3L, 4L))
            println(Math.max(3.0, 4.0))
            println(Math.max(3.0f, 4.0f))
            println(Integer.parseInt("42"))
            println(Character.isDigit('5'))
            println(Character.isDigit(53))
            val list = java.util.ArrayList<Int>()
            println(list.size)
        }
        """, "true\nfallback\n4\n4\n4.0\n4.0\n42\ntrue\ntrue\n0\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionMemberDispatchGaps(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionMemberDispatchGaps.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionMemberDispatchGaps.out"), encoding: .utf8)
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: mode, root: root)
            let sequenceSource = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.kt"), encoding: .utf8)
            let sequenceExpected = try String(contentsOf: fixtures.appendingPathComponent("sequenceAggregateDispatch.out"), encoding: .utf8)
            let runtimes = [try m11Runtime(), try ownStdlibLibrary().path]
            for (index, runtime) in runtimes.enumerated() {
                let name = index == 0 ? "sequence-official" : "sequence-own"
                try assertJVMAppOutput(root: root, sources: [("sequence.kt", sequenceSource)], name: name + (mode == .jvmJar ? ".jar" : "classes"), mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "SequenceKt", expected: sequenceExpected, expectEmptyStderr: true)
            }
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4286LowPriorityCtorShimCompilesAndRuns(mode: EmitMode) throws {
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
        try assertJVMOutput(source, expected: "2024\n2022\n", mode: mode)
    }
}
#endif
