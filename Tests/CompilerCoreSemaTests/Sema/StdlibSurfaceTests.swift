@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport
import RuntimeABI

/// Legacy snapshot archive coverage. Normal stdlib artifacts now use
/// compact-indexed lazy imports and do not emit or consume this archive.
@Suite
struct StdlibSemaSnapshotArchiveTests {
    let target = TargetTriple.hostDefault()

    @Test
    func fingerprintKeepsKnownCompositeHashVector() {
        let data = Data("FNV fingerprint".utf8) + Data([0x00, 0xFF]) + Data("probe".utf8)

        #expect(
            StdlibSemaSnapshotArchive.fingerprint(data)
                == "22-dcf9d90996563182-6ad5d0993b2d0cc0"
        )
    }

    // MARK: - load gating

    @Test
    func schemaOneSnapshotIsRejected() throws {
        let dir = try makeArtifactDirectory(inlineBlobNames: ["alpha.kirbin"])
        defer { try? FileManager.default.removeItem(at: dir) }
        let payload = try makePayload(
            schemaVersion: 1,
            artifact: dir,
            relativePaths: ["inline-kir/alpha.kirbin"]
        )
        try writeSnapshot(payload, to: dir)

        #expect(load(artifact: dir) == nil)
    }

    @Test
    func currentSchemaSnapshotLoadsItsInlineDescriptors() throws {
        let dir = try makeArtifactDirectory(inlineBlobNames: ["alpha.kirbin", "beta.kirbin"])
        defer { try? FileManager.default.removeItem(at: dir) }
        let payload = try makePayload(
            schemaVersion: StdlibSemaSnapshotArchive.schemaVersion,
            artifact: dir,
            relativePaths: ["inline-kir/alpha.kirbin", "inline-kir/beta.kirbin"]
        )
        try writeSnapshot(payload, to: dir)

        let loaded = try #require(load(artifact: dir))
        #expect(loaded.inlineFunctions.count == 2)
        #expect(
            Set(loaded.inlineFunctions.map(\.relativePath))
                == ["inline-kir/alpha.kirbin", "inline-kir/beta.kirbin"]
        )
    }

    @Test
    func snapshotReferencingAMissingInlineBlobIsRejected() throws {
        let dir = try makeArtifactDirectory(inlineBlobNames: ["alpha.kirbin"])
        defer { try? FileManager.default.removeItem(at: dir) }
        let payload = try makePayload(
            schemaVersion: StdlibSemaSnapshotArchive.schemaVersion,
            artifact: dir,
            relativePaths: ["inline-kir/alpha.kirbin", "inline-kir/lost.kirbin"]
        )
        try writeSnapshot(payload, to: dir)

        #expect(load(artifact: dir) == nil)
    }

    // MARK: - write capture

    /// The capture compile defers every compact-indexed inline body, so the
    /// snapshot must register a descriptor per pending binding — the bug was
    /// that only eagerly-imported `$default` stubs were serialised.
    @Test
    func writeCapturesEveryDeferredInlineDescriptor() throws {
        let dir = try makeFakeArtifact(inlineMangledNames: ["alpha_inline", "beta_inline"])
        defer { try? FileManager.default.removeItem(at: dir) }

        try StdlibSemaSnapshotArchive.write(forArtifactAt: dir.path, target: target)

        let snapshot = try #require(load(artifact: dir))
        #expect(snapshot.inlineFunctions.count == 2)
        #expect(Set(snapshot.inlineFunctions.map(\.name)) == ["alpha_inline", "beta_inline"])
    }

    /// A snapshot already inside the artifact must not short-circuit the
    /// rewrite's own capture compile: the second write rebuilds the import
    /// state from the index and still emits every descriptor.
    @Test
    func rewritingOverAnExistingSnapshotKeepsAllDescriptors() throws {
        let dir = try makeFakeArtifact(inlineMangledNames: ["alpha_inline"])
        defer { try? FileManager.default.removeItem(at: dir) }

        try StdlibSemaSnapshotArchive.write(forArtifactAt: dir.path, target: target)
        try StdlibSemaSnapshotArchive.write(forArtifactAt: dir.path, target: target)

        let snapshot = try #require(load(artifact: dir))
        #expect(snapshot.inlineFunctions.map(\.name) == ["alpha_inline"])
    }

    // MARK: - fixtures

    func load(artifact dir: URL) -> SemaSnapshotArchivePayload? {
        StdlibSemaSnapshotArchive.load(
            from: dir.path,
            metadataPath: dir.appendingPathComponent("metadata.bin").path,
            target: target,
            moduleName: "KSwiftKStdlib"
        )
    }

    private func makeArtifactDirectory(inlineBlobNames: [String]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sema-snapshot-test-\(UUID().uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(
            at: dir.appendingPathComponent("inline-kir"),
            withIntermediateDirectories: true
        )
        try Data("metadata".utf8).write(to: dir.appendingPathComponent("metadata.bin"))
        for name in inlineBlobNames {
            try Data().write(to: dir.appendingPathComponent("inline-kir/\(name)"))
        }
        return dir
    }

    private func makePayload(
        schemaVersion: Int,
        artifact dir: URL,
        relativePaths: [String]
    ) throws -> SemaSnapshotArchivePayload {
        let metadata = try Data(contentsOf: dir.appendingPathComponent("metadata.bin"))
        return SemaSnapshotArchivePayload(
            schemaVersion: schemaVersion,
            compilerVersion: CompilerBuildInfo.version,
            target: "\(target.arch)-\(target.vendor)-\(target.os)",
            moduleName: "KSwiftKStdlib",
            metadataFingerprint: StdlibSemaSnapshotArchive.fingerprint(metadata),
            symbols: SymbolTable().makeSemaSnapshot(interner: StringInterner()),
            types: TypeSystem().makeSemaSnapshot(),
            inlineFunctions: relativePaths.enumerated().map { index, path in
                SemaSnapshotInlineFunction(
                    symbol: SymbolID(rawValue: Int32(index)),
                    relativePath: path,
                    signature: nil,
                    name: path,
                    reifiedComponentTokens: false,
                    packedValueParameterTypes: nil
                )
            }
        )
    }

    private func writeSnapshot(
        _ payload: SemaSnapshotArchivePayload,
        to dir: URL
    ) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(payload)
            .write(to: dir.appendingPathComponent(StdlibSemaSnapshotArchive.fileName))
    }

    /// The smallest artifact the snapshot writer can capture from: a compact
    /// v2 metadata index of inline function records plus one `.kirbin` blob
    /// per record, mirroring `writeFakeArtifact` in `StdlibArtifactCacheTests`.
    func makeFakeArtifact(inlineMangledNames: [String]) throws -> URL {
        let fm = FileManager.default
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("sema-snapshot-write-\(UUID().uuidString)")
        let artifact = outputBase.appendingPathExtension("kklib")
        try fm.createDirectory(
            at: artifact.appendingPathComponent("inline-kir"),
            withIntermediateDirectories: true
        )
        try fm.createDirectory(
            at: artifact.appendingPathComponent("objects"),
            withIntermediateDirectories: true
        )
        try Data().write(to: artifact.appendingPathComponent("objects/KSwiftKStdlib_0.o"))

        let records = inlineMangledNames.map {
            MetadataRecord(
                kind: .function,
                mangledName: $0,
                fqName: "test.\($0)",
                isInline: true
            )
        }
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: artifact.appendingPathComponent("metadata.bin"))
        try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
            .write(to: artifact.appendingPathComponent("bundled-members.bin"))

        for name in inlineMangledNames {
            try Data().write(
                to: artifact.appendingPathComponent(
                    "inline-kir/\(MetadataEncoder.inlineKIRFileName(for: name))"
                )
            )
        }

        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "KSwiftKStdlib",
            "libraryKind": "stdlib",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": CompilerBuildInfo.version,
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "objects": ["objects/KSwiftKStdlib_0.o"],
            "metadata": "metadata.bin",
            "bundledMemberIndex": "bundled-members.bin",
            "inlineKIRDir": "inline-kir",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: artifact.appendingPathComponent("manifest.json"))
        return artifact
    }
}

@Suite
struct StdlibSpecialCallRegistryTests {
    /// KSP-604: `repeat` resolves to the bundled Kotlin declaration in
    /// `Stdlib/kotlin/Standard.kt`, so it must no longer carry a synthetic stub
    /// nor a `StdlibSpecialCallKind` marker.
    @Test
    func testRepeatResolvesToBundledKotlinDeclaration() throws {
        let ctx = try semaContext(from: """
        fun sample() {
            repeat(2) { index ->
                println(index)
            }
        }
        """, includeStdlib: true)

        #expect(!(ctx.diagnostics.hasError), "resolve: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let repeatFQName = ["kotlin", "repeat"].map { ctx.interner.intern($0) }
        let repeatSymbol = try #require(sema.symbols.lookup(fqName: repeatFQName))
        let repeatFlags = try #require(sema.symbols.symbol(repeatSymbol)?.flags)
        #expect(!repeatFlags.contains(.synthetic))
        #expect(repeatFlags.contains(.inlineFunction))

        let repeatCall = try #require(
            firstExprID(in: ast) { _, expr in
                guard case let .call(calleeExpr, _, _, _) = expr,
                      case let .nameRef(calleeName, _) = ast.arena.expr(calleeExpr)
                else {
                    return false
                }
                return calleeName == sema.symbols.symbol(repeatSymbol)?.name
            },
            "Expected top-level repeat call"
        )
        #expect(sema.bindings.stdlibSpecialCallKind(for: repeatCall) == nil)
        #expect(sema.bindings.callBinding(for: repeatCall)?.chosenCallee == repeatSymbol)
    }
}

@Suite
struct StdlibSurfaceSpecTests {
    @Test func testCollectionHOFSpecKeysAreUnique() {
        var seen: Set<SpecKey> = []

        for spec in StdlibSurfaceSpec.collectionHOFMembers {
            let key = SpecKey(
                ownerKind: spec.ownerKind,
                memberName: spec.memberName,
                arityMinimum: spec.arity.minimum,
                arityMaximum: spec.arity.maximum
            )
            #expect(
                seen.insert(key).inserted,
                "Duplicate stdlib surface spec for \(key)"
            )
        }
    }

    @Test func testCollectionHOFSpecRuntimeLinksAreNonEmpty() {
        for spec in StdlibSurfaceSpec.collectionHOFMembers {
            #expect(
                !spec.runtimeLinkName.isEmpty,
                "Expected runtime link for \(spec.ownerKind.rawValue).\(spec.memberName)/\(spec.arity.minimum)"
            )
        }
    }

    @Test func testCollectionHOFSpecRuntimeLinksAreRegisteredInRuntimeABI() {
        let abiNames = Set(RuntimeABISpec.allFunctions.map(\.name))

        for spec in StdlibSurfaceSpec.collectionHOFMembers {
            #expect(
                abiNames.contains(spec.runtimeLinkName),
                "Expected RuntimeABISpec to register \(spec.runtimeLinkName) for \(spec.ownerKind.rawValue).\(spec.memberName)"
            )
        }
    }

    @Test func testCollectionHOFSpecABIShapesMatchLambdaAndThrowingContracts() throws {
        let specsByName = Dictionary(uniqueKeysWithValues: RuntimeABISpec.allFunctions.map { ($0.name, $0) })

        for surface in StdlibSurfaceSpec.collectionHOFMembers {
            let runtime = try #require(
                specsByName[surface.runtimeLinkName],
                "Expected RuntimeABISpec entry for \(surface.runtimeLinkName)"
            )
            #expect(runtime.returnType == .intptr, "Collection HOF \(surface.runtimeLinkName) must return a handle")

            let hasThrownChannel = runtime.parameters.last?.type == .nullableIntptrPointer
            #expect(
                runtime.isThrowing == hasThrownChannel,
                "\(surface.runtimeLinkName) throwing flag must agree with its trailing outThrown parameter"
            )

            switch surface.lambdaExpectation {
            case .none:
                break
            default:
                #expect(
                    runtime.parameters.contains { $0.name == "fnPtr" },
                    "\(surface.runtimeLinkName) must carry a function pointer for its lambda"
                )
                #expect(
                    runtime.parameters.contains { $0.name == "closureRaw" },
                    "\(surface.runtimeLinkName) must carry the lambda closure handle"
                )
            }
        }
    }

    @Test func testCollectionHOFSpecContainsV1Surface() {
        let expected: Set<SpecKey> = [
            list("forEach", 1),

            // Map and Set HOFs are source-backed and intentionally have no
            // runtime surface-spec entries.
            // `intersect` is a Collection/Iterable operation, not a Sequence one.
            sequence("plus", 1),
            sequence("plusElement", 1),
            sequence("contains", 1),
            sequence("indexOf", 1),
            sequence("constrainOnce", 0),
            sequence("count", 0),
            sequence("shuffled", 0),
            sequence("shuffled", 1),
            sequence("elementAtOrNull", 1),
            sequence("elementAt", 1),
            sequence("elementAtOrElse", 2),
            sequence("none", 0),
            sequence("first", 0),
            sequence("firstOrNull", 0),
            sequence("minOrNull", 0),
            sequence("indexOfLast", 1),
            sequence("maxOrNull", 0),
            sequence("indexOfFirst", 1),
            sequence("min", 0),
            sequence("filterNotNull", 0),
            sequence("requireNoNulls", 0),
            sequence("minus", 1),
        ]

        let actual = Set(StdlibSurfaceSpec.collectionHOFMembers.map(SpecKey.init(spec:)))
        #expect(
            expected.isSubset(of: actual),
            "Missing expected stdlib surface specs: \(expected.subtracting(actual))"
        )
    }

    @Test func testNonSequenceSurfaceSpecsCannotOverrideCollectionReturningClassification() {
        let interner = StringInterner()
        let names = KnownCompilerNames(interner: interner)
        for spec in StdlibSurfaceSpec.collectionHOFMembers where spec.ownerKind != .sequence {
            let surfaceCollectionReturning: Bool = switch spec.returnStrategy {
            case .destinationArgument, .list, .set, .map, .sequence, .receiver:
                true
            case .any, .nullableAny, .receiverElement, .nullableReceiverElement,
                 .unit, .boolean, .int, .double:
                false
            }
            let name = interner.intern(spec.memberName)
            let collectionReturning = name == names.plus || name == names.minus
                ? spec.ownerKind == .map
                : names.collectionReturningMembers.contains(name)
            #expect(surfaceCollectionReturning == collectionReturning,
                    "Conflicting collection-returning classification for \(spec.ownerKind).\(spec.memberName)")
        }
    }

    @Test func testSequenceShuffledSourceOverloadsPreserveLegacyABIContracts() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        let sema = try #require(ctx.sema)
        let memberFQName = ["kotlin", "sequences", "Sequence", "shuffled"].map(ctx.interner.intern)
        let extensionFQName = ["kotlin", "sequences", "shuffled"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: memberFQName).isEmpty)

        let declarations = sema.symbols.lookupAll(fqName: extensionFQName)
        #expect(declarations.count == 2)
        let runtimeSpecs = Dictionary(uniqueKeysWithValues: RuntimeABISpec.allFunctions.map { ($0.name, $0) })
        for arity in 0...1 {
            let spec = try #require(StdlibSurfaceSpec.collectionHOFMember(
                ownerKind: .sequence, memberName: "shuffled", arity: arity
            ))
            let declaration = try #require(declarations.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
            })
            #expect(sema.symbols.isSourceBackedSymbol(declaration))
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration))
            #expect(sema.symbols.externalLinkName(for: declaration) != spec.runtimeLinkName)
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal Sequence receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(receiverClass.classSymbol))
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            if arity == 1 {
                guard case let .classType(randomClass) = sema.types.kind(of: signature.parameterTypes[0]) else {
                    Issue.record("Expected a nominal Random parameter")
                    continue
                }
                let random = try #require(sema.symbols.symbol(randomClass.classSymbol))
                #expect(random.fqName.map(ctx.interner.resolve) == ["kotlin", "random", "Random"])
            }
            // The old runtime path is still available to the stdlib-free
            // bootstrap, but no longer owns the public source declaration.
            let runtime = try #require(runtimeSpecs[spec.runtimeLinkName])
            #expect(runtime.parameters.count == arity + 1)
            #expect(runtime.parameters.allSatisfy { $0.type == .intptr })
            #expect(runtime.returnType == .intptr)
            #expect(!runtime.isThrowing)
        }
    }

    @Test func testSpecDrivenCollectionFallbackMembersKeepLambdaAndReturnTypes() throws {
        let source = """
        fun mapIndexedToSpec(values: List<Int>, destination: MutableList<Int>): MutableList<Int> {
            return values.mapIndexedTo(destination) { index, value -> index + value }
        }

        fun mapValuesToSpec(values: Map<Int, String>, destination: MutableMap<Int, Int>): MutableMap<Int, Int> {
            return values.mapValuesTo(destination) { entry -> entry.value.length }
        }

        fun filterKeysSpec(values: Map<Int, String>): Map<Int, String> {
            return values.filterKeys { key -> key + 1 > 1 }
        }

        fun filterValuesSpec(values: Map<Int, String>): Map<Int, String> {
            return values.filterValues { value -> value.length > 1 }
        }

        fun sequenceMapIndexedSpec(values: Sequence<Int>): Sequence<Int> {
            return values.mapIndexed { index, value -> index + value }
        }

        fun sequenceFirstNotNullOfSpec(values: Sequence<Int>): String {
            return values.firstNotNullOf<Int, String> { value -> if (value == 2) "two" else null }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let diagnostics = diagnosticSummary(in: ctx)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected spec-backed collection fallback cases to type-check cleanly, got: \(diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedTypes: [(memberName: String, className: String)] = [
            ("mapIndexedTo", "MutableList"),
            ("mapValuesTo", "MutableMap"),
            ("filterKeys", "Map"),
            ("filterValues", "Map"),
            ("mapIndexed", "Sequence"),
        ]

        for (memberName, expectedClassName) in expectedTypes {
            let callExpr = try memberCall(named: memberName, in: ast, interner: ctx.interner)
            let type = try #require(sema.bindings.exprType(for: callExpr))
            #expect(
                stdlibSurfaceClassName(of: type, sema: sema, interner: ctx.interner) == expectedClassName,
                "Expected \(memberName) to return \(expectedClassName)"
            )
        }

        let firstNotNullOfCall = try memberCall(named: "firstNotNullOf", in: ast, interner: ctx.interner)
        #expect(sema.bindings.exprType(for: firstNotNullOfCall) == sema.types.stringType)
    }
}

private struct SpecKey: Hashable, CustomStringConvertible {
    let ownerKind: StdlibSurfaceOwnerKind
    let memberName: String
    let arityMinimum: Int
    let arityMaximum: Int

    init(ownerKind: StdlibSurfaceOwnerKind, memberName: String, arityMinimum: Int, arityMaximum: Int) {
        self.ownerKind = ownerKind
        self.memberName = memberName
        self.arityMinimum = arityMinimum
        self.arityMaximum = arityMaximum
    }

    init(spec: StdlibSurfaceSpec) {
        self.init(
            ownerKind: spec.ownerKind,
            memberName: spec.memberName,
            arityMinimum: spec.arity.minimum,
            arityMaximum: spec.arity.maximum
        )
    }

    var description: String {
        "\(ownerKind.rawValue).\(memberName)/\(arityMinimum)...\(arityMaximum)"
    }
}

private func list(_ memberName: String, _ arity: Int) -> SpecKey {
    SpecKey(ownerKind: .list, memberName: memberName, arityMinimum: arity, arityMaximum: arity)
}

private func sequence(_ memberName: String, _ arity: Int) -> SpecKey {
    SpecKey(ownerKind: .sequence, memberName: memberName, arityMinimum: arity, arityMaximum: arity)
}

private func diagnosticSummary(in ctx: CompilationContext) -> String {
    ctx.diagnostics.diagnostics
        .map { "\($0.code): \($0.message)" }
        .joined(separator: " | ")
}

private func memberCall(
    named memberName: String,
    in ast: ASTModule,
    interner: StringInterner
) throws -> ExprID {
    try #require(firstExprID(in: ast) { _, expr in
        guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
        return interner.resolve(callee) == memberName
    }, "Expected member call to \(memberName)")
}

private func stdlibSurfaceClassName(
    of type: TypeID,
    sema: SemaModule,
    interner: StringInterner
) -> String? {
    guard case let .classType(classType) = sema.types.kind(of: type),
          let symbol = sema.symbols.symbol(classType.classSymbol)
    else {
        return nil
    }
    return interner.resolve(symbol.name)
}
