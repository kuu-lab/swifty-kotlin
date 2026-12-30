#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct LibMetadataImportIntegrationTests {
    private func loadMetadataFixture(
        path: String, moduleName: String, libDir: URL
    ) throws -> CompilationContext {
        let ctx = makeCompilationContext(
            inputs: [path],
            moduleName: moduleName,
            emit: .kirDump,
            searchPaths: [libDir.path],
            includeStdlib: true
        )
        try runToKIR(ctx)
        return ctx
    }

    @Test func testVTableOverloadSignaturesMatchAfterTypeParameterRebasing() {
        let metadataReceiver = "RLkotlinx.coroutines.CancellableContinuation<T22804>;"
        let importedReceiver = "RLkotlinx.coroutines.CancellableContinuation<T-1022804>;"
        let metadataCallback = "F3<Lkotlin.Throwable;,T22813,Lkotlin.coroutines.CoroutineContext;,U>"
        let importedCallback = "F3<Lkotlin.Throwable;,T-1022813,Lkotlin.coroutines.CoroutineContext;,U>"
        let otherCallback = "Q<F1<Lkotlin.Throwable;,U>>"
        let metadataSignature = "F2<\(metadataReceiver),T22813,\(metadataCallback),U>"
        let importedSignature = "F2<\(importedReceiver),T-1022813,\(importedCallback),U>"
        let otherOverload = "F2<\(importedReceiver),T-1022804,\(otherCallback),U>"

        #expect(
            canonicalizeMangledTypeParameterIDs(metadataSignature)
                == canonicalizeMangledTypeParameterIDs(importedSignature)
        )
        #expect(
            canonicalizeMangledTypeParameterIDs(importedSignature)
                != canonicalizeMangledTypeParameterIDs(otherOverload)
        )
    }

    @Test
    func testInlineParameterReturnModesSurviveSignatureNormalization() throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        let manifest = """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "InlineParameters", "metadata": "metadata.bin"}
        """
        let records = [
            MetadataRecord(
                kind: .function,
                mangledName: "_KK_inlineParameters",
                fqName: "test.inlineParameters",
                arity: 3,
                isInline: true,
                typeSignature: "F3<F0<Z>,F0<Z>,F0<Z>,Z>",
                valueParameterAllowsNonLocalReturn: [true, false, false],
                valueParameterNames: ["block", "crossinlineBlock", "noinlineBlock"]
            ),
            MetadataRecord(
                kind: .class, mangledName: "_KK_CompanionOwner",
                fqName: "test.CompanionOwner", companionObjectFQName: "test.CompanionOwner.Companion"
            ),
            MetadataRecord(
                kind: .object, mangledName: "_KK_CompanionOwner_Companion",
                fqName: "test.CompanionOwner.Companion"
            ),
            MetadataRecord(
                kind: .class, mangledName: "_KK_NoCompanion",
                fqName: "test.NoCompanion"
            )
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = makeCompilationContext(
                inputs: [path], searchPaths: [libDir.path], includeStdlib: false
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let function = try #require(ctx.symbol("test.inlineParameters"))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            #expect(signature.parameterTypes.count == 3)
            #expect(signature.valueParameterAllowsNonLocalReturn == [true, false, false])
            let owner = try #require(ctx.symbol("test.CompanionOwner"))
            let linkedCompanion = try #require(sema.symbols.companionObjectSymbol(for: owner))
            let companion = try #require(ctx.symbol("test.CompanionOwner.Companion"))
            #expect(linkedCompanion == companion)
            #expect(sema.symbols.symbol(companion)?.kind == .object)
            let noCompanion = try #require(ctx.symbol("test.NoCompanion"))
            #expect(sema.symbols.companionObjectSymbol(for: noCompanion) == nil)
        }
    }

    @Test func testInputOnlyTypeParameterAnnotationIsRestored() throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        let manifest = """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "InputOnly", "metadata": "metadata.bin"}
        """
        let metadata = """
        symbols=1
        function _KK_inputOnly fq=test.inputOnly schema=v1 arity=1 sig=F1<T0,Z> callTParams=T0 inputOnlyTParams=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_KK_inputOnly", fqName: "test.inputOnly", arity: 1)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "InputOnlyApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let function = try #require(ctx.symbol("test.inputOnly"))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            let parameter = try #require(signature.typeParameterSymbols.first)
            #expect(sema.symbols.annotations(for: parameter).contains {
                $0.annotationFQName == "kotlin.internal.OnlyInputTypes"
            })
        }
    }

    // MARK: - Manifest Schema Validation Tests

    @Test func testManifestMissingFormatVersionEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "moduleName": "NoVersion",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=nv.foo schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "NoVersionApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0010", in: ctx)
            let noSymbols = ctx.sema?.symbols.lookupAll(fqName: ["nv", "foo"].map(ctx.interner.intern))
                .compactMap { ctx.sema?.symbols.symbol($0) }
                .contains { symbol in symbol.flags.contains(.synthetic) }
            #expect(!(noSymbols ?? false))
        }
    }

    @Test func testManifestUnsupportedFormatVersionEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 99,
          "moduleName": "BadVersion",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=bv.bar schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "BadVersionApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0010", in: ctx)
        }
    }

    @Test func testManifestMissingModuleNameEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=nm.baz schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "nm.baz", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "NoModuleNameApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0011", in: ctx)
        }
    }

    @Test func testManifestEmptyModuleNameEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=em.qux schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "em.qux", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "EmptyModuleNameApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0011", in: ctx)
        }
    }

    @Test func testManifestUnsupportedKotlinLanguageVersionEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "BadLang",
          "kotlinLanguageVersion": "1.9.0",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=bl.fn schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "bl.fn", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "BadLangApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0012", in: ctx)
        }
    }

    @Test func testManifestIncompatibleTargetEmitsErrorAndSkipsLibrary() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "WrongTarget",
          "kotlinLanguageVersion": "2.3.10",
          "target": "fake-unknown-invalid",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=wt.fn schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "wt.fn", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "WrongTargetApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0013", in: ctx)
            let hasImported = ctx.sema?.symbols.lookupAll(fqName: ["wt", "fn"].map(ctx.interner.intern))
                .compactMap { ctx.sema?.symbols.symbol($0) }
                .contains { symbol in symbol.flags.contains(.synthetic) }
            #expect(!(hasImported ?? false))
        }
    }

    @Test func testManifestCompatibleTargetDoesNotEmitTargetError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "GoodTarget",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=gt.fn schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "gt.fn", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "GoodTargetApp", libDir: libDir)

            assertNoDiagnostic("KSWIFTK-LIB-0010", in: ctx)
            assertNoDiagnostic("KSWIFTK-LIB-0011", in: ctx)
            assertNoDiagnostic("KSWIFTK-LIB-0012", in: ctx)
            assertNoDiagnostic("KSWIFTK-LIB-0013", in: ctx)
        }
    }

    @Test func testManifestMissingMetadataFileEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "NoMeta",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "nonexistent.bin"
        }
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "NoMetaApp", libDir: libDir)

            assertHasDiagnostic("KSWIFTK-LIB-0014", in: ctx)
        }
    }

    @Test func testManifestMissingObjectFileEmitsWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "MissingObj",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "objects": ["objects/missing.o"],
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=mo.fn schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "mo.fn", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "MissingObjApp", libDir: libDir)

            let pathWarnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-LIB-0014" && $0.severity == .warning
            }
            #expect(!pathWarnings.isEmpty)
        }
    }

    @Test func testManifestMissingInlineKIRDirEmitsWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "MissingInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "nonexistent-dir"
        }
        """
        let metadata = """
        symbols=1
        function _ fq=mi.fn schema=v1 arity=0
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "_", fqName: "mi.fn", arity: 0)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "MissingInlineApp", libDir: libDir)

            let pathWarnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-LIB-0014" && $0.severity == .warning
            }
            #expect(!pathWarnings.isEmpty)
        }
    }

    @Test func testInlineKIRArtifactWithExcessiveParameterCountEmitsError() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "HugeInline",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let metadata = """
        symbols=1
        function HugeParams fq=lib.foo schema=v1 arity=0 suspend=0 inline=1
        """
        let kirbin = "version=2\nparams=2000000000\n"

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "HugeParams", fqName: "lib.foo", arity: 0, isInline: true)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        try kirbin.write(to: inlineDir.appendingPathComponent("HugeParams.kirbin"), atomically: true, encoding: .utf8)

        // The artifact is only parsed when a call site expands to it, so the
        // app must actually call `foo` — and the diagnostic lands during
        // lowering, not import.
        let appSource = """
        import lib.foo
        fun main() { foo() }
        """
        try withTemporaryFile(contents: appSource) { path in
            let ctx = try loadMetadataFixture(path: path, moduleName: "HugeInlineApp", libDir: libDir)
            try LoweringPhase().run(ctx)

            assertHasDiagnostic("KSWIFTK-LIB-0020", in: ctx)
        }
    }

    @Test func testImportedCallableAndFunctionTypeAritiesAreBounded() throws {
        // Negative and unrepresentable arities cannot be encoded as current
        // unsigned index fields. Keep the original inner-record input to the
        // raw parser, independently of the outer artifact transport.
        let raw = """
        symbols=4
        function AtLimit fq=lib.AtLimit schema=v1 arity=1024
        function HugeRecord fq=lib.HugeRecord schema=v1 arity=2000000000
        function NegativeRecord fq=lib.NegativeRecord schema=v1 arity=-1
        function OverflowRecord fq=lib.OverflowRecord schema=v1 arity=999999999999999999999999999
        """
        do {
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let phase = DataFlowSemaPhase()
            let decoded = MetadataDecoder().decode(raw)
            #expect(decoded.count == 4)
            let records = decoded.compactMap { record in
                phase.makeImportedLibraryRecord(
                    record, path: "fixture.kklib/metadata.bin", diagnostics: diagnostics,
                    interner: interner, nominalTypeParametersSignature: { _ in nil }
                )
            }
            #expect(records.count == 1)
            #expect(records.first?.arity == 1024)
            #expect(diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0024" }.count == 3)
            #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0003" })
        }

        // The representable oversized record is also rejected by the current
        // compact-index shell validator, before any consumer lookup.
        let lines = raw.split(separator: "\n").dropFirst()
        let boundedContext = try compileWithCurrentMetadata(
            [MetadataRecord(kind: .function, mangledName: "AtLimit", fqName: "lib.AtLimit", arity: 1024),
             MetadataRecord(kind: .function, mangledName: "HugeRecord", fqName: "lib.HugeRecord", arity: 2_000_000_000)],
            recordBodies: lines.prefix(2).map { Data($0.utf8) },
            moduleName: "BoundedCallableArityApp"
        )
        assertArityDiagnosticCount(1, in: boundedContext)

        // A forged body can carry an invalid arity even when its registration
        // shell is representable. Preserve the original negative and overflow
        // bytes and reject them when the current importer demands the body.
        for (name, body) in zip(["NegativeRecord", "OverflowRecord"], lines.dropFirst(2)) {
            let fqName = "lib." + name
            let context = try compileWithCurrentMetadata(
                [MetadataRecord(kind: .function, mangledName: name, fqName: fqName, arity: 0)],
                recordBodies: [Data(body.utf8)],
                moduleName: "ForgedArityApp" + name, demand: fqName
            )
            assertArityDiagnosticCount(1, in: context)
        }

        let functionContext = try compileWithCurrentMetadata(
            [MetadataRecord(kind: .function, mangledName: "HugeFunctionType", fqName: "lib.HugeFunctionType", arity: 0)],
            recordBodies: [Data("function HugeFunctionType fq=lib.HugeFunctionType schema=v1 arity=0 sig=F2000000000<I,U>".utf8)],
            moduleName: "BoundedFunctionTypeArityApp", demand: "lib.HugeFunctionType"
        )
        assertArityDiagnosticCount(1, in: functionContext)

        let contextReceiverContext = try compileWithCurrentMetadata(
            [MetadataRecord(kind: .function, mangledName: "HugeContextType", fqName: "lib.HugeContextType", arity: 0)],
            recordBodies: [Data("function HugeContextType fq=lib.HugeContextType schema=v1 arity=0 sig=F0<C2000000000<I>,I>".utf8)],
            moduleName: "BoundedContextArityApp", demand: "lib.HugeContextType"
        )
        assertArityDiagnosticCount(1, in: contextReceiverContext)
    }

    private func compileWithCurrentMetadata(
        _ records: [MetadataRecord], recordBodies: [Data], moduleName: String, demand: String? = nil
    ) throws -> CompilationContext {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"
        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "\(moduleName)",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin"
        }
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try MetadataEncoder().serializeCompactIndexedFixture(records, recordBodies: recordBodies)
            .write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        var result: CompilationContext?
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: moduleName,
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)
            if let demand {
                let symbol = try #require(ctx.symbol(demand))
                _ = try #require(ctx.sema).symbols.functionSignature(for: symbol)
            }
            result = ctx
        }
        return try #require(result)
    }

    private func assertArityDiagnosticCount(_ expectedCount: Int, in ctx: CompilationContext) {
        assertHasDiagnostic("KSWIFTK-LIB-0024", in: ctx)
        let arityDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-LIB-0024")
        #expect(arityDiagnostics.count == expectedCount)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0003" })
    }

    /// KSP-461: an unparsable instruction used to be dropped silently, leaving the
    /// following instructions reading registers that were never defined (the call
    /// site then produced garbage). The whole body must be rejected instead.
    @Test func testInlineKIRArtifactWithUnsupportedInstructionIsRejected() throws {
        let ctx = try compileWithInlineKIRBody(
            moduleName: "UnsupportedInline",
            body: """
            beginBlock
            totallyUnknownOpcode result=1
            returnValue value=1
            """
        )
        assertHasDiagnostic("KSWIFTK-LIB-0023", in: ctx)
    }

    /// KSP-461: `virtualCall` is emitted into inline KIR artifacts (any inline
    /// stdlib function that dispatches through an interface, e.g. a `Comparator`
    /// parameter), so the importer has to understand it.
    @Test func testInlineKIRArtifactWithVirtualCallIsImported() throws {
        let ctx = try compileWithInlineKIRBody(
            moduleName: "VirtualCallInline",
            body: """
            beginBlock
            virtualCall symbol=_ calleeB64=\(base64("compare")) receiver=1 args=[2,3] result=4 canThrow=1 thrownResult=_ dispatch=itableDynamic:12345:0
            virtualCall symbol=_ calleeB64=\(base64("size")) receiver=1 args=[] result=5 canThrow=0 thrownResult=_ dispatch=itable:0:1
            virtualCall symbol=_ calleeB64=\(base64("hashCode")) receiver=1 args=[] result=6 canThrow=0 thrownResult=_ dispatch=vtable:2
            returnValue value=4
            """
        )
        assertNoDiagnostic("KSWIFTK-LIB-0023", in: ctx)
    }

    @Test func testInlineKIRSymlinkOutsideLibraryIsRejected() throws {
        let outsideKIR = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kirbin")
        try "version=2\nparams=0\nsuspend=false\nbody:\nreturnValue value=_\n"
            .write(to: outsideKIR, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outsideKIR) }

        let ctx = try compileWithInlineKIRBody(
            moduleName: "ExternalInline",
            body: "returnValue value=_",
            externalKIRURL: outsideKIR
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0019" && $0.severity == .error && $0.message == "Inline KIR path for 'InlineBody' escapes inline directory" })
    }

    private func base64(_ value: String) -> String {
        Data(value.utf8).base64EncodedString()
    }

    /// Builds a one-function library whose inline KIR artifact contains `body`,
    /// then compiles a trivial program against it.
    private func compileWithInlineKIRBody(
        moduleName: String,
        body: String,
        externalKIRURL: URL? = nil
    ) throws -> CompilationContext {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        let inlineDir = libDir.appendingPathComponent("inline-kir")
        try fm.createDirectory(at: inlineDir, withIntermediateDirectories: true)
        let t = defaultTargetTriple()
        let targetStr = "\(t.arch)-\(t.vendor)-\(t.os)"

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "\(moduleName)",
          "kotlinLanguageVersion": "2.3.10",
          "target": "\(targetStr)",
          "metadata": "metadata.bin",
          "inlineKIRDir": "inline-kir"
        }
        """
        let metadata = """
        symbols=1
        function InlineBody fq=lib.foo schema=v1 arity=0 suspend=0 inline=1
        """
        let kirbin = """
        version=2
        params=0
        suspend=false
        body:
        \(body)
        """

        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(kind: .function, mangledName: "InlineBody", fqName: "lib.foo", arity: 0, isInline: true)
        try MetadataEncoder().serializeCompactIndexedFixture(
            [record], recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        let inlineKIRURL = inlineDir.appendingPathComponent("InlineBody.kirbin")
        if let externalKIRURL {
            try fm.createSymbolicLink(at: inlineKIRURL, withDestinationURL: externalKIRURL)
        } else {
            try kirbin.write(to: inlineKIRURL, atomically: true, encoding: .utf8)
        }

        // Deferred import only reads the artifact when `foo` is expanded,
        // so the app calls it and the parse diagnostics land in lowering.
        let appSource = """
        import lib.foo
        fun main() { foo() }
        """
        var result: CompilationContext!
        try withTemporaryFile(contents: appSource) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: moduleName + "App",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            result = ctx
        }
        return result
    }

    @Test
    func testClassAndFactoryAcrossLibrariesKeepDistinctKinds() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        func library(_ module: String, records: [MetadataRecord]) throws -> String {
            let path = directory.appendingPathComponent(module).appendingPathExtension("kklib")
            try fm.createDirectory(at: path, withIntermediateDirectories: true)
            try "{\"formatVersion\":2,\"sourceVarargStorageABI\":\"array-v1\",\"moduleName\":\"\(module)\",\"metadata\":\"metadata.bin\"}"
                .write(to: path.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            let encoder = MetadataEncoder()
            let metadata = encoder.serializeCompactIndexed(records)
            try metadata.write(to: path.appendingPathComponent("metadata.bin"), options: .atomic)
            return path.path
        }

        let classLibrary = try library("ClassLib", records: [
            MetadataRecord(kind: .class, mangledName: "_Foo", fqName: "dup.Foo"),
            MetadataRecord(kind: .constructor, mangledName: "_Foo_init", fqName: "dup.Foo.<init>",
                           arity: 1, typeSignature: "F1<I,Ldup.Foo;>"),
            MetadataRecord(kind: .class, mangledName: "_Other", fqName: "dup.Other"),
            MetadataRecord(kind: .function, mangledName: "_extension", fqName: "dup.extension",
                           arity: 0, receiverOwnerFQName: "dup.Foo", typeSignature: "F0<RLdup.Foo;,I>"),
            MetadataRecord(kind: .function, mangledName: "_member_extension", fqName: "dup.Foo.memberExtension",
                           arity: 0, isMemberExtension: true, receiverOwnerFQName: "dup.Other",
                           typeSignature: "F0<RLdup.Other;,I>"),
        ])
        let factoryLibrary = try library("FactoryLib", records: [
            MetadataRecord(kind: .function, mangledName: "_Foo_factory", fqName: "dup.Foo",
                           arity: 0, typeSignature: "F0<I>"),
        ])
        for paths in [[classLibrary, factoryLibrary], [factoryLibrary, classLibrary]] {
            try withTemporaryFile(contents: "fun constructor(): dup.Foo = dup.Foo(3)\nfun factory(): Int = dup.Foo()") { path in
                let ctx = makeCompilationContext(inputs: [path], searchPaths: paths, includeStdlib: false)
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0031" })
                let sema = try #require(ctx.sema)
                let candidates = sema.symbols.lookupAll(fqName: ["dup", "Foo"].map(ctx.interner.intern))
                let kinds = candidates.compactMap { sema.symbols.symbol($0)?.kind }
                #expect(kinds.contains(.class))
                #expect(kinds.contains(.function))
                let owner = try #require(candidates.first { sema.symbols.symbol($0)?.kind == .class })
                let other = try #require(ctx.symbol("dup.Other"))
                let extensionSymbol = try #require(ctx.symbol("dup.extension"))
                let memberExtension = try #require(ctx.symbol("dup.Foo.memberExtension"))
                #expect(sema.symbols.parentSymbol(for: extensionSymbol) == owner)
                #expect(sema.symbols.parentSymbol(for: memberExtension) == owner)
                #expect(sema.symbols.parentSymbol(for: memberExtension) != other)
            }
        }
    }

    // KUU-1213: two libraries exporting the same class FQName used to trap
    // building the per-symbol binding map (duplicate SymbolID → SIGILL).
    // The first library on the search path now wins and the shadowed
    // duplicate reports KSWIFTK-LIB-0031 instead of crashing. The losing
    // class's members shadow with it — a loser-only member resolving onto
    // the winner's layout would compile and then crash at runtime.
    @Test
    func testDuplicateClassAcrossLibrariesFirstWinsWithWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: baseDir) }

        func writeLibrary(_ moduleName: String, extraMember: Bool = false) throws -> URL {
            let libDir = baseDir.appendingPathComponent(moduleName).appendingPathExtension("kklib")
            try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
            try """
            {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "\(moduleName)", "metadata": "metadata.bin"}
            """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            var records = [
                MetadataRecord(
                    kind: .class,
                    mangledName: "_KK_\(moduleName)_Owner",
                    fqName: "dup.Owner"
                ),
                MetadataRecord(
                    kind: .property,
                    mangledName: "_KK_\(moduleName)_Owner_value",
                    fqName: "dup.Owner.value",
                    typeSignature: "I"
                ),
                MetadataRecord(
                    kind: .class,
                    mangledName: "_KK_\(moduleName)_Nested",
                    fqName: "dup.Owner.Nested"
                ),
                MetadataRecord(
                    kind: .property,
                    mangledName: "_KK_\(moduleName)_Nested_value",
                    fqName: "dup.Owner.Nested.value",
                    typeSignature: "I"
                ),
            ]
            if extraMember {
                records.append(
                    MetadataRecord(
                        kind: .property,
                        mangledName: "_KK_\(moduleName)_Owner_extra",
                        fqName: "dup.Owner.extra",
                        typeSignature: "I"
                    )
                )
                records.append(
                    MetadataRecord(
                        kind: .property,
                        mangledName: "_KK_\(moduleName)_Nested_extra",
                        fqName: "dup.Owner.Nested.extra",
                        typeSignature: "I"
                    )
                )
            }
            let encoder = MetadataEncoder()
            let metadata = encoder.serializeCompactIndexed(records)
            try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
            return libDir
        }

        let firstModule = "DuplicateA"
        let secondModule = "DuplicateB"
        let libA = try writeLibrary(firstModule)
        let libB = try writeLibrary(secondModule, extraMember: true)

        func assertWinningOwner(searchPaths: [String], expectedModule: String, winnerHasExtra: Bool) throws {
            try withTemporaryFile(contents: "fun main() = 0") { path in
                let ctx = makeCompilationContext(
                    inputs: [path],
                    searchPaths: searchPaths,
                    includeStdlib: false
                )
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                let sema = try #require(ctx.sema)
                // The current compact index reports shadowing on the owner lookup.
                let owner = try #require(ctx.symbol("dup.Owner"))
                assertHasDiagnostic("KSWIFTK-LIB-0031", in: ctx)
                #expect(sema.symbols.moduleFQN(for: owner) == ctx.interner.intern(expectedModule))
                // Both libraries declare `dup.Owner.value`: exactly one
                // symbol survives. The losing library's extra member is
                // hidden with its owner instead of resolving onto the
                // winner's layout.
                #expect(sema.symbols.lookupAll(
                    fqName: ["dup", "Owner", "value"].map(ctx.interner.intern)
                ).count == 1)
                let extraSymbols = sema.symbols.lookupAll(
                    fqName: ["dup", "Owner", "extra"].map(ctx.interner.intern)
                )
                #expect(extraSymbols.isEmpty != winnerHasExtra)
                for symbol in extraSymbols {
                    #expect(sema.symbols.moduleFQN(for: symbol) == ctx.interner.intern(expectedModule))
                }

                let nested = try #require(ctx.symbol("dup.Owner.Nested"))
                #expect(sema.symbols.moduleFQN(for: nested) == ctx.interner.intern(expectedModule))
                #expect(sema.symbols.lookupAll(
                    fqName: ["dup", "Owner", "Nested", "value"].map(ctx.interner.intern)
                ).count == 1)
                let nestedExtra = sema.symbols.lookupAll(
                    fqName: ["dup", "Owner", "Nested", "extra"].map(ctx.interner.intern)
                )
                #expect(nestedExtra.isEmpty != winnerHasExtra)
                for symbol in nestedExtra {
                    #expect(sema.symbols.moduleFQN(for: symbol) == ctx.interner.intern(expectedModule))
                }
            }
        }

        try assertWinningOwner(searchPaths: [libA.path, libB.path], expectedModule: firstModule, winnerHasExtra: false)
        try assertWinningOwner(searchPaths: [libB.path, libA.path], expectedModule: secondModule, winnerHasExtra: true)
    }

    @Test
    func testSourceDeclarationShadowsImportedLibraryWithSameFQName() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let library = directory.appendingPathComponent("Dependency.kklib")
        try fm.createDirectory(at: library, withIntermediateDirectories: true)
        try """
        {"formatVersion":2, "sourceVarargStorageABI": "array-v1","moduleName":"Dependency","metadata":"metadata.bin"}
        """.write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .class, mangledName: "_Dependency_Foo", fqName: "dup.Foo"),
            MetadataRecord(
                kind: .constructor,
                mangledName: "_Dependency_Foo_init",
                fqName: "dup.Foo.<init>",
                arity: 1,
                typeSignature: "F1<I,Ldup.Foo;>"
            ),
            MetadataRecord(
                kind: .property,
                mangledName: "_Dependency_Foo_value",
                fqName: "dup.Foo.value",
                typeSignature: "I"
            ),
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try metadata.write(to: library.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: """
        package dup
        public data class Foo(val value: Int)
        public class CompatibilityProbe
        """) { sourcePath in
            try withTemporaryFile(contents: """
            package elsewhere
            public class Foo
            """) { otherPackagePath in
                let ctx = makeCompilationContext(
                    inputs: [sourcePath, otherPackagePath],
                    moduleName: "SourceOverride",
                    searchPaths: [library.path],
                    includeStdlib: false
                )
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })

                let sema = try #require(ctx.sema)
                let classFQName = ["dup", "Foo"].map(ctx.interner.intern)
                let classCandidates = sema.symbols.lookupAll(fqName: classFQName).filter {
                    sema.symbols.symbol($0)?.kind == .class
                }
                let sourceClass = try #require(sema.symbols.lookup(fqName: classFQName))
                let importedClass = try #require(classCandidates.first {
                    guard let symbol = sema.symbols.symbol($0) else { return false }
                    return symbol.flags.contains(.importedLibrary)
                })
                #expect(classCandidates.count == 2)
                #expect(sema.symbols.moduleFQN(for: sourceClass) == ctx.interner.intern("SourceOverride"))
                #expect(sema.symbols.moduleFQN(for: importedClass) == ctx.interner.intern("Dependency"))
                #expect(sema.symbols.sourceFileID(for: sourceClass) != nil)

                let propertyFQName = ["dup", "Foo", "value"].map(ctx.interner.intern)
                let sourceProperty = try #require(sema.symbols.lookup(fqName: propertyFQName))
                #expect(sema.symbols.parentSymbol(for: sourceProperty) == sourceClass)
                #expect(sema.symbols.lookupAll(fqName: propertyFQName).count == 2)
            }
        }
    }

    @Test func testSourceCoroutineNameShadowsBundledStdlibArtifact() throws {
        TestStdlibCache.shared.prepare()
        let stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(
            from: """
        package kotlinx.coroutines
        public data class CoroutineName(val name: String)
        """,
            moduleName: "CoroutineNameSourceOverride",
            includeStdlib: false,
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineName"].map(ctx.interner.intern)
        let classCandidates = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.symbol($0)?.kind == .class
        }
        let candidateDetails = classCandidates.compactMap { id -> String? in
            guard let symbol = sema.symbols.symbol(id) else { return nil }
            let module = sema.symbols.moduleFQN(for: id).map(ctx.interner.resolve) ?? "<none>"
            let file = sema.symbols.sourceFileID(for: id).map { String($0.rawValue) } ?? "<none>"
            return "id=\(id.rawValue) flags=\(symbol.flags.rawValue) module=\(module) file=\(file)"
        }
        #expect(!ctx.diagnostics.hasError, "diagnostics=\(ctx.diagnostics.diagnostics); candidates=\(candidateDetails)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
        let sourceClass = try #require(sema.symbols.lookup(fqName: fqName))
        #expect(classCandidates.contains(sourceClass))
        #expect(sema.symbols.moduleFQN(for: sourceClass) == ctx.interner.intern("CoroutineNameSourceOverride"))
    }

    // KUU-4265: a source `fun interface` shadowing an imported nominal at the
    // same FQ name used to make `normalizeImportedOwnerTypeParameters` resolve
    // the owner through the shadowed FQ name, rewriting the imported member
    // signature's owner type parameters to the *source* declaration's symbols
    // while `typeParameterSymbols` kept the imported ones. SAM conversion of
    // `collect { value -> ... }` then left the lambda parameter as the
    // unsubstituted `T`, failing with KSWIFTK-SEMA-0002 against
    // kotlinx-coroutines' `FlowCollector`.
    @Test func testSourceFlowCollectorShadowKeepsImportedSamSignatureConsistent() throws {
        TestStdlibCache.shared.prepare()
        let stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(
            from: """
        package kotlinx.coroutines.flow
        public fun interface FlowCollector<in T> {
            public suspend fun emit(value: T)
        }
        public suspend fun Flow<Int>.probe(destination: MutableCollection<Int>): MutableCollection<Int> {
            collect { value ->
                destination.add(value)
            }
            return destination
        }
        """,
            moduleName: "FlowCollectorSourceOverride",
            includeStdlib: false,
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4265: kotlinx-coroutines declares its own `Flow` interface with a
    // `collect(collector: FlowCollector<T>)` member, shadowing the bundled
    // stdlib nominal that only carries `collect` extensions. The SAM-call
    // interception used to resolve `collect { ... }` against scope candidates
    // alone, so the bundled `Flow<T>.collect(FlowCollector<T>)` extension won
    // over the source member and its receiver constraint failed with
    // KSWIFTK-TYPE-0001 / KSWIFTK-SEMA-0002. Members on the implicit receiver
    // must take precedence, matching `this.collect { ... }`.
    @Test func testSourceFlowMemberCollectWinsOverBundledSamExtension() throws {
        TestStdlibCache.shared.prepare()
        let stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(
            from: """
        package kotlinx.coroutines.flow
        public fun interface FlowCollector<in T> {
            public suspend fun emit(value: T)
        }
        public interface Flow<out T> {
            public suspend fun collect(collector: FlowCollector<T>)
        }
        public suspend fun <T, C : MutableCollection<in T>> Flow<T>.toCollection(destination: C): C {
            collect { value ->
                destination.add(value)
            }
            return destination
        }
        """,
            moduleName: "FlowMemberSourceOverride",
            includeStdlib: false,
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func sameModuleDuplicateClassStillReportsSema0001() throws {
        try withTemporaryFile(contents: "package dup\npublic class Foo") { firstPath in
            try withTemporaryFile(contents: "package dup\npublic class Foo") { secondPath in
                let ctx = makeCompilationContext(
                    inputs: [firstPath, secondPath],
                    includeStdlib: false
                )
                try runSema(ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0001", in: ctx)
            }
        }
    }
}
#endif
