@testable import CompilerCore
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct StdlibSemaSnapshotTests {
    @Test
    func timingEligibilityExplainsRejectionsWithoutBuildingSnapshot() {
        let base = CompilerOptions(
            moduleName: "SnapshotEligibility", inputs: ["Input.kt"], outputPath: "",
            emit: .kirDump, target: .hostDefault(), includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: base) == nil)
        var options = base
        options.frontendFlags = ["time-phases"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "frontend-flags")
        options = base
        options.includeStdlib = false
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "stdlib-disabled")
        options = base
        options.stdlibOnly = true
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "stdlib-producer")
        options = base
        options.stdlibProfile = .minimal
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "profile")
        options = base
        options.emit = .executable
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "emit")
        options = base
        options.target = TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil)
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "target")
        options = base
        options.searchPaths = ["/virtual/library"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "library-search-paths")
        options = base
        options.incrementalCachePath = "/virtual/cache"
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "incremental-cache")
        options = base
        options.inputs = []
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "no-inputs")
        options.inputs = ["__bundled_example.kt"]
        #expect(StdlibSemaSnapshot.eligibilityFailure(options: options) == "bundled-inputs")
    }

    @Test
    func timingDoesNotChangeOptionsOrInjectStdlibForBareContext() throws {
        let timer = PhaseTimer()
        timer.beginPhase("TestSema.context")
        let input = "/virtual/Input.kt"
        let context = makeCompilationContext(
            inputs: [input], includeStdlib: false, reuseBundledStdlib: true, timing: timer
        )
        _ = context.sourceManager.addFile(path: input, contents: Data("fun value(): Int = 1".utf8))
        timer.endPhase()
        #expect(context.phaseTimer === timer)
        #expect(context.options.frontendFlags.isEmpty)
        #expect(context.stdlibSemaSnapshot == nil)
        try runSema(context, timing: timer)
        #expect(context.errorDiagnostics.isEmpty)
        let records = timer.phaseRecords
        #expect(records.map(\.name) == ["TestSema.context", "TestSema.frontend", "TestSema.sema"])
        #expect(records[0].subRecords.contains { $0.name == "snapshot.ineligible.stdlib-disabled" })
        #expect(records[1].subRecords.contains { $0.name == "BuildAST" })
        #expect(records[2].subRecords.contains { $0.name == "TypeCheckSema" })
    }

    @Test
    func sourceCompilationsReuseSnapshotWithIndependentSemaState() throws {
        let first = try compileHeaders(["""
        package first
        fun snapshotOnlyInFirst(): List<Int> = listOf(1)
        """])
        let second = try compileHeaders([
            "package second\nfun producer(): List<String> = listOf(\"two\")",
            "package second\nfun snapshotOnlyInSecond(): String = producer()[0]",
        ])

        let snapshot = try #require(first.stdlibSemaSnapshot)
        #expect(second.stdlibSemaSnapshot === snapshot)
        let firstAST = try #require(first.ast)
        let secondAST = try #require(second.ast)
        #expect(snapshot.canRestoreSema(in: firstAST))
        #expect(snapshot.canRestoreSema(in: secondAST))
        #expect(snapshot.canRestoreHeaders(in: firstAST))
        #expect(snapshot.canRestoreHeaders(in: secondAST))
        let firstSema = try #require(first.sema)
        let secondSema = try #require(second.sema)
        #expect(firstSema.symbols !== secondSema.symbols)
        #expect(firstSema.types !== secondSema.types)
        #expect(firstSema.bindings !== secondSema.bindings)
        #expect(firstAST.arena !== secondAST.arena)

        let list = ["kotlin", "collections", "List"].map(second.interner.intern)
        let stdlibSymbol = try #require(secondSema.symbols.lookupNominal(fqName: list))
        let fileID = try #require(secondSema.symbols.sourceFileID(for: stdlibSymbol))
        #expect(second.sourceManager.origin(of: fileID) == .bundledStdlib)
        let stdlibFile = try #require(secondAST.file(for: fileID))
        #expect(stdlibFile.topLevelDecls.contains { secondSema.bindings.declSymbols[$0] == stdlibSymbol })
        #expect(secondSema.symbols.lookup(fqName: ["second", "snapshotOnlyInSecond"].map(second.interner.intern)) != nil)
        #expect(secondSema.symbols.lookup(fqName: ["first", "snapshotOnlyInFirst"].map(second.interner.intern)) == nil)
        #expect(firstAST.files.filter { first.sourceManager.origin(of: $0.fileID) == .user }.count == 1)
        #expect(secondAST.files.filter { second.sourceManager.origin(of: $0.fileID) == .user }.count == 2)
    }

    @Test
    func bundledNamespaceRunsSharedHeaderSetupAndNoStdlibSkipsSnapshot() throws {
        let inKotlin = try compileHeaders(["""
        package kotlin.snapshottest
        fun values(): List<Int> = listOf(1)
        """])
        let snapshot = try #require(inKotlin.stdlibSemaSnapshot)
        let ast = try #require(inKotlin.ast)
        #expect(!snapshot.canRestoreSema(in: ast))

        let withNominal = try compileHeaders(["class Holder(val values: List<Int>)"])
        let nominalAST = try #require(withNominal.ast)
        #expect(withNominal.stdlibSemaSnapshot === snapshot)
        #expect(snapshot.canRestoreSema(in: nominalAST))
        #expect(!snapshot.canRestoreHeaders(in: nominalAST))

        let withoutStdlib = try compileHeaders(["fun value(): Int = 1"], includeStdlib: false)
        #expect(withoutStdlib.stdlibSemaSnapshot == nil)
    }

    private func compileHeaders(_ sources: [String], includeStdlib: Bool = true) throws -> CompilationContext {
        var result: CompilationContext?
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, includeStdlib: includeStdlib, reuseBundledStdlib: true
            )
            try runFrontend(ctx)
            try LargeStackExecutor.run { try DataFlowSemaPhase().run(ctx) }
            #expect(ctx.errorDiagnostics.isEmpty)
            result = ctx
        }
        return try #require(result)
    }
}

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
