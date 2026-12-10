#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ASTDeclarationModifierPrefixLeanTests {
    @Test(arguments: [
        "private public class C",
        "private private class C",
        "private enum class C",
        "private companion object C",
        "private val x = 1",
        "private typealias T = X",
        "private fun interface I { fun run() }",
        "private fun private interface I",
        "@Ann(nested = call(private, override), other = [public]) private override class C",
        "@pkg.private.Annot private class C",
        "private . public class C",
        "@Ann({ private }, [override]) public class C",
        "@Ann<private> public class C",
        "context(x: Int) private fun f() {}",
        "private constructor class C",
        ") private class C",
        "private \"${override}\" class C",
    ])
    func scanMatchesPreviousSwift(source: String) throws {
        let tokens = Array(lex(source).tokens.dropLast())
        let modifierScan = try #require(LeanParser.scanASTDeclarationModifierPrefix(tokens))
        let legacyModifiers = legacyModifierScan(tokens: tokens)
        #expect(modifierScan.stopIndex == legacyModifiers.stop)
        #expect(modifierScan.modifierIndices == legacyModifiers.modifiers)
        #expect(modifierScan.repeatedIndices == legacyModifiers.repeated)
        #expect(modifierScan.targetIndex == nil)

        for target in [Keyword.override, .fun, .private, .class, .interface] {
            let targetScan = try #require(LeanParser.scanASTDeclarationModifierPrefix(tokens, target: target))
            #expect(targetScan.targetIndex == legacyTargetIndex(tokens: tokens, target: target))
        }
    }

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

    private struct LegacyModifierScan {
        let stop: Int
        let modifiers: [Int]
        let repeated: [Int]
    }

    private func legacyModifierScan(tokens: [Token]) -> LegacyModifierScan {
        let builder = BuildASTPhase()
        var modifiers: Modifiers = []
        var modifierIndices: [Int] = []
        var repeatedIndices: [Int] = []
        var depth = BuildASTPhase.BracketDepth()
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            depth.track(token.kind)
            if depth.isAtTopLevel, case let .keyword(keyword) = token.kind {
                switch keyword {
                case .fun:
                    if let nextKeywordIndex = builder.firstTopLevelKeywordIndex(in: tokens, after: index),
                       case .keyword(.interface) = tokens[nextKeywordIndex].kind {
                        if modifiers.insert(.funModifier).inserted {
                            modifierIndices.append(index)
                        }
                        index += 1
                        continue
                    }
                    return LegacyModifierScan(stop: index, modifiers: modifierIndices, repeated: repeatedIndices)
                case .class, .object, .interface, .val, .var, .typealias:
                    return LegacyModifierScan(stop: index, modifiers: modifierIndices, repeated: repeatedIndices)
                default:
                    break
                }
            }
            if depth.isAtTopLevel, let modifier = builder.modifier(from: token) {
                let isQualifiedNameSegment =
                    (index > 0 && tokens[index - 1].kind == .symbol(.dot))
                    || (index + 1 < tokens.count && tokens[index + 1].kind == .symbol(.dot))
                if !isQualifiedNameSegment {
                    if modifiers.insert(modifier).inserted {
                        modifierIndices.append(index)
                    } else {
                        repeatedIndices.append(index)
                    }
                }
            }
            index += 1
        }
        return LegacyModifierScan(stop: tokens.count, modifiers: modifierIndices, repeated: repeatedIndices)
    }

    private func legacyTargetIndex(tokens: [Token], target: Keyword) -> Int? {
        var depth = BuildASTPhase.BracketDepth()
        for index in tokens.indices {
            let token = tokens[index]
            depth.track(token.kind)
            if depth.isAtTopLevel, case let .keyword(keyword) = token.kind {
                if keyword == target {
                    return index
                }
                switch keyword {
                case .fun, .class, .object, .interface, .val, .var, .typealias:
                    return nil
                default:
                    break
                }
            }
        }
        return nil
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
