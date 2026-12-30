@testable import CompilerCore
import Foundation
import Testing

@Suite
struct AndroidLibrarySetTests {
    @Test
    func unpacksAARInCentralDirectoryOrder() throws {
        var jar = ZipArchiveTests.ZipBuilder()
        jar.addStored("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\r\n\r\n")
        let jarBytes = jar.build()
        var zip = ZipArchiveTests.ZipBuilder()
        zip.addStored("libs/z.jar", jarBytes)
        zip.addStored("AndroidManifest.xml", "<manifest package=\"lib.widget\"/>")
        zip.addStored("res/values/strings.xml", "<resources/>")
        zip.addStored("classes.jar", jarBytes)
        zip.addStored("assets/説明.txt", "asset")
        zip.addStored("jni/arm64-v8a/libwidget.so", "native")
        zip.addStored("libs/nested/a.jar", jarBytes)
        for name in ["lint.jar", "libs/upper.JAR", "assets/", "jni/arm64-v8a/debug.txt", "../ignored/"] {
            zip.addDeflated(name, compressed: [], uncompressed: [1])
        }
        try withAAR(zip) { aar in
            let dependency = aar.deletingLastPathComponent().appendingPathComponent("external.jar")
            try Data(jarBytes).write(to: dependency)
            let set = try AndroidLibrarySet.prepare([(origin: "fixture", file: aar), (origin: "plain", file: dependency)])
            let directory = set.directory.appendingPathComponent("aar-0")
            #expect(set.jars == ["libs/z.jar", "classes.jar", "libs/nested/a.jar"].map {
                directory.appendingPathComponent($0).path
            } + [dependency.path])
            #expect(try Data(contentsOf: directory.appendingPathComponent("classes.jar")) == Data(jarBytes))
            let library = try #require(set.libraries.first)
            #expect(library.package == "lib.widget")
            #expect(library.manifest?[attribute: "package"] == "lib.widget")
            let resources = try #require(library.resources)
            let assets = try #require(library.assets)
            let nativeLibraries = try #require(library.nativeLibraries)
            #expect(try String(contentsOf: resources.appendingPathComponent("values/strings.xml"), encoding: .utf8)
                == "<resources/>")
            #expect(try String(contentsOf: assets.appendingPathComponent("説明.txt"), encoding: .utf8) == "asset")
            #expect(try String(contentsOf: nativeLibraries.appendingPathComponent("arm64-v8a/libwidget.so"), encoding: .utf8)
                == "native")
        }
    }

    @Test(arguments: ["/ignored.txt", "ignored/../ignored.txt"])
    func rejectsUnsafeFilesBeforeClassifying(_ name: String) throws {
        var zip = ZipArchiveTests.ZipBuilder()
        zip.addDeflated(name, compressed: [], uncompressed: [1])
        try withAAR(zip) { aar in
            let error = #expect(throws: AndroidPackagingError.self) {
                try AndroidLibrarySet.prepare([(origin: "fixture", file: aar)])
            }
            #expect(error?.description == "Android library fixture has an unsafe entry: \(name)")
        }
    }

    @Test
    func readsSelectedPayloadBeforeValidatingLaterPaths() throws {
        var zip = ZipArchiveTests.ZipBuilder()
        zip.addStored("AndroidManifest.xml", "")
        zip.addStored("../ignored.txt", "")
        try withAAR(zip) { aar in
            let error = #expect(throws: AndroidPackagingError.self) {
                try AndroidLibrarySet.prepare([(origin: "fixture", file: aar)])
            }
            #expect(error?.description.hasPrefix("Android library fixture has an invalid manifest: ") == true)
        }
    }

    @Test
    func preparationAttachmentRetainsInputLibraryOwnershipAndDexOrder() throws {
        var jar = ZipArchiveTests.ZipBuilder()
        jar.addStored("META-INF/MANIFEST.MF", "Manifest-Version: 1.0\r\n\r\n")
        var aar = ZipArchiveTests.ZipBuilder()
        aar.addStored("AndroidManifest.xml", "<manifest package=\"lib.widget\"/>")
        aar.addStored("classes.jar", jar.build())
        aar.addStored("libs/extra.jar", jar.build())
        aar.addStored("jni/arm64-v8a/libwidget.so", "native")

        try withAAR(aar) { file in
            var libraries: AndroidLibrarySet? = try AndroidLibrarySet.prepare([(origin: "fixture", file: file)])
            let libraryDirectory = try #require(libraries?.directory)
            let expectedJars = try #require(libraries?.jars)
            let nativeLibraries = libraries?.libraries.compactMap(\.nativeLibraries)
            let expectedNative = try #require(nativeLibraries)
            weak var weakLibraries = libraries
            let options = CompilerOptions(
                moduleName: "Attachment", inputs: [], outputPath: "/unused",
                emit: .dex, target: .hostDefault(), includeStdlib: false
            )
            var inputs: AndroidBuildInputs? = try AndroidBuildInputs.prepare(
                options: options, androidJarPath: "/unused/android.jar",
                libraries: libraries, resourceClassFiles: [], phaseTimer: nil
            )
            weak var weakInputs = inputs
            let context = CompilationContext(options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner())
            #expect(context.androidPreparation == nil)
            context.androidPreparation = AndroidPreparationAttachment(inputs: inputs)
            inputs = nil
            libraries = nil
            #expect(weakInputs != nil)
            #expect(weakLibraries != nil)
            #expect(FileManager.default.fileExists(atPath: libraryDirectory.path))
            #expect(context.androidPreparation?.inputs?.dexJars == expectedJars)
            #expect(context.androidPreparation?.inputs?.nativeLibraryDirectories == expectedNative)
            context.androidPreparation = nil
            #expect(weakInputs == nil)
            #expect(weakLibraries == nil)
            #expect(!FileManager.default.fileExists(atPath: libraryDirectory.path))
        }
    }

    @Test
    func preparationAttachmentSeparatesSelectedAppFallbackAndLibraryRClasses() throws {
        final class Resources: AndroidPreparedResources {
            let toolchain: AndroidToolchain
            let androidJarPath = "/fixture/android.jar"
            let directory = URL(fileURLWithPath: "/fixture/work")
            let unsignedAPK = "/fixture/work/unsigned.apk"
            let classFiles = [("app/R.class", Data([1])), ("app/R$unused.class", Data([2]))]
            let libraryClassFiles = [("lib/R.class", Data([3])), ("lib/R$string.class", Data([4]))]

            init() {
                toolchain = AndroidToolchain(
                    buildToolsDirectory: URL(fileURLWithPath: "/fixture/tools"),
                    d8Path: "/fixture/d8", aapt2Path: nil, zipalignPath: nil,
                    apksignerPath: nil, androidJarPath: androidJarPath
                )
            }
        }
        var resources: Resources? = Resources()
        weak var weakResources = resources
        var attachment: AndroidPreparationAttachment? = AndroidPreparationAttachment(resources: resources)
        resources = nil
        #expect(weakResources != nil)
        #expect(attachment?.resources?.classFiles.map(\.0) == ["app/R.class", "app/R$unused.class"])
        let selected = try #require(attachment?.dexResourceClassFiles(appFallback: [("app/R.class", Data([1]))]))
        #expect(selected.map(\.0) == ["app/R.class", "lib/R.class", "lib/R$string.class"])
        #expect(selected.map(\.1) == [Data([1]), Data([3]), Data([4])])
        attachment = nil
        #expect(weakResources == nil)
    }

    private func withAAR(_ zip: ZipArchiveTests.ZipBuilder, _ body: (URL) throws -> Void) throws {
        let directory = try AndroidBuildTool.makeWorkDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let aar = directory.appendingPathComponent("fixture.aar")
        try Data(zip.build()).write(to: aar)
        try body(aar)
    }
}

@Suite("Driver.AndroidResourceOverlayPlan")
struct AndroidResourceOverlayPlanTests {
    @Test
    func dependencyResourcesReverseAndApplicationIsLast() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["z.lib", nil, "a.lib"],
            appPackage: "app",
            hasAppResources: true
        )
        #expect(plan.resourceInputOrder == [2, 1, 0, 3])
        #expect(plan.appResourceInput == .overlay)
        #expect(plan.generatesR)
    }

    @Test
    func dependencyResourcesHaveNoApplicationMarkerWithoutAppResources() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["z.lib", nil, "a.lib"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.resourceInputOrder == [2, 1, 0])
        #expect(plan.appResourceInput == .none)
        #expect(plan.generatesR)
    }

    @Test
    func applicationOnlyAndEmptyInputsDecodeBaseAndNoResourceClasses() {
        let applicationOnly = androidResourceOverlayPlanWithLean(
            resourcePackages: [],
            appPackage: "app",
            hasAppResources: true
        )
        #expect(applicationOnly.appResourceInput == .base)
        let empty = androidResourceOverlayPlanWithLean(
            resourcePackages: [],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(!empty.generatesR)
    }

    @Test
    func packageOrderingIsPrefixAware() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["lib2", "lib.feature", "lib"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.extraPackageIndices == [2, 1, 0])
    }

    @Test
    func packageOrderingMatchesSwiftCanonicalStringOrdering() {
        let packages = ["a\u{301}", "b", "az", "é", "e\u{301}z", "lib", "lib.feature", "lib2"]
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: packages,
            appPackage: "app",
            hasAppResources: false
        )
        let expected = packages.indices.sorted { packages[$0] < packages[$1] }
        #expect(plan.extraPackageIndices == expected)
    }

    @Test
    func canonicallyEquivalentPackageNamesDeduplicate() {
        let plan = androidResourceOverlayPlanWithLean(
            resourcePackages: ["á", "a\u{301}", "z"],
            appPackage: "app",
            hasAppResources: false
        )
        #expect(plan.extraPackageIndices == [2, 0])
    }
}

@Suite("Driver.AndroidXMLAttributeOrder")
struct AndroidXMLAttributeOrderTests {
    @Test
    func parsingUsesTheAttributeOrderWhenSerializing() throws {
        let root = try AndroidXMLElement.parse(Data("""
            <manifest z="last" package="pkg" xmlns\u{0345}="ordinary" xmlns:android="ns" a="first">
              <application z="last" android:name=".App" android:name2="ordinary" />
              <empty />
              <single attr="value" />
            </manifest>
            """.utf8))
        #expect(root.serialized() == """
            <?xml version="1.0" encoding="utf-8"?>
            <manifest xmlns:android="ns" package="pkg" a="first" xmlns\u{0345}="ordinary" z="last">
                <application android:name=".App" android:name2="ordinary" z="last" />
                <empty />
                <single attr="value" />
            </manifest>

            """)
    }
}

@Suite("Driver.AndroidXMLEscape")
struct AndroidXMLEscapeTests {
    @Test
    func serializationEscapesDelimitersBeforeCombiningMarks() throws {
        let mark = "\u{301}"
        let value = "日本語 &\(mark)<\(mark)>\(mark)\"\(mark) ' e\(mark) 😀"
        let escaped = "日本語 &amp;\(mark)&lt;\(mark)&gt;\(mark)&quot;\(mark) ' e\(mark) 😀"
        let root = AndroidXMLElement(name: "manifest", attributes: [("label", value)])
        root.text = value

        let serialized = root.serialized()
        let expected = """
        <?xml version="1.0" encoding="utf-8"?>
        <manifest label="\(escaped)">\(escaped)</manifest>

        """
        #expect(serialized.utf8.elementsEqual(expected.utf8))

        let parsed = try AndroidXMLElement.parse(Data(serialized.utf8))
        let label = try #require(parsed[attribute: "label"])
        #expect(label.utf8.elementsEqual(value.utf8))
        #expect(parsed.text.utf8.elementsEqual(value.utf8))
    }

    @Test
    func serializationPreservesEmptyAndOrdinaryValues() throws {
        let value = "a&<>\"]]> &amp; '"
        let escaped = "a&amp;&lt;&gt;&quot;]]&gt; &amp;amp; '"
        let root = AndroidXMLElement(name: "root", attributes: [("empty", ""), ("value", value)])
        root.text = value

        let serialized = root.serialized()
        #expect(serialized.contains("<root empty=\"\" value=\"\(escaped)\">\(escaped)</root>"))

        let parsed = try AndroidXMLElement.parse(Data(serialized.utf8))
        #expect(parsed[attribute: "empty"] == "")
        #expect(parsed[attribute: "value"] == value)
        #expect(parsed.text == value)
    }

    private func parse(_ text: String) throws -> AndroidXMLElement {
        try AndroidXMLElement.parse(Data(text.utf8))
    }

    private func errorDescription(_ text: String) -> String? {
        do {
            _ = try parse(text)
            return nil
        } catch let error as AndroidPackagingError {
            return String(describing: error)
        } catch {
            return nil
        }
    }

    @Test
    func xmlReaderUsesDecodedEntitiesInTextAndAttributes() throws {
        let root = try parse(#"<a x="前😀&quot;&apos;&amp;&lt;&gt;後">日本語&#128512;&#x1F600;&amp;末</a>"#)
        #expect(root[attribute: "x"] == "前😀\"'&<>後")
        #expect(root.text == "日本語😀😀&末")
    }

    @Test
    func xmlReaderRejectsInvalidScalarReferences() {
        for entity in ["&#55296;", "&#xD800;", "&#xDFFF;", "&#x110000;", "&#4294967296;"] {
            #expect(errorDescription("<a>\(entity)</a>")?.contains("unknown entity") == true)
        }
    }

    @Test
    func xmlReaderDistinguishesUnknownNamesAndMissingSemicolons() {
        #expect(errorDescription("<a>&nope;</a>")?.contains("unknown entity &nope;") == true)
        #expect(errorDescription("<a>&amp</a>")?.contains("expected ';'") == true)
        #expect(errorDescription("<a>&abcdefghijkl;</a>")?.contains("unknown entity") == true)
        #expect(errorDescription("<a>&abcdefghijklm;</a>")?.contains("expected ';'") == true)
    }

    @Test
    func serializationMatchesGoldenForEscapingAttributesAndNestedIndentation() {
        let root = AndroidXMLElement(name: "manifest", attributes: [
            ("z", "&amp;"),
            ("a", "<![CDATA[x]]>\"é🙂"),
        ])
        root.text = "  <![CDATA[y]]> & é🙂\n"
        let child = AndroidXMLElement(name: "uses-feature", attributes: [("android:name", "café")])
        child.text = "  child <text>  "
        let empty = AndroidXMLElement(name: "empty")
        child.children.append(empty)
        root.children.append(child)

        #expect(root.serialized() ==
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" +
            "<manifest z=\"&amp;amp;\" a=\"&lt;![CDATA[x]]&gt;&quot;é🙂\">&lt;![CDATA[y]]&gt; &amp; é🙂\n" +
            "    <uses-feature android:name=\"café\">child &lt;text&gt;\n" +
            "        <empty />\n" +
            "    </uses-feature>\n" +
            "</manifest>\n")
    }

    @Test
    func unicodeWhitespaceIsTrimmedLikeTheSwiftWriter() {
        let element = AndroidXMLElement(name: "space")
        element.text = "\u{a0}\u{2007}\u{200b}\u{2028}x\u{3000}\u{a0}\u{200b}"
        #expect(element.serialized().contains("<space>x</space>"))
    }

    @Test
    func roundtripPreservesSpecialTextAttributesAndNestedStructure() throws {
        let root = AndroidXMLElement(name: "manifest", attributes: [("xmlns:android", "&\""), ("package", "é🙂")])
        root.text = "  alpha & beta  "
        let child = AndroidXMLElement(name: "application", attributes: [("android:name", "<Main>")])
        child.text = "omega"
        root.children.append(child)

        let reparsed = try AndroidXMLElement.parse(Data(root.serialized().utf8))
        #expect(reparsed.attributes.map { "\($0.0)=\($0.1)" } == root.attributes.map { "\($0.0)=\($0.1)" })
        #expect(reparsed.text.trimmingCharacters(in: .whitespacesAndNewlines) == "alpha & beta")
        #expect(reparsed.child("application")?.attributes.map { "\($0.0)=\($0.1)" } == child.attributes.map { "\($0.0)=\($0.1)" })
        #expect(reparsed.child("application")?.text.trimmingCharacters(in: .whitespacesAndNewlines) == "omega")
    }
}
