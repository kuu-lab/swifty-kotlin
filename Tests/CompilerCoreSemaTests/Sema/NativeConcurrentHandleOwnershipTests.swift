@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Test(arguments: [false, true])
func nativeConcurrentHandleUsesSourceOrSyntheticNominal(hasSource: Bool) throws {
    let path = "native-handle-client.kt"
    let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
    let user = """
    @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
    import kotlin.native.internal.NativePtr as ConcurrentHandle
    import kotlinx.cinterop.NativePtr as CInteropHandle
    fun keepConcurrent(value: ConcurrentHandle): ConcurrentHandle = value
    fun keepInterop(value: CInteropHandle): CInteropHandle = value
    """
    _ = ctx.sourceManager.addFile(path: path, contents: Data(user.utf8))
    if hasSource {
        let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
            path.deletingLastPathComponent()
        }
        let url = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/native/internal/NativePtr.kt")
        let source = try String(contentsOf: url, encoding: .utf8)
        _ = ctx.sourceManager.addFile(path: "bundled-native-handle.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }
    try runToKIR(ctx)
    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    let sema = try #require(ctx.sema)
    let concurrentName = ["kotlin", "native", "internal", "NativePtr"].map(ctx.interner.intern)
    let owners = sema.symbols.lookupAll(fqName: concurrentName)
    #expect(owners.count == 1)
    let handle = try #require(owners.first.flatMap(sema.symbols.symbol))
    #expect(handle.kind == .class)
    #expect((handle.declSite != nil) == hasSource)
    #expect(handle.flags.contains(.synthetic) == !hasSource)
    #expect(sema.types.nominalTypeParameterSymbols(for: handle.id).isEmpty)
    #expect(sema.symbols.annotations(for: handle.id).isEmpty)
    let pkg = try #require(sema.symbols.lookup(fqName: Array(concurrentName.dropLast())))
    #expect(sema.symbols.parentSymbol(for: handle.id) == pkg)
    let cinterop = try #require(sema.symbols.lookup(fqName: ["kotlinx", "cinterop", "NativePtr"].map(ctx.interner.intern)))
    #expect(cinterop != handle.id)
    let concurrentType = sema.types.make(.classType(ClassType(classSymbol: handle.id, nullability: .nonNull)))
    #expect(sema.symbols.propertyType(for: handle.id) == concurrentType)
    let interopType = sema.types.make(.classType(ClassType(classSymbol: cinterop, nullability: .nonNull)))
    for (function, type) in [("keepConcurrent", concurrentType), ("keepInterop", interopType)] {
        let id = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(function)]))
        let signature = try #require(sema.symbols.functionSignature(for: id))
        #expect(signature.parameterTypes == [type])
        #expect(signature.returnType == type)
    }
}
