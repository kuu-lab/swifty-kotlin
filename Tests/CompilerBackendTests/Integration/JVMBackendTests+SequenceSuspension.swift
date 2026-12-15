#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
#endif
