@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct BundledStdlibExtensionVisibilityTests {
    @Test(arguments: [false, true])
    func userExtensionPropertySurvivesBundledClassifierImport(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.ChannelResult

        public val ChannelResult<*>.holdsValue: Boolean get() = false

        fun probe(result: ChannelResult<Int>): Boolean = result.holdsValue
        """,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func internalExtensionPropertyReadReportsInvisibleAccess(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.Channel

        fun probe(ch: Channel<Int>): Boolean {
            val result = ch.trySend(1)
            return result.holdsValue
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func internalExtensionVarWriteReportsInvisibleAccess() throws {
        let ctx = try semaContext(
            from: """
        import kotlin.native.ref.WeakReference

        @OptIn(ExperimentalNativeApi::class)
        fun probe() {
            val ref = WeakReference(Any())
            ref.pointer = null
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func publicCompanionExtensionPropertyStillResolves(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.Channel

        fun probe(): Int = Channel.CONFLATED
        """,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameModuleInternalExtensionPropertyRemainsAccessible() throws {
        let ctx = try semaContext(
            from: [
            "internal val String.secretTag: Int get() = length",
            "fun probe(): Int = \"ab\".secretTag",
        ],
            emit: .executable
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func bundledInternalBitwiseExtensionDoesNotEnterOverloadSet(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try withTemporaryFile(contents: """
        fun probe(x: Int): Int = x and 1L
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func bundledInternalHelperIsUnresolvedNotInvisible() throws {
        try withTemporaryFile(contents: """
        fun probe(x: Int): Int = x.reverseBytes()
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .executable)
            try runSema(ctx)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func intInfixAndResolvesWithoutBundledInternal(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        fun probe(a: Int, b: Int): Boolean {
            var zzAttributes = a and b
            if (zzAttributes and 1 == 1) {
                zzAttributes = zzAttributes shr 1
            }
            return zzAttributes and 1 == 1
        }
        """,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
