#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "seq_zipwithnext_throw_retry",
        "sequence_windowed_source_failure",
        "control_zipwithnext_normal",
        "control_windowed_transform_failure",
        "control_chunked_transform_failure",
        "sequence_builder_failure_state",
        "sequence_internal_failure_boundaries"
    ], JVMSequenceAuditLane.allCases)
    func sequenceInternalFailuresPoisonIterators(name: String, lane: JVMSequenceAuditLane) throws {
        try runSequenceAuditFixture(name, lane: lane)
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        "seq_mapindexed_throw_retry",
        "seq_oneachindexed_throw_retry",
        "sequence_mapindexednotnull_throw_retry",
        "sequence_filterindexed_throw_retry",
        "control_indexed_normal",
        "sequence_indexed_source_failure"
    ], JVMSequenceAuditLane.allCases)
    func sequenceIndexedCallbacksAdvanceBeforeExceptions(name: String, lane: JVMSequenceAuditLane) throws {
        try runSequenceAuditFixture(name, lane: lane)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sequencePlusOverloadsCallKotlinRuntime(mode: EmitMode) throws {
        let source = #"""
        fun main() {
            val first = sequenceOf(1, 2)
            val second = sequenceOf(3)
            println((first + second).toList())
            println(first.plus(second).toList())
            println((first + listOf(4)).toList())
            println((first + arrayOf(5)).toList())
            println((first + 6).toList())
        }
        """#
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "[1, 2, 3]\n[1, 2, 3]\n[1, 2, 4]\n[1, 2, 5]\n[1, 2, 6]\n", mode: mode, runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}

extension JVMBackendTests {
    @Test
    func sequenceSuspensionDiagnosticsPointToRejectedCalls() throws {
        let source = """
        suspend fun outside() {}
        inline fun inPlace(body: () -> Unit) { body() }
        fun build() = sequence<Int> outer@ {
            inPlace { yield(1); outside() }
            val separate: suspend () -> Unit = { yield(2) }
            yieldAll(sequence<Int> { this@outer.yield(3); yield(4) })
        }
        """
        let rejected = ["outside()", "yield(2)", "this@outer.yield(3)"]
        let expectedRanges = try rejected.map { call in
            let match = try #require(source.range(of: call, options: .backwards))
            let start = source[..<match.lowerBound].utf8.count
            return start ..< start + call.utf8.count
        }
        try withWorkspace { root in
            let (status, diagnostics) = try compile(source, root: root, mode: .jvmClass)
            #expect(status == 1)
            let errors = diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0310", count: expectedRanges.count))
            let ranges = errors.compactMap(\.primaryRange).map { $0.start.offset ..< $0.end.offset }
            #expect(ranges == expectedRanges)
        }
    }
}

extension JVMBackendTests {
    @Test
    func setBuilderLinksAgainstOwnStdlibAndFreezesResult() throws {
        try runRuntimeParity("""
        fun main() {
            println(buildSet<String> {})
            val values = buildSet<String?>(4) {
                add("second")
                addAll(listOf(null, "first", "second"))
            }
            println(values)
            try {
                (values as MutableSet<String?>).add("third")
            } catch (_: UnsupportedOperationException) {
                println("frozen")
            }
            try {
                buildSet<String>(-1) {}
            } catch (_: IllegalArgumentException) {
                println("negative capacity")
            }
        }
        """, expected: "[]\n[second, null, first]\nfrozen\nnegative capacity\n", mode: .jvmJar)
        
    }
}
#endif
