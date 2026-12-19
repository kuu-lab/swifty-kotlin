#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testDebugProbesTrackCoroutineStateContextAndCreationStack() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.debug.*

        fun main() = runBlocking {
            DebugProbes.install()
            DebugProbes.enableCreationStackTraces = true
            DebugProbes.sanitizeStackTraces = false

            val job = launch { delay(60000) }
            yield()

            val info = DebugProbes.dumpCoroutinesInfo().firstOrNull { it.job === job }
            println("installed:${DebugProbes.isInstalled}")
            println("tracked:${info != null}")
            println("suspended:${info?.state == State.SUSPENDED}")
            println("has-job-context:${info?.context?.get(Job) === job}")
            println("creation-stack:${info?.creationStackTrace?.isNotEmpty()}")
            DebugProbes.dumpCoroutines()

            job.cancel()
            val cancelledInfo = DebugProbes.dumpCoroutinesInfo().firstOrNull { it.job === job }
            println("cancelled:${cancelledInfo?.state == State.CANCELLED}")
            job.join()
            println("removed:${DebugProbes.dumpCoroutinesInfo().isEmpty()}")
            DebugProbes.uninstall()

            println("with-result:${DebugProbes.withDebugProbes { 123 }}")
            println("installed-after:${DebugProbes.isInstalled}")
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "DebugProbesTracking",
            expected: "installed:true\ntracked:true\nsuspended:true\nhas-job-context:true\ncreation-stack:true\ncancelled:true\nremoved:true\nwith-result:123\ninstalled-after:false\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testFileUseLinesListResultMemberAccessThroughArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let fixtureURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("KSwiftK-FileUseLines-\(UUID().uuidString).txt")
        try Data("alpha\nbeta\n".utf8).write(to: fixtureURL)
        defer { try? FileManager.default.removeItem(at: fixtureURL) }

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(fixtureURL.path)")
            val collected = file.useLines { it.toList() }
            println(collected.size)
            println(collected.first())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "Bug238FileUseLinesArtifact",
            expected: "2\nalpha\n",
            expectEmptyStderr: true,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testGenericDoubleUpperBoundArithmetic() throws {
        let source = try diffCaseSource("generic_double_upper_bound_arithmetic.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "GenericDoubleUpperBoundArithmetic",
            expected: "4.0\n2.0\n",
            expectEmptyStderr: true,
            requireNoDiagnosticErrors: true,
            timeout: 10
        )
    }
}
#endif
