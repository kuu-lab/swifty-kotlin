@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedHierarchyRestorationContractTests {
    @Test(arguments: [false, true])
    func eagerAndIndexedMetadataRetainEdgesAndSealedCompleteness(indexed: Bool) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manifest = """
        {"formatVersion": 1, "moduleName": "HierarchyContract", "metadata": "metadata.bin"}
        """
        let records = [
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Root", fqName: "proof.Root", modality: .abstract,
                           isSealedClass: true, sealedSubclassFQNames: ["proof.ChildB", "proof.ChildA"]),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_ChildA", fqName: "proof.ChildA", superFQName: "proof.Root"),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_ChildB", fqName: "proof.ChildB", superFQName: "proof.Root"),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Partial", fqName: "proof.Partial", modality: .abstract,
                           isSealedClass: true, sealedSubclassFQNames: ["proof.Present", "proof.Absent"]),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Present", fqName: "proof.Present", superFQName: "proof.Partial"),
        ]
        let encoder = MetadataEncoder()
        let metadata = indexed ? encoder.serializeIndexed(records) : encoder.serialize(records)
        try manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: """
        fun fromA(value: proof.ChildA): proof.Root = value
        fun fromB(value: proof.ChildB): proof.Root = value
        fun fromPartial(value: proof.Present): proof.Partial = value
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let root = try #require(ctx.symbol("proof.Root"))
            let childA = try #require(ctx.symbol("proof.ChildA"))
            let childB = try #require(ctx.symbol("proof.ChildB"))
            let partial = try #require(ctx.symbol("proof.Partial"))
            let present = try #require(ctx.symbol("proof.Present"))

            for (child, parent) in [(childA, root), (childB, root), (present, partial)] {
                #expect(sema.symbols.directSupertypes(for: child).filter { $0 == parent }.count == 1)
                #expect(sema.types.isNominalSubtypeSymbol(child, of: parent))
            }
            #expect(sema.symbols.sealedSubclasses(for: root) == [childB, childA])
            #expect(sema.symbols.sealedSubclasses(for: partial) == [])
        }
    }
}
