#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct IOBufferingAPIContractTests {
    private struct Index: Decodable {
        let schemaVersion: Int
        let upstreamCommit: String
        let rows: [Shape]
    }
    private struct Shape: Decodable {
        struct Parameter: Decodable {
            let name: String
            let type: String
            let `default`: Bool
        }
        let fqName: String
        let visibility: String
        let receiver: String?
        let signature: String
        let parameters: [Parameter]
        let annotationFQNames: [String]
        let upstreamRef: String
    }

    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try #require(ctx.options.stdlibLibraryPath == artifact && ctx.options.includeStdlib == !library)
        return ctx
    }

    @Test(arguments: [false, true])
    func officialBufferingSignaturesDefaultsAndAnnotations(library: Bool) throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let fixture = root.appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/buffering-api-shapes.expected.json")
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: fixture))
        try #require(index.schemaVersion == 1 && index.upstreamCommit == "362bdc35e159bad6da1e08101c8321792d762281")
        try #require(index.rows.count == 30)
        let ctx = try context("fun main() = 0", library: library)
        var records: [MetadataRecord] = []
        if library {
            let directory = URL(fileURLWithPath: try #require(ctx.options.stdlibLibraryPath), isDirectory: true)
            let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("manifest.json"))) as? [String: Any])
            try #require(manifest["moduleName"] as? String == "KSwiftKStdlib")
            try #require(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
            try #require(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            records = MetadataDecoder().decode(try Data(contentsOf: directory.appendingPathComponent("metadata.bin")))
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        let mangler = NameMangler()
        func encode(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: symbols, types: sema.types, nameResolver: resolve, unboxValueClasses: false)
        }
        for row in index.rows {
            let matching = symbols.lookupAll(fqName: row.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }.filter {
                    $0.kind == .function && !$0.flags.contains(.extensionMemberAlias)
                        && mangler.mangledSignature(for: $0, symbols: symbols, types: sema.types, nameResolver: resolve, unboxValueClasses: false) == row.signature
                }
            try #require(matching.count == 1, "\(row.upstreamRef): exact overload \(row.signature)")
            let symbol = try #require(matching.first)
            let signature = try #require(symbols.functionSignature(for: symbol.id))
            #expect(String(describing: symbol.visibility) == row.visibility)
            #expect(symbol.flags.contains(.importedLibrary) == library)
            #expect(signature.receiverType.map(encode) == row.receiver)
            #expect(signature.parameterTypes.map(encode) == row.parameters.map(\.type))
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.parameters.map(\.name))
            #expect(signature.valueParameterHasDefaultValues == row.parameters.map(\.default))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: row.parameters.count))
            let annotations = symbols.annotations(for: symbol.id).filter {
                $0.annotationFQName == "kotlinx.io.InternalIoApi" || $0.annotationFQName == "kotlin.IgnorableReturnValue"
            }
            #expect(annotations.map(\.annotationFQName) == row.annotationFQNames, "Exact annotation identity; BINARY survives the actual artifact")
            #expect(annotations.allSatisfy { $0.arguments.isEmpty && $0.useSiteTarget == nil })
            if library {
                let record = try #require(records.first { $0.fqName == row.fqName && $0.typeSignature == row.signature })
                #expect(record.valueParameterNames == row.parameters.map(\.name))
                #expect(record.valueParameterHasDefaultValues == row.parameters.map(\.default))
            }
        }
        for owner in ["Source", "Sink"] {
            let types = symbols.lookupAll(fqName: ["kotlinx", "io", owner].map { ctx.interner.intern($0) })
                .compactMap { symbols.symbol($0) }.filter { $0.kind == .interface }
            try #require(types.count == 1)
            #expect(types[0].visibility == .public && types[0].flags.contains(.sealedType))
            #expect(types[0].flags.contains(.importedLibrary) == library)
            let fqName = "kotlinx.io." + owner + ".buffer"
            let properties = symbols.lookupAll(fqName: fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }.filter { $0.kind == .property }
            try #require(properties.count == 1)
            let property = try #require(properties.first)
            #expect(property.visibility == .public && !property.flags.contains(.mutable))
            #expect(property.flags.contains(.importedLibrary) == library)
            #expect(encode(try #require(symbols.propertyType(for: property.id))) == "Lkotlinx.io.Buffer;")
            let annotations = symbols.annotations(for: property.id).filter { $0.annotationFQName == "kotlinx.io.InternalIoApi" }
            try #require(annotations.count == 1)
            #expect(annotations[0].arguments.isEmpty && annotations[0].useSiteTarget == nil)
        }
    }

    /// KUU-3911: a source declaration inside the compiled module shadows an
    /// imported declaration with the same fqName at every member-semantics
    /// position — supertype binding, inherited-member collection, abstract
    /// completeness and override checks must see only the source nominal's
    /// own members, never the bundled `kotlinx.io` contract surface. (Source
    /// mode is a different scenario: both declarations are then genuine
    /// same-package duplicates and SEMA-0001 correctly rejects them.)
    @Test
    func sameFqNameSourceDeclarationsShadowBundledMembers() throws {
        let ctx = try context("""
        package kotlinx.io

        public interface Source {
            public val buffer: Buffer
        }
        public interface Sink {
            public val buffer: Buffer
        }
        public class Buffer : Source, Sink {
            override val buffer: Buffer get() = this
        }
        """, library: true)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let fqName: (String) -> [InternedString] = { name in
            name.split(separator: ".").map { ctx.interner.intern(String($0)) }
        }
        // `kotlinx.io.Buffer` resolves to two classifiers here (the user class
        // and the bundled/imported one); the supertype must anchor on the
        // source-declared `Source`/`Sink`, so the only abstract member the
        // class owes is the `buffer` property it overrides.
        let bufferClass = try #require(
            symbols.lookupAll(fqName: fqName("kotlinx.io.Buffer"))
                .first { id in
                    symbols.symbol(id)?.kind == .class
                        && symbols.symbol(id)?.flags.contains(.importedLibrary) == false
                }
        )
        let supertypes = symbols.directSupertypes(for: bufferClass)
        let namedSupertypes = supertypes.filter { supertype in
            guard let superSym = symbols.symbol(supertype) else { return false }
            return superSym.fqName == fqName("kotlinx.io.Source") || superSym.fqName == fqName("kotlinx.io.Sink")
        }
        try #require(namedSupertypes.count == 2)
        for supertype in namedSupertypes {
            let superSym = try #require(symbols.symbol(supertype))
            #expect(superSym.kind == .interface)
            #expect(superSym.flags.contains(.importedLibrary) == false)
        }
    }

    @Test
    func fullyQualifiedBufferAndImportedStringExtensionsResolveFromBundledSources() throws {
        let ctx = try context("""
        import kotlinx.io.readString
        import kotlinx.io.writeString

        fun main() {
            val buffer = kotlinx.io.Buffer()
            buffer.writeString("ab")
            println(buffer.readString())
        }
        """, library: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func userRawSubtypesResolveInheritedAndDefaultCalls(library: Bool) throws {
        let ctx = try context("""
        @file:OptIn(kotlinx.io.InternalIoApi::class)
        package kuu1730core
        import kotlinx.io.*
        class UserSource : RawSource {
            override fun readAtMostTo(sink: Buffer, byteCount: Long): Long = -1L
            override fun close() {}
        }
        class UserSink : RawSink {
            override fun write(source: Buffer, byteCount: Long) {}
            override fun flush() {}
            override fun close() {}
        }
        fun selected(source: Source, sink: Sink, buffer: Buffer): Int {
            val rawSource: RawSource = UserSource()
            val rawSink: RawSink = UserSink()
            val wrappedSource: Source = rawSource.buffered()
            val wrappedSink: Sink = rawSink.buffered()
            rawSource.readAtMostTo(buffer, 1L)
            source.readAtMostTo(buffer, 1L)
            buffer.readAtMostTo(Buffer(), 1L)
            rawSink.write(buffer, 0L)
            sink.write(buffer, 0L)
            wrappedSource.readAtMostTo(ByteArray(2))
            source.readAtMostTo(ByteArray(2), endIndex = 1)
            wrappedSink.write(ByteArray(2))
            sink.write(ByteArray(2), endIndex = 1)
            return 0
        }
        """, library: library)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        var ranges: Set<SourceRange> = []
        var fqNames: [String] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ["readAtMostTo", "write", "buffered"].contains(ctx.interner.resolve(name)) else { continue }
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                  sema.bindings.exprType(for: id) != nil else { continue }
            guard ranges.insert(range).inserted else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            fqNames.append(symbol.fqName.map { ctx.interner.resolve($0) }.joined(separator: "."))
        }
        #expect(ranges.count == 11)
        #expect(fqNames.filter { $0 == "kotlinx.io.RawSource.readAtMostTo" }.count == 2)
        #expect(fqNames.filter { $0 == "kotlinx.io.Buffer.readAtMostTo" }.count == 1)
        #expect(fqNames.filter { $0 == "kotlinx.io.Source.readAtMostTo" }.count == 2)
        #expect(fqNames.filter { $0 == "kotlinx.io.buffered" }.count == 2)
        #expect(fqNames.filter { $0 == "kotlinx.io.RawSink.write" }.count == 2)
        #expect(fqNames.filter { $0 == "kotlinx.io.Sink.write" }.count == 2)
    }

    @Test(arguments: [false, true])
    func nativeEOFConstructorsKeepExactPublicNullableShape(library: Bool) throws {
        let ctx = try context("""
        package kuu1730eofcore
        import kotlinx.io.EOFException
        import kotlinx.io.IOException
        class Child(message: String?, cause: Throwable?) : EOFException(message, cause)
        fun make(root: Throwable?): EOFException = EOFException(cause = root, message = null)
        fun view(root: Throwable?): IOException = make(root)
        """, library: library)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let fqName = ["kotlinx", "io", "EOFException"].map { ctx.interner.intern($0) }
        let owner = try #require(symbols.lookup(fqName: fqName))
        let ownerInfo = try #require(symbols.symbol(owner))
        #expect(ownerInfo.kind == .class && ownerInfo.visibility == .public)
        #expect(ownerInfo.flags.contains(.openType) && ownerInfo.flags.contains(.importedLibrary) == library)
        let base = try #require(symbols.lookup(fqName: ["kotlinx", "io", "IOException"].map { ctx.interner.intern($0) }))
        #expect(symbols.directSupertypes(for: owner).contains(base))
        let throwable = try #require(symbols.lookup(fqName: ["kotlin", "Throwable"].map { ctx.interner.intern($0) }))
        let ownerType = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let nullableCause = sema.types.make(.classType(ClassType(classSymbol: throwable, args: [], nullability: .nullable)))
        let nullableMessage = sema.types.makeNullable(sema.types.stringType)
        let constructors = symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
            .compactMap { symbols.symbol($0) }.filter { $0.kind == .constructor }
        try #require(constructors.count == 3, "Native has noarg/message/message+cause, no cause-only or synthetic extra constructor")
        let expectedTypes: [[TypeID]] = [[], [nullableMessage], [nullableMessage, nullableCause]]
        let expectedNames = [[], ["message"], ["message", "cause"]]
        var records: [MetadataRecord] = []
        if let path = ctx.options.stdlibLibraryPath {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf:
                directory.appendingPathComponent("manifest.json"))) as? [String: Any])
            try #require(manifest["moduleName"] as? String == "KSwiftKStdlib")
            try #require(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            try #require(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
            records = MetadataDecoder().decode(try Data(contentsOf: directory.appendingPathComponent("metadata.bin")))
            let ownerRecord = try #require(records.first { $0.kind == .class && $0.fqName == "kotlinx.io.EOFException" })
            #expect(ownerRecord.visibility == .public && ownerRecord.isOpenClass)
        }
        let mangler = NameMangler()
        for (parameterTypes, names) in zip(expectedTypes, expectedNames) {
            let matches = constructors.filter { symbols.functionSignature(for: $0.id)?.parameterTypes == parameterTypes }
            try #require(matches.count == 1, "Exact Native EOF constructor parameter types")
            let constructor = try #require(matches.first)
            let signature = try #require(symbols.functionSignature(for: constructor.id))
            #expect(constructor.visibility == .public && constructor.flags.contains(.importedLibrary) == library)
            #expect(signature.receiverType == ownerType && signature.returnType == ownerType)
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0).map { ctx.interner.resolve($0.name) } } == names)
            #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: parameterTypes.count))
            #expect(signature.valueParameterIsVararg == Array(repeating: false, count: parameterTypes.count))
            if library {
                let encoded = mangler.mangledSignature(for: constructor, symbols: symbols, types: sema.types,
                    nameResolver: { ctx.interner.resolve($0) }, unboxValueClasses: false)
                let matchingRecords = records.filter {
                    $0.kind == .constructor && $0.fqName == "kotlinx.io.EOFException.<init>" && $0.typeSignature == encoded
                }
                try #require(matchingRecords.count == 1)
                let record = try #require(matchingRecords.first)
                #expect(record.visibility == .public && record.arity == parameterTypes.count)
                #expect(record.valueParameterNames == names && record.valueParameterHasDefaultValues == Array(repeating: false, count: names.count))
                #expect(record.externalLinkName?.isEmpty == false && record.defaultStubExternalLinkName == nil)
            } else {
                #expect(symbols.isSourceBackedSymbol(constructor.id))
            }
        }
    }

    @Test(arguments: [false, true])
    func implementationTypesStayInaccessibleToIndependentConsumer(library: Bool) throws {
        for body in ["RealSource(Buffer())", "RealSink(Buffer())", "PeekSource(Buffer())", "DiscardingSink()"] {
            let ctx = try context("package independentconsumer\nimport kotlinx.io.*\nfun illegal() = \(body)", library: library)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Each distinct internal/private constructor must be rejected: \(body)")
            let sema = try #require(ctx.sema)
            let typeName = String(body.prefix { $0 != "(" })
            let candidates = sema.symbols.lookupAll(fqName: ["kotlinx", "io", typeName].map { ctx.interner.intern($0) })
                .compactMap { sema.symbols.symbol($0) }.filter { $0.kind == .class }
            // A producer may omit unused private declarations; a present record
            // must retain its official visibility, never become public.
            if !library { try #require(!candidates.isEmpty) }
            #expect(candidates.allSatisfy { $0.visibility == (typeName == "DiscardingSink" ? .private : .internal) })
        }
        // This checks independent rejection, not diagnostic codes or statement ranges.
    }
}

@Suite
struct IOFileAPIContractTests {
    private struct Index: Decodable {
        let schemaVersion: Int
        let upstreamCommit: String
        let rowCount: Int
        let canonicalRecordCount: Int
        let allowedExistingExtras: [Extra]
        let rows: [Row]
    }
    private struct Extra: Decodable {
        let fqName: String
        let kind: String
        let typeSignature: String
    }
    private struct Row: Decodable {
        let rowID: String
        let canonicalKey: String
        let upstreamRef: String
        let fqName: String
        let kind: String
        let visibility: String
        let receiverKind: String
        let receiverTypeSignature: String?
        let typeSignature: String?
        let parameterNames: [String]
        let parameterTypeSignatures: [String]
        let vararg: [Bool]
        let defaults: [Bool]
        let returnTypeSignature: String?
        let inline: Bool
        let operatorDeclared: Bool
        let `override`: Bool
        let typeParameterCount: Int
        let open: Bool
        let sealed: Bool
        let annotations: [Annotation]
        let superFQNames: [String]
        let getterSignature: String?
    }
    private struct Annotation: Decodable {
        struct Argument: Decodable {
            let name: String?
            let expression: String
        }
        let fqName: String
        let arguments: [Argument]
    }

    private func context(_ source: String, library: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        #expect(ctx.options.stdlibLibraryPath == artifact)
        #expect(ctx.options.includeStdlib == !library)
        if let artifact {
            let url = URL(fileURLWithPath: artifact, isDirectory: true)
            let data = try Data(contentsOf: url.appendingPathComponent("manifest.json"))
            let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(manifest["moduleName"] as? String == "KSwiftKStdlib")
            #expect(manifest["formatVersion"] as? Int == 2)
            #expect(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        }
        return ctx
    }

    private func checkPathProvenance(_ ctx: CompilationContext, library: Bool) throws {
        let sema = try #require(ctx.sema)
        let id = try #require(sema.symbols.lookupAll(fqName: ["kotlinx", "io", "files", "Path"].map { ctx.interner.intern($0) }).first {
            sema.symbols.symbol($0)?.kind == .class
        })
        #expect(sema.symbols.symbol(id)?.flags.contains(.importedLibrary) == library)
    }

    @Test(arguments: [false, true])
    func all41CommonNativeViewsMatch32Declarations(library: Bool) throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/files-api-shapes.expected.json")
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: fixture))
        #expect(index.schemaVersion == 1)
        #expect(index.upstreamCommit == "362bdc35e159bad6da1e08101c8321792d762281")
        #expect(index.rowCount == 41 && index.rows.count == 41)
        #expect(Set(index.rows.map(\.rowID)).count == 41)
        #expect(Set(index.rows.map(\.canonicalKey)).count == index.canonicalRecordCount)
        #expect(index.canonicalRecordCount == 32)
        let ctx = try context("fun main() = 0", library: library)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        let mangler = NameMangler()
        func encode(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: symbols, types: sema.types, nameResolver: resolve, unboxValueClasses: false)
        }
        func signature(_ symbol: SemanticSymbol) -> String? {
            guard [.property, .constructor, .function].contains(symbol.kind) else { return nil }
            return mangler.mangledSignature(for: symbol, symbols: symbols, types: sema.types,
                                           nameResolver: resolve, unboxValueClasses: false)
        }
        var records: [MetadataRecord] = []
        if let path = ctx.options.stdlibLibraryPath {
            records = MetadataDecoder().decode(try Data(contentsOf: URL(fileURLWithPath: path + "/metadata.bin")))
            #expect(!records.isEmpty)
        }
        var matched = Set<SymbolID>()
        for row in index.rows {
            let candidates = symbols.lookupAll(fqName: row.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }.filter {
                    String(describing: $0.kind) == row.kind && !$0.flags.contains(.extensionMemberAlias)
                        && signature($0) == row.typeSignature
                }
            #expect(candidates.count == 1, "\(row.rowID) \(row.upstreamRef): \(candidates.count) candidates")
            let symbol = try #require(candidates.first)
            matched.insert(symbol.id)
            #expect(String(describing: symbol.visibility) == row.visibility)
            #expect(symbol.flags.contains(.importedLibrary) == library)
            #expect(!symbol.flags.contains(.memberExtension))
            #expect(!symbol.flags.contains(.inlineFunction) && row.inline == false)
            #expect(symbol.flags.contains(.operatorFunction) == row.operatorDeclared)
            #expect(symbol.flags.contains(.overrideMember) == row.override)
            if row.kind == "class" { #expect(symbol.flags.contains(.openType) == row.open) }
            if row.kind == "class" || row.kind == "interface" { #expect(symbol.flags.contains(.sealedType) == row.sealed) }
            if row.kind == "function" || row.kind == "constructor" {
                let fn = try #require(symbols.functionSignature(for: symbol.id))
                #expect(TypeCheckHelpers().declaresExtensionReceiver(symbol.id, sema: sema, interner: ctx.interner) == (row.receiverKind == "PACKAGE_EXTENSION"))
                #expect(fn.receiverType.map(encode) == row.receiverTypeSignature)
                #expect(fn.parameterTypes.map(encode) == row.parameterTypeSignatures)
                #expect(fn.valueParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.parameterNames)
                #expect(fn.valueParameterIsVararg == row.vararg)
                #expect(fn.valueParameterHasDefaultValues == row.defaults)
                #expect(encode(fn.returnType) == row.returnTypeSignature)
                #expect(fn.typeParameterSymbols.count == row.typeParameterCount)
                #expect(fn.contextReceiverTypes.isEmpty && !fn.isSuspend)
            }
            if row.kind == "property" {
                #expect(!symbol.flags.contains(.mutable) && !symbol.flags.contains(.constValue))
                #expect(symbols.extensionPropertyReceiverType(for: symbol.id) == nil)
                let propertyType = try #require(symbols.propertyType(for: symbol.id))
                #expect(encode(propertyType) == row.typeSignature)
                #expect(symbol.fqName.dropLast().map(resolve).joined(separator: ".") == row.fqName.split(separator: ".").dropLast().joined(separator: "."))
                #expect("F0<" + (row.receiverTypeSignature.map { "R" + $0 + "," } ?? "") + encode(propertyType) + ">" == row.getterSignature)
            }
            if row.kind == "class" || row.kind == "interface" {
                #expect(symbols.directSupertypes(for: symbol.id).compactMap { symbols.symbol($0)?.fqName.map(resolve).joined(separator: ".") }.sorted() == row.superFQNames.sorted())
            }
            try checkAnnotations(symbols.annotations(for: symbol.id), expected: row.annotations)
            if library {
                let emitted = records.filter { $0.fqName == row.fqName && String(describing: $0.kind) == row.kind && $0.typeSignature == row.typeSignature }
                #expect(emitted.count == 1, "\(row.rowID) must have one canonical emitted record")
                let record = try #require(emitted.first)
                try checkAnnotations(record.annotations, expected: row.annotations)
                if row.kind == "property" {
                    if symbols.propertyHasCustomGetter(for: symbol.id) {
                        #expect(record.propertyGetterExternalLinkName?.isEmpty == false)
                    } else {
                        #expect(record.propertyGetterExternalLinkName == nil)
                    }
                    #expect(record.propertySetterExternalLinkName == nil && record.propertyReceiverTypeSignature == nil)
                    #expect(record.constValueLiteral == nil)
                }
                if row.defaults.contains(true) { #expect(record.defaultStubExternalLinkName?.isEmpty == false) }
            }
        }
        #expect(matched.count == 32)
        var retained = Set<SymbolID>()
        for extra in index.allowedExistingExtras {
            let found = symbols.lookupAll(fqName: extra.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }.filter { String(describing: $0.kind) == extra.kind && signature($0) == extra.typeSignature }
            #expect(found.count == 1, "Retained existing extra \(extra.fqName)")
            let extraSymbol = try #require(found.first)
            retained.insert(extraSymbol.id)
        }
        let retainedGetters = Set(retained.compactMap { symbols.extensionPropertyGetterAccessor(for: $0) })
        func hasPublicOwnerChain(_ symbol: SemanticSymbol) -> Bool {
            var current: SymbolID? = symbol.id
            var visited = Set<SymbolID>()
            while let id = current {
                guard visited.insert(id).inserted, let owner = symbols.symbol(id) else { return false }
                if owner.kind != .package && owner.visibility != .public && owner.visibility != .protected { return false }
                current = symbols.parentSymbol(for: id)
            }
            return true
        }
        let publicAPIs = symbols.allSymbols().filter { symbol in
            guard symbol.fqName.map(resolve).joined(separator: ".").hasPrefix("kotlinx.io.files."),
                  symbol.visibility == .public || symbol.visibility == .protected,
                  [.function, .constructor, .property, .class, .interface, .object, .enumClass, .annotationClass, .typeAlias].contains(symbol.kind),
                  !symbol.flags.contains(.extensionMemberAlias),
                  hasPublicOwnerChain(symbol),
                  symbols.propertySymbol(forAccessor: symbol.id) == nil,
                  symbols.accessorOwnerProperty(for: symbol.id) == nil,
                  !retainedGetters.contains(symbol.id) else { return false }
            // Import reconstructs a companion initializer solely from the owner's metadata link.
            if symbol.flags == [.synthetic, .importedLibrary],
               let owner = symbols.parentSymbol(for: symbol.id), matched.contains(owner),
               symbols.companionObjectInitializerSymbol(for: owner) == symbol.id { return false }
            return true
        }
        #expect(Set(publicAPIs.map(\.id)) == matched.union(retained), "Unexpected APIs: \(publicAPIs.filter { !matched.contains($0.id) && !retained.contains($0.id) }.map { $0.fqName.map(resolve).joined(separator: ".") })")
    }

    @Test(arguments: [false, true])
    func legacyExtensionsResolveAndReportActualErrorDeprecations(library: Bool) throws {
        let ctx = try context("""
        import kotlinx.io.files.Path
        import kotlinx.io.files.source
        import kotlinx.io.files.sink
        fun read(path: Path) = path.source()
        fun write(path: Path) = path.sink()
        """, library: library)
        try? runSema(ctx)
        try checkPathProvenance(ctx, library: library)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
        #expect(errors.contains { $0.message.contains("Use FileSystem.source instead") })
        #expect(errors.contains { $0.message.contains("Use FileSystem.sink instead") })
    }

    @Test(arguments: [false, true])
    func ordinaryConsumerCannotCallInternalPathConstructor(library: Bool) throws {
        let ctx = try context("import kotlinx.io.files.Path\nfun forbidden() = Path(\"a\", true)", library: library)
        try? runSema(ctx)
        try checkPathProvenance(ctx, library: library)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [false, true])
    func systemFileSystemIsAValueNotANominalType(library: Bool) throws {
        let ctx = try context("import kotlinx.io.files.SystemFileSystem\nfun forbidden(value: SystemFileSystem) = value", library: library)
        try? runSema(ctx)
        try checkPathProvenance(ctx, library: library)
        #expect(ctx.diagnostics.hasError)
    }

    private func checkAnnotations(_ actual: [MetadataAnnotationRecord], expected: [Annotation]) throws {
        let declarations = actual.filter { $0.annotationFQName != "kotlin.Metadata" && $0.annotationFQName != "kotlin.OptIn" }
        #expect(Set(declarations.map(\.annotationFQName)) == Set(expected.map(\.fqName)))
        for annotation in expected {
            let record = try #require(declarations.first { $0.annotationFQName == annotation.fqName })
            #expect(record.useSiteTarget == nil && record.arguments.count == annotation.arguments.count)
            for (argument, observed) in zip(annotation.arguments, record.arguments) {
                let expression: String
                if let name = argument.name {
                    let parts = observed.split(separator: "=", maxSplits: 1)
                    #expect(parts.count == 2 && parts[0].trimmingCharacters(in: .whitespacesAndNewlines) == name)
                    expression = parts.count == 2 ? String(parts[1]) : observed
                } else { expression = observed }
                #expect(canonicalExpression(expression) == canonicalExpression(argument.expression))
            }
        }
    }

    private func canonicalExpression(_ expression: String) -> String {
        var quoted = false
        var escaped = false
        var result = ""
        for char in expression {
            if quoted {
                result.append(char)
                if escaped { escaped = false }
                else if char == "\\" { escaped = true }
                else if char == "\"" { quoted = false }
            } else if char == "\"" {
                quoted = true
                result.append(char)
            } else if !char.isWhitespace { result.append(char) }
        }
        return result
    }
}
#endif
