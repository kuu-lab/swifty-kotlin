@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true])
func nativeNullPointerUsesSourceOrPreservedFallback(hasSource: Bool) throws {
    let ctx = makeCompilationContext(inputs: ["native-null-client.kt"], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlinx.cinterop.NativePtr
    import kotlinx.cinterop.nativeNullPtr
    fun nativeNull(): NativePtr = nativeNullPtr()
    fun zeroBits(): Long = nativeNullPtr().toLong()
    """
    _ = ctx.sourceManager.addFile(path: "native-null-client.kt", contents: Data(user.utf8))
    if hasSource {
        let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
        _ = ctx.sourceManager.addFile(path: "pointer-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
            path.deletingLastPathComponent()
        }
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/cinterop/NativeNullPointer.kt")
        let source = try String(contentsOf: url, encoding: .utf8)
        _ = ctx.sourceManager.addFile(path: "pointer-source.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "nativeNullPtr"].map(ctx.interner.intern))
    let conversions = candidates.filter { sema.symbols.externalLinkName(for: $0) == "kk_native_null_ptr" }
    #expect(conversions.count == 1)
    let selected = try #require(conversions.first.flatMap(sema.symbols.symbol))
    #expect((selected.declSite != nil) == hasSource)
    let signature = try #require(sema.symbols.functionSignature(for: selected.id))
    let nativePtr = try #require(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)))
    #expect(signature.returnType == sema.types.make(.classType(ClassType(classSymbol: nativePtr, nullability: .nonNull))))
    #expect(signature.parameterTypes.isEmpty)
    #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
    let module = try #require(ctx.kir)
    let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
    let calls = dump.split(separator: "\n").filter { $0.contains("call kk_native_null_ptr ") }
    #expect(calls.count == 2)
    #expect(calls.allSatisfy { $0.contains("args=[]") && $0.contains("thrown=false") })
    #expect(dump.contains("call kk_native_ptr_toLong "))
}
