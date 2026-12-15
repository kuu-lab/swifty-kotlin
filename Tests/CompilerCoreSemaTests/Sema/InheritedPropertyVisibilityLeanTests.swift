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
    func firstDeclaredSupertypeWinsAcrossDiamondAndCyclesTerminate() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let value = interner.intern("value")

        func defineOwner(_ name: String) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: .interface, name: interned, fqName: [interned], declSite: nil, visibility: .public)
        }

        func defineProperty(in owner: SymbolID, visibility: Visibility) throws -> SymbolID {
            let ownerName = try #require(symbols.symbol(owner)?.name)
            let id = symbols.define(
                kind: .property, name: value, fqName: [ownerName, value], declSite: nil, visibility: visibility
            )
            symbols.setParentSymbol(owner, for: id)
            return id
        }

        let root = defineOwner("Root")
        let left = defineOwner("Left")
        let right = defineOwner("Right")
        let leaf = defineOwner("Leaf")
        let shared = try defineProperty(in: root, visibility: .protected)
        _ = try defineProperty(in: left, visibility: .private)
        let rightProperty = try defineProperty(in: right, visibility: .internal)
        let property = try defineProperty(in: leaf, visibility: .public)
        symbols.setDirectSupertypes([root], for: left)
        symbols.setDirectSupertypes([root], for: right)

        symbols.setDirectSupertypes([left, right], for: leaf)
        #expect(LeanParser.inheritedPropertyVisibility(of: property, symbols: symbols) { _ in nil } == .protected)

        symbols.setDirectSupertypes([right, left], for: leaf)
        #expect(LeanParser.inheritedPropertyVisibility(of: property, symbols: symbols) { _ in nil } == .internal)

        symbols.setDirectSupertypes([left], for: root)
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let implicit = PropertyDecl(
            range: SourceRange(start: location, end: location), name: value, modifiers: [.override], type: nil
        )
        #expect(LeanParser.inheritedPropertyVisibility(of: property, symbols: symbols) {
            $0 == rightProperty || $0 == shared ? implicit : nil
        } == nil)

        symbols.setDirectSupertypes([leaf], for: root)
        #expect(LeanParser.inheritedPropertyVisibility(of: property, symbols: symbols) {
            $0 == rightProperty || $0 == shared ? implicit : nil
        } == nil)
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
