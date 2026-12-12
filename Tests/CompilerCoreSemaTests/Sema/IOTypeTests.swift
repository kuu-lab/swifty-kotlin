@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct IOBufferContractTests {
    private struct Index: Decodable {
        let schemaVersion: Int
        let upstreamCommit: String
        let ledger_count: Int
        let functions: [Function]
        let context_properties: [ContextProperty]
    }
    private struct Function: Decodable {
        struct Parameter: Decodable {
            let name: String
            let type: String
        }
        let fqName: String
        let receiver: String
        let signature: String
        let parameters: [Parameter]
        let effectiveDefaults: [Bool]
    }
    private struct ContextProperty: Decodable {
        let official_property: String
        let official_type: String
        let private_implementation: String
    }

    private func index() throws -> Index {
        var directory = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { directory.deleteLastPathComponent() }
        let result = try JSONDecoder().decode(Index.self, from: Data(contentsOf:
            directory.appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/buffer-api-shapes.expected.json")))
        try #require(result.schemaVersion == 1 && result.ledger_count == 218)
        try #require(result.upstreamCommit == "362bdc35e159bad6da1e08101c8321792d762281")
        try #require(result.functions.count == 30 && result.context_properties.count == 3)
        return result
    }

    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        if let artifact {
            let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf:
                URL(fileURLWithPath: artifact).appendingPathComponent("manifest.json"))) as? [String: Any])
            try #require(manifest["moduleName"] as? String == "KSwiftKStdlib")
            try #require(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            try #require(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let result = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = result.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try #require(result.options.includeStdlib == !library && result.options.stdlibLibraryPath == artifact)
        return result
    }

    @Test(arguments: [false, true])
    func publicBufferShapesAndDefaultsMatchTheRelease(library: Bool) throws {
        let expected = try index()
        let ctx = try context("fun main() = 0", library: library)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let mangler = NameMangler()
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        func encoded(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: symbols, types: sema.types, nameResolver: resolve, unboxValueClasses: false)
        }
        for row in expected.functions {
            let matches = symbols.lookupAll(fqName: row.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }.filter {
                    $0.kind == .function && !$0.flags.contains(.extensionMemberAlias)
                        && mangler.mangledSignature(for: $0, symbols: symbols, types: sema.types,
                            nameResolver: resolve, unboxValueClasses: false) == row.signature
                }
            try #require(matches.count == 1, "Exact Buffer overload \(row.fqName) \(row.signature)")
            let symbol = try #require(matches.first)
            let signature = try #require(symbols.functionSignature(for: symbol.id))
            #expect(symbol.visibility == .public && symbol.flags.contains(.importedLibrary) == library)
            #expect(signature.receiverType.map(encoded) == row.receiver)
            #expect(signature.parameterTypes.map(encoded) == row.parameters.map(\.type))
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.parameters.map(\.name))
            #expect(signature.valueParameterHasDefaultValues == row.effectiveDefaults)
            if row.fqName == "kotlinx.io.Buffer.get" { #expect(symbol.flags.contains(.operatorFunction)) }
            if row.fqName == "kotlinx.io.Buffer.hintEmit" {
                #expect(symbols.annotations(for: symbol.id).filter { $0.annotationFQName == "kotlinx.io.InternalIoApi" }.count == 1)
            }
        }
        let size = symbols.lookupAll(fqName: "kotlinx.io.Buffer.size".split(separator: ".").map { ctx.interner.intern(String($0)) })
            .compactMap { symbols.symbol($0) }.filter { $0.kind == .property }
        try #require(size.count == 1)
        let property = try #require(size.first)
        #expect(property.visibility == .public && !property.flags.contains(.mutable))
        #expect(encoded(try #require(symbols.propertyType(for: property.id))) == "J")
    }

    @Test(arguments: [false, true])
    func internalContextPropertiesHaveTypedGettersAndPrivateImplementations(library: Bool) throws {
        let ctx = try context("fun main() = 0", library: library)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        // Bundled source declarations are typechecked here but are not emitted
        // into the consumer KIR; the dedicated runtime matrix exercises them.
        let symbols = try #require(ctx.sema).symbols
        let sema = try #require(ctx.sema)
        let mangler = NameMangler()
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        var records: [MetadataRecord] = []
        if let path = ctx.options.stdlibLibraryPath {
            records = MetadataDecoder().decode(try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("metadata.bin")))
        }
        for row in try index().context_properties {
            let name = "kotlinx.io.unsafe." + row.official_property
            let all = symbols.lookupAll(fqName: name.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }
            let properties = all.filter { $0.kind == .property }
            try #require(properties.count == 1, "\(name) is a property rather than the old object classifier")
            #expect(all.allSatisfy { $0.kind == .property || $0.kind == .function })
            let property = try #require(properties.first)
            #expect(property.visibility == .internal && !property.flags.contains(.mutable))
            #expect(property.flags.contains(.importedLibrary) == library)
            let type = try #require(symbols.propertyType(for: property.id))
            #expect(mangler.encodeType(type, symbols: symbols, types: sema.types, nameResolver: resolve,
                unboxValueClasses: false) == "Lkotlinx.io.unsafe.\(row.official_type);")
            let getterID = symbols.extensionPropertyGetterAccessor(for: property.id)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property.id)
            #expect(symbols.propertyHasCustomGetter(for: property.id))
            if library {
                let signature = try #require(symbols.functionSignature(for: getterID))
                #expect(signature.parameterTypes.isEmpty && signature.returnType == type && signature.receiverType == nil)
                let getter = try #require(symbols.symbol(getterID), "An artifact must restore its emitted getter")
                #expect(getter.visibility == property.visibility && getter.visibility == .internal)
                #expect(getter.flags.contains(.importedLibrary))
                #expect(symbols.accessorOwnerProperty(for: getterID) == property.id)
            }
            for annotation in ["kotlin.PublishedApi", "kotlinx.io.UnsafeIoApi"] {
                let entries = symbols.annotations(for: property.id).filter { $0.annotationFQName == annotation }
                #expect(entries.count == 1 && entries.allSatisfy { $0.arguments.isEmpty && $0.useSiteTarget == nil })
            }
            let getterMarkers = (symbols.annotations(for: property.id) + symbols.annotations(for: getterID))
                .filter { $0.annotationFQName == "kotlin.jvm.JvmSynthetic" }
            #expect(!getterMarkers.isEmpty && getterMarkers.allSatisfy {
                $0.arguments.isEmpty && ($0.useSiteTarget == nil || $0.useSiteTarget == "get")
            })
            if library {
                let record = try #require(records.first { $0.fqName == name && $0.kind == .property })
                #expect(record.visibility == .internal && record.propertyGetterExternalLinkName?.isEmpty == false)
                #expect(record.propertySetterExternalLinkName == nil)
                for item in records where item.fqName == "kotlinx.io.unsafe." + row.private_implementation {
                    #expect(item.visibility == .private, "Backing object must not become public/internal API")
                }
            } else {
                let implementations = symbols.lookupAll(fqName: ("kotlinx.io.unsafe." + row.private_implementation)
                    .split(separator: ".").map { ctx.interner.intern(String($0)) }).compactMap { symbols.symbol($0) }
                #expect(!implementations.isEmpty && implementations.allSatisfy { $0.visibility == .private })
            }
        }
    }

    @Test(arguments: [false, true], ["SegmentReadContextImpl", "SegmentWriteContextImpl", "BufferIterationContextImpl",
        "SegmentReadContextSingleton", "SegmentWriteContextSingleton", "BufferIterationContextSingleton"])
    func unsuppressedConsumersCannotAccessContextInternals(library: Bool, name: String) throws {
        let source = """
        @file:OptIn(kotlinx.io.UnsafeIoApi::class)
        import kotlinx.io.unsafe.*
        fun rejected() = \(name)
        """
        let ctx = try context(source, library: library)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "One isolated invisible value use must fail: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        var ranges: Set<SourceRange> = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .nameRef(value, _) = expr, ctx.interner.resolve(value) == name else { continue }
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { continue }
            ranges.insert(range)
            #expect(sema.bindings.identifierSymbol(for: id) == nil)
        }
        #expect(ranges.count == 1, "Actual rejected source occurrence must be present")
    }
}

@Suite
struct IONumericAPIContractTests {
    private struct Index: Decodable {
        let schemaVersion: Int
        let upstreamCommit: String
        let commonLedgerCount: Int
        let neighborControlCount: Int
        let optInRetention: String
        let rows: [Shape]
    }
    private struct Shape: Decodable {
        struct Parameter: Decodable {
            let name: String
            let type: String
            let `default`: Bool
        }
        let rowID: String
        let fqName: String
        let visibility: String
        let receiver: String
        let signature: String
        let parameters: [Parameter]
        let optInArguments: [String]
        let sourceOnly: Bool
        let abstract: Bool
        let upstreamRef: String
        let scope: String
    }

    private func root() -> URL {
        var result = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { result.deleteLastPathComponent() }
        return result
    }

    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try #require(ctx.options.stdlibLibraryPath == artifact)
        try #require(ctx.options.includeStdlib == !library)
        return ctx
    }

    @Test(arguments: [false, true])
    func commonNumericAndArrayMetadataMatchesOfficialSource(library: Bool) throws {
        let fixture = root().appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/numeric-api-shapes.expected.json")
        let pinned = try JSONDecoder().decode(Index.self, from: Data(contentsOf: fixture))
        try #require(pinned.schemaVersion == 1)
        try #require(pinned.upstreamCommit == "362bdc35e159bad6da1e08101c8321792d762281")
        try #require(pinned.commonLedgerCount == 46 && pinned.neighborControlCount == 6)
        try #require(pinned.rows.count == 52 && Set(pinned.rows.map(\.rowID)).count == 52)
        try #require(pinned.rows.filter { $0.scope == "KUU1731_COMMON_LEDGER" }.count == 46)
        // Kotlin 2.3.10 OptIn is SOURCE retention, not a library annotation.
        try #require(pinned.optInRetention == "SOURCE")
        let ctx = try context("fun main() = 0", library: library)
        var records: [MetadataRecord] = []
        if library {
            let path = try #require(ctx.options.stdlibLibraryPath)
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            let manifest = try #require(JSONSerialization.jsonObject(
                with: Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            ) as? [String: Any])
            try #require(manifest["moduleName"] as? String == "KSwiftKStdlib")
            try #require(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            try #require(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
            records = MetadataDecoder().decode(try Data(
                contentsOf: directory.appendingPathComponent("metadata.bin")
            ))
            try #require(!records.isEmpty)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        let mangler = NameMangler()
        func encoded(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: symbols, types: sema.types,
                               nameResolver: resolve, unboxValueClasses: false)
        }
        for row in pinned.rows {
            if library && row.sourceOnly {
                for record in records where record.fqName == row.fqName {
                    #expect(record.visibility == .private, "Private helper may never be exported as public")
                }
                continue
            }
            let observed = symbols.lookupAll(fqName: row.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }
                .filter { $0.kind == .function && !$0.flags.contains(.extensionMemberAlias)
                    && mangler.mangledSignature(for: $0, symbols: symbols, types: sema.types,
                                                nameResolver: resolve, unboxValueClasses: false) == row.signature }
            try #require(observed.count == 1, "\(row.rowID) \(row.upstreamRef): expected exact overload \(row.signature)")
            let symbol = try #require(observed.first)
            let signature = try #require(symbols.functionSignature(for: symbol.id))
            #expect(String(describing: symbol.visibility) == row.visibility, "\(row.rowID) visibility")
            #expect(symbol.flags.contains(.importedLibrary) == library, "Actual requested producer mode")
            #expect(signature.receiverType.map(encoded) == row.receiver, "\(row.rowID) receiver")
            #expect(signature.parameterTypes.map(encoded) == row.parameters.map(\.type))
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.parameters.map(\.name))
            #expect(signature.valueParameterHasDefaultValues == row.parameters.map(\.default))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: row.parameters.count))
            #expect(signature.typeParameterSymbols.isEmpty && !signature.isSuspend)
            let optIn = symbols.annotations(for: symbol.id).filter { $0.annotationFQName == "kotlin.OptIn" }
            if library || row.optInArguments.isEmpty {
                #expect(optIn.isEmpty, "\(row.rowID) exact SOURCE-retention boundary")
            } else {
                try #require(optIn.count == 1, "\(row.rowID) official OptIn")
                let annotation = try #require(optIn.first)
                #expect(annotation.useSiteTarget == nil)
                #expect(annotation.arguments.map(canonicalMarker) == row.optInArguments.map(canonicalMarker),
                        "\(row.rowID) exact marker class literals and order")
            }
            if library {
                let record = try #require(records.first { $0.fqName == row.fqName && $0.typeSignature == row.signature })
                #expect(record.valueParameterNames == row.parameters.map(\.name))
                #expect(record.valueParameterHasDefaultValues == row.parameters.map(\.default))
                if !row.abstract && row.parameters.contains(where: { $0.default }) {
                    #expect(record.defaultStubExternalLinkName?.isEmpty == false, "Actual default stub must cross artifact boundary")
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func privateArrayImplementationIsNotCallableByConsumer(library: Bool) throws {
        let ctx = try context("""
        import kotlinx.io.*
        fun illegal(source: Source): ByteArray = source.readByteArrayImpl(1)
        """, library: library)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        var ranges: Set<SourceRange> = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ctx.interner.resolve(name) == "readByteArrayImpl" else { continue }
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { continue }
            ranges.insert(range)
            #expect(sema.bindings.callBinding(for: id) == nil)
        }
        #expect(ranges.count == 1)
    }

    private func canonicalMarker(_ value: String) -> String {
        let text = value.replacingOccurrences(of: " ", with: "")
        // Exact official imported marker identities only; no suffix matching.
        let names = ["InternalIoApi", "DelicateIoApi", "UnsafeIoApi"]
        for name in names where text == name + "::class" { return "kotlinx.io." + text }
        if text == "UnsafeByteStringApi::class" { return "kotlinx.io.bytestring.unsafe." + text }
        return text
    }
}

@Suite(.serialized)
struct IOAppleAPIContractTests {
    @Test(arguments: [false, true])
    func sixAppleExtensionsHaveRealTypedPublicSourceAndImportedShapes(library: Bool) throws {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun main() = 0".utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let rows: [(String, String, String)] = [
            ("kotlinx.io.bytestring.toNSData", "Lkotlinx.io.bytestring.ByteString;", "Lplatform.Foundation.NSData;"),
            ("kotlinx.io.bytestring.toByteString", "Lplatform.Foundation.NSData;", "Lkotlinx.io.bytestring.ByteString;"),
            ("kotlinx.io.asSource", "Lplatform.Foundation.NSInputStream;", "Lkotlinx.io.RawSource;"),
            ("kotlinx.io.asSink", "Lplatform.Foundation.NSOutputStream;", "Lkotlinx.io.RawSink;"),
            ("kotlinx.io.asNSInputStream", "Lkotlinx.io.Source;", "Lplatform.Foundation.NSInputStream;"),
            ("kotlinx.io.asNSOutputStream", "Lkotlinx.io.Sink;", "Lplatform.Foundation.NSOutputStream;"),
        ]
        let mangler = NameMangler()
        func encoded(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: sema.symbols, types: sema.types,
                nameResolver: { ctx.interner.resolve($0) }, unboxValueClasses: false)
        }
        var records: [MetadataRecord] = []
        if let artifact {
            let directory = URL(fileURLWithPath: artifact, isDirectory: true)
            let manifest = try #require(JSONSerialization.jsonObject(with:
                Data(contentsOf: directory.appendingPathComponent("manifest.json"))) as? [String: Any])
            try #require(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
            records = MetadataDecoder().decode(try Data(contentsOf: directory.appendingPathComponent("metadata.bin")))
        }
        for (fqName, receiver, result) in rows {
            let name = fqName.split(separator: ".").map { ctx.interner.intern(String($0)) }
            let matches = sema.symbols.lookupAll(fqName: name).compactMap { id -> SemanticSymbol? in
                guard let signature = sema.symbols.functionSignature(for: id),
                    let type = signature.receiverType, encoded(type) == receiver,
                    let symbol = sema.symbols.symbol(id), symbol.kind == .function,
                    !symbol.flags.contains(.extensionMemberAlias) else { return nil }
                return symbol
            }
            let symbol = try #require(matches.count == 1 ? matches.first : nil, "\(fqName): \(matches)")
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            #expect(symbol.visibility == .public)
            #expect(symbol.flags.contains(.importedLibrary) == library)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.valueParameterHasDefaultValues.isEmpty)
            #expect(encoded(signature.returnType) == result)
            let optIn = sema.symbols.annotations(for: symbol.id).filter { $0.annotationFQName == "kotlin.OptIn" }
            let expectedMarkers: [String]
            switch fqName {
            case "kotlinx.io.bytestring.toNSData":
                expectedMarkers = ["kotlinx.cinterop.UnsafeNumber::class", "kotlinx.cinterop.BetaInteropApi::class", "kotlinx.cinterop.ExperimentalForeignApi::class"]
            case "kotlinx.io.bytestring.toByteString":
                expectedMarkers = ["kotlinx.cinterop.ExperimentalForeignApi::class", "kotlinx.cinterop.UnsafeNumber::class", "kotlinx.io.bytestring.unsafe.UnsafeByteStringApi::class"]
            default: expectedMarkers = []
            }
            if library || expectedMarkers.isEmpty {
                #expect(optIn.isEmpty, "Exact SOURCE-retention and unannotated function boundary")
            } else {
                try #require(optIn.count == 1)
                let annotation = try #require(optIn.first)
                #expect(annotation.useSiteTarget == nil)
                #expect(annotation.arguments.map(canonicalMarker) == expectedMarkers)
            }
            if library {
                let encodedSignature = mangler.mangledSignature(for: symbol, symbols: sema.symbols, types: sema.types,
                    nameResolver: { ctx.interner.resolve($0) }, unboxValueClasses: false)
                let record = try #require(records.first { $0.kind == .function && $0.fqName == fqName && $0.typeSignature == encodedSignature })
                #expect(record.visibility == .public)
                #expect(record.valueParameterHasDefaultValues.isEmpty)
                #expect(record.annotations.allSatisfy { $0.annotationFQName != "kotlin.OptIn" })
            }
        }
    }

    private func canonicalMarker(_ value: String) -> String {
        let text = value.replacingOccurrences(of: " ", with: "")
        let cinteropMarkers = ["UnsafeNumber", "BetaInteropApi", "ExperimentalForeignApi"]
        for name in cinteropMarkers where text == name + "::class" { return "kotlinx.cinterop." + text }
        if text == "UnsafeByteStringApi::class" { return "kotlinx.io.bytestring.unsafe." + text }
        return text
    }
}
