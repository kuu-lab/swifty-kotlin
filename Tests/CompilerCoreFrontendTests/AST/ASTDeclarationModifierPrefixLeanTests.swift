#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ASTDeclarationModifierPrefixLeanTests {
    @Test
    func softConstructorAndInitDoNotActAsModifiersOrBoundaries() throws {
        let tokens = [
            syntheticToken(.keyword(.private), offset: 0, width: 7),
            syntheticToken(.softKeyword(.constructor), offset: 8, width: 11),
            syntheticToken(.softKeyword(.`init`), offset: 20, width: 4),
            syntheticToken(.keyword(.public), offset: 25, width: 6),
            syntheticToken(.keyword(.class), offset: 32, width: 5),
        ]
        let scan = try #require(LeanParser.scanASTDeclarationModifierPrefix(tokens))
        #expect(scan.stopIndex == 4)
        #expect(scan.modifierIndices == [0, 3])
        #expect(scan.repeatedIndices == [])
    }

    @Test
    func funInterfaceKeepsPrivateAndFunInTheAST() throws {
        let source = "private fun interface I { fun run() }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let interfaceDecl = try #require(firstInterfaceDecl(named: "I", in: ast, interner: context.interner))
        #expect(interfaceDecl.modifiers == [.private, .funModifier])
        #expect(interfaceDecl.isFunInterface)
    }

    @Test
    func repeatedDeclarationModifierKeepsTheLaterTokenRange() throws {
        let source = "private private fun f() {}"
        let context = try buildASTModule(from: source, includeStdlib: false).1
        let repeated = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0448" }
        #expect(repeated.count == 1)
        let diagnostic = try #require(repeated.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(diagnostic.message == "repeated 'private'.")
        #expect(range.start.offset == 8)
        #expect(range.end.offset == 15)
    }

    @Test
    func overrideRangeSkipsNestedAnnotationTokens() throws {
        let source = "annotation class Ann(val value: Int)\nclass C { @Ann(override) override fun f() {} }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))
        let range = try #require(function.overrideKeywordRange)
        let bytes = Array(source.utf8)
        #expect(String(decoding: bytes[range.start.offset..<range.end.offset], as: UTF8.self) == "override")
        #expect(range.start.offset == utf8Offsets(of: "override", in: source).last)
    }

    @Test
    func nestedAnnotationAndContextTokensDoNotEnterTheProductionModifierPrefix() throws {
        let source = """
        @Ann(private, override) internal class C
        context(x: Int) private fun f() {}
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let classDecl = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))
        #expect(classDecl.modifiers == [.internal])
        #expect(function.modifiers == [.private])
    }

    private func syntheticToken(_ kind: TokenKind, offset: Int, width: Int) -> Token {
        let file = FileID(rawValue: 0)
        return Token(
            kind: kind,
            range: SourceRange(
                start: SourceLocation(file: file, offset: offset),
                end: SourceLocation(file: file, offset: offset + width)
            )
        )
    }

    private func utf8Offsets(of needle: String, in source: String) -> [Int] {
        let bytes = Array(source.utf8)
        let needleBytes = Array(needle.utf8)
        guard needleBytes.count <= bytes.count else { return [] }
        return (0...(bytes.count - needleBytes.count)).filter { offset in
            Array(bytes[offset..<(offset + needleBytes.count)]) == needleBytes
        }
    }
}
#endif
