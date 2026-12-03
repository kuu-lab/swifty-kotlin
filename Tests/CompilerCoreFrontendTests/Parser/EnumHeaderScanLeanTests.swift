#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumHeaderScanLeanTests {
    private func parseMembers(_ source: String) -> (kinds: [SyntaxKind], diagnostics: DiagnosticEngine, interner: StringInterner) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let (arena, root) = parser.parseFile()
        let declarations = arena.children(of: root).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        guard let declaration = declarations.first else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let body = arena.children(of: declaration).compactMap { child -> NodeID? in
            guard case let .node(id) = child, arena.node(id).kind == .block else { return nil }
            return id
        }.first
        guard let body else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let members = arena.children(of: body).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        return (members.map { arena.node($0).kind }, lexed.diagnostics, lexed.interner)
    }

    @Test
    func plainEnumEntriesParse() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByObjectLiteralBodyIsNotEnumBody() throws {
        // The braces of the object literal are delegate content; the enum body follows.
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by object : I {} { A, B }")
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByWhenBraceContinuesDelegate() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by when (x) { else -> obj } { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func bracesInsideDelegationTypeArgumentsDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I<out X> { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func bracesInsideLambdaArgumentDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by lazy({ obj }) { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func commaSeparatedSupertypesEndAtBraceBy() throws {
        // After a comma a brace is the enum body, not a delegate continuation.
        let (kinds, diagnostics, _) = parseMembers("enum class E : J, I { A }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry])
    }
}
#endif
