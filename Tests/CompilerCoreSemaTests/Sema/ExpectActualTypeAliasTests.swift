@testable import CompilerCore
@testable import CompilerTestSupport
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
