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
