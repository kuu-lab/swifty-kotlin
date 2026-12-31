#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct DeclarationGraphBuilderTests {
    @Test
    func identifiersUseSliceRelativeOffsetsAndDecodeMalformedBytes() {
        let prefixed = Data("skip:42alpha `two words` 名 `` tail".utf8)
        let slice = prefixed.dropFirst(5)
        #expect(LeanParser.declarationIdentifiers(in: slice) == Set(["alpha", "two words", "名", "", "tail"]))
        #expect(LeanParser.declarationIdentifiers(in: Data()) == Set<String>())
        #expect(LeanParser.declarationIdentifiers(in: Data([0xFF, 0x78, 0x2E, 0xFF, 0x78])) == Set(["\u{FFFD}x"]))
        #expect(LeanParser.declarationIdentifiers(in: Data("`unclosed\nnext".utf8)) == Set(["unclosed", "next"]))
    }

    private func graph(_ source: String, padding: Int = 0) throws -> DeclarationDependencyGraph {
        let dir = NSTemporaryDirectory() + "kswk-decl-fixed"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = dir + "/a.kt"
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try LoadSourcesPhase().run(ctx)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        let ast = try #require(ctx.ast)
        guard padding != 0 else { return DeclarationGraphBuilder.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner) }
        let graphSources = SourceManager()
        #expect(graphSources.addFile(path: path, contents: Data((String(repeating: "p", count: padding) + source).utf8).dropFirst(padding)) == ast.files.first?.fileID)
        return DeclarationGraphBuilder.build(ast: ast, sourceManager: graphSources, interner: ctx.interner)
    }

    private func invalidatedNames(_ old: String, _ new: String) throws -> Set<String> {
        let newGraph = try graph(new)
        let ids = newGraph.invalidated(since: try graph(old))
        return Set(ids.map { $0.components(separatedBy: "::").last ?? "" })
    }

    private let base = """
    package p
    fun helper(x: Int): Int { return x + 1 }
    fun user(): Int { return helper(2) }
    fun other(): Int { return 7 }
    """

    @Test(arguments: [0, 64])
    func wholeAndSplitDeclarationHashesRemainExact(padding: Int) throws {
        let source = """
        package verify

        class C0(val x: Int) { fun value(): Int = x + 0 }
        fun f0(x: Int): Int { return x + 0 }
        val p0: Int = 0
        typealias A0 = C0
        """ + "\n"
        let result = try graph(source, padding: padding)
        let expected = [
            ("verify.A0#0", "6d81382f540c2251d617ac0d70076284eea55ff28b07c8f85e2f7bcea5980071", "6d81382f540c2251d617ac0d70076284eea55ff28b07c8f85e2f7bcea5980071"),
            ("verify.C0#0", "474030127a46490a60d783230cf34766be4db0309bc5a317d194337ce385e3e5", "474030127a46490a60d783230cf34766be4db0309bc5a317d194337ce385e3e5"),
            ("verify.f0#0", "960e1747e862552bd0106c5c59dbead68bc0f1c47394a54baf534cd8addec9fe", "21dd71565eff4d016c68e947cc7618cc904d16e8e359c8f192577ab70c8b27f4"),
            ("verify.p0#0", "4936b2f576abf67e67b3ee22f046d5f3dd1f3ffdd9e10dd3a30df6bf3ff6f14c", "4936b2f576abf67e67b3ee22f046d5f3dd1f3ffdd9e10dd3a30df6bf3ff6f14c"),
        ]
        #expect(result.units.count == expected.count)
        for (suffix, signatureHash, bodyHash) in expected {
            let unit = try #require(result.units.values.first { $0.id.hasSuffix(suffix) })
            #expect(unit.signatureHash == signatureHash)
            #expect(unit.bodyHash == bodyHash)
        }
    }

    @Test
    func identicalSourcesInvalidateNothing() throws {
        #expect(try invalidatedNames(base, base).isEmpty)
    }

    @Test
    func bodyEditInvalidatesOnlyThatFunction() throws {
        let edited = base.replacingOccurrences(of: "return x + 1", with: "return x + 2")
        #expect(try invalidatedNames(base, edited) == ["p.helper#0"])
    }

    @Test
    func signatureEditInvalidatesCallersButNotUnrelatedFunctions() throws {
        let edited = base.replacingOccurrences(of: "fun helper(x: Int): Int", with: "fun helper(x: Long): Int")
        #expect(try invalidatedNames(base, edited) == ["p.helper#0", "p.user#0"])
    }

    @Test
    func inferredReturnTypeBodyEditCountsAsSignatureChange() throws {
        let old = "package p\nfun f() = 1\nfun g(): Int { return f() }\nfun h(): Int { return 3 }\n"
        let new = old.replacingOccurrences(of: "fun f() = 1", with: "fun f() = \"s\"")
        #expect(try invalidatedNames(old, new) == ["p.f#0", "p.g#0"])
    }

    @Test
    func inlineBodyEditInvalidatesCallers() throws {
        let old = "package p\ninline fun f(): Int { return 1 }\nfun g(): Int { return f() }\nfun h(): Int { return 3 }\n"
        let new = old.replacingOccurrences(of: "return 1", with: "return 2")
        #expect(try invalidatedNames(old, new) == ["p.f#0", "p.g#0"])
    }

    @Test
    func operatorConventionDeclarationInvalidatesUnitsThatNeverSpellItsName() throws {
        let old = """
        package p
        class V(val x: Int)
        operator fun V.plus(o: V): V { return V(x + o.x) }
        fun use(a: V, b: V): V { return a + b }
        """
        let new = old.replacingOccurrences(of: "operator fun V.plus(o: V): V", with: "operator fun V.plus(o: V): V?")
        let names = try invalidatedNames(old, new)
        #expect(names.contains("p.plus#0"))
        #expect(names.contains("p.use#0"))
    }

    @Test
    func referenceEdgesKeepOverloadsDropSelfAndIgnoreUnknownNames() throws {
        let source = """
        package p
        class V(val x: Int)
        fun same(x: Int): Int { return same(x) }
        fun same(): Int { return 1 }
        operator fun V.plus(o: V): V { return V(x + o.x) }
        fun use(): Int { return missing }
        """
        let graph = try graph(source)
        func unit(_ suffix: String) throws -> DeclarationUnit {
            try #require(graph.units.values.first { $0.id.hasSuffix(suffix) })
        }

        let recursive = try unit("p.same#0")
        let overload = try unit("p.same#1")
        let plus = try unit("p.plus#0")
        let use = try unit("p.use#0")

        #expect(recursive.references.contains(overload.id))
        #expect(!recursive.references.contains(recursive.id))
        #expect(overload.references.contains(recursive.id))
        #expect(!overload.references.contains(overload.id))
        #expect(use.references.contains(plus.id))
        #expect(!use.references.contains(recursive.id))
        #expect(!use.references.contains(overload.id))

        let drafts = [
            LeanDeclarationGraphDraft(id: "id0", name: "e\u{301}", identifiers: ["é"]),
            LeanDeclarationGraphDraft(id: "é", name: "é", identifiers: ["é"]),
            LeanDeclarationGraphDraft(id: "conv", name: "plus", identifiers: []),
        ]
        let rows = try #require(buildDeclarationReferenceEdgesWithLean(declarations: drafts, conventionNames: ["plus"]))
        #expect(rows == [Set(["é", "conv"]), Set(["id0", "conv"]), Set<String>()])
        let spelling = try #require(rows.first?.first { $0 == "é" })
        #expect(Array(spelling.utf8) == Array("e\u{301}".utf8))
    }

    @Test
    func addingAnOverloadDoesNotChangeUnrelatedBodiesHashes() throws {
        let added = base + "\nfun brandNew(): Int { return 0 }\n"
        #expect(try invalidatedNames(base, added) == ["p.brandNew#0"])
    }
}

extension DeclarationGraphBuilderTests {
    @Test
    func identifierScanUsesByteClassification() {
        let data = Data("23foo007 Foo_9 _7 aé2 🙂4 ×9 foo007".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["foo007", "Foo_9", "_7", "aé2", "🙂4", "×9"])
    }

    @Test
    func identifierScanRetainsEmptyAndQuotedBodies() {
        let data = Data("`` `two words` `9-x\ry` `inner-NAME`tail".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["", "two words", "9-x\ry", "inner-NAME", "tail"])
    }

    @Test
    func identifierScanResumesAfterUnclosedBacktick() {
        let data = Data("`one two\n`closed phrase` `three\r\nfour `five-six".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["one", "two", "closed phrase", "three", "four", "five", "six"])
    }

    @Test
    func identifierScanRepairsUTF8WithinEachSpan() {
        let data = Data([0xFF, 0x31, 0x20, 0xE2, 0x82, 0x20, 0x60, 0x61, 0x80, 0x00, 0x60, 0x20, 0xA1])
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["�1", "�", "a�\0"])
    }

    @Test
    func identifierScanHonorsNonzeroSliceBounds() {
        let bytes = Data("outsidepre `left right` tailoutside".utf8)
        let slice = bytes[7 ..< (bytes.count - 7)]
        #expect(slice.startIndex == 7)
        #expect(DeclarationGraphBuilder.identifiers(in: slice) == ["pre", "left right", "tail"])
        #expect(DeclarationGraphBuilder.identifiers(in: bytes[7 ..< 7]).isEmpty)
        #expect(DeclarationGraphBuilder.identifiers(in: Data("123 = \r\n".utf8)).isEmpty)
    }
}
#endif

#if canImport(Testing)
extension DriverIncrementalTests {
    @Test(arguments: ["fun helper(): Int", "inline fun helper(): Int", "fun helper()"])
    func declarationBodyEditUpdatesIncrementalGraph(functionHeader: String) throws {
        try withTemporaryFiles(contents: [
            "\(functionHeader) = 1",
            "fun caller(): Int = helper()",
            "fun unrelated(): Int = 7",
        ]) { paths in
            let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: scratch) }
            let cachePath = scratch.appendingPathComponent("cache").path
            let options = CompilerOptions(
                moduleName: "Test", inputs: paths, outputPath: scratch.appendingPathComponent("output").path,
                emit: .kirDump, target: defaultTargetTriple(), frontendFlags: ["incremental-stats"],
                includeStdlib: false, incrementalCachePath: cachePath
            )

            func compileAndLoadGraph() throws -> DeclarationDependencyGraph {
                let result = CompilerDriver().runForTesting(options: options)
                try #require(result.exitCode == 0, "Diagnostics: \(result.diagnostics.map(\.message))")
                let cache = IncrementalCompilationCache(cachePath: cachePath)
                cache.loadPreviousState()
                return try #require(cache.dependencyGraph?.declarationGraph)
            }

            let original = try compileAndLoadGraph()
            try "\(functionHeader) = 200".write(toFile: paths[0], atomically: true, encoding: .utf8)
            let edited = try compileAndLoadGraph()

            let helper = try #require(edited.units.values.first { $0.id.hasSuffix("::helper#0") })
            let originalHelper = try #require(original.units[helper.id])
            let caller = try #require(edited.units.values.first { $0.id.hasSuffix("::caller#0") })
            let affectsCaller = functionHeader != "fun helper(): Int"
            let expectedInvalidations: Set<String> = affectsCaller ? [helper.id, caller.id] : [helper.id]
            #expect(caller.references.contains(helper.id))
            #expect(helper.bodyHash != originalHelper.bodyHash)
            #expect((helper.signatureHash != originalHelper.signatureHash) == affectsCaller)
            #expect(edited.invalidated(since: original) == expectedInvalidations)
        }
    }
}
#endif

#if canImport(Testing)
@Suite
struct FileFingerprintTests {

    // MARK: - Compute from file contents

    @Test
    func testComputeFromContentsProducesConsistentHash() {
        let data = Data("fun main() {}".utf8)
        let fp1 = FileFingerprint.compute(for: "/fake/path.kt", contents: data)
        let fp2 = FileFingerprint.compute(for: "/fake/path.kt", contents: data)
        #expect(fp1.contentHash == fp2.contentHash)
        #expect(fp1.path == "/fake/path.kt")
    }

    @Test
    func testComputeFromContentsDifferentContentsDifferentHash() {
        let data1 = Data("fun main() {}".utf8)
        let data2 = Data("fun main() { println() }".utf8)
        let fp1 = FileFingerprint.compute(for: "/a.kt", contents: data1)
        let fp2 = FileFingerprint.compute(for: "/a.kt", contents: data2)
        #expect(fp1.contentHash != fp2.contentHash)
    }

    @Test
    func testComputeFromContentsEmptyData() {
        let data = Data()
        let fp = FileFingerprint.compute(for: "/empty.kt", contents: data)
        // SHA-256 of empty input is a well-known constant
        #expect(fp.contentHash == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    // MARK: - Compute from file path

    @Test
    func testComputeFromPathReturnsNilForNonExistentFile() {
        let fp = FileFingerprint.compute(for: "/nonexistent/path/that/does/not/exist.kt")
        #expect(fp == nil)
    }

    @Test
    func testComputeFromPathReturnsValidFingerprintForExistingFile() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt")
        try "hello world".write(to: tempURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let fp = FileFingerprint.compute(for: tempURL.path)
        #expect(fp != nil)
        #expect(fp?.path == tempURL.path)
        #expect(fp?.contentHash.isEmpty == false)
        #expect(try #require(fp?.mtimeNanos) > 0)
    }

    // MARK: - contentChanged

    @Test
    func testContentChangedReturnsTrueForDifferentHashes() {
        let fp1 = FileFingerprint(path: "/a.kt", contentHash: "aaa", mtimeNanos: 100)
        let fp2 = FileFingerprint(path: "/a.kt", contentHash: "bbb", mtimeNanos: 100)
        #expect(fp1.contentChanged(from: fp2))
    }

    @Test
    func testContentChangedReturnsFalseForSameHash() {
        let fp1 = FileFingerprint(path: "/a.kt", contentHash: "same", mtimeNanos: 100)
        let fp2 = FileFingerprint(path: "/a.kt", contentHash: "same", mtimeNanos: 200)
        #expect(!(fp1.contentChanged(from: fp2)))
    }

    // MARK: - Codable round-trip

    @Test
    func testCodableRoundTrip() throws {
        let fp = FileFingerprint(path: "/test.kt", contentHash: "deadbeef", mtimeNanos: 42)
        let encoder = JSONEncoder()
        let data = try encoder.encode(fp)
        let decoder = JSONDecoder()
        let restored = try decoder.decode(FileFingerprint.self, from: data)
        #expect(fp == restored)
    }

    // MARK: - SHA-256 correctness

    @Test
    func testSHA256KnownVector() {
        // "abc" -> ba7816bf 8f01cfea 414140de 5dae2223 b00361a3 96177a9c b410ff61 f20015ad
        let data = Data("abc".utf8)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test
    func testSHA256MultiBlockVector() {
        // 56-byte NIST vector: padding spills into a second block, exercising
        // the tail path of the in-place buffer hasher.
        let data = Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    @Test
    func testSHA256MillionAVector() {
        // 1_000_000 'a' — many full blocks plus a non-empty tail block.
        let data = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    @Test
    func testSHA256BlockAlignedInput() {
        // Exactly 64 bytes — no tail bytes at all; the padding block is all
        // zeros after the 0x80 marker.
        let data = Data(repeating: UInt8(ascii: "b"), count: 64)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "a0fab1377f49a759b57f63318262ebe89fabfc990e8e93ceac2984561482b9d4")
    }
}

@Suite
struct IncrementalEnvironmentFingerprintTests {

    private let tempDir = FileManager.default.temporaryDirectory.path
        + "/kswiftk-envfp-\(UUID().uuidString)"

    private func makeOptions(
        searchPaths: [String] = [],
        libraryPaths: [String] = [],
        linkLibraries: [String] = []
    ) -> CompilerOptions {
        CompilerOptions(
            moduleName: "T", inputs: [tempDir + "/main.kt"],
            outputPath: tempDir + "/out", emit: .kirDump,
            searchPaths: searchPaths, libraryPaths: libraryPaths,
            linkLibraries: linkLibraries,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
    }

    // MARK: - file signature

    @Test
    func testSignatureNilForMissingFile() {
        #expect(IncrementalEnvironmentFingerprint.signature(of: tempDir + "/missing") == nil)
    }

    @Test
    func testSignatureChangesWithFileContents() throws {
        let path = tempDir + "/libthing.a"
        try FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("v1".utf8).write(to: URL(fileURLWithPath: path))
        let first = try #require(IncrementalEnvironmentFingerprint.signature(of: path))
        // Size is part of the signature, so a rewrite changes it.
        try Data("v1-v1".utf8).write(to: URL(fileURLWithPath: path))
        let second = try #require(IncrementalEnvironmentFingerprint.signature(of: path))
        #expect(first != second)
    }

    // MARK: - environment sensitivity

    @Test
    func testFingerprintDeterministicForSameInputs() {
        let options = makeOptions()
        let environment = ["PATH": "/usr/bin:/bin", "HOME": "/home/test"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first == second)
    }

    @Test
    func testEnvironmentVariableChangeAltersFingerprint() {
        let options = makeOptions()
        let base = ["PATH": "/usr/bin:/bin"]
        let changed = ["PATH": "/usr/bin:/bin", "KSWIFTK_EXTRA": "1"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: base
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: changed
        )
        #expect(first != second)
        #expect(second.contains { $0 == "env:KSWIFTK_EXTRA=1" })
    }

    // MARK: - link library inputs

    @Test
    func testLinkLibraryResolutionAltersFingerprint() throws {
        let libDir = tempDir + "/libs"
        try FileManager.default.createDirectory(atPath: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("lib".utf8).write(to: URL(fileURLWithPath: libDir + "/libfoo.a"))

        let environment = ["PATH": "/usr/bin:/bin"]
        let withoutLib = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(libraryPaths: [libDir], linkLibraries: ["foo"]),
            environment: environment
        )
        #expect(withoutLib.contains { $0.hasPrefix("lib:foo=") })

        // Replacing the library bytes changes the signature part.
        try Data("lib-lib".utf8).write(to: URL(fileURLWithPath: libDir + "/libfoo.a"))
        let relinked = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(libraryPaths: [libDir], linkLibraries: ["foo"]),
            environment: environment
        )
        #expect(withoutLib != relinked)
    }

    // MARK: - .kklib inputs

    @Test
    func testKklibManifestAndObjectsAlterFingerprint() throws {
        let searchDir = tempDir + "/search"
        let kklib = searchDir + "/Dep.kklib"
        try FileManager.default.createDirectory(atPath: kklib, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("obj".utf8).write(to: URL(fileURLWithPath: kklib + "/dep.o"))
        try Data("metadata".utf8).write(to: URL(fileURLWithPath: kklib + "/metadata.bin"))
        try #"{"objects":["dep.o"]}"#.write(
            toFile: kklib + "/manifest.json", atomically: true, encoding: .utf8
        )

        let environment = ["PATH": "/usr/bin:/bin"]
        let options = makeOptions(searchPaths: [searchDir])
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first.contains { $0.hasPrefix("kklib=") && $0.contains("Dep.kklib") })
        #expect(first == IncrementalEnvironmentFingerprint.fingerprint(for: options, environment: environment))

        // A manifest rewrite invalidates the fingerprint even when object
        // bytes are untouched.
        try #"{"objects":["dep.o"],"other":1}"#.write(
            toFile: kklib + "/manifest.json", atomically: true, encoding: .utf8
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first != second)
    }

    @Test
    func testUnrelatedOptionsKeepStaticParts() {
        // The environment/toolchain portion must not depend on source inputs,
        // so two compiles in one process share the same static parts.
        let environment = ["PATH": "/usr/bin:/bin"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(), environment: environment
        )
        var other = makeOptions()
        other.inputs = [tempDir + "/other.kt"]
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: other, environment: environment
        )
        #expect(first == second)
        #expect(first.contains { $0.hasPrefix("executable=") })
    }
}
#endif
