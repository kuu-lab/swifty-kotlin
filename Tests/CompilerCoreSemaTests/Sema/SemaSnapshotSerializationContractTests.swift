@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct SemaSnapshotLambdaSymbolTests {
    private func codec(owners: [Int32], nonLambdaOwners: [Int32] = []) -> SemaSnapshotCodec {
        let expressions = (owners + nonLambdaOwners).map { ExprID(rawValue: $0) }
        let lambdas = Set(expressions.prefix(owners.count))
        return SemaSnapshotCodec(
            interner: StringInterner(), symbols: SymbolTable(), types: TypeSystem(), localSymbols: [],
            exprMapping: SnapshotExprMapping(
                relativeIndex: { expressions.firstIndex(of: $0) },
                expr: { expressions.indices.contains($0) ? expressions[$0] : nil },
                isLambda: { lambdas.contains($0) }
            )
        )
    }

    @Test
    func preservesRawIDsAtOwnerAndSlotBoundaries() {
        let codec = codec(owners: [0, 1, 8_384_701])
        let vectors: [(index: Int, slot: Int, rawValue: Int32)] = [
            (0, 0, -1_000_000),
            (0, 255, -1_000_255),
            (1, 0, -1_000_256),
            (1, 255, -1_000_511),
            (2, 0, -2_147_483_456),
            (2, 192, .min),
        ]
        for vector in vectors {
            let ref = SnapshotSymbol.lambdaParameter(lambdaIndex: vector.index, slot: vector.slot)
            let symbol = SymbolID(rawValue: vector.rawValue)
            #expect(codec.encode(symbol: symbol) == ref)
            #expect(codec.decode(symbol: ref) == symbol)
        }
    }

    @Test
    func remapsTheSameRelativeOwnerToADifferentLiveID() {
        let source = codec(owners: [2, 5])
        let target = codec(owners: [18, 21])
        let original = SymbolID(rawValue: -1_001_283)
        let remapped = SymbolID(rawValue: -1_005_379)
        let ref = SnapshotSymbol.lambdaParameter(lambdaIndex: 1, slot: 3)
        #expect(source.encode(symbol: original) == ref)
        #expect(target.decode(symbol: ref) == remapped)
        #expect(target.encode(symbol: remapped) == ref)
    }

    @Test
    func rejectsSymbolsOutsideTheBandOrWithoutALambdaOwner() {
        let codec = codec(owners: [0], nonLambdaOwners: [1])
        let invalid: [Int32] = [-1_001_024, -1_000_256, -999_999, -1, 0, 1, .max]
        for rawValue in invalid {
            #expect(codec.encode(symbol: SymbolID(rawValue: rawValue)) == nil)
        }
    }

    @Test
    func rejectsUnrepresentableSnapshotReferences() {
        let codec = codec(owners: [0, 1, 8_384_701, 8_384_702, -1, .max], nonLambdaOwners: [2])
        let invalid: [(index: Int, slot: Int)] = [
            (0, -1), (0, 256), (0, .min), (0, .max), (2, 193), (3, 0), (4, 0), (5, 0),
            (6, 0), (7, 0),
        ]
        for (index, slot) in invalid {
            #expect(codec.decode(symbol: .lambdaParameter(lambdaIndex: index, slot: slot)) == nil)
        }
    }

    @Test
    func malformedRelativeOwnerRejectsRestoration() throws {
        let ctx = try semaContext(from: """
            fun earlier(): Int = 1 + 2
            fun compute(n: Int): Int {
                val f = { y: Int -> y + n }
                return f(2)
            }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declaration = try #require(sema.bindings.declSymbols.keys.first {
            if case let .funDecl(function) = ast.arena.decl($0) {
                return ctx.interner.resolve(function.name) == "compute"
            }
            return false
        })
        var snapshot = try #require(FunctionBodySemaSnapshot.capture(
            declID: declaration, ast: ast, sema: sema, interner: ctx.interner
        ))
        let original = try #require(snapshot.identifierSymbols.first {
            if case .lambdaParameter = $0.value { return true }
            return false
        })
        for invalidIndex in [Int.min, -1, Int(Int32.max), Int.max] {
            snapshot.identifierSymbols = [
                .init(index: original.index, value: .lambdaParameter(lambdaIndex: invalidIndex, slot: 0)),
            ]
            #expect(snapshot.restore(declID: declaration, ast: ast, sema: sema, interner: ctx.interner) == nil)
        }
    }
}

#if canImport(Testing)
extension StdlibSemaSnapshotArchiveTests {
    @Test
    func fingerprintPreservesCompositeFormat() {
        #expect(StdlibSemaSnapshotArchive.fingerprint(Data("metadata".utf8)) == "8-28475f88f42fd020-7e5e866412912cf")
    }

    @Test
    func fingerprintHandlesEmptyAllBytesAndChunkBoundaries() {
        let allBytes = Data(UInt8.min ... UInt8.max)
        // Four 16 KiB FNV chunks plus a three-byte tail. The second hash
        // lane marshals the entire byte buffer in one scan instead.
        let longInput = Data((0 ..< 65_539).map { UInt8(truncatingIfNeeded: $0 ^ ($0 >> 8)) })
        #expect(StdlibSemaSnapshotArchive.fingerprint(Data()) == "0-cbf29ce484222325-9e3779b97f4a7c15")
        #expect(StdlibSemaSnapshotArchive.fingerprint(allBytes) == "256-4242dc5249c33625-4691fa411a25f603")
        #expect(StdlibSemaSnapshotArchive.fingerprint(longInput) == "65539-ca2ee8bb7de37928-2b627ca11b93f584")
    }

    @Test
    func sameLengthMetadataChangeInvalidatesSnapshot() throws {
        let dir = try makeFakeArtifact(inlineMangledNames: ["alpha_inline"])
        defer { try? FileManager.default.removeItem(at: dir) }

        try StdlibSemaSnapshotArchive.write(forArtifactAt: dir.path, target: target)
        let metadataURL = dir.appendingPathComponent("metadata.bin")
        let metadata = try Data(contentsOf: metadataURL)
        let snapshot = try #require(load(artifact: dir))
        #expect(snapshot.metadataFingerprint == legacyFingerprint(metadata))

        var modifiedMetadata = metadata
        modifiedMetadata[modifiedMetadata.startIndex] ^= 1
        try modifiedMetadata.write(to: metadataURL)
        #expect(load(artifact: dir) == nil)

        try metadata.write(to: metadataURL)
        #expect(load(artifact: dir)?.metadataFingerprint == snapshot.metadataFingerprint)
    }

    private func legacyFingerprint(_ data: Data) -> String {
        var first: UInt64 = 0xcbf29ce484222325
        var second: UInt64 = 0x9e3779b97f4a7c15
        for byte in data {
            first = (first ^ UInt64(byte)) &* 0x100000001b3
            second ^= UInt64(byte) &+ 0x9e3779b97f4a7c15 &+ (second << 6) &+ (second >> 2)
        }
        return "\(data.count)-\(String(first, radix: 16))-\(String(second, radix: 16))"
    }
}
#endif
