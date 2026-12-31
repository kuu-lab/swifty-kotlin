@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import RuntimeABI
import Testing

@Suite
struct KlibIrModuleTests {
    private static var fixturePath: String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
            .path
    }

    private static func openFixture() throws -> KlibIrModule? {
        guard FileManager.default.fileExists(atPath: fixturePath) else { return nil }
        return try KlibIrModule(container: KlibContainer(path: fixturePath))
    }

    @Test
    func readsFileAndStringTables() throws {
        guard let module = try Self.openFixture() else { return }
        #expect(module.hasIR)
        #expect(module.fileCount == 1)

        let file = try module.file(0)
        #expect(try module.fqName(file.fqName, fileIndex: 0) == "demo")
        // demo.kt declares `add` and `Greeter` at top level.
        #expect(file.declarationIds.count == 2)
    }

    @Test
    func decodesTopLevelDeclarations() throws {
        guard let module = try Self.openFixture() else { return }
        let declarations = try module.declarations(fileIndex: 0)
        #expect(declarations.count == 2)

        var functionNames: [String] = []
        var classNames: [String] = []
        for declaration in declarations {
            switch declaration {
            case .function(let function):
                functionNames.append(try module.string(function.base.nameType.nameIndex, fileIndex: 0))
                #expect(function.base.base.symbol.kind == .function)
                // `add` has a serialized body.
                #expect(function.base.bodyIndex != nil)
            case .class(let cls):
                classNames.append(try module.string(cls.nameIndex, fileIndex: 0))
                #expect(cls.base.symbol.kind == .class)
            default:
                Issue.record("unexpected declaration: \(declaration)")
            }
        }
        #expect(functionNames == ["add"])
        #expect(classNames == ["Greeter"])
    }

    @Test
    func bulkDeclarationsPreserveOrderAndFirstFailure() throws {
        func words(_ values: [UInt32]) -> [UInt8] {
            values.flatMap { withUnsafeBytes(of: $0.bigEndian, Array.init) }
        }
        func table(_ records: [[UInt8]]) -> [UInt8] {
            words([UInt32(records.count)] + records.map { UInt32($0.count) }) + records.joined()
        }
        func anonymousInit(_ body: UInt8) -> [UInt8] {
            [0x0A, 0x08, 0x0A, 0x04, 0x08, 0, 0x10, 0, 0x10, body]
        }
        let row = words([3, 7, 40, 10, 9, 50, 10, 8, 60, 1])
            + anonymousInit(1) + anonymousInit(2) + [0x80]
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        let component = root.appendingPathComponent("default")
        let ir = component.appendingPathComponent("ir")
        try fs.createDirectory(at: ir, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        try Data("unique_name=bulk-declarations\n".utf8).write(to: component.appendingPathComponent("manifest"))
        let files: [[UInt8]] = [[0x08, 9, 0x08, 7, 0x08, 9], [0x08, 8, 0x08, 99], [0x08, 99, 0x08, 8], []]
        try Data(table(files)).write(to: ir.appendingPathComponent("files.knf"))
        try Data(table([row, row, row, []])).write(to: ir.appendingPathComponent("irDeclarations.knd"))
        for name in ["bodies.knb", "types.knt", "signatures.knt", "strings.knt"] {
            try Data(table(Array(repeating: table([]), count: files.count))).write(to: ir.appendingPathComponent(name))
        }

        let module = try KlibIrModule(container: KlibContainer(path: root.path))
        let declarations = try module.declarations(fileIndex: 0)
        let bodies = declarations.compactMap { declaration -> Int32? in
            guard case .anonymousInit(let value) = declaration else { return nil }
            return value.bodyIndex
        }
        #expect(bodies == [2, 1, 2])
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            try module.declarations(fileIndex: 1)
        }
        #expect(throws: KlibFormatError.corruptChunk("no coordinates for declaration id 99")) {
            try module.declarations(fileIndex: 2)
        }
        #expect(try module.declarations(fileIndex: 3).isEmpty)
    }

    @Test
    func decodesClassMembers() throws {
        guard let module = try Self.openFixture() else { return }
        let declarations = try module.declarations(fileIndex: 0)
        guard case .class(let cls) = declarations.first(where: {
            if case .class = $0 { return true }
            return false
        }) else {
            Issue.record("no class declaration")
            return
        }

        var memberNames: [String] = []
        var sawConstructor = false
        var sawProperty = false
        for member in cls.declarations {
            switch member {
            case .function(let function):
                memberNames.append(try module.string(function.base.nameType.nameIndex, fileIndex: 0))
            case .constructor:
                sawConstructor = true
            case .property:
                sawProperty = true
            default:
                break
            }
        }
        #expect(memberNames.contains("greet"))
        #expect(sawConstructor)
        // `val name` in the primary constructor.
        #expect(sawProperty)
    }

    @Test
    func decodesFunctionBody() throws {
        guard let module = try Self.openFixture() else { return }
        let declarations = try module.declarations(fileIndex: 0)
        guard case .function(let function) = declarations.first(where: {
            guard case .function = $0 else { return false }
            return true
        }), let bodyIndex = function.base.bodyIndex else {
            Issue.record("no function with a body")
            return
        }

        let body = try module.body(bodyIndex, fileIndex: 0)
        guard case .blockBody(let statements) = body.kind else {
            Issue.record("expected blockBody, got \(body.kind)")
            return
        }
        #expect(!statements.isEmpty)
    }

    @Test
    func resolvesSignaturesToReadableNames() throws {
        guard let module = try Self.openFixture() else { return }
        let declarations = try module.declarations(fileIndex: 0)
        guard case .function(let function) = declarations.first(where: {
            guard case .function = $0 else { return false }
            return true
        }) else {
            Issue.record("no function declaration")
            return
        }
        let signature = try module.signature(function.base.base.symbol.signatureIndex, fileIndex: 0)
        let description = try module.signatureDescription(signature, fileIndex: 0)
        #expect(description.hasPrefix("demo/add"))
    }

    @Test
    func dumpCoversFileAndDeclarations() throws {
        guard let module = try Self.openFixture() else { return }
        let text = try KlibIrDump.dump(module)
        #expect(text.contains("package demo"))
        #expect(text.contains("fun add"))
        #expect(text.contains("class Greeter"))
        #expect(text.contains("greet"))
    }

    @Test
    func handlesKlibWithoutIr() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        try fm.createDirectory(at: root.appendingPathComponent("default"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try "unique_name=noir\nabi_version=2.3.0\nir_signature_versions=1\n".write(
            to: root.appendingPathComponent("default/manifest"), atomically: true, encoding: .utf8
        )

        let module = try KlibIrModule(container: KlibContainer(path: root.path))
        #expect(!module.hasIR)
        #expect(module.fileCount == 0)
        #expect(throws: KlibFormatError.self) {
            _ = try module.declarations(fileIndex: 0)
        }
    }

    @Test
    func symbolKindsKeepTheirDumpNames() throws {
        let names = [
            "function", "constructor", "enumEntry", "field", "valueParameter", "returnableBlock",
            "class", "typeParameter", "variable", "anonymousInit", "standaloneField",
            "receiverParameter", "property", "localDelegatedProperty", "typeAlias", "file",
        ]
        for (rawValue, expected) in names.enumerated() {
            let kind = try #require(KlibSymbolKind(rawValue: rawValue))
            #expect(String(describing: kind) == expected)
        }
    }

    @Test
    func decodesBinarySymbolAndLatticeHelpers() {
        // symbol = (signatureId << 8) | kind
        let code: Int64 = (123 << 8) | Int64(KlibSymbolKind.function.rawValue)
        let ref = KlibSymbolRef(code)
        #expect(ref?.signatureIndex == 123)
        #expect(ref?.kind == .function)
        #expect(KlibSymbolRef((1 << 8) | 200) == nil) // invalid kind

        // name_type lattice: encode (17, 5) with the Kotlin interleave
        // algorithm, then decode back.
        let encoded = Self.interleave(17) | (Self.interleave(5) << 1)
        let pair = KlibBinaryEncoding.decodeNameAndType(Int64(bitPattern: encoded))
        #expect(pair.nameIndex == 17)
        #expect(pair.typeIndex == 5)
    }

    /// Mirrors Kotlin `BinaryLattice.interleaveBits` for test round-trips.
    private static func interleave(_ input: Int32) -> UInt64 {
        var word = UInt64(UInt32(bitPattern: input))
        word = (word ^ (word << 16)) & 0x0000_FFFF_0000_FFFF
        word = (word ^ (word << 8)) & 0x00FF_00FF_00FF_00FF
        word = (word ^ (word << 4)) & 0x0F0F_0F0F_0F0F_0F0F
        word = (word ^ (word << 2)) & 0x3333_3333_3333_3333
        word = (word ^ (word << 1)) & 0x5555_5555_5555_5555
        return word
    }
}

@Suite
struct KlibLatestCompatibilityTests {
    private var fixturePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/basics.klib").path
    }

    @Test
    func readsLatestNativeManifestAndMultipleFiles() throws {
        let container = try KlibContainer(path: fixturePath)
        let manifest = try container.manifest()
        #expect(manifest.compilerVersion == KlibManifest.Version("2.4.21"))
        #expect(manifest.abiVersion == KlibManifest.Version("2.4.0"))
        #expect(manifest.builtinsPlatform == "NATIVE")
        #expect(manifest.compatibility == .supported)
        let module = try KlibIrModule(container: container)
        #expect(module.fileCount == 3)
        let dump = try KlibIrDump.dump(module)
        for name in ["add", "defaults", "Counter", "acrossFile", "identity"] {
            #expect(dump.contains(name))
        }
        for index in 0 ..< module.fileCount {
            let file = try module.file(index)
            #expect(try module.fqName(file.fqName, fileIndex: index) == "kliblatest")
            for declaration in try module.declarations(fileIndex: index) {
                if case .function(let function) = declaration, let body = function.base.bodyIndex {
                    _ = try module.body(body, fileIndex: index)
                    _ = try module.signature(function.base.base.symbol.signatureIndex, fileIndex: index)
                }
            }
        }
    }

    @Test
    func readsModernOmittedArgumentsAndDependentDefaults() throws {
        let module = try KlibIrModule(container: KlibContainer(path: fixturePath))
        var sawDefaults = false
        var sawMissingArgument = false
        for fileIndex in 0 ..< module.fileCount {
            for case .function(let function) in try module.declarations(fileIndex: fileIndex) {
                let name = try module.string(function.base.nameType.nameIndex, fileIndex: fileIndex)
                if name == "defaults" {
                    #expect(function.base.regularParameters.count == 2)
                    for parameter in function.base.regularParameters {
                        let index = try #require(parameter.defaultValueIndex)
                        _ = try module.expressionBody(index, fileIndex: fileIndex)
                    }
                    sawDefaults = true
                }
                if name == "callDefaults" {
                    let body = try module.body(#require(function.base.bodyIndex), fileIndex: fileIndex)
                    guard case .blockBody(let statements) = body.kind,
                          case .expression(let expression) = statements.first?.kind,
                          case .return(_, let value) = expression.kind,
                          case .call(_, let access, _, _) = value.kind,
                          case .missingExpression = access.arguments.first?.kind else {
                        Issue.record("expected a modern call with an omitted first argument")
                        continue
                    }
                    #expect(access.arguments.count == 2)
                    #expect(access.regularArguments.isEmpty)
                    sawMissingArgument = true
                }
            }
        }
        #expect(sawDefaults)
        #expect(sawMissingArgument)
    }

    @Test
    func importsVisibilityModalityAndVarargElementTypes() throws {
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let phase = DataFlowSemaPhase()
        let loaded = try #require(phase.loadKlibModule(path: fixturePath, diagnostics: diagnostics))
        let records = phase.materializeKlibRecords(module: loaded, interner: interner, diagnostics: diagnostics).records
        func record(_ name: String) throws -> DataFlowSemaPhase.ImportedLibrarySymbolRecord {
            try #require(records.first { $0.fqName.map { interner.resolve($0) }.joined(separator: ".") == name })
        }
        #expect(try record("kliblatest.hidden").visibility == .private)
        #expect(try record("kliblatest.internalHelper").visibility == .internal)
        #expect(try record("kliblatest.Base.number").modality == .open)
        #expect(try record("kliblatest.count").typeSignature == "F1<I,I>")
        #expect(try record("kliblatest.count").valueParameterIsVararg == [true])
        #expect(try record("kliblatest.Counter.<init>").kind == .constructor)
        #expect(try record("kliblatest.Counter.value").typeSignature == "I")
        #expect(records.contains {
            $0.kind == .backingField
                && $0.fqName.dropLast().map(interner.resolve) == ["kliblatest", "Counter"]
                && $0.typeSignature == "I"
        })

        let nullableFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/TypeOperators/type-operators.klib").path
        let nullableModule = try #require(phase.loadKlibModule(path: nullableFixture, diagnostics: diagnostics))
        let nullableRecords = phase.materializeKlibRecords(
            module: nullableModule, interner: interner, diagnostics: diagnostics
        ).records
        let expectedSignatures = [
            "klibtypeops.erasedIs": "F1<Q<A>,Z>",
            "klibtypeops.typedIs": "F1<Q<Lkotlin_String;>,Z>",
            "klibtypeops.cast": "F1<Q<A>,Lkotlin_String;>",
            "klibtypeops.castNullable": "F1<Q<A>,Q<Lkotlin_String;>>",
            "klibtypeops.safeCast": "F1<Q<Lkotlin_String;>,Q<Lkotlin_String;>>",
        ]
        for (name, expected) in expectedSignatures {
            let actual = try #require(nullableRecords.first {
                $0.fqName.map { interner.resolve($0) }.joined(separator: ".") == name
            })
            #expect(actual.typeSignature == expected)
        }
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func restoresInheritedDefaultsAfterBindingImportedSignatures() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: CompilerOptions(
                moduleName: "KlibDefaultsImport", inputs: [], outputPath: "/tmp/unused-klib-import",
                emit: .kirDump, searchPaths: [fixturePath], target: defaultTargetTriple()
            ),
            symbols: symbols, types: TypeSystem(), diagnostics: diagnostics,
            interner: interner, importedInlineFunctions: ImportedInlineFunctionStore()
        )
        #expect(work.klibModules.count == 1)
        let base = try #require(symbols.lookupAll(fqName: ["kliblatest", "Base", "number"].map { interner.intern($0) }).first)
        let derived = try #require(symbols.lookupAll(fqName: ["kliblatest", "Derived", "number"].map { interner.intern($0) }).first)
        #expect(symbols.functionSignature(for: derived)?.valueParameterHasDefaultValues == [true])
        #expect(symbols.overrideDefaultsBaseSymbol(for: derived) == base)
        #expect(!diagnostics.hasError)
    }

    @Test
    func readsLosslessStringLiteralsFromLatestNativeCompiler() throws {
        let module = try KlibIrModule(container: KlibContainer(path: fixturePath))
        let expected: [String: [UInt16]] = [
            "highSurrogate": [0xD800], "lowSurrogate": [0xDC00],
            "markers": [0xE800, 0xE000], "supplementary": [0xD83D, 0xDE00],
            "embeddedNull": [0x41, 0, 0x42],
        ]
        var observed = Set<String>()
        for fileIndex in 0 ..< module.fileCount {
            for case .function(let function) in try module.declarations(fileIndex: fileIndex) {
                let name = try module.string(function.base.nameType.nameIndex, fileIndex: fileIndex)
                guard let units = expected[name] else { continue }
                let body = try module.body(#require(function.base.bodyIndex), fileIndex: fileIndex)
                guard case .blockBody(let statements) = body.kind,
                      case .expression(let expression) = statements.first?.kind,
                      case .return(_, let value) = expression.kind,
                      case .constString(let index) = value.kind else {
                    Issue.record("expected a returned string literal for \(name)")
                    continue
                }
                let literal = try module.stringLiteral(index, fileIndex: fileIndex)
                #expect(KotlinStringSurrogateEncoding.utf16CodeUnits(literal) == units)
                observed.insert(name)
            }
        }
        #expect(observed == Set(expected.keys))
    }

    @Test
    func readsUnpackedLatestKlibAndRejectsInconsistentTableRows() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        defer { try? fm.removeItem(at: root) }
        let packed = try KlibContainer(path: fixturePath)
        let component = root.appendingPathComponent("default")
        for entry in packed.entryPaths() {
            let path = component.appendingPathComponent(entry)
            try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(packed.read(entry)).write(to: path)
        }
        let unpacked = try KlibIrModule(container: KlibContainer(path: root.path))
        #expect(try KlibIrDump.dump(unpacked) == KlibIrDump.dump(KlibIrModule(container: packed)))
        try Data([0, 0, 0, 0]).write(to: component.appendingPathComponent("ir/types.knt"))
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrModule(container: KlibContainer(path: root.path))
        }
    }
}
