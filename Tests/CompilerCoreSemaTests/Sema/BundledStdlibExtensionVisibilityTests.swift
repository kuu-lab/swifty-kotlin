@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledStdlibExtensionVisibilityTests {
    @Test
    func userExtensionPropertySurvivesBundledClassifierImport() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.ChannelResult

        public val ChannelResult<*>.holdsValue: Boolean get() = false

        fun probe(result: ChannelResult<Int>): Boolean = result.holdsValue
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func internalExtensionPropertyReadReportsInvisibleAccess() throws {
        TestStdlibCache.shared.prepare()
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
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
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
            emit: .executable,
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func publicChannelFactoryConstantsResolveThroughArtifact() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.Channel
        import kotlinx.coroutines.channels.Channel.Factory.BUFFERED as CAP

        const val rendezvous: Int = Channel.RENDEZVOUS
        const val unlimited: Int = Channel.Factory.UNLIMITED
        const val conflated: Int = Channel.CONFLATED
        const val buffered: Int = CAP
        annotation class Capacity(val value: Int)
        @Capacity(Channel.BUFFERED)
        class Annotated
        fun probe(): Int = Channel.Factory.BUFFERED
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let factoryPath = ["kotlinx", "coroutines", "channels", "Channel", "Factory"].map(ctx.interner.intern)
        let factory = try #require(sema.symbols.lookupNominal(fqName: factoryPath))
        let constants: [(String, Int64)] = [
            ("RENDEZVOUS", 0), ("UNLIMITED", 2147483647), ("CONFLATED", -1), ("BUFFERED", -2),
        ]
        for (name, value) in constants {
            let property = try #require(sema.symbols.lookup(fqName: factoryPath + [ctx.interner.intern(name)]))
            #expect(sema.symbols.parentSymbol(for: property) == factory)
            #expect(sema.symbols.constValueExprKind(for: property) == .intLiteral(value))
            #expect(sema.symbols.extensionPropertyReceiverType(for: property) == nil)
        }
    }

    @Test
    func sameModuleInternalExtensionPropertyRemainsAccessible() throws {
        let ctx = try semaContext(
            from: [
            "internal val String.secretTag: Int get() = length",
            "fun probe(): Int = \"ab\".secretTag",
        ],
            emit: .executable,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bundledInternalBitwiseExtensionDoesNotEnterOverloadSet() throws {
        TestStdlibCache.shared.prepare()
        try withTemporaryFile(contents: """
        fun probe(x: Int): Int = x and 1L
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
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
            let ctx = makeCompilationContext(inputs: [path], emit: .executable, includeStdlib: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func intInfixAndResolvesWithoutBundledInternal() throws {
        TestStdlibCache.shared.prepare()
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
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
