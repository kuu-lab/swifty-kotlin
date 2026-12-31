@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExpectActualTypeAliasTests {
    @Test
    func linksNestedMembersThroughMultipleAliases() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect class Platform
            expect class Surface {
                class Nested
                fun value(): Int
            }
            """,
            """
            package sample.kmp
            actual typealias Surface = First
            typealias First = Second
            typealias Second = Platform
            actual class Platform {
                class Nested
                fun value(): Int = 7
            }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = ["sample", "kmp"].map(ctx.interner.intern)
        func find(_ path: [String], where matches: (SemanticSymbol) -> Bool) throws -> SymbolID {
            try #require(sema.symbols.lookupAll(fqName: prefix + path.map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first(where: matches)?.id)
        }
        let platform = try find(["Platform"]) { $0.flags.contains(.actualDeclaration) }
        let surface = try find(["Surface"]) { $0.flags.contains(.expectDeclaration) }
        let alias = try find(["Surface"]) { $0.kind == .typeAlias }
        #expect(sema.symbols.actualSymbol(for: surface) == alias)
        for member in ["Nested", "value"] {
            let expect = try find(["Surface", member]) { sema.symbols.parentSymbol(for: $0.id) == surface }
            let actual = try find(["Platform", member]) { sema.symbols.parentSymbol(for: $0.id) == platform }
            #expect(sema.symbols.actualSymbol(for: expect) == actual)
        }
    }

    @Test(arguments: ["Platform?", "Intermediate"])
    func rejectsNullableActualTypeAlias(underlying: String) throws {
        _ = try semaContext(from: [
            "package sample.kmp; expect class Surface",
            """
            package sample.kmp
            class Platform
            typealias Intermediate = Platform?
            actual typealias Surface = \(underlying)
            """,
        ], expecting: [.error("KSWIFTK-MPP-UNRESOLVED", containing: "'sample.kmp.Surface'")],
            includeStdlib: false)
    }

    @Test
    func rejectsMemberWithDifferentKind() throws {
        _ = try semaContext(from: [
            "package sample.kmp; expect class Surface { fun value(): Int }",
            """
            package sample.kmp
            actual typealias Surface = Platform
            class Platform { val value: Int = 7 }
            """,
        ], expecting: [.error("KSWIFTK-MPP-UNRESOLVED", containing: "'sample.kmp.Surface.value'")],
            includeStdlib: false)
    }

    @Test
    func rejectsCyclicActualTypeAlias() throws {
        _ = try semaContext(from: [
            "package sample.kmp; expect class Surface",
            """
            package sample.kmp
            actual typealias Surface = First
            typealias First = Second
            typealias Second = First
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-ALIAS-CYCLE", count: 3),
            .error("KSWIFTK-MPP-UNRESOLVED", containing: "'sample.kmp.Surface'"),
        ], includeStdlib: false)
    }
}

#if canImport(Testing)
@Suite
struct ExpectActualResolutionTests {
    private static let missing = "KSWIFTK-MPP-UNRESOLVED"
    private static let optionalExpectationAnnotation = """
    package kotlin
    annotation class OptionalExpectation
    """

    @Test
    func sourceChecksTopLevelExpectsBeforeAliasAndNestedMembers() throws {
        let ctx = try semaContext(from: [
            Self.optionalExpectationAnnotation,
            """
            package mpp
            expect object ZMissing { fun child(): Int }
            expect object AMissing
            @kotlin.OptionalExpectation
            expect annotation class Marker(val value: Int)
            expect class Api {
                fun pick(value: Int): Int
                fun resolved(value: Int): Int
            }
            """,
            """
            package mpp
            class Platform {
                fun pick(value: String): Int = 1
                fun pick(value: Boolean): Int = 2
                fun resolved(value: String): Int = 3
                fun resolved(value: Int): Int = 4
            }
            actual typealias Api = Platform
            """,
        ], expecting: [
            .error(Self.missing, containing: "'mpp.ZMissing'."),
            .error(Self.missing, containing: "'mpp.AMissing'."),
            .error(Self.missing, containing: "'mpp.ZMissing.child'."),
            .error(Self.missing, containing: "'mpp.Api.pick'. Found 2 actual candidates"),
        ], includeStdlib: false)

        let messages = ctx.errorDiagnostics.map(\.message)
        let orderedNames = ["ZMissing", "AMissing", "ZMissing.child", "Api.pick"]
        #expect(zip(messages, orderedNames).allSatisfy { $0.contains("'mpp.\($1)'.") }, "\(messages)")

        let sema = try #require(ctx.sema)
        let resolved = try #require(declarations("mpp.Api.resolved", in: ctx).first)
        let actual = try #require(sema.symbols.actualSymbol(for: resolved.id))
        let signature = try #require(sema.symbols.functionSignature(for: actual))
        #expect(signature.parameterTypes == [sema.types.intType])
        let platformOverloads = try declarations("mpp.Platform.resolved", in: ctx)
        #expect(platformOverloads.contains { $0.id == actual })
    }

    @Test
    func commonModuleReportsWrongKindDirectActualAndSuppressesMissingOptionalActual() throws {
        let ctx = try semaContext(from: [
            Self.optionalExpectationAnnotation,
            """
            package mpp
            expect object Missing
            expect object WrongKind
            @kotlin.OptionalExpectation
            expect annotation class Marker
            """,
            """
            package mpp
            actual fun WrongKind(): Int = 0
            actual fun Marker(): Int = 0
            """,
        ], expecting: [
            .error(Self.missing, containing: "'mpp.WrongKind'. No actual candidates"),
        ], frontendFlags: ["common-module"], includeStdlib: false)

        #expect(ctx.errorDiagnostics.count == 1)
    }

    @Test(arguments: [false, true])
    func klibCandidatesRespectOriginOptionalityAndDiagnosticOrder(commonModule: Bool) throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library) }

        try withTemporaryFile(contents: """
        package mpp
        actual fun overloaded(): Int = 1
        actual fun overloaded(value: Int): Int = value
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                searchPaths: [library.path],
                frontendFlags: commonModule ? ["common-module"] : [],
                includeStdlib: false
            )
            try runSema(ctx)

            let sema = try #require(ctx.sema)
            let overloads = try declarations("mpp.overloaded", in: ctx)
            let expected = try #require(overloads.first { $0.flags.contains(.expectDeclaration) })
            let importedActual = try #require(overloads.first {
                $0.flags.contains([.actualDeclaration, .importedLibrary])
            })
            let selected = try #require(sema.symbols.actualSymbol(for: expected.id))
            #expect(selected != importedActual.id)
            #expect(sema.symbols.functionSignature(for: selected)?.parameterTypes.isEmpty == true)

            let marker = try #require(declarations("mpp.Marker", in: ctx).first)
            #expect(marker.flags.contains([.expectDeclaration, .importedLibrary]))
            #expect(sema.symbols.actualSymbol(for: marker.id) == nil)

            let topLevel = try ["Owner", "zMissing", "aMissing", "importedOnly"].map { name in
                let symbol = try #require(declarations("mpp.\(name)", in: ctx).first { $0.flags.contains(.expectDeclaration) })
                let depth = sema.symbols.parentSymbol(for: symbol.id) == nil ? 0 : 1
                return (name: name, depth: depth, id: symbol.id.rawValue)
            }
            let owner = try #require(topLevel.first { $0.name == "Owner" })
            let nested = try #require(declarations("mpp.Owner.child", in: ctx).first)
            #expect(sema.symbols.parentSymbol(for: nested.id)?.rawValue == owner.id)
            let names = topLevel.sorted { ($0.depth, $0.id) < ($1.depth, $1.id) }.map(\.name) + ["Owner.child"]
            let diagnostics = ctx.errorDiagnostics
            if commonModule {
                #expect(diagnostics.isEmpty)
            } else {
                #expect(diagnostics.map(\.code) == Array(repeating: Self.missing, count: names.count))
                let expectedMessages = names.map { name in
                    "Missing matching 'actual' declaration for expect symbol 'mpp.\(name)'. No actual candidates found with same FQ name."
                }
                #expect(diagnostics.map(\.message) == expectedMessages)
            }
        }
    }

    private func declarations(_ name: String, in ctx: CompilationContext) throws -> [SemanticSymbol] {
        let symbols = try #require(ctx.sema?.symbols)
        let fqName = name.split(separator: ".").map { ctx.interner.intern(String($0)) }
        return symbols.lookupAll(fqName: fqName).compactMap { symbols.symbol($0) }
    }

    private func makeLibrary() throws -> URL {
        let records = [
            MetadataRecord(kind: .class, mangledName: "common_owner", fqName: "mpp.Owner", isExpect: true),
            MetadataRecord(kind: .function, mangledName: "common_child", fqName: "mpp.Owner.child", typeSignature: "F0<I>", isExpect: true),
            MetadataRecord(kind: .function, mangledName: "common_z", fqName: "mpp.zMissing", typeSignature: "F0<I>", isExpect: true),
            MetadataRecord(kind: .function, mangledName: "common_a", fqName: "mpp.aMissing", typeSignature: "F0<I>", isExpect: true),
            MetadataRecord(
                kind: .annotationClass, mangledName: "common_marker", fqName: "mpp.Marker",
                annotations: [MetadataAnnotationRecord(annotationFQName: "kotlin.OptionalExpectation")],
                isExpect: true
            ),
            MetadataRecord(kind: .function, mangledName: "common_overload", fqName: "mpp.overloaded", typeSignature: "F0<I>", isExpect: true),
            MetadataRecord(kind: .function, mangledName: "platform_overload", fqName: "mpp.overloaded", typeSignature: "F0<I>", isActual: true),
            MetadataRecord(kind: .function, mangledName: "common_imported", fqName: "mpp.importedOnly", typeSignature: "F0<I>", isExpect: true),
            MetadataRecord(kind: .function, mangledName: "platform_imported", fqName: "mpp.importedOnly", typeSignature: "F0<I>", isActual: true),
        ]
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        do {
            let manifest = """
            { "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "Common", "metadata": "metadata.bin" }
            """
            let metadata = MetadataEncoder().serializeCompactIndexed(records)
            try manifest.write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            try metadata.write(to: library.appendingPathComponent("metadata.bin"), options: .atomic)
            return library
        } catch {
            try? FileManager.default.removeItem(at: library)
            throw error
        }
    }

    @Test func matchesNestedExpectActualFunctionAndClassTypes() throws {
        let ctx = makeContextFromSources([
            """
            package sample.kmp
            import kotlin.reflect.KClass

            interface Marker

            expect class Composite<T : Marker> {
                fun apply(
                    handler: context(Marker) suspend T?.(List<out T?>) -> T?,
                    type: KClass<T>
                ): KClass<T>
            }
            """,
            """
            package sample.kmp
            import kotlin.reflect.KClass

            actual class Composite<U : Marker> {
                actual fun apply(
                    handler: context(Marker) suspend U?.(List<out U?>) -> U?,
                    type: KClass<U>
                ): KClass<U> = type
            }
            """,
        ])

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics for matching nested types: \(errors)")
        let sema = try #require(ctx.sema)
        let owner = ["sample", "kmp", "Composite"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: owner).compactMap { sema.symbols.symbol($0) }
        let expectSymbol = try #require(declarations.first { $0.flags.contains(.expectDeclaration) })
        let actualSymbol = try #require(declarations.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expectSymbol.id) == actualSymbol.id)
    }

    @Test func rejectsExpectActualFunctionTypesWithDifferentSuspendShape() throws {
        let ctx = makeContextFromSources([
            """
            package sample.kmp
            expect class Platform {
                fun accept(block: suspend () -> Unit)
            }
            """,
            """
            package sample.kmp
            actual class Platform {
                actual fun accept(block: () -> Unit) {}
            }
            """,
        ])

        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-MPP-UNRESOLVED" }, "Expected a type-shape mismatch: \(errors)")
    }
}

@Suite
struct OrphanActualDiagnosticsTests {
    @Test
    func reportsOrphanOverloadsAndOwnerAtTheirDeclarationSites() throws {
        let source = """
            package platform
            actual fun missing(value: Int): Int = value
            actual fun missing(value: String): String = value
            actual class Owner {
                actual fun member(): Int = 1
            }
            """
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-0410", count: 3)],
            includeStdlib: false
        )
        let lines = ctx.errorDiagnostics.compactMap(\.primaryRange).map {
            ctx.sourceManager.lineColumn(of: $0.start).line
        }
        #expect(lines.sorted() == [2, 3, 4])
    }

    @Test
    func sameNameExpectUsesSignatureDiagnosticsAndKeepsOverloadLinks() throws {
        _ = try semaContext(
            from: [
                """
                package platform
                expect fun value(input: Int): Int
                expect fun value(input: String): String
                expect fun incompatible(input: Int): Int
                """,
                """
                package platform
                actual fun value(input: Int): Int = input
                actual fun value(input: String): String = input
                actual fun incompatible(input: String): String = input
                """,
                """
                package other
                actual fun value(input: Int): Int = input
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "none were compatible"),
                .error("KSWIFTK-SEMA-0410"),
            ],
            includeStdlib: false
        )
    }

    @Test(arguments: [SourceOrigin.bundledStdlib, .residualStdlib])
    func bundledActualWithoutExpectIsExempt(origin: SourceOrigin) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        let source = "actual fun bundledValue(): Int = 1"
        let file = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin)
        try runSema(ctx)
        assertExpectedDiagnostics([], in: ctx)
        let symbols = try #require(ctx.sema?.symbols)
        let actuals = symbols.lookupAll(fqName: [ctx.interner.intern("bundledValue")]).compactMap(symbols.symbol)
        #expect(actuals.contains { $0.flags.contains(.actualDeclaration) && $0.declSite?.start.file == file })
    }

}
#endif

#if canImport(Testing)
@Suite
struct ConstructorPropertyActualTests {
    @Test(arguments: [
        "class C(actual val x: Int)",
        "class C(actual var x: Int)",
        "data class C(actual val id: Int, actual var size: Int)",
        "class Outer { class C(actual val x: Int) }",
    ])
    func constructorPropertyActualDoesNotRequireAnExpect(source: String) throws {
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func orphanDiagnosticsStayOnOrdinaryPropertiesAfterAConstructorProperty() throws {
        let ctx = try semaContext(
            from: """
            class C(actual val x: Int) {
                actual val body: Int = 1
            }
            actual val top: Int = 1
            """,
            expecting: [.error("KSWIFTK-SEMA-0410", count: 2)],
            includeStdlib: false
        )
        let lines = ctx.errorDiagnostics.compactMap(\.primaryRange).map {
            ctx.sourceManager.lineColumn(of: $0.start).line
        }
        #expect(lines.sorted() == [2, 4])
    }
}
#endif
