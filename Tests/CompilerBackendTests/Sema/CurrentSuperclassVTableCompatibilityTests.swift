@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CurrentSuperclassVTableCompatibilityTests {
    enum Mode: CaseIterable, Sendable {
        case matchingSource, grownSource, matchingArtifact, grownArtifact
        var grown: Bool { self == .grownSource || self == .grownArtifact }
        var artifact: Bool { self == .matchingArtifact || self == .grownArtifact }
    }

    private func addBase(to ctx: CompilationContext, grown: Bool) {
        let source = """
            package fixtures
            open class Base {
                open fun prior(): Int = 1
                \(grown ? "open fun added(): Int = 2" : "")
            }
            """
        _ = ctx.sourceManager.addFile(path: "__bundled_fixtures/Base.kt", contents: Data(source.utf8), origin: .bundledStdlib)
    }

    private func baseArtifact(at destination: URL, grown: Bool) throws {
        let ctx = makeCompilationContext(inputs: [], moduleName: "CurrentBaseStdlib", emit: .library,
            outputPath: destination.path, includeStdlib: false, stdlibOnly: true)
        addBase(to: ctx, grown: grown)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
    }

    @Test(arguments: Mode.allCases)
    func currentSourceOrStdlibArtifactRejectsProvableImportedPrefixCollision(mode: Mode) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let oldBase = dir.appendingPathComponent("old-base.kklib")
        let oldChild = dir.appendingPathComponent("old-child.kklib")
        try baseArtifact(at: oldBase, grown: false)
        let childPath = "/virtual/prior-child.kt"
        let producer = makeCompilationContext(inputs: [childPath], moduleName: "PriorChild", emit: .library,
            outputPath: oldChild.path, includeStdlib: false, stdlibLibraryPath: oldBase.path)
        _ = producer.sourceManager.addFile(path: childPath, contents: Data("""
            package fixtures
            open class Child : Base() {
                override fun prior(): Int = 7
                open fun marker(): Int = 123
            }
            """.utf8))
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let replayedChild = try #require(producer.symbol("fixtures.Child"))
        let prior = try #require(producer.symbol("fixtures.Child.prior"))
        let marker = try #require(producer.symbol("fixtures.Child.marker"))
        let oldLayout = try #require(producerSema.symbols.nominalLayout(for: replayedChild))
        #expect(oldLayout.vtableSlots[prior] == 0)
        #expect(oldLayout.vtableSlots[marker] == 1)
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: oldChild.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: oldChild.appendingPathComponent(metadataPath)))
        let childRecord = try #require(records.first { $0.fqName == "fixtures.Child" && $0.kind == .class })
        #expect(childRecord.vtableSlots?.contains("fixtures.Child.marker") == true)
        #expect(childRecord.vtableSlots?.contains("@1") == true)

        let currentBase = mode.grown ? dir.appendingPathComponent("current-base.kklib") : oldBase
        if mode == .grownArtifact { try baseArtifact(at: currentBase, grown: true) }
        let userPath = "/virtual/current-consumer.kt"
        let usage = """
            import fixtures.Base
            import fixtures.Child
            fun inherited(x: Base): Int = x.prior()
            fun marker(x: Child): Int = x.marker()
            """ + (mode.grown ? "\nfun added(x: Base): Int = x.added()" : "")
        let ctx = makeCompilationContext(inputs: [userPath], moduleName: "Consumer", emit: .kirDump,
            searchPaths: [oldChild.path], includeStdlib: false,
            stdlibLibraryPath: mode.artifact ? currentBase.path : nil)
        if !mode.artifact { addBase(to: ctx, grown: mode.grown) }
        _ = ctx.sourceManager.addFile(path: userPath, contents: Data(usage.utf8))
        try runSema(ctx)
        // A lazy imported nominal can first be demanded by KIR layout.
        // Match the actual driver boundary: do not enter later phases after
        // an error, and require rejection before object generation/linking.
        if !ctx.diagnostics.hasError {
            try BuildKIRPhase().run(ctx)
        }
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        if mode.grown {
            #expect(errors.count == 1, "\(errors)")
            #expect(errors.first?.code == "KSWIFTK-LIB-0040")
            #expect(errors.first?.message.contains("fixtures.Child.marker") == true)
            #expect(errors.first?.message.contains("Rebuild the dependent library") == true)
        } else {
            try #require(errors.isEmpty, "\(errors)")
            let sema = try #require(ctx.sema)
            let base = try #require(ctx.symbol("fixtures.Base"))
            let child = try #require(ctx.symbol("fixtures.Child"))
            let childPrior = try #require(ctx.symbol("fixtures.Child.prior"))
            let childMarker = try #require(ctx.symbol("fixtures.Child.marker"))
            #expect(sema.symbols.nominalLayout(for: base)?.vtableSize == 1)
            #expect(sema.symbols.nominalLayout(for: child)?.vtableSlots[childPrior] == 0)
            #expect(sema.symbols.nominalLayout(for: child)?.vtableSlots[childMarker] == 1)
        }
    }
}
