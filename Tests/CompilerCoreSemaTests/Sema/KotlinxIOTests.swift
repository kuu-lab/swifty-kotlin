@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-1367: the bundled `kotlinx.io` surface mirrors upstream kotlinx-io 0.9.1,
/// where `ByteString.hex()`, `ByteString.utf8()`,
/// `ByteArray.encodeToByteString()`, `Buffer.snapshot(byteCount)`, and
/// `ByteString` iteration do not exist — they are okio APIs, not kotlinx-io.
/// Real kotlinc + kotlinx-io 0.9.1 rejects every one of them, so the bundled
/// surface must keep rejecting them too. The real kotlinx-io members
/// (`snapshot()`, `toHexString()`, `decodeToString()`, `encodeToByteString()`
/// on `String`) must keep resolving.
@Suite
struct KotlinxIOByteStringSurfaceTests {
    @Test
    func realKotlinxIoByteStringSurfaceResolves() throws {
        let source = """
        import kotlinx.io.*
        import kotlinx.io.bytestring.*

        fun use(buffer: Buffer, bytes: ByteString): Int {
            val full = buffer.snapshot()
            val hex = bytes.toHexString()
            val text = bytes.decodeToString()
            val roundtrip = "hi".encodeToByteString()
            val parsed = "00ff".hexToByteString()
            val first = bytes[0]
            val range = bytes.indices
            return full.size + hex.length + text.length + roundtrip.size +
                parsed.size + first + range.count
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func okioOnlyByteStringMembersStayRejected() throws {
        let source = """
        import kotlinx.io.*
        import kotlinx.io.bytestring.*

        fun use(buffer: Buffer, bytes: ByteString) {
            bytes.hex()
            bytes.utf8()
            byteArrayOf(1).encodeToByteString()
            buffer.snapshot(2)
            for (b in bytes) { println(b) }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 5)], includeStdlib: true)
        let codes = ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map(\.code)
            .sorted()
        #expect(codes == [
            "KSWIFTK-SEMA-0002",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0172",
        ], "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct KotlinxIOPathSourceTests {
    @Test
    func testPathFactoriesPropertiesAndFileExceptionResolveFromBundledSource() throws {
        let source = """
        import kotlinx.io.files.Path
        import kotlinx.io.files.SystemPathSeparator
        import kotlinx.io.files.SystemTemporaryDirectory
        import kotlinx.io.files.FileNotFoundException

        fun simple(): Path = Path("/tmp/test")
        fun child(): Path = Path(Path("/tmp"), "a", "b")
        fun parentOf(path: Path): Path? = path.parent
        fun baseName(path: Path): String = path.name
        fun rooted(path: Path): Boolean = path.isAbsolute
        fun separator(): Char = SystemPathSeparator
        fun temporary(): Path = SystemTemporaryDirectory
        fun missing(): FileNotFoundException = FileNotFoundException("missing")
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        for name in ["Path", "FileNotFoundException"] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["kotlinx", "io", "files", name].map { interner.intern($0) }
            ))
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
        }
    }
}

@Suite
struct ByteStringAPIShapeTests {
    private struct Index: Decodable {
        let schemaVersion: Int
        let upstreamCommit: String
        let rowCount: Int
        let canonicalRecordCount: Int
        let rows: [Row]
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
        let inline: Bool
        let operatorDeclared: Bool
        let `override`: Bool
        let typeParameterNames: [String]
        let typeParameterBounds: [[String]]
        let nonLocalCallbackIndices: [Int]
        let callsInPlace: [String]
        let callsInPlaceParameterIndices: [Int]
        let annotations: [Annotation]
        let superFQNames: [String]
        let genericSuperSignatures: [String]
        let getterSignature: String?

        var parentFQName: String {
            fqName.components(separatedBy: ".").dropLast().joined(separator: ".")
        }

        var expectedPropertyReceiverTypeSignature: String? {
            receiverKind == "PACKAGE_EXTENSION" ? receiverTypeSignature : nil
        }
    }

    private struct Annotation: Decodable {
        struct Argument: Decodable {
            let name: String?
            let kind: String
            let value: String
        }

        let fqName: String
        let sourceOnly: Bool
        let arguments: [Argument]
    }

    @Test(arguments: [false, true])
    func allPinnedCommonNativeAPIShapesMatch(allowDefaultStdlibLibrary: Bool) throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/bytestring-api-shapes.expected.json")
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: fixture))
        #expect(index.schemaVersion == 1)
        #expect(index.upstreamCommit == "362bdc35e159bad6da1e08101c8321792d762281")
        #expect(index.rowCount == 65 && index.rows.count == 65)
        #expect(Set(index.rows.map(\.rowID)).count == 65)
        #expect(Set(index.rows.map(\.canonicalKey)).count == index.canonicalRecordCount)
        #expect(index.canonicalRecordCount == 60)

        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let selectedLibrary: String? = allowDefaultStdlibLibrary ? CompilerOptions.defaultStdlibLibraryPath : nil
        let inputPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [inputPath], includeStdlib: true, stdlibLibraryPath: selectedLibrary,
                                         allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data("fun main() = 0".utf8))
        #expect(ctx.options.stdlibLibraryPath == selectedLibrary)
        var importedRecords: [MetadataRecord] = []
        if allowDefaultStdlibLibrary {
            let path = try #require(ctx.options.stdlibLibraryPath, "Library mode cannot fall back to bundled source")
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            let manifestData = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            let manifest = try #require(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
            #expect(manifest["moduleName"] as? String == "KSwiftKStdlib")
            #expect(manifest["formatVersion"] as? Int == 2)
            #expect(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
            #expect(!ctx.options.includeStdlib, "Library mode cannot inject bundled source")
            let metadata = try Data(contentsOf: directory.appendingPathComponent("metadata.bin"))
            importedRecords = MetadataDecoder().decode(metadata)
            #expect(!importedRecords.isEmpty, "Cached artifact must contain decodable metadata")
        } else {
            #expect(ctx.options.stdlibLibraryPath == nil)
            #expect(ctx.options.includeStdlib)
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let mangler = NameMangler()
        let symbols = sema.symbols
        let resolve: (InternedString) -> String = { ctx.interner.resolve($0) }
        let importedGroups = Dictionary(grouping: importedRecords, by: \.fqName)
        var matched = Set<SymbolID>()
        var canonicalAccessorViews = Set<SymbolID>()

        func encode(_ type: TypeID) -> String {
            mangler.encodeType(type, symbols: symbols, types: sema.types, nameResolver: resolve, unboxValueClasses: false)
        }
        func normalize(_ encoded: String, _ parameters: [SymbolID]) -> String {
            // Tokens are matched as complete numbers: T12 must never rewrite T123.
            let replacements = Dictionary(uniqueKeysWithValues: parameters.enumerated().map { ("T\($0.element.rawValue)", "T\($0.offset)") })
            let regex = try! NSRegularExpression(pattern: "T-?[0-9]+")
            let range = NSRange(encoded.startIndex..., in: encoded)
            var result = encoded
            for match in regex.matches(in: encoded, range: range).reversed() {
                guard let tokenRange = Range(match.range, in: encoded),
                      let replacement = replacements[String(encoded[tokenRange])],
                      let resultRange = Range(match.range, in: result) else { continue }
                result.replaceSubrange(resultRange, with: replacement)
            }
            return result
        }
        func signature(_ symbol: SemanticSymbol) -> String? {
            guard [.function, .constructor, .property].contains(symbol.kind) else { return nil }
            let params = symbols.functionSignature(for: symbol.id)?.typeParameterSymbols ?? []
            return normalize(mangler.mangledSignature(for: symbol, symbols: symbols, types: sema.types,
                                                     nameResolver: resolve, unboxValueClasses: false), params)
        }
        func receiverSignature(_ symbol: SemanticSymbol) -> String? {
            if symbol.kind == .property { return symbols.extensionPropertyReceiverType(for: symbol.id).map(encode) }
            return symbols.functionSignature(for: symbol.id)?.receiverType.map(encode)
        }

        for row in index.rows {
            let candidates = symbols.lookupAll(fqName: row.fqName.split(separator: ".").map { ctx.interner.intern(String($0)) })
                .compactMap { symbols.symbol($0) }
                .filter { String(describing: $0.kind) == row.kind && !$0.flags.contains(.extensionMemberAlias)
                    && signature($0) == row.typeSignature }
            #expect(candidates.count == 1, "\(row.rowID) \(row.upstreamRef): expected one \(row.canonicalKey), got \(candidates.count)")
            let symbol = try #require(candidates.first, "Missing \(row.rowID): \(row.canonicalKey)")
            matched.insert(symbol.id)
            #expect(String(describing: symbol.visibility) == row.visibility, "\(row.rowID) visibility")
            #expect(symbol.flags.contains(.importedLibrary) == allowDefaultStdlibLibrary,
                    "\(row.rowID) must use the requested source/library mode")
            #expect(!symbol.flags.contains(.memberExtension), "\(row.rowID) is not a member extension")
            if row.kind != "property" {
                #expect(receiverSignature(symbol) == row.receiverTypeSignature, "\(row.rowID) receiver")
            } else if row.receiverKind == "PACKAGE_EXTENSION" {
                #expect(receiverSignature(symbol) == row.receiverTypeSignature, "\(row.rowID) extension property receiver")
            } else {
                #expect(symbols.extensionPropertyReceiverType(for: symbol.id) == nil, "\(row.rowID) member property")
                #expect(symbol.fqName.dropLast().map(resolve).joined(separator: ".") == row.parentFQName)
            }

            if row.kind == "function" || row.kind == "constructor" {
                let fn = try #require(symbols.functionSignature(for: symbol.id))
                #expect(fn.parameterTypes.map(encode).map { normalize($0, fn.typeParameterSymbols) } == row.parameterTypeSignatures,
                        "\(row.rowID) parameter types")
                #expect(fn.valueParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.parameterNames,
                        "\(row.rowID) formal names")
                #expect(fn.valueParameterIsVararg == row.vararg, "\(row.rowID) vararg flags")
                #expect(fn.valueParameterHasDefaultValues == row.defaults, "\(row.rowID) default flags")
                #expect(symbol.flags.contains(.inlineFunction) == row.inline, "\(row.rowID) inline")
                #expect(symbol.flags.contains(.operatorFunction) == row.operatorDeclared, "\(row.rowID) declared operator")
                #expect(symbol.flags.contains(.overrideMember) == row.override, "\(row.rowID) override")
                #expect(!fn.isSuspend && !symbol.flags.contains(.infixFunction), "\(row.rowID) suspend/infix")
                #expect(fn.typeParameterSymbols.count == row.typeParameterNames.count, "\(row.rowID) type parameter count")
                if !allowDefaultStdlibLibrary {
                    #expect(fn.typeParameterSymbols.compactMap { symbols.symbol($0).map { resolve($0.name) } } == row.typeParameterNames,
                            "\(row.rowID) source type parameter names")
                }
                #expect(fn.typeParameterUpperBoundsList.map { $0.map { normalize(encode($0), fn.typeParameterSymbols) } } == row.typeParameterBounds,
                        "\(row.rowID) type parameter bounds")
                for parameterIndex in row.nonLocalCallbackIndices {
                    #expect(parameterIndex < fn.valueParameterAllowsNonLocalReturn.count
                        && fn.valueParameterAllowsNonLocalReturn[parameterIndex], "\(row.rowID) inline callback permission")
                }
                let effects = symbols.contractCallsInPlaceEffects(for: symbol.id)
                let actualKinds = effects.compactMap { effect -> String? in
                    guard fn.valueParameterSymbols.contains(effect.parameterSymbol) else { return nil }
                    switch effect.kind {
                    case .exactlyOnce: return "EXACTLY_ONCE"
                    case .atMostOnce: return "AT_MOST_ONCE"
                    case .atLeastOnce: return "AT_LEAST_ONCE"
                    case .unknown: return "UNKNOWN"
                    }
                }
                #expect(actualKinds == row.callsInPlace, "\(row.rowID) callsInPlace kind")
                #expect(effects.compactMap { fn.valueParameterSymbols.firstIndex(of: $0.parameterSymbol) } == row.callsInPlaceParameterIndices,
                        "\(row.rowID) callsInPlace formal")
            }

            if row.kind == "property" {
                #expect(!symbol.flags.contains(.mutable), "\(row.rowID) read-only property")
                let type = try #require(symbols.propertyType(for: symbol.id))
                let getter = "F0<" + (row.receiverTypeSignature.map { "R" + $0 + "," } ?? "") + encode(type) + ">"
                #expect(getter == row.getterSignature, "\(row.rowID) getter contract represented by property")
                if row.receiverKind == "PACKAGE_EXTENSION" {
                    let accessorID = try #require(symbols.extensionPropertyGetterAccessor(for: symbol.id))
                    let accessor = try #require(symbols.symbol(accessorID))
                    #expect(symbols.parentSymbol(for: accessorID) == symbol.id, "\(row.rowID) getter owner")
                    #expect(accessor.visibility == symbol.visibility, "\(row.rowID) getter visibility")
                    #expect(accessor.flags.contains(.synthetic), "\(row.rowID) synthetic property getter")
                    #expect(accessor.flags.contains(.importedLibrary) == allowDefaultStdlibLibrary)
                    #expect(signature(accessor) == row.getterSignature, "\(row.rowID) actual getter signature")
                    #expect(symbols.extensionPropertySetterAccessor(for: symbol.id) == nil, "\(row.rowID) no setter")
                    canonicalAccessorViews.insert(accessorID)
                }
            }
            if !row.superFQNames.isEmpty {
                #expect(!symbol.flags.contains(.openType), "\(row.rowID) nominal finality")
                let supers = symbols.directSupertypes(for: symbol.id)
                #expect(supers.compactMap { symbols.symbol($0)?.fqName.map(resolve).joined(separator: ".") }.sorted() == row.superFQNames.sorted(),
                        "\(row.rowID) direct supertypes")
                let genericSupers = supers.compactMap { parent -> String? in
                    let args = sema.types.nominalSupertypeTypeArgs(for: symbol.id, supertype: parent)
                    guard !args.isEmpty else { return nil }
                    return encode(sema.types.make(.classType(ClassType(classSymbol: parent, args: args, nullability: .nonNull))))
                }
                #expect(genericSupers.sorted() == row.genericSuperSignatures.sorted(), "\(row.rowID) generic supertypes")
            }
            try checkAnnotations(symbols.annotations(for: symbol.id), row: row, imported: allowDefaultStdlibLibrary)

            if allowDefaultStdlibLibrary {
                let records = (importedGroups[row.fqName] ?? []).filter { record in
                    String(describing: record.kind) == row.kind
                        && normalizeWireSignature(record.typeSignature, parameters: record.callableTypeParameterSignatures) == row.typeSignature
                }
                #expect(records.count == 1, "\(row.rowID) one emitted canonical record")
                let record = try #require(records.first)
                if row.kind == "property" {
                    #expect(record.propertyGetterExternalLinkName?.isEmpty == false, "\(row.rowID) emitted getter link")
                    #expect(record.propertySetterExternalLinkName == nil, "\(row.rowID) no setter")
                    #expect(record.propertyReceiverTypeSignature == row.expectedPropertyReceiverTypeSignature)
                }
                if row.defaults.contains(true) {
                    #expect(record.defaultStubExternalLinkName?.isEmpty == false, "\(row.rowID) emitted default stub")
                }
            }
        }
        #expect(matched.count == 60, "The 65 ledger views map to exactly 60 semantic declarations")
        func isImportedInitializer(_ symbol: SemanticSymbol) -> Bool {
            guard symbol.kind == .function,
                  symbol.flags == [.synthetic, .importedLibrary],
                  symbol.declSite == nil,
                  let ownerID = symbols.parentSymbol(for: symbol.id),
                  matched.contains(ownerID),
                  let owner = symbols.symbol(ownerID),
                  Array(symbol.fqName.dropLast()) == owner.fqName,
                  let linkName = symbols.externalLinkName(for: symbol.id), !linkName.isEmpty,
                  let fn = symbols.functionSignature(for: symbol.id),
                  fn.receiverType == nil, fn.contextReceiverTypes.isEmpty,
                  fn.parameterTypes.isEmpty, fn.typeParameterSymbols.isEmpty,
                  !fn.isSuspend, fn.returnType == sema.types.unitType else { return false }
            switch symbol.fqName.last.map(resolve) {
            case "__object_init":
                return owner.kind == .object && symbols.objectInitializerSymbol(for: ownerID) == symbol.id
            case "__object_lazy_init":
                return owner.kind == .object && symbols.objectLazyInitializerSymbol(for: ownerID) == symbol.id
            case "__companion_init":
                return [.class, .interface, .enumClass, .annotationClass].contains(owner.kind)
                    && symbols.companionObjectSymbol(for: ownerID) != nil
                    && symbols.companionObjectInitializerSymbol(for: ownerID) == symbol.id
            default:
                return false
            }
        }
        let isPlatformSpecificInterop: (SemanticSymbol) -> Bool = { symbol in
            let fq = symbol.fqName.map(resolve).joined(separator: ".")
            if ["kotlinx.io.bytestring.asReadOnlyByteBuffer",
                "kotlinx.io.bytestring.toNSData",
                "kotlinx.io.bytestring.getByteString",
                "kotlinx.io.bytestring.putByteString",
                "kotlinx.io.bytestring.toByteString"].contains(fq) {
                return true
            }
            if ["kotlinx.io.bytestring.decodeToString", "kotlinx.io.bytestring.encodeToByteString"].contains(fq) {
                if let fn = symbols.functionSignature(for: symbol.id), !fn.parameterTypes.isEmpty {
                    return true
                }
            }
            return false
        }
        let declaredAPIs = symbols.allSymbols().filter { symbol in
            let fq = symbol.fqName.map(resolve).joined(separator: ".")
            guard fq.hasPrefix("kotlinx.io.bytestring."),
                  !isPlatformSpecificInterop(symbol),
                  symbol.visibility == .public || symbol.visibility == .protected || fq == "kotlinx.io.bytestring.ByteString.getBackingArrayReference",
                  [.function, .constructor, .property, .class, .interface, .annotationClass, .object, .enumClass, .typeAlias].contains(symbol.kind),
                  !symbol.flags.contains(.extensionMemberAlias),
                  !isImportedInitializer(symbol),
                  !canonicalAccessorViews.contains(symbol.id),
                  symbols.propertySymbol(forAccessor: symbol.id) == nil,
                  symbols.accessorOwnerProperty(for: symbol.id) == nil else { return false }
            return !["equals", "hashCode", "toString"].contains(fq.replacingOccurrences(of: "kotlinx.io.bytestring.unsafe.UnsafeByteStringApi.", with: ""))
                || !fq.hasPrefix("kotlinx.io.bytestring.unsafe.UnsafeByteStringApi.")
        }
        #expect(Set(declaredAPIs.map(\.id)) == matched,
                "Unexpected/missing API declarations: \(declaredAPIs.filter { !matched.contains($0.id) }.map { $0.fqName.map(resolve).joined(separator: ".") })")
    }

    private func normalizeWireSignature(_ signature: String?, parameters: [String]) -> String? {
        guard var result = signature else { return nil }
        let regex = try! NSRegularExpression(pattern: "T[0-9]+")
        let original = result
        for match in regex.matches(in: original, range: NSRange(original.startIndex..., in: original)).reversed() {
            guard let range = Range(match.range, in: original),
                  let index = parameters.firstIndex(of: String(original[range])),
                  let resultRange = Range(match.range, in: result) else { continue }
            result.replaceSubrange(resultRange, with: "T\(index)")
        }
        return result
    }

    private func checkAnnotations(_ actual: [MetadataAnnotationRecord], row: Row, imported: Bool) throws {
        let expected = row.annotations.filter { !imported || !$0.sourceOnly }
        let apiAnnotations = actual.filter { $0.annotationFQName != "kotlin.Metadata" && $0.annotationFQName != "kotlin.OptIn" }
        #expect(Set(apiAnnotations.map(\.annotationFQName)) == Set(expected.filter { !$0.sourceOnly }.map(\.fqName)),
                "\(row.rowID) exact declaration annotations")
        for annotation in expected {
            let values = actual.filter { $0.annotationFQName == annotation.fqName }
            #expect(values.count == 1, "\(row.rowID) annotation \(annotation.fqName)")
            let value = try #require(values.first)
            #expect(value.useSiteTarget == nil, "\(row.rowID) annotation owner target")
            #expect(value.arguments.count == annotation.arguments.count, "\(row.rowID) annotation arguments")
            for (argument, observed) in zip(annotation.arguments, value.arguments) {
                var text = observed
                if let equals = text.firstIndex(of: "=") {
                    if let name = argument.name { #expect(String(text[..<equals]) == name, "\(row.rowID) named annotation argument") }
                    text = String(text[text.index(after: equals)...])
                }
                switch argument.kind {
                case "string":
                    let flattened = text.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "+", with: "")
                    #expect(flattened == argument.value, "\(row.rowID) full annotation string")
                case "enum", "classLiteral":
                    text = text.replacingOccurrences(of: "::class", with: "")
                    let canonical = argument.value.replacingOccurrences(of: "kotlin.annotation.", with: "").replacingOccurrences(of: "kotlin.contracts.", with: "").replacingOccurrences(of: "kotlin.", with: "")
                    #expect(text == argument.value || text == canonical, "\(row.rowID) annotation enum/class value")
                default:
                    #expect(text == argument.value, "\(row.rowID) annotation value")
                }
            }
        }
    }
}
