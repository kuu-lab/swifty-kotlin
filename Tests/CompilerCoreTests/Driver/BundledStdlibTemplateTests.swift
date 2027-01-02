#if canImport(Testing)
import Foundation
@testable import CompilerCore
import JVMFrontend
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledStdlibTemplateTests {
    // Structural checks read the same immutable packaged Native sources.
    private static let bundledNativeSources: Result<[(path: String, contents: Data)], Error> = Result {
        try BundledStdlib.collectBundledStdlibSources()
    }

    private static let layoutTemplate = """
    // Ordinary comments may precede the directives.
    //@   file  Ints Int  Long
    //@ file Small Byte
    //@ header
    package p

    //@ body
    //@ note notes are dropped from every output
    fun {{T}}Array.a() = 1

    //@ only Int
    fun IntOnly() = 1
    //@ else
    fun {{T}}Else() = 2
    //@ end

    //@ except Long Byte
    fun notLongOrByte() = 3
    //@ end

    """

    private func expand(_ template: String) throws -> [(path: String, text: String)] {
        try BundledStdlibTemplate.expand(Data(template.utf8), at: "kotlin/x/Foo.kt.tmpl")
            .map { (path: $0.relativePath, text: String(decoding: $0.contents, as: UTF8.self)) }
    }

    private func withStdlibResources(_ files: [String: String], _ body: (String) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("KSwiftKTemplate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, contents) in files {
            let url = root.appendingPathComponent("Stdlib/\(path)")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }
        try body(root.path)
    }

    @Test(arguments: [false, true])
    func targetTemplatesStampOneSharedBodyAndTheSelectedDeclarations(wasm: Bool) throws {
        let template = """
        //@ file Sample @wasm @native
        //@ header
        package example
        //@ body
        class Common
        //@ only @native
        class NativeMember
        //@ else
        class WasmMember
        //@ end
        """
        try withStdlibResources(["example/Sample.kt.tmpl": template]) { path in
            let sources = try BundledStdlib.collectBundledStdlibSources(resourcePath: path, forWasmTarget: wasm)
            #expect(sources.map(\.path) == ["__bundled_example/Sample.kt"])
            let bytes = try #require(sources.first?.contents)
            let platform = wasm ? "WasmMember" : "NativeMember"
            #expect(String(decoding: bytes, as: UTF8.self) == "package example\nclass Common\nclass \(platform)\n")
        }
    }

    @Test
    func sharedTemplatesSelectTheJvmBodyOnlyForJvm() throws {
        let template = Data("""
        //@ file Sample @jvm @bundled
        //@ header
        package example
        //@ body
        class Common
        //@ only @jvm
        class JvmMember
        //@ else
        class SharedMember
        //@ end
        """.utf8)
        let path = "example/Sample.kt.tmpl"
        let jvm = try BundledStdlibTemplate.expand(template, at: path, platform: .jvm)
        #expect(jvm.map(\.contents) == [Data("package example\nclass Common\nclass JvmMember\n".utf8)])
        for wasm in [false, true] {
            let shared = try BundledStdlibTemplate.expand(template, at: path, forWasmTarget: wasm)
            #expect(shared.map(\.contents) == [Data("package example\nclass Common\nclass SharedMember\n".utf8)])
        }
    }

    @Test(arguments: [
        "@native", "@wasm @wasm", "Int @native", "@native @other", "@native @wasm Int",
        "@bundled", "@jvm @jvm", "@jvm @native", "@bundled @wasm", "@jvm @bundled Int",
    ])
    func targetTemplatesRejectIncompleteOrMixedSelectors(selectors: String) throws {
        let template = "//@ file Sample \(selectors)\n//@ header\npackage example\n//@ body\nclass Common\n"
        try withStdlibResources(["example/Sample.kt.tmpl": template]) { path in
            #expect(throws: BundledStdlib.LoadError.self) {
                try BundledStdlib.collectBundledStdlibSources(resourcePath: path)
            }
        }
    }

    @Test
    func testExpandStampsBodyPerTypeAndAppliesConditionals() throws {
        let outputs = try expand(Self.layoutTemplate)
        #expect(outputs.map(\.path) == ["kotlin/x/Ints", "kotlin/x/Small"])
        // Header verbatim, per-type bodies without trailing blanks joined by one
        // blank line, one final newline; `else` and `except` select per type.
        #expect(outputs[0].text == """
        package p

        fun IntArray.a() = 1

        fun IntOnly() = 1

        fun notLongOrByte() = 3

        fun LongArray.a() = 1

        fun LongElse() = 2

        """)
        #expect(outputs[1].text == "package p\n\nfun ByteArray.a() = 1\n\nfun ByteElse() = 2\n")
    }

    @Test
    func testUuidTemplateRetainsNativeAndWasmSourceBytes() throws {
        let path = "__bundled_kotlin/uuid/Uuid.kt"
        let native = try Self.bundledNativeSources.get().filter { $0.path == path }
        try #require(native.count == 1)
        let bytes = try #require(native.first?.contents)
        #expect(bytes.count == 19000)
        var hash = StableFNV1a64.Hasher()
        hash.update(bytes: bytes)
        #expect(hash.hexString() == "5579a4289b984d04")
        let wasm = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: true)
        #expect(wasm.filter { $0.path == path }.map(\.contents) == [bytes])
    }

    @Test
    func testAtomicFUCommonTemplateRetainsPinnedSourcePathAndBytes() throws {
        let sources = try Self.bundledNativeSources.get()
        let path = "__bundled_kotlinx/atomicfu/AtomicFUCommon.kt"
        let matches = sources.filter { $0.path == path }
        try #require(matches.count == 1)
        let bytes = try #require(matches.first?.contents)
        // Exact pre-template bundled 0.33.0 source bytes, including license,
        // file annotations, generic updates, declaration order and array APIs.
        // Change this receipt only for an intentional update of that source.
        #expect(bytes.count == 7372)
        var hash = StableFNV1a64.Hasher()
        hash.update(bytes: bytes)
        #expect(hash.hexString() == "f3919ea443c3b83a")
        let wasm = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: true)
        #expect(wasm.filter { $0.path == path }.map(\.contents) == [bytes])
        for forWasmTarget in [false, true] {
            let minimal = try BundledStdlib.collectBundledStdlibSources(profile: .minimal, forWasmTarget: forWasmTarget)
            #expect(!minimal.contains { $0.path == path })
        }
    }

    @Test
    func testPrimitiveArrayInitializerTemplateRetainsEveryOriginalBody() throws {
        let types = ["Boolean", "Byte", "Char", "Double", "Float", "Long", "Short"]
        let path = "__bundled_kotlin/PrimitiveArrayInitConstructors.kt"
        for forWasmTarget in [false, true] {
            let sources = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: forWasmTarget)
            let matches = sources.filter { $0.path == path }
            try #require(matches.count == 1)
            let bytes = try #require(matches.first?.contents)
            #expect(bytes.count == 1656)
            var hash = StableFNV1a64.Hasher()
            hash.update(bytes: bytes)
            // Original complete seven bodies, sorted by their old virtual paths,
            // with one common package header; Long retains index += 1.
            #expect(hash.hexString() == "5a407390c376d0eb")
            for type in types {
                #expect(!sources.contains { $0.path == "__bundled_kotlin/\(type)Array/Stdlib.kt" })
            }
        }
    }

    @Test
    func testExpandIsDeterministic() throws {
        let first = try expand(Self.layoutTemplate)
        let second = try expand(Self.layoutTemplate)
        #expect(first.map(\.path) == second.map(\.path))
        #expect(first.map(\.text) == second.map(\.text))
    }

    @Test
    func testExpandRejectsMalformedTemplates() {
        let prelude = "//@ file A Int\n//@ header\n//@ body\n"
        let cases: [(template: String, reason: String)] = [
            ("//@ header\n//@ body\n", "before any //@ file"),
            ("fun x() = 1\n", "expected a //@ directive"),
            ("//@ file A Int\n//@ header\n", "missing //@ file, //@ header or //@ body"),
            ("//@ file A Int\n//@ file A Long\n//@ body\n", "duplicate output A"),
            ("//@ file a/b Int\n//@ body\n", "usage: //@ file"),
            (prelude + "//@   nope\t未知😀  ignored\n", "line 4: unexpected directive //@ nope\t未知😀"),
            (prelude + "//@ only Short\n//@ end\n", "needs Types declared by //@ file"),
            (prelude + "//@ only Int\n//@ except Int\n", "conditionals do not nest"),
            (prelude + "//@ else\n", "unexpected //@ else"),
            (prelude + "//@ end\n", "unexpected //@ end"),
            (prelude + "//@ only Int\nfun x() = 1\n", "unterminated"),
            (prelude + "fun {{t}}() = 1\n", "unknown placeholder"),
        ]
        for (template, reason) in cases {
            do {
                _ = try expand(template)
                Issue.record("Expected failure containing '\(reason)'")
            } catch {
                #expect(String(describing: error).contains(reason), "\(reason) not in \(error)")
            }
        }
    }

    @Test
    func testCollectInjectsTemplateOutputsAtTheirSortedVirtualPaths() throws {
        let files = [
            "kotlin/x/Gamma.kt": "package kotlin.x\n",
            "kotlin/x/Foo.kt.tmpl": "//@ file Beta Int\n//@ file Alpha Long\n//@ header\npackage kotlin.x\n\n//@ body\nval {{T}}Value = 1\n",
        ]
        try withStdlibResources(files) { root in
            let sources = try BundledStdlib.collectBundledStdlibSources(resourcePath: root)
            #expect(sources.map(\.path) == [
                "__bundled_kotlin/x/Alpha.kt",
                "__bundled_kotlin/x/Beta.kt",
                "__bundled_kotlin/x/Gamma.kt",
            ])
            #expect(String(decoding: sources[0].contents, as: UTF8.self) == "package kotlin.x\n\nval LongValue = 1\n")
        }
    }

    @Test
    func testJVMPlatformTemplatesUseSortedVirtualPathsAndStayOutOfOtherTargets() throws {
        let template = "//@ file Beta Int\n//@ file Alpha Long\n//@ header\npackage kotlin\n\n//@ body\nval {{T}}Value = 1\n"
        let files = [
            "kotlin/Real.kt": "package kotlin\n",
            "native/Native.kt.tmpl": template,
            "wasm/Wasm.kt.tmpl": template,
            "jvm/kotlin/Real.kt": "package kotlin\n",
            "jvm/kotlin/Generated.kt.tmpl": template,
            "jvm/kotlin/ignored.json": "{}",
            "jvm/manifest.json": "{}",
        ]
        try withStdlibResources(files) { root in
            let stdlib = URL(fileURLWithPath: root).appendingPathComponent("Stdlib")
            let directory = stdlib.appendingPathComponent("jvm/kotlin")
            let platform = try JVMStdlibCatalog.platformImplementationSources(at: directory)
            // Virtual template outputs do not exist on disk; compare their
            // physical containing directory and exact filenames in order.
            let canonicalDirectory = try #require(CompilerFileSystem.canonicalExistingURL(directory))
            let platformPaths = try platform.map { source in
                let url = URL(fileURLWithPath: source.path)
                let parent = try #require(CompilerFileSystem.canonicalExistingURL(url.deletingLastPathComponent()))
                return parent.appendingPathComponent(url.lastPathComponent).path
            }
            #expect(platformPaths == ["Alpha.kt", "Beta.kt", "Real.kt"].map { canonicalDirectory.appendingPathComponent($0).path })
            #expect(String(decoding: platform[0].contents, as: UTF8.self) == "package kotlin\n\nval LongValue = 1\n")
            #expect(String(decoding: platform[1].contents, as: UTF8.self) == "package kotlin\n\nval IntValue = 1\n")

            let native = try BundledStdlib.collectBundledStdlibSources(resourcePath: root)
            let wasm = try BundledStdlib.collectBundledStdlibSources(resourcePath: root, forWasmTarget: true)
            #expect(native.map(\.path) == ["__bundled_kotlin/Real.kt", "__bundled_native/Alpha.kt", "__bundled_native/Beta.kt"])
            #expect(wasm.map(\.path) == ["__bundled_kotlin/Real.kt", "__bundled_wasm/Alpha.kt", "__bundled_wasm/Beta.kt"])

            let before = try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: stdlib)
            #expect(before == [
                FileFingerprint.sha256Hex(Data("{}".utf8)),
                "jvm/kotlin/Generated.kt.tmpl", FileFingerprint.sha256Hex(Data(template.utf8)),
                "jvm/kotlin/Real.kt", FileFingerprint.sha256Hex(Data("package kotlin\n".utf8)),
            ])
            #expect(!before.contains("jvm/kotlin/ignored.json"))
            let canonicalStdlib = try #require(CompilerFileSystem.canonicalExistingURL(stdlib))
            #expect(try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: canonicalStdlib) == before)
            // A differently nested symlink to the same root must not leak
            // its path depth into the content fingerprint or source order.
            let aliasParent = URL(fileURLWithPath: root).appendingPathComponent("aliases/nested")
            try FileManager.default.createDirectory(at: aliasParent, withIntermediateDirectories: true)
            let alias = aliasParent.appendingPathComponent("source-root")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: canonicalStdlib)
            #expect(try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: alias) == before)
            try Data((template + "// changed template\n").utf8).write(to: directory.appendingPathComponent("Generated.kt.tmpl"))
            let after = try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: stdlib)
            #expect(before != after)
            #expect(try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: canonicalStdlib) == after)
            #expect(try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: alias) == after)
            try Data("changed".utf8).write(to: directory.appendingPathComponent("ignored.json"))
            #expect(try JVMRuntimeSourceFingerprint.runtimePlatformFingerprintParts(at: stdlib) == after)
        }
    }

    @Test
    func testJVMPlatformTemplateOutputCannotCollideWithLiteralOrOtherTemplate() throws {
        let template = "//@ file Real Int\n//@ header\n//@ body\nval x = 1\n"
        for second in ["jvm/kotlin/Real.kt", "jvm/kotlin/Other.kt.tmpl"] {
            let files = [
                "jvm/kotlin/Generated.kt.tmpl": template,
                second: second.hasSuffix(".tmpl") ? template : "val y = 2\n",
            ]
            try withStdlibResources(files) { root in
                let directory = URL(fileURLWithPath: root).appendingPathComponent("Stdlib/jvm/kotlin")
                #expect(throws: JVMFrontendError.self) {
                    try JVMStdlibCatalog.platformImplementationSources(at: directory)
                }
            }
        }
    }

    @Test
    func testCollectAppliesStdlibProfileToExpandedPackage() throws {
        let files = ["kotlinx/coroutines/Foo.kt.tmpl": "//@ file Bar Int\n//@ header\npackage kotlinx.coroutines\n\n//@ body\nval x = 1\n"]
        try withStdlibResources(files) { root in
            let full = try BundledStdlib.collectBundledStdlibSources(resourcePath: root, profile: .full)
            let minimal = try BundledStdlib.collectBundledStdlibSources(resourcePath: root, profile: .minimal)
            #expect(full.count == 1)
            #expect(minimal.isEmpty)
        }
    }

    @Test
    func testCollectRejectsOutputCollidingWithRealSource() throws {
        let files = [
            "kotlin/x/Bar.kt": "package kotlin.x\n",
            "kotlin/x/Foo.kt.tmpl": "//@ file Bar Int\n//@ header\n//@ body\nval x = 1\n",
        ]
        try withStdlibResources(files) { root in
            #expect(throws: BundledStdlib.LoadError.self) {
                try BundledStdlib.collectBundledStdlibSources(resourcePath: root)
            }
        }
    }

    @Test
    func testOptionalPrimitiveTemplateKeepsNominalPathsAndTypeSpecificBodies() throws {
        let sources = try Self.bundledNativeSources.get()
        let cases = [("Double", "0.0"), ("Int", "0"), ("Long", "0L")]
        for (type, zero) in cases {
            let name = "Optional\(type)"
            let path = "__bundled_java/util/\(name).kt"
            let matches = sources.filter { $0.path == path }
            #expect(matches.count == 1)
            let source = try #require(matches.first)
            let text = String(decoding: source.contents, as: UTF8.self)
            #expect(text.contains("import java.util.function.\(type)Consumer"))
            #expect(text.contains("import java.util.function.\(type)Supplier"))
            #expect(text.contains("import java.util.stream.\(type)Stream"))
            #expect(text.contains("public class \(name) private constructor"))
            #expect(text.contains("public fun getAs\(type)(): \(type)"))
            #expect(text.contains("public fun empty(): \(name) = \(name)(false, \(zero))"))
            #expect(text.contains("value.toBits() == other.value.toBits()") == (type == "Double"))
            #expect(text.contains("value == other.value") == (type != "Double"))
            #expect(text.contains("override fun hashCode(): Int"))
        }
    }

    @Test
    func testPrimitiveArrayIndexedFiltersKeepUnsignedInlineOnlyOutOfTheOwner() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let native = try Self.bundledNativeSources.get()
        for (name, isOwned) in [("SignedArrayIndexedFilters", true), ("UnsignedArrayIndexedFilters", false)] {
            let path = "kotlin/collections/\(name).kt.tmpl"
            let declaration = try #require(manifest.declarations.first { $0.path == path })
            #expect(declaration.commonSource == true)
            #expect(declaration.excludeFromStdlibBuild)
            #expect(manifest.commonSources.contains(path) == isOwned)
            let sharedSource = try #require(native.first {
                $0.path == "__bundled_kotlin/collections/\(name).kt"
            })
            let source = try JVMStdlibCatalog.readDeclaration(declaration)
            #expect(source == sharedSource.contents)
            #expect(String(decoding: source, as: UTF8.self).contains("@kotlin.internal.InlineOnly") == !isOwned)
        }
    }

    /// `PrimitiveArrayHOF.kt.tmpl` replaced six hand-written files. Their virtual
    /// paths fix declaration order (hence SymbolIDs and goldens). The former
    /// unsigned-array drift — indexOf, forEachIndexed, max, min, maxOrNull and
    /// minOrNull on UIntArray only — was normalized in KUU-3627 to all four
    /// unsigned element types; the remaining drift is marked in the template.
    @Test
    func testPrimitiveArrayHOFTemplateKeepsSixPathsAndDrift() throws {
        let sources = try Self.bundledNativeSources.get()
        let names = ["", "+ByteShort", "+DoubleFloat", "+BooleanChar", "+UByteUShort", "+UIntULong"]
        let paths = names.map { "__bundled_kotlin/collections/PrimitiveArrayHOF\($0).kt" }
        #expect(sources.map(\.path).filter { $0.contains("PrimitiveArrayHOF") } == paths.sorted())
        func text(_ index: Int) throws -> String {
            let source = try #require(sources.first { $0.path == paths[index] })
            return String(decoding: source.contents, as: UTF8.self)
        }
        let ints = try text(0), bytes = try text(1), unsignedSmall = try text(4), unsignedWide = try text(5)
        // forEach is inline for every type since KUU-4215; scanIndexed is shared.
        #expect(ints.contains("public inline fun IntArray.forEach("))
        #expect(ints.contains("public inline fun LongArray.forEach(") && bytes.contains("public inline fun ByteArray.forEach("))
        #expect(ints.contains("IntArray.scanIndexed(") && ints.contains("LongArray.scanIndexed("))
        // IntArray.map alone has no blank line before mapIndexed.
        #expect(ints.contains("}\npublic fun <R> IntArray.mapIndexed("))
        #expect(ints.contains("}\n\npublic fun <R> LongArray.mapIndexed("))
        // Signed arrays keep these HOFs in their per-type files, not here.
        #expect(!ints.contains("IntArray.forEachIndexed(") && !ints.contains("IntArray.maxOrNull("))
        // Unsigned arrays carry extra accessors and all six shared HOFs.
        #expect(unsignedSmall.contains("UByteArray.elementAt(") && unsignedSmall.contains("UByteArray.forEachIndexed("))
        #expect(unsignedSmall.contains("public fun UByteArray.max(): UByte") && unsignedSmall.contains("public fun UShortArray.min(): UShort"))
        #expect(unsignedSmall.contains("UByteArray.indexOf(") && unsignedSmall.contains("UShortArray.maxOrNull("))
        #expect(unsignedWide.contains("UIntArray.forEachIndexed(") && unsignedWide.contains("UIntArray.maxOrNull("))
        #expect(unsignedWide.contains("public fun UIntArray.max(): UInt") && unsignedWide.contains("public fun UIntArray.min(): UInt"))
        #expect(unsignedWide.contains("public fun ULongArray.max()") && unsignedWide.contains("public fun ULongArray.min()"))
        #expect(unsignedWide.contains("ULongArray.elementAt(") && unsignedWide.contains("ULongArray.indexOf("))
    }

    @Test
    func testPrimitiveArrayFoldIndexedKeepsUnsignedInlineOnlyOutOfTheOwner() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let native = try Self.bundledNativeSources.get()
        for (name, isOwned) in [("SignedArrayFoldIndexed", true), ("UnsignedArrayFoldIndexed", false)] {
            let path = "kotlin/collections/\(name).kt.tmpl"
            let declaration = try #require(manifest.declarations.first { $0.path == path })
            #expect(declaration.commonSource == true)
            #expect(declaration.excludeFromStdlibBuild)
            #expect(manifest.commonSources.contains(path) == isOwned)
            let sharedSource = try #require(native.first {
                $0.path == "__bundled_kotlin/collections/\(name).kt"
            })
            let source = try JVMStdlibCatalog.readDeclaration(declaration)
            #expect(source == sharedSource.contents)
            #expect(String(decoding: source, as: UTF8.self).contains("@kotlin.internal.InlineOnly") == !isOwned)
        }
    }

    @Test
    func testPrimitiveArrayFindSharesNativeAndConsumerDeclarationsOnly() throws {
        let path = "kotlin/collections/PrimitiveArrayFind.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(!manifest.commonSources.contains(path))
        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let sharedSource = try #require(native.first { $0.path == "__bundled_kotlin/collections/PrimitiveArrayFind.kt" })
        #expect(source == sharedSource.contents)
        let text = String(decoding: source, as: UTF8.self)
        for type in ["Byte", "Short", "Int", "Long", "Float", "Double", "Boolean", "Char",
                     "UByte", "UShort", "UInt", "ULong"] {
            for name in ["find", "findLast"] {
                #expect(text.components(separatedBy: "@kotlin.internal.InlineOnly\npublic inline fun \(type)Array.\(name)(").count == 2)
            }
        }
    }

    @Test
    func testPrimitiveArrayQuantifiersKeepOnlySignedDeclarationsInTheOwner() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let native = try Self.bundledNativeSources.get()
        for (name, isOwned) in [("SignedArrayQuantifiers", true), ("UnsignedArrayQuantifiers", false)] {
            let path = "kotlin/collections/\(name).kt.tmpl"
            let declaration = try #require(manifest.declarations.first { $0.path == path })
            #expect(declaration.commonSource == true)
            #expect(declaration.excludeFromStdlibBuild)
            #expect(manifest.commonSources.contains(path) == isOwned)
            let sharedSource = try #require(native.first {
                $0.path == "__bundled_kotlin/collections/\(name).kt"
            })
            let source = try JVMStdlibCatalog.readDeclaration(declaration)
            #expect(source == sharedSource.contents)
            let contents = String(decoding: source, as: UTF8.self)
            #expect(contents.contains("@kotlin.internal.InlineOnly") == !isOwned)
            let expectedTypeCount = isOwned ? 8 : 4
            #expect(contents.components(separatedBy: "Array.any(): Boolean").count - 1 == expectedTypeCount)
            #expect(contents.components(separatedBy: "Array.none(): Boolean").count - 1 == expectedTypeCount)
            #expect(contents.components(separatedBy: "Array.count(predicate:").count - 1 == expectedTypeCount)
            #expect(!contents.contains("Array.count(): Int"))
        }
    }

    @Test
    func testSequenceSignedSumsShareTheirBodiesAndKeepJVMNamesOnTheFacade() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let bundled = try Self.bundledNativeSources.get()
        let owners = [
            ("SequenceAggregateHOF", ["Int"]),
            ("SequenceConversionsAndSetOps", ["Byte", "Short", "Double", "Float", "Long"]),
        ]
        for (owner, types) in owners {
            let path = "kotlin/sequences/" + owner + ".kt.tmpl"
            let declaration = try #require(manifest.declarations.first { $0.path == path })
            #expect(declaration.commonSource == true)
            #expect(declaration.excludeFromStdlibBuild)
            #expect(declaration.runtimeFacade == "kotlin/sequences/SequencesKt")
            #expect(manifest.commonSources.filter { $0 == path }.count == 1)
            let source = try #require(bundled.first { $0.path == "__bundled_kotlin/sequences/" + owner + ".kt" })
            let native = String(decoding: source.contents, as: UTF8.self)
            let jvm = try String(decoding: JVMStdlibCatalog.readDeclaration(declaration), as: UTF8.self)
            #expect(!native.contains("@file:kotlin.jvm.JvmName"))
            #expect(!native.contains("@kotlin.jvm.JvmName(\"sumOf"))
            #expect(jvm.hasPrefix("@file:kotlin.jvm.JvmName(\"SequencesKt\")"))
            let methods = jvm.components(separatedBy: "\n\n").filter { $0.contains(">.sum():") }
            try #require(methods.count == types.count)
            var remainder = native[...]
            for (type, method) in zip(types, methods) {
                let result = type == "Byte" || type == "Short" ? "Int" : type
                #expect(method.hasPrefix("@kotlin.jvm.JvmName(\"sumOf\(type)\")\npublic fun Sequence<\(type)>.sum(): \(result)"))
                let body = method.split(separator: "\n").dropFirst().joined(separator: "\n")
                let range = try #require(remainder.range(of: body))
                remainder = remainder[range.upperBound...]
            }
        }
    }

    @Test
    func testCollectionScalarCountSharesNativeAndConsumerDeclarationsOnly() throws {
        let path = "kotlin/collections/CollectionCount.kt"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(!manifest.commonSources.contains(path))
        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let shared = try #require(native.first { $0.path == "__bundled_kotlin/collections/CollectionCount.kt" })
        #expect(source == shared.contents)
        let nativeText = native.map { String(decoding: $0.contents, as: UTF8.self) }.joined()
        #expect(nativeText.components(separatedBy: "public inline fun <T> Collection<T>.count(): Int = size").count == 2)
    }

    @Test
    func testSignedArrayScalarCountSharesNativeAndConsumerDeclarationsOnly() throws {
        let path = "kotlin/collections/SignedArrayCount.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(!manifest.commonSources.contains(path))
        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let shared = try #require(native.first { $0.path == "__bundled_kotlin/collections/SignedArrayCount.kt" })
        #expect(source == shared.contents)
        let contents = String(decoding: source, as: UTF8.self)
        for type in ["Byte", "Short", "Int", "Long", "Float", "Double", "Boolean", "Char"] {
            #expect(contents.components(separatedBy: "@kotlin.internal.InlineOnly\npublic inline fun \(type)Array.count(): Int = this.size").count == 2)
        }
        let hofSources = native.filter { $0.path.contains("PrimitiveArrayHOF") }
        let hof = hofSources.map { String(decoding: $0.contents, as: UTF8.self) }.joined()
        #expect(hof.components(separatedBy: "Array.count(): Int = this.size").count - 1 == 4)
        #expect(!hof.contains("Array.count(predicate:"))
    }

    @Test
    func testUnsignedArrayInlineEndpointsShareNativeAndConsumerDeclarationsOnly() throws {
        let path = "kotlin/collections/UnsignedArrayInlineEndpoints.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(!manifest.commonSources.contains(path))

        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let sharedSource = try #require(native.first {
            $0.path == "__bundled_kotlin/collections/UnsignedArrayInlineEndpoints.kt"
        })
        #expect(source == sharedSource.contents)
        let text = String(decoding: source, as: UTF8.self)
        for type in ["UByte", "UShort", "UInt", "ULong"] {
            for name in ["first", "firstOrNull", "last", "lastOrNull"] {
                let prefix = "@kotlin.internal.InlineOnly\npublic inline fun \(type)Array.\(name)("
                #expect(text.components(separatedBy: prefix + "predicate:").count == 2)
                let scalarCount = (name == "first" || name == "last") ? 2 : 1
                #expect(text.components(separatedBy: prefix + ")").count == scalarCount)
            }
        }
    }

    @Test
    func testSignedArrayPredicateEndpointsShareNativeAndOwnedJVMSource() throws {
        let path = "kotlin/collections/SignedArrayPredicateEndpoints.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(manifest.commonSources.contains(path))
        #expect(declaration.runtimeFacade == "kotlin/collections/ArraysKt")
        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let sharedSource = try #require(native.first {
            $0.path == "__bundled_kotlin/collections/SignedArrayPredicateEndpoints.kt"
        })
        #expect(source == sharedSource.contents)
    }

    @Test
    func testUnsignedArrayNullableEndpointsShareNativeAndOwnedJVMSource() throws {
        let path = "kotlin/collections/UnsignedArrayNullableEndpoints.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(manifest.commonSources.contains(path))
        #expect(declaration.runtimeFacade == "kotlin/collections/unsigned/UArraysKt")
        let source = try JVMStdlibCatalog.readDeclaration(declaration)
        let native = try Self.bundledNativeSources.get()
        let sharedSource = try #require(native.first {
            $0.path == "__bundled_kotlin/collections/UnsignedArrayNullableEndpoints.kt"
        })
        #expect(source == sharedSource.contents)
    }

    /// `PrimitiveArrayCollectionOps.kt.tmpl` replaced one hand-written file of
    /// eight identical per-type blocks. The cross-type toSortedSet trailer rides on
    /// the last (Double) body verbatim, directly after its closing brace.
    @Test
    func testPrimitiveArrayCollectionOpsTemplateKeepsPathAndTrailer() throws {
        let sources = try Self.bundledNativeSources.get()
        let path = "__bundled_kotlin/collections/PrimitiveArrayCollectionOps.kt"
        #expect(sources.map(\.path).filter { $0.contains("PrimitiveArrayCollectionOps") } == [path])
        let source = try #require(sources.first { $0.path == path })
        let text = String(decoding: source.contents, as: UTF8.self)
        let types = ["Int", "Long", "Byte", "Short", "Char", "Boolean", "Float", "Double"]
        let blockStarts = types.compactMap { text.range(of: "public fun \($0)Array.toHashSet(")?.lowerBound }
        #expect(blockStarts.count == types.count && blockStarts == blockStarts.sorted())
        #expect(text.contains("}\n// Natural ordering only (JVM parity)"))
        #expect(text.components(separatedBy: "Array.toSortedSet(").count - 1 == types.count)
        #expect(text.hasSuffix("public fun CharArray.toSortedSet(): java.util.SortedSet<Char> = asList().toSortedSet()\n"))
    }

    @Test
    func testArraySearchHOFTemplateKeepsUnsignedSuffixOrder() throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let path = "__bundled_kotlin/collections/ArraySearchHOF.kt"
        #expect(sources.map(\.path).filter { $0.contains("ArraySearchHOF") } == [path])
        let source = try #require(sources.first { $0.path == path })
        let text = String(decoding: source.contents, as: UTF8.self)
        let types = ["UByte", "UShort", "UInt", "ULong"]
        let starts = types.compactMap { text.range(of: "@ExperimentalUnsignedTypes\npublic operator fun \($0)Array.contains(element: \($0))")?.lowerBound }
        #expect(starts.count == types.count && starts == starts.sorted())
        #expect(text.contains("public inline fun <T> Array<out T>.find("))
    }

    @Test
    func testIterableAveragesShareTheSixNamedOverloads() throws {
        let path = "kotlin/collections/Iterables.kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(declaration.runtimeFacade == "kotlin/collections/CollectionsKt")
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let bundled = try Self.bundledNativeSources.get()
        let source = try #require(bundled.first { $0.path == "__bundled_kotlin/collections/Iterables.kt" })
        let native = String(decoding: source.contents, as: UTF8.self)
        let jvm = try String(decoding: JVMStdlibCatalog.readDeclaration(declaration), as: UTF8.self)
        #expect(!native.contains("@file:kotlin.jvm.JvmName"))
        #expect(jvm.hasPrefix("@file:kotlin.jvm.JvmName(\"CollectionsKt\")"))
        #expect(native.contains("private fun checkAverageCountOverflow(count: Int) {"))
        #expect(jvm.contains("private fun checkAverageCountOverflow(count: Int): Int {"))
        let averages = jvm.components(separatedBy: "\n\n").filter { $0.contains(">.average(): Double") }
        try #require(averages.count == 6)
        #expect(native.contains(averages.joined(separator: "\n\n")))
        #expect(!jvm.contains("Iterable<T>.firstOrNull("))
        #expect(!jvm.contains("Iterable<T>.last("))
        #expect(native.components(separatedBy: ".average(): Double").count == 7)
        for type in ["Byte", "Short", "Int", "Long", "Float", "Double"] {
            #expect(native.contains("@kotlin.jvm.JvmName(\"averageOf\(type)\")\npublic fun Iterable<\(type)>.average(): Double"))
        }
    }

    @Test
    func floatingExtremaShareTraversalAndKeepPlatformComparisons() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let bundled = try Self.bundledNativeSources.get()
        let owners = [
            ("Iterable", "collections/Iterables", "collections/IterableExtrema", "collections/CollectionsKt"),
            ("Sequence", "sequences/SequenceAggregateHOF", "sequences/SequenceScalarExtrema", "sequences/SequencesKt"),
        ]
        for (receiver, owner, residual, facade) in owners {
            let path = "kotlin/\(owner).kt.tmpl"
            let common = try #require(manifest.declarations.first { $0.path == path })
            let platform = try #require(manifest.declarations.first { $0.path == "kotlin/\(residual).kt" })
            #expect(common.commonSource == true)
            #expect(common.runtimeFacade == "kotlin/\(facade)")
            let source = try #require(bundled.first { $0.path == "__bundled_kotlin/\(owner).kt" })
            let native = String(decoding: source.contents, as: UTF8.self)
            let jvm = try String(decoding: JVMStdlibCatalog.readDeclaration(common), as: UTF8.self)
            let remaining = try String(decoding: JVMStdlibCatalog.readDeclaration(platform), as: UTF8.self)
            for type in ["Float", "Double"] {
                for operation in ["min", "max"] {
                    let prefix = "public fun \(receiver)<\(type)>.\(operation)OrNull(): \(type)? {"
                    #expect(!remaining.contains(prefix))
                    let start = try #require(native.range(of: prefix)?.lowerBound)
                    let end = try #require(native[start...].range(of: "\n}")?.upperBound)
                    let body = String(native[start ..< end])
                    let helper = operation == "min" ? "comparisonMinOf" : "kk_max_\(type.lowercased())"
                    #expect(body.contains(helper + "("))
                    #expect(jvm.contains(body.replacingOccurrences(of: helper, with: "kotlin.math.\(operation)")))
                }
            }
        }
    }

    @Test
    func testIterableSignedSumsApplyTheAliasesOnlyToTheJVMFacade() throws {
        try verifyIterableSums(
            "ListCollectionOps", facade: "CollectionsKt",
            types: ["Byte", "Double", "Float", "Int", "Long", "Short"],
            results: ["Int", "Double", "Float", "Int", "Long", "Int"]
        )
    }

    @Test
    func testIterableUnsignedSumsPreserveBundledOrderAndJVMNames() throws {
        try verifyIterableSums(
            "ListCollectionOpsUnsigned", facade: "UCollectionsKt",
            types: ["UByte", "UInt", "ULong", "UShort"], results: ["UInt", "UInt", "ULong", "UInt"]
        )
    }

    private func verifyIterableSums(
        _ file: String, facade: String, types: [String], results: [String]
    ) throws {
        let path = "kotlin/collections/\(file).kt.tmpl"
        let manifest = try JVMStdlibCatalog.manifest()
        let declaration = try #require(manifest.declarations.first { $0.path == path })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(declaration.runtimeFacade == "kotlin/collections/\(facade)")
        #expect(manifest.commonSources.filter { $0 == path }.count == 1)
        let bundled = try Self.bundledNativeSources.get()
        let source = try #require(bundled.first { $0.path == "__bundled_kotlin/collections/\(file).kt" })
        let native = String(decoding: source.contents, as: UTF8.self)
        let jvm = try String(decoding: JVMStdlibCatalog.readDeclaration(declaration), as: UTF8.self)
        #expect(!native.contains("kotlin.jvm.JvmName("))
        #expect(jvm.hasPrefix("@file:kotlin.jvm.JvmName(\"\(facade)\")"))
        let shared = jvm.components(separatedBy: "\n\n").filter { $0.hasPrefix("@kotlin.jvm.JvmName") }
        #expect(shared.count == types.count)
        for block in shared {
            let body = block.split(separator: "\n").dropFirst().joined(separator: "\n")
            #expect(native.contains(body))
        }
        let declarations = zip(types, results).map { type, result in
            return "public fun Iterable<\(type)>.sum(): \(result) {"
        }
        let functions = native.components(separatedBy: "\n").filter {
            $0.hasPrefix("public fun Iterable<") && $0.contains(">.sum():")
        }
        #expect(functions == declarations)
        for (type, function) in zip(types, declarations) {
            #expect(jvm.contains("@kotlin.jvm.JvmName(\"sumOf\(type)\")\n\(function)"))
        }
    }

    @Test
    func testPrimitiveArrayReductionsKeepUnsignedInlineOnlyOutOfTheOwner() throws {
        let manifest = try JVMStdlibCatalog.manifest()
        let native = try Self.bundledNativeSources.get()
        for (name, isOwned) in [("SignedArrayReductions", true), ("UnsignedArrayReductions", false)] {
            let path = "kotlin/collections/\(name).kt.tmpl"
            let declaration = try #require(manifest.declarations.first { $0.path == path })
            #expect(declaration.commonSource == true)
            #expect(declaration.excludeFromStdlibBuild)
            #expect(manifest.commonSources.contains(path) == isOwned)
            let sharedSource = try #require(native.first {
                $0.path == "__bundled_kotlin/collections/\(name).kt"
            })
            let source = try JVMStdlibCatalog.readDeclaration(declaration)
            #expect(source == sharedSource.contents)
            #expect(String(decoding: source, as: UTF8.self).contains("@kotlin.internal.InlineOnly") == !isOwned)
        }
    }

    /// `StableSort.kt.tmpl` replaced one hand-written file whose generic
    /// comparator helpers became the header and whose eleven per-type
    /// `stableSortImpl` blocks became the body. Only Double and Float compare
    /// through `compareTo`, keeping total ordering for NaN and signed zero.
    @Test
    func testStableSortTemplateKeepsPathAndFloatingCompare() throws {
        let sources = try Self.bundledNativeSources.get()
        let path = "__bundled_kotlin/collections/StableSort.kt"
        #expect(sources.map(\.path).filter { $0.contains("StableSort") } == [path])
        let source = try #require(sources.first { $0.path == path })
        let text = String(decoding: source.contents, as: UTF8.self)
        let types = ["Int", "Long", "Byte", "Short", "Char", "Double", "Float", "UByte", "UShort", "UInt", "ULong"]
        let blockStarts = types.compactMap { text.range(of: "internal fun \($0)Array.stableSortImpl(")?.lowerBound }
        #expect(blockStarts.count == types.count && blockStarts == blockStarts.sorted())
        #expect(text.contains("internal fun <T> MutableList<T>.stableSortWith(comparator: Comparator<T>)"))
        #expect(text.components(separatedBy: "this[j].compareTo(element) < 0").count - 1 == 2)
        #expect(text.components(separatedBy: "this[j] < element").count - 1 == types.count - 2)

        let sortingPath = "__bundled_kotlin/collections/ArraySortingHOF.kt"
        #expect(sources.map(\.path).filter { $0.contains("ArraySortingHOF") } == [sortingPath])
        let sorting = try #require(sources.first { $0.path == sortingPath })
        let sortingText = String(decoding: sorting.contents, as: UTF8.self)
        let rangeStarts = types.compactMap { sortingText.range(of: "private fun \($0)Array.sortRange(")?.lowerBound }
        #expect(rangeStarts.count == types.count && rangeStarts == rangeStarts.sorted())
        #expect(sortingText.components(separatedBy: "val cmp = this[mid].compareTo(element)").count - 1 == 2)
        #expect(sortingText.components(separatedBy: "val midVal = this[mid]").count - 1 == types.count - 2)
        let trailerTypes = ["Int", "Long", "Short", "Byte", "Char", "Double", "Float", "UByte", "UShort", "UInt", "ULong"]
        let trailerStarts = trailerTypes.compactMap { sortingText.range(of: "public fun \($0)Array.sortedDescending(): List<\($0)>")?.lowerBound }
        #expect(trailerStarts.count == trailerTypes.count && trailerStarts == trailerStarts.sorted())
    }

    @Test
    func testPrimitiveArraySumTemplateKeepsPathAndDeprecatedSuffixOrder() throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let path = "__bundled_kotlin/collections/PrimitiveArraySum.kt"
        #expect(sources.map(\.path).filter { $0.contains("PrimitiveArraySum") } == [path])
        let source = try #require(sources.first { $0.path == path })
        let text = String(decoding: source.contents, as: UTF8.self)
        let types = ["Byte", "Short", "Int", "Long", "Float", "Double", "Boolean", "Char", "UByte", "UShort", "UInt", "ULong"]
        let blockStarts = types.compactMap { text.range(of: "public inline fun \($0)Array.sumByDouble(selector: (\($0)) -> Double): Double")?.lowerBound }
        #expect(blockStarts.count == types.count && blockStarts == blockStarts.sorted())
        #expect(text.components(separatedBy: "Array.sumByDouble(").count - 1 == types.count)
        let first = try #require(blockStarts.first)
        let suffix = String(text[first...])
        #expect(suffix.components(separatedBy: "@ExperimentalUnsignedTypes").count - 1 == 4)
        #expect(text.contains("public fun IntArray.sum(): Int"))
        #expect(text.contains("public inline fun ULongArray.sumBy(selector: (ULong) -> UInt): UInt"))
    }

    @Test
    func testFileDirectivePlacementAndDuplicateSpellingArePreserved() throws {
        let prelude = "//@ file B Long Int\n//@ file A Int Byte\n//@ header\n//@ body\n"
        let outputs = try expand(prelude + "fun f{{T}}() = 0\n")
        #expect(outputs.map(\.path) == ["kotlin/x/B", "kotlin/x/A"])
        #expect(outputs.map(\.text) == [
            "fun fLong() = 0\n\nfun fInt() = 0\n",
            "fun fInt() = 0\n\nfun fByte() = 0\n",
        ])

        // Swift String equality considers these canonically equivalent, but
        // the error must retain the original UTF-8 spelling of the second name.
        let first = "\u{00E9}"
        let duplicate = "e\u{0301}"
        let cases = [
            ("//@ file \(first) Int\n//@   file  \(duplicate) Long\n//@ body\n",
             "line 2: duplicate output \(duplicate)"),
            ("//@ file B Int\n//@ header\n//@ file B Long\n//@ body\n",
             "line 3: unexpected directive //@ file"),
            ("//@ file\n//@ body\n", "line 1: usage: //@ file <Name> <Type>..."),
            ("//@ file B Int\n//@ file B\n//@ body\n", "line 2: duplicate output B"),
        ]
        for (template, expectedReason) in cases {
            do {
                _ = try expand(template)
                Issue.record("Expected file directive rejection")
            } catch BundledStdlib.LoadError.templateExpansionFailed(let path, let reason) {
                #expect(path == "kotlin/x/Foo.kt.tmpl")
                #expect(Data(reason.utf8) == Data(expectedReason.utf8))
            } catch {
                Issue.record("Unexpected error: \(error)")
            }
        }
    }

    @Test
    func testBrokenTemplateEmits0102AndThrows() throws {
        try withStdlibResources(["kotlin/x/Foo.kt.tmpl": "//@ body\n"]) { root in
            let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
            #expect(throws: (any Error).self) {
                try LoadSourcesPhase().injectBundledStdlib(into: ctx, resourcePath: root)
            }
            assertHasDiagnostic("KSWIFTK-SOURCE-0102", in: ctx)
        }
    }
}
#endif
