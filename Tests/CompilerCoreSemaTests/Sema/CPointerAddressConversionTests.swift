@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true])
func nullablePointerAddressResolution(hasSource: Bool) throws {
    let ctx = makeCompilationContext(inputs: ["pointer-client.kt"], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlinx.cinterop.*
    fun address(pointer: CPointer<ByteVar>?): Long = pointer.toLong()
    fun addressNonNull(pointer: CPointer<IntVar>): Long = pointer.toLong()
    fun integerIdentity(value: Int): Long = value.toLong()
    """
    _ = ctx.sourceManager.addFile(path: "pointer-client.kt", contents: Data(user.utf8))
    if hasSource {
        let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
        _ = ctx.sourceManager.addFile(path: "pointer-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
            path.deletingLastPathComponent()
        }
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/CPointerConversions.kt")
        let source = try String(contentsOf: url, encoding: .utf8)
        _ = ctx.sourceManager.addFile(path: "pointer-source.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    // This removed bootstrap helper never declared a callable function,
    // but leaked a private reified type parameter into the symbol table.
    let orphanOwner = ["kotlinx", "cinterop", "unwrapKotlinObjectHolder"].map(ctx.interner.intern)
    #expect(sema.symbols.lookupAll(fqName: orphanOwner).isEmpty)
    #expect(sema.symbols.lookupAll(fqName: orphanOwner + [ctx.interner.intern("T")]).isEmpty)
    let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "toLong"].map(ctx.interner.intern))
    let conversions = candidates.filter { sema.symbols.externalLinkName(for: $0) == "kk_cpointer_toLong" }
    #expect(conversions.count == 1)
    let selected = try #require(conversions.first.flatMap(sema.symbols.symbol))
    #expect((selected.declSite != nil) == hasSource)
    #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    let calls = dump.split(separator: "\n").filter { $0.contains("call kk_cpointer_toLong ") }
    #expect(calls.count == 2)
    #expect(calls.allSatisfy { $0.contains("thrown=false") })
}
