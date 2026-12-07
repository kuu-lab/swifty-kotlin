@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct JvmSynchronizedAnnotationTests {
    @Test(arguments: [false, true])
    func functionAndAccessorTargetsResolve(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let ctx = try semaContext(
            from: """
        class Counter {
            var first = 0
                @Synchronized get
            var second = 0
                @Synchronized set
            @Synchronized fun method() = 1
            @get:Synchronized var third = 0
            @set:Synchronized var fourth = 0
        }
        @Synchronized fun topLevel() = 2
        """,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classTargetRemainsInvalid() throws {
        let ctx = try semaContext(from: "@Synchronized class NotAValidTarget", expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
    }
}
