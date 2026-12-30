#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BuildKIRPhaseTimingTests {
    @Test
    func timingPreservesMultifileKIRAndInitializerOrder() throws {
        let inputs = ["/virtual/One.kt", "/virtual/Two.kt", "/virtual/Skipped.kt"]
        let sources = [
            Data("""
            val one = 1
            fun value(): Int = one
            """.utf8),
            Data("""
            val two = value()
            fun main(): Int = two
            """.utf8),
            Data("fun skippedBundled(): Int = 3".utf8),
        ]
        func build(timer: PhaseTimer?, detailed: Bool = false) throws -> String {
            let ctx = makeCompilationContext(
                inputs: inputs, frontendFlags: detailed ? ["time-kir-files"] : [], includeStdlib: false
            )
            for (index, path) in inputs.enumerated() {
                _ = ctx.sourceManager.addFile(
                    path: path, contents: sources[index], origin: index == 2 ? .bundledStdlib : .user
                )
            }
            try runSema(ctx)
            if let timer { ctx.installPhaseTimer(timer) }
            timer?.beginPhase("BuildKIR")
            defer { timer?.endPhase() }
            try BuildKIRPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
            return try #require(ctx.kir).dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
        }

        let unmeasured = try build(timer: nil)
        let timer = PhaseTimer()
        let measured = try build(timer: timer)
        #expect(unmeasured == measured)
        let phase = try #require(timer.phaseRecords.first)
        #expect(phase.name == "BuildKIR")
        #expect(phase.subRecords.map(\.name) == [
            "moduleSetup", "propertyConstantInitializers", "functionDefaultArguments",
            "skippedBundledFiles", "lowerSourceFiles", "synthesizeCompanionsAndEnumHelpers",
            "prepareInitializerCalls", "lowerImportedKlibs", "synthesizeLibraryInitializer",
            "finalizeTopLevelInitializers", "finalizeGeneratedDeclarations",
        ])
        let ordinaryFiles = try #require(phase.subRecords.first { $0.name == "lowerSourceFiles" })
        let ordinarySkipped = try #require(phase.subRecords.first { $0.name == "skippedBundledFiles" })
        #expect(ordinaryFiles.subRecords.isEmpty)
        #expect(ordinarySkipped.subRecords.isEmpty)

        let detailedTimer = PhaseTimer()
        #expect(try build(timer: detailedTimer, detailed: true) == unmeasured)
        #expect(try build(timer: nil, detailed: true) == unmeasured)
        let detailedPhase = try #require(detailedTimer.phaseRecords.first)
        #expect(detailedPhase.subRecords.map(\.name) == phase.subRecords.map(\.name))
        let lowered = try #require(detailedPhase.subRecords.first { $0.name == "lowerSourceFiles" })
        let skipped = try #require(detailedPhase.subRecords.first { $0.name == "skippedBundledFiles" })
        #expect(lowered.subRecords.count == 2)
        #expect(skipped.subRecords.count == 1)

        func prefix(_ index: Int, status: String) -> String {
            let path = FileFingerprint.sha256Hex(Data(inputs[index].utf8))
            let source = FileFingerprint.sha256Hex(sources[index])
            return "sourceFile.\(status).id\(index).path\(path).sha\(source)"
        }
        for (index, row) in lowered.subRecords.enumerated() {
            let key = prefix(index, status: "lowered")
            #expect(row.name.hasPrefix(key + ".decl"))
            let counts = row.name.dropFirst(key.count).split(separator: ".")
            #expect(counts.count == 3)
            for (component, label) in zip(counts, ["decl", "expr", "fileDecl"]) {
                #expect(component.hasPrefix(label))
                let count = try #require(Int(component.dropFirst(label.count)))
                #expect(count > 0)
            }
            #expect(row.endTime >= row.startTime)
        }
        let omitted = try #require(skipped.subRecords.first)
        #expect(omitted.name == prefix(2, status: "skipped") + ".decl0.expr0.fileDecl0")
        #expect(omitted.durationNanos == 0)
    }

    @Test
    func importedInitializerOrderSkipsIndexedDuplicateOwners() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"InitOrder","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let firstLink = "_KK_probe_First_init", secondLink = "_KK_probe_Second_init"
        let enumLink = "_KK_probe_Color_init", libraryLink = "_KK_probe_library_init"
        let records = [
            MetadataRecord(kind: .object, mangledName: "_KK_probe_First", fqName: "probe.First",
                           objectInitializerLinkName: firstLink),
            MetadataRecord(kind: .object, mangledName: "_KK_probe_Second", fqName: "probe.Second",
                           objectInitializerLinkName: secondLink),
            MetadataRecord(kind: .enumClass, mangledName: "_KK_probe_Color", fqName: "probe.Color",
                           enumStaticInitLinkName: enumLink),
        ]
        try MetadataEncoder().serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"))
        let path = "/virtual/InitializerOrder.kt"
        let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun main() {}".utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let firstName = ["probe", "First"].map(ctx.interner.intern)
        let secondName = ["probe", "Second"].map(ctx.interner.intern)
        #expect(!symbols.allSymbols().contains { $0.fqName == firstName })
        let second = try #require(symbols.lookup(fqName: secondName))
        let secondInitializer = try #require(symbols.objectInitializerSymbolIfKnown(for: second))
        #expect(symbols.externalLinkNameIfKnown(for: secondInitializer) == secondLink)

        let libraryName = ctx.interner.intern("__kk_library_top_level_init_InitOrder")
        let library = symbols.define(kind: .function, name: libraryName, fqName: [libraryName],
                                     declSite: nil, visibility: .public, flags: [.importedLibrary])
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: sema.types.unitType), for: library)
        symbols.setExternalLinkName(libraryLink, for: library)
        try BuildKIRPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        let expected = [secondLink, firstLink, enumLink, libraryLink]
        let links = main.body.compactMap { instruction -> String? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            let link = ctx.interner.resolve(callee)
            return expected.contains(link) ? link : nil
        }
        #expect(links == expected)
    }

}
#endif
