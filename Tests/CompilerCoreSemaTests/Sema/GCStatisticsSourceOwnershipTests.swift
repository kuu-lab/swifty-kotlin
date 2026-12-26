@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct GCStatisticsSourceOwnershipTests {
    private let names = ["GCInfo", "RootSetStatistics", "SweepStatistics", "MemoryUsage"]

    @Test func noStdlibDoesNotInventGCStatisticsNominals() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in names {
            #expect(sema.symbols.lookupAll(fqName: ["kotlin", "native", "runtime", name].map(ctx.interner.intern)).isEmpty)
        }
    }

    @Test func declaredStatisticsOwnTheirConstructorsAndProperties() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.native.runtime.NativeRuntimeApi::class)
        import kotlin.native.runtime.GCInfo
        import kotlin.native.runtime.RootSetStatistics
        import kotlin.native.runtime.SweepStatistics
        import kotlin.native.runtime.MemoryUsage

        fun root(): RootSetStatistics = RootSetStatistics(1L, 2L, 3L, 4L)
        fun sweep(): SweepStatistics = SweepStatistics(7L, 8L)
        fun memory(): MemoryUsage = MemoryUsage(9L)
        fun read(info: GCInfo): Long =
            info.rootSet.threadLocalReferences + info.markedCount +
                info.sweepStatistics["heap"]!!.sweptCount +
                info.memoryUsageAfter["heap"]!!.totalObjectsSizeBytes
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["native/runtime/NativeRuntimeApi.kt", "native/runtime/GCInfo.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in names {
            let fqName = ["kotlin", "native", "runtime", name].map(ctx.interner.intern)
            let declarations = sema.symbols.lookupAll(fqName: fqName)
            #expect(declarations.count == 1)
            let symbol = try #require(declarations.first)
            let declaration = try #require(sema.symbols.symbol(symbol))
            #expect(declaration.kind == .class)
            #expect(!declaration.flags.contains(.synthetic))
            let file = try #require(sema.symbols.sourceFileID(for: symbol))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(sema.symbols.annotations(for: symbol).contains {
                $0.annotationFQName == "kotlin.native.runtime.NativeRuntimeApi"
            })
        }
    }
}
