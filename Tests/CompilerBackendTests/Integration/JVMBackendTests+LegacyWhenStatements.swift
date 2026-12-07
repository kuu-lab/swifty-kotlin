#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func legacyWhenFlagAllowsDiscardedIncompleteWhenOnly() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            sealed class Result { object Ready : Result(); object Pending : Result() }
            fun observe(callback: (Result) -> Unit) {
                callback(Result.Pending)
                callback(Result.Ready)
            }
            fun main() {
                observe { result -> when (result) { is Result.Ready -> println("ready") } }
                when (false) { true -> error("unexpected true") }
                println("done")
            }
            """
            try assertJVMDiagnosticsInWorkspace(source, root: root, code: "KSWIFTK-SEMA-0071", classpath: [stdlib.path])

            let flags = [CompilerOptions.legacyNonExhaustiveWhenFlag]
            try assertJVMOutputInWorkspace(source, root: root, expected: "ready\ndone\n", flags: flags, classpath: [stdlib.path], useJarLauncher: false)

            let expression = """
            sealed class Result { object Ready : Result(); object Pending : Result() }
            fun value(result: Result): Int = when (result) { is Result.Ready -> 1 }
            """
            try assertJVMDiagnosticsInWorkspace(expression, root: root, code: "KSWIFTK-SEMA-0071", flags: flags, classpath: [stdlib.path])
        }
    }
}
#endif
