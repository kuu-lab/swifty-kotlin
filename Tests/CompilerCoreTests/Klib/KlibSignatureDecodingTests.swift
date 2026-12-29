@testable import CompilerCore
import Testing
import Foundation
@testable import CompilerTestSupport

@Suite
struct KlibIdSignatureTests {
    private func varint(_ value: UInt64) -> [UInt8] {
        guard value >= 0x80 else { return [UInt8(value)] }
        return [UInt8(value & 0x7F) | 0x80] + varint(value >> 7)
    }

    private func scalar(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        varint(field << 3) + varint(value)
    }

    private func message(_ field: UInt64, _ bytes: [UInt8]) -> [UInt8] {
        varint(field << 3 | 2) + varint(UInt64(bytes.count)) + bytes
    }

    private func fixed64(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        varint(field << 3 | 1) + (0 ..< 8).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private func decode(_ bytes: [UInt8]) throws -> KlibIdSignature {
        try KlibIrDecoding.idSignature(ProtoFields(bytes))
    }

    @Test
    func selectsEveryVariantInFieldPriorityAcrossWireOrders() throws {
        let pair = scalar(1, 8) + scalar(2, 9)
        let arms: [(bytes: [UInt8], value: KlibIdSignature)] = [
            (message(1, []), .common(packageFqName: [], declarationFqName: [], memberId: nil, flags: 0, debugInfo: nil)),
            (message(2, pair), .fileLocal(container: 8, localId: 9)),
            (message(3, pair + scalar(3, 10)), .accessor(propertySignature: 8, name: 9, hashId: 10, flags: 0, debugInfo: nil)),
            (scalar(4, 0x1_FFFF_FFFF), .scopedLocal(-1)),
            (message(5, pair), .composite(container: 8, inner: 9)),
            (message(6, message(1, [8, 9])), .local(fqName: [8, 9], hash: nil)),
            (message(7, []), .file),
        ]
        for (index, earlier) in arms.enumerated() {
            #expect(try decode(earlier.bytes) == earlier.value)
            for later in arms.dropFirst(index + 1) {
                #expect(try decode(earlier.bytes + later.bytes) == earlier.value)
                #expect(try decode(later.bytes + earlier.bytes) == earlier.value)
            }
        }
    }

    @Test
    func selectsModernMemberIDAndPreservesScalarDefaultsAndSignedBits() throws {
        let names = scalar(1, 3) + message(1, [4, 5]) + scalar(2, 6)
        let legacy = scalar(3, UInt64.max - 1)
        let modern = fixed64(6, UInt64.max)
        let cases: [(bytes: [UInt8], memberId: Int64?, flags: Int64, debugInfo: Int32?)] = [
            ([], nil, 0, nil),
            (legacy, -2, 0, nil),
            (modern, -1, 0, nil),
            (legacy + modern, -1, 0, nil),
            (modern + legacy, -1, 0, nil),
            (legacy + fixed64(6, 0), 0, 0, nil),
            (modern + scalar(6, 1) + legacy, -2, 0, nil),
            (legacy + message(3, [0x80]), nil, 0, nil),
            (scalar(4, UInt64.max) + scalar(5, 0x1_FFFF_FFFF), nil, -1, -1),
            (scalar(4, 7) + fixed64(4, 6) + message(5, [0x80]), nil, 0, nil),
        ]
        for entry in cases {
            let expected = KlibIdSignature.common(
                packageFqName: [3, 4, 5], declarationFqName: [6], memberId: entry.memberId,
                flags: entry.flags, debugInfo: entry.debugInfo
            )
            #expect(try decode(message(1, names + entry.bytes + message(100, [0x80]))) == expected)
        }
        let accessor = scalar(1, 8) + scalar(2, 9) + scalar(3, UInt64.max)
        let accessorWithFlags = accessor + scalar(4, 15) + scalar(5, 0)
        #expect(try decode(message(3, accessorWithFlags)) == .accessor(
            propertySignature: 8, name: 9, hashId: -1, flags: 15, debugInfo: 0
        ))
        #expect(try decode(message(6, scalar(2, UInt64.max))) == .local(fqName: [], hash: -1))
    }

    @Test
    func onlyOpensTheSelectedLastOccurrenceAndPreservesFileFallback() throws {
        let scoped = scalar(4, 8)
        #expect(try decode(message(1, [0x80]) + scalar(1, 1) + scoped) == .scopedLocal(8))
        #expect(try decode(message(1, [0x80]) + message(1, []) + scoped) == .common(
            packageFqName: [], declarationFqName: [], memberId: nil, flags: 0, debugInfo: nil
        ))
        #expect(try decode(scoped + message(5, [0x80]) + message(7, [0x80])) == .scopedLocal(8))
        #expect(try decode(scoped + message(4, [0x80]) + scalar(7, 1)) == .file)
        #expect(try decode(message(7, [0x80]) + fixed64(7, 0)) == .file)
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            _ = try decode(scalar(7, 1) + message(7, [0x80]))
        }
        #expect(throws: KlibFormatError.corruptProto("IdSignature has no id_sig set")) {
            _ = try decode(scalar(1, 1) + message(4, [0x80]) + message(100, [0x80]))
        }
    }

    @Test
    func preservesWirePackedListAndRequiredFieldErrorOrder() {
        #expect(throws: KlibFormatError.corruptProto("unsupported wire type 3 on field 9")) {
            _ = try decode(message(1, [0x80]) + [0x4B])
        }
        #expect(throws: KlibFormatError.corruptProto("invalid field tag 0")) {
            _ = try decode(message(1, message(1, [0x80]) + [0]) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("field 1 is not a varint list")) {
            _ = try decode(message(1, message(2, [0x80]) + fixed64(1, 0)) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            _ = try decode(message(1, message(1, [0x80]) + fixed64(2, 0)) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field private_sig.container")) {
            _ = try decode(message(3, [0x80]) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field accessor_sig.name")) {
            _ = try decode(message(3, scalar(1, 0) + fixed64(2, 0)) + scalar(4, 8))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field composite_sig.inner_sig")) {
            _ = try decode(message(5, scalar(1, 0)) + message(6, [0x80]))
        }
    }
}

@Suite
struct KlibPublicSignatureTests {
    @Test
    func qualifiedNamePreservesSegmentOrderAndFirstFailure() throws {
        let module = try module(signatures: [], stringBytes: [Array("日本語".utf8), [], Array("a.b".utf8), [0x80]])
        #expect(try module.fqName([2, 0, 1, 2], fileIndex: 0) == "a.b.日本語..a.b")
        #expect(try module.fqName([], fileIndex: -1) == "")
        #expect(throws: KlibFormatError.corruptChunk("invalid WobblyTF8 leading byte")) {
            try module.fqName([3, 99], fileIndex: 0)
        }
        #expect(throws: KlibFormatError.corruptChunk("column index 99 out of bounds (row 0 has 4)")) {
            try module.fqName([99, 3], fileIndex: 0)
        }
        #expect(throws: KlibFormatError.corruptChunk("column index -1 out of bounds (row 0 has 4)")) {
            try module.fqName([-1], fileIndex: 0)
        }
        #expect(throws: KlibFormatError.corruptChunk("row index -1 out of bounds (rows 1)")) {
            try module.fqName([0], fileIndex: -1)
        }
    }

    @Test
    func assemblesPublicNodesAndSuppressesLocalVariants() throws {
        let module = try module(
            signatures: [
                message(1, scalar(1, 0) + scalar(2, 1) + scalar(3, 42) + scalar(4, 8)),
                accessor(property: 0, name: 2),
                composite(container: 0, inner: 1),
                message(2, scalar(1, -1) + scalar(2, 2)),
                scalar(4, 0),
                message(6, scalar(1, 99)),
                message(7, []),
            ],
            strings: ["sample", "value", "<get-value>"]
        )
        let common = KlibPublicSignature.common(packageName: ["sample"], declarationName: ["value"], memberId: 42, flags: 8)
        let getter = KlibPublicSignature.accessor(property: common, name: "<get-value>", hashId: -7, flags: 16)
        #expect(try module.publicSignature(0, fileIndex: 0) == common)
        #expect(try module.publicSignature(1, fileIndex: 0) == getter)
        #expect(try module.publicSignature(2, fileIndex: 0) == .composite(container: common, inner: getter))
        for index in 3 ... 6 {
            #expect(try module.publicSignature(index, fileIndex: 0) == nil)
        }
    }

    @Test
    func preservesNilAndDecodingErrorOrder() throws {
        let module = try module(signatures: [
            message(7, []),
            [],
            accessor(property: 0, name: 91),
            composite(container: 0, inner: 1),
            accessor(property: 1, name: 91),
            message(1, scalar(1, 7) + scalar(2, 8)),
            composite(container: 5, inner: 1),
            accessor(property: 5, name: 91),
            composite(container: 1, inner: 0),
            message(1, []),
            accessor(property: 9, name: 91),
            composite(container: 9, inner: 1),
            composite(container: 9, inner: 0),
            accessor(property: -1, name: 91),
        ])
        for index in [2, 3, 12] {
            #expect(try module.publicSignature(index, fileIndex: 0) == nil)
        }
        for index in [4, 8, 11] {
            #expect(throws: KlibFormatError.corruptProto("IdSignature has no id_sig set")) {
                try module.publicSignature(index, fileIndex: 0)
            }
        }
        for index in [5, 6, 7] {
            #expect(throws: KlibFormatError.corruptChunk("column index 7 out of bounds (row 0 has 0)")) {
                try module.publicSignature(index, fileIndex: 0)
            }
        }
        #expect(throws: KlibFormatError.corruptChunk("column index 91 out of bounds (row 0 has 0)")) {
            try module.publicSignature(10, fileIndex: 0)
        }
        #expect(throws: KlibFormatError.corruptChunk("column index -1 out of bounds (row 0 has 14)")) {
            try module.publicSignature(13, fileIndex: 0)
        }
    }

    @Test
    func boundsDepthBeforeReadingTheNextNode() throws {
        let chain = (1 ... 63).map { accessor(property: $0, name: 0) }
        let module = try module(
            signatures: chain + [message(1, []), accessor(property: 0, name: 0), accessor(property: 65, name: 0)],
            strings: ["getter"]
        )
        let leaf = KlibPublicSignature.common(packageName: [], declarationName: [], memberId: nil, flags: 0)
        let expected = (0 ..< 63).reduce(leaf) { signature, _ in
            .accessor(property: signature, name: "getter", hashId: -7, flags: 16)
        }
        #expect(try module.publicSignature(0, fileIndex: 0) == expected)
        for index in [64, 65] {
            #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
                try module.publicSignature(index, fileIndex: 0)
            }
        }

        let malformed = try self.module(signatures: chain + [accessor(property: 64, name: 0), []], strings: ["getter"])
        #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
            try malformed.publicSignature(0, fileIndex: 0)
        }
        #expect(throws: KlibFormatError.corruptProto("IdSignature has no id_sig set")) {
            try malformed.publicSignature(1, fileIndex: 0)
        }
    }

    @Test
    func descriptionsRejectCyclicReferencesAndKeepSharedSubtrees() throws {
        let module = try module(
            signatures: [
                accessor(property: 0, name: 0),                   // self accessor
                message(2, scalar(1, 2) + scalar(2, 1)),          // 1 -> 2
                composite(container: 1, inner: 3),                // 2 -> 1
                message(7, []),                                   // shared file
                message(2, scalar(1, 4) + scalar(2, 2)),          // self fileLocal
                composite(container: 5, inner: 3),                // self composite container
                composite(container: 3, inner: 6),                // self composite inner
                composite(container: 3, inner: 3),                // shared DAG child
                accessor(property: 3, name: 0),
                message(2, scalar(1, 8) + scalar(2, 42)),
                composite(container: 9, inner: 7),
            ],
            strings: ["getter"]
        )
        for index in [0, 1, 2, 4, 5, 6] {
            let signature = try module.signature(index, fileIndex: 0)
            let symbol = try #require(KlibSymbolRef(Int64(index) << 8))
            #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
                try module.signatureDescription(signature, fileIndex: 0)
            }
            #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
                try module.symbolDescription(symbol, fileIndex: 0)
            }
        }

        // A path-local visited set must not reject a valid shared node, and
        // an earlier failed traversal must not poison later descriptions.
        let shared = try module.signature(7, fileIndex: 0)
        #expect(try module.signatureDescription(shared, fileIndex: 0) == "<file>+<file>")
        let nested = try module.signature(10, fileIndex: 0)
        let expected = "<file>.<accessor getter:-7>!<local:42>+<file>+<file>"
        #expect(try module.signatureDescription(nested, fileIndex: 0) == expected)
        let symbol = try #require(KlibSymbolRef(Int64(10) << 8))
        #expect(try module.symbolDescription(symbol, fileIndex: 0) == "function:" + expected)
    }

    @Test
    func descriptionsBoundDepthBeforeDecodingAnotherReference() throws {
        let chain = (1 ... 63).map { message(2, scalar(1, $0) + scalar(2, 1)) }
        let valid = try module(signatures: chain + [message(7, [])])
        let root = try valid.signature(0, fileIndex: 0)
        let expected = "<file>" + String(repeating: "!<local:1>", count: 63)
        #expect(try valid.signatureDescription(root, fileIndex: 0) == expected)
        let symbol = try #require(KlibSymbolRef(0))
        #expect(try valid.symbolDescription(symbol, fileIndex: 0) == "function:" + expected)

        for terminal in [message(7, []), []] {
            let invalid = try module(signatures: chain + [message(2, scalar(1, 64) + scalar(2, 1)), terminal])
            let invalidRoot = try invalid.signature(0, fileIndex: 0)
            #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
                try invalid.signatureDescription(invalidRoot, fileIndex: 0)
            }
            #expect(throws: KlibFormatError.corruptProto("recursive IR signature")) {
                try invalid.symbolDescription(symbol, fileIndex: 0)
            }
        }
    }

    @Test
    func readsPublicAndNonPublicSignaturesFromKotlinNativeKlib() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/basics.klib")
        let module = try KlibIrModule(container: KlibContainer(path: fixture.path))
        let property = KlibPublicSignature.common(
            packageName: ["kliblatest"], declarationName: ["MAGIC"], memberId: 5277305673318283361, flags: 0
        )
        #expect(try module.publicSignature(0, fileIndex: 0) == property)
        #expect(try module.publicSignature(4, fileIndex: 0) == .accessor(
            property: property, name: "<get-MAGIC>", hashId: -2968099228261192984, flags: 0
        ))
        for index in [1, 2, 99, 104] {
            #expect(try module.publicSignature(index, fileIndex: 0) == nil)
        }
    }

    private func module(
        signatures: [[UInt8]], strings: [String] = [], stringBytes: [[UInt8]]? = nil
    ) throws -> KlibIrModule {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        let component = root.appendingPathComponent("default")
        let ir = component.appendingPathComponent("ir")
        try fs.createDirectory(at: ir, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }

        try Data("unique_name=signature-tests\n".utf8).write(to: component.appendingPathComponent("manifest"))
        let tables: [(String, [[UInt8]])] = [
            ("files.knf", [[]]),
            ("irDeclarations.knd", [table([])]),
            ("bodies.knb", [table([])]),
            ("types.knt", [table([])]),
            ("signatures.knt", [table(signatures)]),
            ("strings.knt", [table(stringBytes ?? strings.map { Array($0.utf8) })]),
        ]
        for (name, records) in tables {
            try Data(table(records)).write(to: ir.appendingPathComponent(name))
        }
        return try KlibIrModule(container: KlibContainer(path: root.path))
    }

    private func table(_ records: [[UInt8]]) -> [UInt8] {
        let words = [records.count] + records.map(\.count)
        return words.flatMap { count in withUnsafeBytes(of: UInt32(count).bigEndian, Array.init) } + records.joined()
    }

    private func accessor(property: Int, name: Int) -> [UInt8] {
        message(3, scalar(1, property) + scalar(2, name) + scalar(3, -7) + scalar(4, 16))
    }

    private func composite(container: Int, inner: Int) -> [UInt8] {
        message(5, scalar(1, container) + scalar(2, inner))
    }

    private func scalar(_ field: UInt8, _ value: Int) -> [UInt8] {
        var word = UInt64(bitPattern: Int64(value))
        var bytes = [field << 3]
        while word >= 128 {
            bytes.append(UInt8(word & 127) | 128)
            word >>= 7
        }
        bytes.append(UInt8(word))
        return bytes
    }

    private func message(_ field: UInt8, _ payload: [UInt8]) -> [UInt8] {
        [field << 3 | 2, UInt8(payload.count)] + payload
    }
}

@Suite
struct KlibCallableSignatureTests {

    @Test
    func materializesNativeRecordsAndRestoresKIRCallArguments() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/CallableSignatures/callables.klib").path
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let loaded = try #require(phase.loadKlibModule(path: fixture, diagnostics: diagnostics))
        let records = phase.materializeKlibRecords(module: loaded, interner: interner, diagnostics: diagnostics).records
        func record(_ name: [String]) throws -> DataFlowSemaPhase.ImportedLibrarySymbolRecord {
            try #require(records.first { $0.fqName.map { interner.resolve($0) } == ["klibcallables"] + name })
        }

        let constructor = try record(["Box", "<init>"])
        let typeParam = try #require(constructor.callableTypeParameterSignatures.first)
        let selfType = "Lklibcallables.Box<\(typeParam)>;"
        #expect(constructor.typeSignature == "F1<R\(selfType),\(typeParam),\(selfType)>")
        #expect(try record(["Box", "get"]).typeSignature == "F0<R\(selfType),\(typeParam)>")
        let describe = try record(["describe"])
        #expect(describe.typeSignature == "SF1<C2<Lklibcallables.Marker;,J>,RI,Lkotlin_String;,Lkotlin_String;>")
        #expect(describe.valueParameterIsVararg == [true])
        #expect(diagnostics.diagnostics.isEmpty)

        let source = """
        import klibcallables.Marker
        import klibcallables.describe
        context(marker: Marker, offset: Long)
        suspend fun consumer(): String = 7.describe("!")
        """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], searchPaths: [fixture], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let sema = try #require(ctx.sema)
        let describeName = ["klibcallables", "describe"].map { ctx.interner.intern($0) }
        let callee = try #require(sema.symbols.lookupAll(fqName: describeName).first)
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        #expect(signature.isSuspend)
        #expect(signature.receiverType == sema.types.intType)
        #expect(signature.parameterTypes == [sema.types.stringType])
        #expect(signature.valueParameterIsVararg == [true])
        #expect(signature.returnType == sema.types.stringType)
        #expect(signature.contextParameterTypes.count == 2)

        let kir = try #require(ctx.kir)
        let caller = try findKIRFunction(named: "consumer", in: kir, interner: ctx.interner)
        let arguments = try #require(caller.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == callee else { return nil }
            return arguments
        }.first)
        #expect(arguments.count == 4)
        #expect(arguments.prefix(3).compactMap { kir.arena.exprType($0) } ==
                [sema.types.intType] + signature.contextParameterTypes)
    }
}
