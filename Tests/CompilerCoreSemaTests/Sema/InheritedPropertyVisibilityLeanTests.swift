#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct InheritedPropertyVisibilityLeanTests {
    @Test
    func inheritedProtectedVisibilitySkipsPrivateShadowAcrossMultipleGenerations() throws {
        _ = try semaContext(
            from: """
            interface PrivateShadow {
                private val value: Int get() = 0
            }
            open class Base {
                protected open var value: Int = 1
            }
            open class Middle : Base() {
                override var value: Int = 2
            }
            class Leaf : PrivateShadow, Middle() {
                override var value: Int = 3
                    public set
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0477", containing: "setter visibility cannot be more permissive")],
            includeStdlib: false
        )
    }

    @Test
    func explicitIntermediateVisibilityStopsInheritance() throws {
        _ = try semaContext(
            from: """
            open class Base {
                protected open var value: Int = 1
            }
            open class Middle : Base() {
                public override var value: Int = 2
            }
            class Leaf : Middle() {
                override var value: Int = 3
                    public set
            }
            """,
            includeStdlib: false
        )
    }

    @Test
    func importedProtectedPropertyRetainsSetterDiagnostic() throws {
        let producer = try semaContext(
            from: """
            package visibilityfixture
            open class Base {
                protected open var value: Int = 1
            }
            """,
            moduleName: "VisibilityLibrary",
            includeStdlib: false
        )
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "VisibilityLibrary",
            interner: producer.interner, functionLinkNames: [:], includeSynthetic: false
        ).filter { $0.fqName == "visibilityfixture" || $0.fqName.hasPrefix("visibilityfixture.") }
        try #require(records.contains { $0.fqName == "visibilityfixture.Base.value" })

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion":2,"moduleName":"VisibilityLibrary","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"))

        try withTemporaryFile(contents: """
        import visibilityfixture.Base
        class Leaf : Base() {
            override var value: Int = 2
                public set
        }
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], moduleName: "VisibilityConsumer", searchPaths: [directory.path], includeStdlib: false
            )
            try runSema(ctx)
            assertExpectedDiagnostics(
                [.error("KSWIFTK-SEMA-0477", containing: "setter visibility cannot be more permissive")],
                in: ctx
            )
        }
    }
}
#endif
