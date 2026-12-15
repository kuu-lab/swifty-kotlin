@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibPublicSignatureTests {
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

    private func module(signatures: [[UInt8]], strings: [String] = []) throws -> KlibIrModule {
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
            ("strings.knt", [table(strings.map { Array($0.utf8) })]),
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
