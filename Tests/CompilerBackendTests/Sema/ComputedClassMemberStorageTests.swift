@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ComputedClassMemberStorageTests {
    private let classSource = """
            class MutableComputed(var stored: Int) {
                var computed: Int
                    get() = stored + 1
                    set(value) { stored = value - 1 }
                var backed: Int = 2
                    get() = field + 1
                    set(value) { field = value - 1 }
                var defaultGetter: Int = 3
                    set(value) { field = value - 1 }
                var defaultSetter: Int = 4
                    get() = field + 1
                val readOnly: Int get() = stored + 1
                val explicit: Int
                    field = 5
            }
            """

    private let probeSource = """
            fun probe(v: MutableComputed): Int {
                v.computed = 10
                v.backed = 20
                v.defaultGetter = 30
                v.defaultSetter = 40
                return v.computed + v.backed + v.defaultGetter + v.defaultSetter + v.readOnly + v.explicit
            }
            """

    @Test
    func fullyCustomMutableMemberHasNoStorage() throws {
        let source = classSource + "\n" + probeSource
        let path = "/virtual/mutable-computed.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("MutableComputed"))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        let module = try #require(ctx.kir)
        let globals = Set(module.arena.declarations.compactMap { decl -> SymbolID? in
            guard case let .global(global) = decl else { return nil }
            return global.symbol
        })
        for name in ["computed", "readOnly"] {
            let property = try #require(ctx.symbol("MutableComputed." + name))
            #expect(sema.symbols.propertyHasCustomGetter(for: property))
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil, "Unexpected backing field for \(name)")
            #expect(layout.fieldOffsets[property] == nil)
            #expect(!globals.contains(property), "Unexpected KIR storage for \(name)")
        }
        for name in ["stored", "backed", "defaultGetter", "defaultSetter", "explicit"] {
            let property = try #require(ctx.symbol("MutableComputed." + name))
            let storage = sema.symbols.backingFieldSymbol(for: property) ?? property
            #expect(layout.fieldOffsets[storage] != nil, "Missing backing slot for \(name)")
            #expect(globals.contains(storage), "Missing KIR storage for \(name)")
        }
        let computed = try #require(ctx.symbol("MutableComputed.computed"))
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        #expect(!kirCalls(to: SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: computed), in: probe).isEmpty)
        #expect(!kirCalls(to: SyntheticSymbolScheme.propertySetterAccessorSymbol(for: computed), in: probe).isEmpty)
    }
    @Test
    func currentProjectArtifactOmitsOnlyComputedSlots() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let libraryPath = directory.appendingPathComponent("ComputedMembers.kklib")
        let sourcePath = "/virtual/computed-library.kt"
        let producer = makeCompilationContext(
            inputs: [sourcePath], moduleName: "ComputedMembers", emit: .library,
            outputPath: libraryPath.path, includeStdlib: false
        )
        _ = producer.sourceManager.addFile(path: sourcePath, contents: Data(classSource.utf8))
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: libraryPath.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: libraryPath.appendingPathComponent(metadataPath)))
        let ownerRecord = try #require(records.first { $0.fqName == "MutableComputed" && $0.kind == .class })
        let offsets = try #require(ownerRecord.fieldOffsets)
        let computed = try #require(records.first { $0.fqName == "MutableComputed.computed" && $0.kind == .property })
        #expect(computed.propertyGetterExternalLinkName?.isEmpty == false)
        #expect(computed.propertySetterExternalLinkName?.isEmpty == false)
        for name in ["computed", "readOnly"] { #expect(!offsets.contains("MutableComputed.\(name)@")) }
        for name in ["stored", "backed", "defaultGetter", "defaultSetter", "explicit"] {
            #expect(offsets.contains("MutableComputed.\(name)@"), "Missing persisted slot for \(name)")
        }

        let consumerPath = "/virtual/computed-application.kt"
        let consumer = makeCompilationContext(
            inputs: [consumerPath], emit: .kirDump, searchPaths: [libraryPath.path], includeStdlib: false
        )
        _ = consumer.sourceManager.addFile(path: consumerPath, contents: Data(probeSource.utf8))
        try runToKIR(consumer)
        try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
        let sema = try #require(consumer.sema)
        let owner = try #require(consumer.symbol("MutableComputed"))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        for name in ["computed", "readOnly"] {
            let property = try #require(consumer.symbol("MutableComputed." + name))
            #expect(layout.fieldOffsets[property] == nil)
        }
        for name in ["stored", "backed", "defaultGetter", "defaultSetter", "explicit"] {
            let property = try #require(consumer.symbol("MutableComputed." + name))
            #expect(layout.fieldOffsets[property] != nil, "Missing imported slot for \(name)")
        }
        let property = try #require(consumer.symbol("MutableComputed.computed"))
        let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
        let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
            ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
        #expect(sema.symbols.externalLinkName(for: getter) == computed.propertyGetterExternalLinkName)
        #expect(sema.symbols.externalLinkName(for: setter) == computed.propertySetterExternalLinkName)
        let module = try #require(consumer.kir)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: consumer.interner)
        #expect(!kirCalls(to: getter, in: probe).isEmpty)
        #expect(!kirCalls(to: setter, in: probe).isEmpty)
    }
}
