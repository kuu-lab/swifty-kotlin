@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedConcreteExtensionAuthorityTests {
    @Test func samePackageUserBodyRemainsSeparateFromLinkedFallback() throws {
        let path = "/virtual/ArrayCValues.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let userFile = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop

            public fun ByteArray.toCValues(): CValues<ByteVar> = this as CValues<ByteVar>
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let array = try #require(ctx.symbol("kotlin.ByteArray"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: array, args: [], nullability: .nonNull)))
        let name = ["kotlinx", "cinterop", "toCValues"].map(ctx.interner.intern)
        let matches = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        let authored = try #require(matches.first {
            sema.symbols.symbol($0)?.declSite?.start.file == userFile
        })
        #expect(!sema.symbols.isSyntheticStubSymbol(authored))
        #expect(sema.symbols.externalLinkName(for: authored) == nil)
        let runtime = try #require(matches.first {
            sema.symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues"
        })
        #expect(runtime != authored)
        #expect(sema.symbols.isSyntheticStubSymbol(runtime))
    }

    @Test func projectFunctionKeepsActualProducerLinkBesideRuntimeFallback() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ProjectConversion.kklib")
        let path = "/virtual/project-conversion.kt"
        let producer = makeCompilationContext(inputs: [path], moduleName: "ProjectConversion",
            emit: .library, outputPath: library.path, includeStdlib: false)
        _ = producer.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop

            public fun ByteArray.toCValues(): CValues<ByteVar> = this as CValues<ByteVar>
            """.utf8))
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
        let authored = records.filter {
            $0.fqName == "kotlinx.cinterop.toCValues" && $0.receiverOwnerFQName == "kotlin.ByteArray"
        }
        try #require(authored.count == 1)
        let producerLink = authored[0].externalLinkName ?? authored[0].mangledName
        #expect(producerLink != "kk_byteArray_toCValues")

        let consumerPath = "/virtual/project-consumer.kt"
        let consumer = makeCompilationContext(inputs: [consumerPath], searchPaths: [library.path],
            includeStdlib: false)
        _ = consumer.sourceManager.addFile(path: consumerPath, contents: Data("fun marker(): Int = 1".utf8))
        try runSema(consumer)
        try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
        let sema = try #require(consumer.sema)
        let array = try #require(consumer.symbol("kotlin.ByteArray"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: array, args: [], nullability: .nonNull)))
        let name = ["kotlinx", "cinterop", "toCValues"].map(consumer.interner.intern)
        let matches = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        let imported = try #require(matches.first {
            sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == true
        })
        #expect(!sema.symbols.isImportedStdlibSymbol(imported))
        #expect(sema.symbols.externalLinkName(for: imported) == producerLink)
        let runtime = try #require(matches.first {
            sema.symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues"
        })
        #expect(runtime != imported)
        #expect(sema.symbols.isSyntheticStubSymbol(runtime))
    }

}
