@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropCEnumOwnershipTests {
    @Test(arguments: [false, true])
    func preservesTheDeprecatedMarkerAcrossStdlibModes(hasBundledSource: Bool) throws {
        let path = "cenum-marker.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let caller = """
        import kotlinx.cinterop.CEnum

        class Marker : CEnum
        fun asMarker(value: Marker): CEnum = value
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/kotlinx/cinterop/CEnum.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "cenum-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "cinterop", "CEnum"].map(ctx.interner.intern)
        let matches = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.symbol($0)?.kind == .interface
        }
        #expect(matches.count == 1)
        let marker = try #require(matches.first)
        #expect(sema.symbols.isSourceBackedSymbol(marker) == hasBundledSource)
        let records = sema.symbols.annotations(for: marker)
        let deprecated = records.filter { $0.annotationFQName == "kotlin.Deprecated" }
        #expect(deprecated.count == 1, "\(records)")
        #expect(deprecated.flatMap(\.arguments).contains { $0.contains("Will be removed.") })
        let implementation = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Marker")]))
        #expect(sema.types.isNominalSubtypeSymbol(implementation, of: marker))

        let packageFQName = [ctx.interner.intern("kotlinx"), ctx.interner.intern("cinterop")]
        let typeName = ctx.interner.intern("Type")
        for ownerName in ["CVariable", "CPrimitiveVar", "CStructVar"] {
            let ownerFQName = packageFQName + [ctx.interner.intern(ownerName)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
            let nested = try #require(sema.symbols.lookupNominal(fqName: ownerFQName + [typeName]))
            #expect(sema.symbols.parentSymbol(for: nested) == owner)
            #expect(sema.symbols.symbol(nested)?.kind == .class)
        }
    }
}
