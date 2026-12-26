@testable import CompilerCore
@testable import CompilerTestSupport
@testable import GoldenHarnessSupport
import Foundation
import Testing
import TestStdlibCache

@Suite
struct GoldenHarnessStdlibModeTests {
    @Test
    func profilesControlStdlibSelection() throws {
        let path = "/tmp/stdlib.kklib"
        let implicit = try GoldenHarnessDump.resolveStdlibMode(spec: nil, stdlibLibraryPath: path)
        #expect(implicit.libraryPath == path)
        let fallback = try GoldenHarnessDump.resolveStdlibMode(spec: nil, stdlibLibraryPath: nil)
        #expect(fallback.includeStdlib)
        #expect(fallback.libraryPath == nil)

        let source = try GoldenHarnessDump.resolveStdlibMode(
            spec: GoldenHarnessCaseSpec(stdlibProfile: .source, targets: []), stdlibLibraryPath: path
        )
        #expect(source.includeStdlib)
        #expect(source.libraryPath == nil)
        let artifact = try GoldenHarnessDump.resolveStdlibMode(
            spec: GoldenHarnessCaseSpec(stdlibProfile: .artifact, targets: []), stdlibLibraryPath: path
        )
        #expect(!artifact.includeStdlib)
        #expect(artifact.libraryPath == path)
        let none = try GoldenHarnessDump.resolveStdlibMode(
            spec: GoldenHarnessCaseSpec(stdlibProfile: .noStdlib, targets: []), stdlibLibraryPath: path
        )
        #expect(!none.includeStdlib)
        #expect(none.libraryPath == nil)
        #expect(throws: GoldenHarnessDumpError.self) {
            try GoldenHarnessDump.resolveStdlibMode(
                spec: GoldenHarnessCaseSpec(stdlibProfile: .artifact, targets: []), stdlibLibraryPath: nil
            )
        }
    }

    @Test
    func profileGoldenValidationKeepsUnrelatedSiblingsIndependent() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("case.kt")
        try "fun main() {}".write(to: source, atomically: true, encoding: .utf8)
        for name in ["case.golden", "other.artifact.golden"] {
            try "".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let caseFile = GoldenHarnessCaseFile(sourceURL: source)
        try GoldenHarnessCaseDiscovery.validateCaseFile(caseFile, requireExpectedGolden: true)
        #expect(throws: GoldenHarnessCaseDiscoveryError.self) {
            try GoldenHarnessCaseDiscovery.loadCases(suite: .sema, directory: directory)
        }

        try "".write(
            to: directory.appendingPathComponent("case.artifact.golden"),
            atomically: true,
            encoding: .utf8
        )
        #expect(throws: GoldenHarnessCaseDiscoveryError.self) {
            try GoldenHarnessCaseDiscovery.validateCaseFile(caseFile, requireExpectedGolden: false)
        }
    }

    @Test
    func renderBatchKeepsPerCaseProfileValidationAndFreshSeparateCalls() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("first", isDirectory: true)
        let second = root.appendingPathComponent("second", isDirectory: true)
        for directory in [first, second] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        func write(_ name: String, _ text: String, in directory: URL) throws {
            try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try write("valid.kt", "fun main() {}", in: first)
        try write("valid.golden", "", in: first)
        try write("profile.kt", "val x = 1", in: first)
        try write("profile.golden-spec", "version=1\nstdlib-profile=no-stdlib\n", in: first)
        try write("profile.no-stdlib.golden", "", in: first)
        try write("bad.kt", "val y = 2", in: first)
        try write("bad.golden-spec", "version=bogus\n", in: first)
        try write("valid.kt", "fun other() {}", in: second)
        try write("valid.artifact.golden", "", in: second)
        let paths = [
            first.appendingPathComponent("valid.kt").path,
            first.appendingPathComponent("profile.kt").path,
            first.appendingPathComponent("bad.kt").path,
            second.appendingPathComponent("valid.kt").path,
            root.appendingPathComponent("missing/absent.kt").path,
        ]
        let batch = GoldenHarness.renderBatch(suiteName: "Lexer", sourcePaths: paths)
        #expect(batch.map(\.sourcePath) == paths)
        #expect(batch.map(\.resolvedProfile) == [nil, "no-stdlib", nil, nil, nil])
        for result in batch {
            do {
                let single = try GoldenHarness.render(suiteName: "Lexer", sourcePath: result.sourcePath)
                #expect(result.output == single)
                #expect(result.errorDescription == nil)
            } catch {
                #expect(result.output == nil)
                #expect(result.errorDescription == String(describing: error))
            }
        }
        #expect(batch[0].output != nil)
        #expect(batch[1].output != nil)
        #expect(batch[2].errorDescription?.contains("invalid .golden-spec") == true)
        #expect(batch[3].errorDescription?.contains("stale or mismatched profile golden") == true)
        #expect(batch[4].output == nil)
        #expect(batch[4].errorDescription != nil)

        // A distinct batch and the single-case API must see a new stale file.
        try write("valid.source.golden", "", in: first)
        let later = GoldenHarness.renderBatch(suiteName: "Lexer", sourcePaths: [paths[0]])
        #expect(later[0].errorDescription?.contains("stale or mismatched profile golden") == true)
        #expect(throws: GoldenHarnessAPIError.self) {
            try GoldenHarness.render(suiteName: "Lexer", sourcePath: paths[0])
        }
        #expect(throws: GoldenHarnessCaseDiscoveryError.self) {
            try GoldenHarness.persistIfUpdating(
                suiteName: "Lexer", sourcePath: paths[0], actual: "must not overwrite", updateMode: true
            )
        }
        #expect(try String(contentsOf: first.appendingPathComponent("valid.golden"), encoding: .utf8).isEmpty)
    }

    @Test
    func sourceProfileDoesNotInheritProcessArtifact() throws {
        TestStdlibCache.shared.prepare()
        let artifactPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = GoldenHarnessSupport.makeCompilationContext(inputs: [path])
            #expect(ctx.options.stdlibLibraryPath == nil)
            #expect(ctx.options.includeStdlib)
            #expect(!ctx.options.allowDefaultStdlibLibrary)
            try LoadSourcesPhase().run(ctx)
            #expect(ctx.sourceManager.fileIDs().contains {
                ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
            })
            let imported = GoldenHarnessSupport.makeCompilationContext(inputs: [path], stdlibLibraryPath: artifactPath)
            #expect(imported.options.stdlibLibraryPath == artifactPath)
            #expect(!imported.options.includeStdlib)
        }
    }
}

#if canImport(Testing)
/// RF-GOLDEN-001 — contract inventory for the Sema golden format.
///
/// These tests pin, as executable cases, which information classes the
/// *ordinary* Sema golden carries today and which classes are explicitly
/// assigned to dedicated tests (stdlib contract goldens, ABI/bridge/runtime
/// suites). They deliberately do not change the renderer or any golden;
/// they make the boundary reproducible so later items (002 / 003 / 005 / 011)
/// can move metadata without silent loss.
///
/// ## Information-class mapping (ordinary golden → verification owner)
///
/// | class | ordinary golden today | dedicated owner |
/// |---|---|---|
/// | fixture 宣言 binding（`decl` / `sym=`） | kept | stays |
/// | expr 推論型 `type=` | kept | stays |
/// | 参照・呼び出し解決 `ref=` / `call=` / `targs=` | kept | stays (key: RF-GOLDEN-010 → RF-GOLDEN-006 public key is the RF-GOLDEN-008 default spelling) |
/// | fixture 所有 symbol の `kind=` / `vis=` / `flags=` / `sig=` / `type=` | kept | stays |
/// | 外部 symbol の推移的 `sig=` / `type=` / `flags=` メタデータ | emitted today | dedicated stdlib golden (RF-GOLDEN-011), migrated by RF-GOLDEN-003 |
/// | 由来（source / synthetic / imported / alias） | `flags=synthetic` + `;origin=fixture`/`;origin=unknown` inside `[...]` reference keys | external-origin tokens stay dedicated: RF-GOLDEN-002 + section stdlib-targets |
/// | `canThrow` / `throwingFunction` | **not emitted** (`;throws` exists only inside `[...]` reference keys — callable identity, not a flag row) | ABI / bridge / runtime tests (RF-GOLDEN-005) |
/// | nominal 宣言側 variance / supertype / 型引数 | **not emitted** | dedicated stdlib golden section (RF-GOLDEN-011) |
/// | typealias underlyingType / 型パラメータ | **not emitted** | dedicated stdlib golden section (RF-GOLDEN-011) |
/// | symbol-level annotations | only `file` line `annotations=` | dedicated stdlib golden section (RF-GOLDEN-011) |
/// | ABI / externalLinkName / runtime export | **not emitted** | `RuntimeABIExternalLinkValidationTests` + `Scripts/validate_runtime_abi_links.sh` |
/// | 実行 profile（source / artifact / no-stdlib） | not modeled | RF-GOLDEN-012 case identity |
/// | error diagnostics / `<error>` types | pinned case sets | no new case may join the inventory without review |
///
@Suite("GoldenHarness.MetadataContract")
struct GoldenHarnessMetadataContractTests {
    /// Checked-in Sema goldens keyed by the case's `.kt` basename
    /// (e.g. `stdlib_kotlin_collections_Map_map.kt`).
    private static func semaGoldenContents() throws -> [String: String] {
        let cases = try GoldenHarnessCaseDiscovery.loadCases(suite: .sema)
        var result: [String: String] = [:]
        for caseFile in cases {
            result[caseFile.basename] = try String(contentsOf: caseFile.goldenURL, encoding: .utf8)
        }
        return result
    }

    // MARK: - Representative cases keep every ordinary info class

    /// Representative fixtures across the constructs named by RF-GOLDEN-001:
    /// a stdlib typealias user (`linkedhashmap_alias`), collection HOFs
    /// (`stdlib_kotlin_collections_Map_map`), a generic nominal (`stdlib_kotlin_Pair_n_n`), user data
    /// class (`data_class_copy_edge`), enum (`enum_class`), object literal
    /// (`object_literal_property_no_init`) and a custom accessor
    /// (`computed_property`). Each must still carry the full ordinary
    /// information classes.
    @Test
    func representativeCasesCarryEveryOrdinaryInfoClass() throws {
        let goldens = try Self.semaGoldenContents()

        let expectations: [String: [String]] = [
            "linkedhashmap_alias.kt": ["symbol fq=", "kind=", "vis=", "flags=", "type=", "ref=", "call="],
            "stdlib_kotlin_collections_Map_map.kt": ["call=", "targs=[", "fn{p="],
            // `kotlin.Pair` is library-owned (no case-file `declSite`), so RF-GOLDEN-001's
            // original "fq=kotlin.Pair[kind=class;gen=2]" standalone symbol line no longer
            // prints — `isExcludedLibrarySymbol` (PR: golden-stdlib-artifact) omits every
            // symbol without a case-file declSite from `symbol` lines, and RF-GOLDEN-008's
            // fixture-owned contract keeps it out by origin as well. The generic-arity
            // metadata (`gen=2`) is still observable through the constructor call site,
            // now spelled with the RF-GOLDEN-006 public key (which adds `ret=`/`names=`).
            "stdlib_kotlin_Pair_n_n.kt": ["call=kotlin.Pair.<init>[kind=ctor;recv=kotlin.Pair<T0,T1>;params=T0,T1;ret=kotlin.Pair<T0,T1>;gen=2"],
            "data_class_copy_edge.kt": ["flags=dataType", ".copy[kind=fun", "defaults=["],
            "enum_class.kt": ["kind=enum"],
            "object_literal_property_no_init.kt": ["__ObjectLiteral_", "flags=synthetic"],
            "computed_property.kt": ["kind=bfield", "flags=mutable"],
        ]
        for (basename, tokens) in expectations {
            let text = try #require(goldens[basename], "missing golden \(basename)")
            for token in tokens {
                #expect(text.contains(token), Comment(rawValue: "\(basename) lost info class \(token)"))
            }
        }
    }

    // MARK: - Diagnostics inventory

    /// The exact set of Sema cases allowed to contain error diagnostics.
    /// A positive fixture must never acquire a new error via mechanical
    /// `UPDATE_GOLDEN` — any new member of this set is either an intended
    /// diagnostic fixture (document it) or a regression to fix first.
    private static let errorDiagnosticCaseBasenames: Set<String> = [
        // KUU-1252: Kotlin Char has no Unicode identifier predicate extension.
        "char_unicode_identifier_part.kt",
        "collection_firstNotNullOfOrNull.kt",
        "contract_returns.kt",
        "deprecated_annotation.kt",
        // DeprecationLevel.HIDDEN fixture for KUU-855: intentional error
        // diagnostics for hidden-level and hiddenSince-reached deprecation.
        "deprecated_hidden_annotation.kt",
        "expect_actual.kt",
        "inner_class.kt",
        // KUU-4051: These existing negative, opt-in, deprecation, and API
        // surface fixtures already carry diagnostics in their committed goldens.
        // The introspection fixture also pins the invalid top-level `inner` modifier.
        "kclass_type_kind_introspection.kt",
        "local_decl.kt",
        // A named object is intentionally rejected in a local position.
        "local_named_nominal.kt",
        // Constructor-property visibility fixtures intentionally reject access.
        "primary_constructor_private_access.kt",
        "primary_constructor_protected_access.kt",
        "sealed_when_missing_branch.kt",
        // `partial` deliberately omits a branch of the nested sealed hierarchy.
        "sealed_when_nested_subinterface.kt",
        // stdlib surface cases carrying errors — flagged for individual
        // investigation; they must not silently grow either.
        // AtomicIntArray's internal constructor becomes correctly invisible
        // cross-module under `.kklib` artifact loading (PR: golden-stdlib-artifact) —
        // an intentional parity fix versus bundled-source injection, not a regression.
        "stdlib_kotlin_concurrent_AtomicIntArray_n_n.kt",
        // Same artifact-mode parity as AtomicIntArray: AtomicLongArray's
        // internal (LongArray) factory is invisible cross-module under `.kklib`
        // loading, so the storage call falls to the synthetic Int factory (KSP-1093).
        "stdlib_kotlin_concurrent_AtomicLongArray_n_n.kt",
        "stdlib_kotlin_collections_Map_iterator.kt",
        "stdlib_kotlin_ranges_IntRange_cross_contains_n.kt",
        "stdlib_kotlin_ranges_UIntRange_cross_contains_n.kt",
        "stdlib_kotlin_native_SymbolName_n_n.kt",
        "try_expression.kt",
        // Uuid.LEXICAL_ORDER is pinned DeprecationLevel.ERROR (KUU-855), so
        // the case's useLexicalOrder intentionally emits a deprecation error.
        "stdlib_kotlin_uuid_Uuid_Companion_Companion_n.kt",
        // Worker.execute rejects capturing job lambda with KSWIFTK-SEMA-0430
        "stdlib_kotlin_native_concurrent_Worker_Worker_n.kt",
        // Number.toChar / CharSequence-style toChar conversions are pinned
        // DeprecationLevel.ERROR — the fixtures intentionally call them.
        "stdlib_kotlin_Number_Number_n.kt",
        "stdlib_kotlin_n_numbers.kt",
        // @OptionalExpectation requires ExperimentalMultiplatform opt-in.
        "stdlib_kotlin_n_OptionalExpectation.kt",
        // `exception is IllegalStateException` on the final
        // IncorrectDereferenceException is always false — kotlinc rejects it
        // with the same "check for instance is always 'false'" error.
        "stdlib_kotlin_native_IncorrectDereferenceException_n_n.kt",
        // Two @file:OptIn uses: OptIn is not @Repeatable — kotlinc emits the
        // same "this annotation is not repeatable" error.
        "stdlib_kotlin_native_concurrent_n_n.kt",
        // Buffer primitive accessors require InternalIoApi opt-in.
        "stdlib_kotlinx_io_buffer_primitives.kt",
        "use_site_variance.kt",
        "variance_violation.kt",
    ]

    @Test
    func errorDiagnosticInventoryIsPinned() throws {
        let goldens = try Self.semaGoldenContents()
        let actual = Set(goldens.filter { $0.value.contains("diagnostic severity=error") }.keys)
        // No new case may join the inventory without review.
        #expect(
            actual.isSubset(of: Self.errorDiagnosticCaseBasenames),
            Comment(rawValue: "new error-diagnostic cases joined the inventory: \(actual.subtracting(Self.errorDiagnosticCaseBasenames).sorted())")
        )
        // Pinned entries must keep emitting errors — a stale entry is drift to fix.
        #expect(
            Self.errorDiagnosticCaseBasenames.isSubset(of: actual),
            Comment(rawValue: "pinned error-diagnostic cases no longer emit errors: \(Self.errorDiagnosticCaseBasenames.subtracting(actual).sorted())")
        )
    }

    /// Cases where an expression type rendered as `<error>` — the same
    /// mechanical-acceptance guard as the diagnostic inventory.
    private static let errorTypeCaseBasenames: Set<String> = [
        // KUU-1252: the rejected Unicode identifier predicate has an error type.
        "char_unicode_identifier_part.kt",
        "inner_class.kt",
        "primary_constructor_private_access.kt",
        "primary_constructor_protected_access.kt",
        "stdlib_kotlin_ranges_IntRange_cross_contains_n.kt",
        "stdlib_kotlin_ranges_UIntRange_cross_contains_n.kt",
        "use_site_variance.kt",
    ]

    @Test
    func errorTypeInventoryIsPinned() throws {
        let goldens = try Self.semaGoldenContents()
        let actual = Set(goldens.filter { $0.value.contains("<error>") }.keys)
        #expect(
            actual.isSubset(of: Self.errorTypeCaseBasenames),
            Comment(rawValue: "new `<error>`-type cases joined the inventory: \(actual.subtracting(Self.errorTypeCaseBasenames).sorted())")
        )
        #expect(
            Self.errorTypeCaseBasenames.isSubset(of: actual),
            Comment(rawValue: "pinned `<error>`-type cases no longer render `<error>`: \(Self.errorTypeCaseBasenames.subtracting(actual).sorted())")
        )
    }

    // MARK: - Flag vocabulary

    /// Every flag name the ordinary renderer can emit. The set is closed so a
    /// formatter change adding a flag (e.g. `throwingFunction`) or dropping one
    /// is a deliberate contract change, not an accident of an update pass.
    // `static` dropped out of the emitted vocabulary under `isExcludedLibrarySymbol`
    // (PR: golden-stdlib-artifact): it was only ever observed on library-owned
    // companion-object symbol lines (e.g. `kotlin.UByte.Companion`), which no
    // longer print — no case-file-local declaration in the corpus carries it.
    private static let ordinaryFlagVocabulary: Set<String> = [
        "_",
        "abstractType",
        "actualDeclaration",
        "constValue",
        "dataType",
        "expectDeclaration",
        "funInterface",
        "inlineFunction",
        "innerClass",
        "mutable",
        "openType",
        "operatorFunction",
        "overrideMember",
        "reifiedTypeParameter",
        "sealedType",
        "suspendFunction",
        "synthetic",
        "valueType",
    ]

    @Test
    func ordinaryFlagVocabularyIsPinned() throws {
        let goldens = try Self.semaGoldenContents()
        var emitted = Set<String>()
        for text in goldens.values {
            for line in text.split(separator: "\n") where line.hasPrefix("symbol fq=") {
                guard let flagsRange = line.range(of: " flags=") else { continue }
                let flags = line[flagsRange.upperBound...].prefix { $0 != " " }
                emitted.formUnion(flags.split(separator: "|").map(String.init))
            }
        }
        // The emitted vocabulary is exactly the pinned set — nothing may be
        // added (e.g. `throwingFunction`) or silently dropped.
        #expect(
            emitted.isSubset(of: Self.ordinaryFlagVocabulary),
            Comment(rawValue: "golden flag vocabulary gained entries: \(emitted.subtracting(Self.ordinaryFlagVocabulary).sorted())")
        )
        #expect(
            Self.ordinaryFlagVocabulary.isSubset(of: emitted),
            Comment(rawValue: "golden flag vocabulary silently lost entries: \(Self.ordinaryFlagVocabulary.subtracting(emitted).sorted())")
        )
    }

    /// The formatter deliberately cannot render ABI-affecting flags — they are
    /// verified by dedicated tests, not this format.
    @Test
    func abiAffectingFlagsStayOutsideOrdinaryRendering() {
        #expect(GoldenHarnessSemaFormat.renderSymbolFlags(.throwingFunction) == "_")
    }

    // MARK: - Explicitly not in the ordinary contract

    /// `throws` / `canThrow` metadata exists in the semantic model
    /// (`SymbolFlags.throwingFunction`, `FunctionSignature.canThrow`). The
    /// flag vocabulary deliberately does not render it — `@Throws` cases still
    /// render `flags=_` — and its verification belongs to ABI / bridge /
    /// runtime tests (RF-GOLDEN-005). Since RF-GOLDEN-008 the RF-GOLDEN-006
    /// public reference key is the ordinary-body spelling, so a bare `throws`
    /// atom can appear *inside `[...]` key brackets* as part of the callee's
    /// overload identity. What stays forbidden is throws metadata as a flag or
    /// named field of its own.
    @Test
    func throwingMetadataIsNotInOrdinaryContract() throws {
        let goldens = try Self.semaGoldenContents()
        let throwsCase = try #require(goldens["stdlib_kotlin_n_Throws.kt"])
        #expect(throwsCase.contains("flags=_"), Comment(rawValue: "@Throws surface unexpectedly gained flag output"))
        for (name, text) in goldens {
            #expect(
                !text.contains("throwingFunction") && !text.contains("canThrow"),
                Comment(rawValue: "\(name) now carries throws metadata in the ordinary golden")
            )
            for line in text.split(separator: "\n") {
                // A `throws` atom is legal only inside a `[...]` reference-key
                // bracket (e.g. `call=...f[kind=fun;params=;throws]`). Any
                // standalone `throws=`/` throws ` field is a contract change.
                #expect(
                    !line.contains("throws=") && !line.contains(" throws "),
                    Comment(rawValue: "\(name) carries throws metadata outside the public key: \(line)")
                )
            }
        }
    }

    /// Metadata classes the ordinary renderer does not emit. Pinning their
    /// absence documents what the dedicated stdlib golden (RF-GOLDEN-011)
    /// owns instead of a quiet extension of this format. Cases carrying a
    /// `.golden-spec` emit a dedicated `section stdlib-targets` that owns the
    /// external-origin tokens, so the check is scoped to the ordinary output
    /// above it. Since RF-GOLDEN-008 the reference keys carry
    /// `;origin=fixture`/`;origin=unknown` inside their brackets — what stays
    /// forbidden is any *external* origin token in ordinary output.
    @Test
    func notEmittedMetadataClassesStayAbsent() throws {
        let goldens = try Self.semaGoldenContents()
        let forbidden = [
            "supertype=", "underlyingType=", "declaredVariance=", "externalLinkName=",
            "origin=bundledSource", "origin=stdlibStub", "origin=sourceBackedAlias", "origin=importedLibrary",
        ]
        for (name, text) in goldens {
            let ordinary = text.components(separatedBy: "section stdlib-targets").first ?? text
            for token in forbidden {
                #expect(
                    !ordinary.contains(token),
                    Comment(rawValue: "\(name) gained \(token) in the ordinary golden")
                )
            }
        }
    }

    // MARK: - Per-kind field coverage

    /// The per-kind field table of `symbol` lines: functions keep `sig=`,
    /// properties keep `type=`, generic nominals keep `gen=`, and every line
    /// keeps `vis=` — these are the identifying fields the dedicated contract
    /// must preserve or deliberately re-home.
    @Test
    func symbolLinesKeepPerKindFields() throws {
        let goldens = try Self.semaGoldenContents()
        for (name, text) in goldens {
            for line in text.split(separator: "\n") where line.hasPrefix("symbol fq=") {
                #expect(line.contains(" vis="), Comment(rawValue: "\(name): symbol line lost visibility"))
                #expect(line.contains(" flags="), Comment(rawValue: "\(name): symbol line lost flags"))
                if line.contains("kind=function") || line.contains("kind=constructor") {
                    #expect(line.contains(" sig="), Comment(rawValue: "\(name): callable symbol line lost signature"))
                }
                if line.contains("kind=property") || line.contains("kind=local") || line.contains("kind=backingField") {
                    #expect(line.contains(" type="), Comment(rawValue: "\(name): value symbol line lost its type"))
                }
            }
        }
    }
}
#endif
