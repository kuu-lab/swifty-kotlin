@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct JvmStaticAccessorAnnotationTests {
    @Test(arguments: [false, true])
    func accessorTargetsAreAvailable(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let ctx = try semaContext(
            from: """
        object C {
            var first = 0
                @JvmStatic get
            var second = 0
                @JvmStatic set
            @JvmStatic var third = 0
            @JvmStatic fun method() = 1
        }
        """,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classTargetRemainsInvalid() throws {
        let ctx = try semaContext(from: "@JvmStatic class NotAValidTarget", expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
    }
}
