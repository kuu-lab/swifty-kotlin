#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumEntryInitBlockTests {
    @Test
    func initBlockInitializesEntryPropertiesInDeclarationOrder() throws {
        let source = """
        enum class E {
            A {
                val before = 40
                val value: Int
                init { value = before + 2 }
                val after = value
            }
        }
        """
        let ctx = try semaContext(source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let enumDeclID = try #require(ast.files.first?.topLevelDecls.first)
        let enumDecl = try #require(ast.arena.decl(enumDeclID))
        guard case let .classDecl(decl) = enumDecl else {
            Issue.record("Expected an enum class declaration")
            return
        }
        let entry = try #require(decl.enumEntries.first)
        #expect(entry.initBlocks.count == 1)
        #expect(entry.classBodyInitOrder == [
            .property(0), .property(1), .initBlock(0), .property(2)
        ])
    }

    @Test
    func incompleteEntryInitializationPathsAreRejected() throws {
        let ctx = try semaContext("""
        enum class E {
            A {
                val value: Int
                init { if (true) value = 1 }
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0424", atLeast: true)])

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0424" })
    }

    @Test
    func entryPropertyWithoutInitializerOrInitBlockIsRejected() throws {
        let ctx = try semaContext("enum class E { A { val value: Int } }", expecting: [.error("KSWIFTK-SEMA-0424", atLeast: true)])

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0424" })
    }

    private func semaContext(
        _ source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try CompilerTestSupport.semaContext(
            from: source,
            expecting: expected,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
