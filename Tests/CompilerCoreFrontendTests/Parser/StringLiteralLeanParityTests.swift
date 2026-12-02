#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct StringLiteralLeanParityTests {
    struct Case: CustomStringConvertible {
        let source: String
        let interpolation: LeanParser.StringInterpolationKind
        let stop: LeanParser.StringScanStop
        var diagnosticCodes: [String] = []

        var description: String { source.debugDescription }
        var comment: Comment { Comment(rawValue: description) }
    }

    @Test(arguments: [
        Case(source: "\"plain\"; tail", interpolation: .none, stop: .closingQuote),
        Case(source: "\"$name ${value}\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(
            source: "\"${}\"; tail", interpolation: .expression, stop: .closingQuote,
            diagnosticCodes: ["KSWIFTK-PARSE-0004"]
        ),
        Case(source: "\"${\"nested\" + value}\"; tail", interpolation: .expression, stop: .closingQuote),
        Case(source: "\"\"\"$name ${\"nested\" + value}\"\"\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "$$\"$name $$value $${value}\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "$$\"\"\"$name $$value $${\"nested\"}\"\"\"; tail", interpolation: .mixed, stop: .closingQuote),
        Case(source: "\"unterminated", interpolation: .none, stop: .endOfInput),
    ])
    func matchesLegacySwift(sourceCase: Case) throws {
        let lexed = lex(sourceCase.source)
        let tokens = lexed.tokens.dropLast()
        let opening = try #require(tokens.first)
        let scan = try #require(
            LeanParser.scanStringLiteral(in: tokens, from: tokens.startIndex + 1, opening: opening.kind),
            sourceCase.comment
        )
        #expect(scan.interpolationKind == sourceCase.interpolation, sourceCase.comment)
        #expect(scan.stop == sourceCase.stop, sourceCase.comment)

        let leanDiagnostics = DiagnosticEngine()
        let leanArena = ASTArena()
        let leanParser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: leanArena, diagnostics: leanDiagnostics
        )
        let leanExpr = try #require(leanParser.parseStringLiteral(), sourceCase.comment)

        let legacyDiagnostics = DiagnosticEngine()
        let legacyArena = ASTArena()
        let legacyParser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: legacyArena, diagnostics: legacyDiagnostics
        )
        let legacyExpr = try #require(legacyParser.parseLegacyStringLiteral(), sourceCase.comment)

        #expect(scan.endIndex == legacyParser.index, sourceCase.comment)
        #expect(leanParser.index == legacyParser.index, sourceCase.comment)
        #expect(leanExpr == legacyExpr, sourceCase.comment)
        #expect(leanArena.exprs == legacyArena.exprs, sourceCase.comment)
        #expect(leanDiagnostics.diagnostics == legacyDiagnostics.diagnostics, sourceCase.comment)
        #expect(leanDiagnostics.diagnostics.map(\.code) == sourceCase.diagnosticCodes, sourceCase.comment)
        #expect(legacyDiagnostics.diagnostics.map(\.code) == sourceCase.diagnosticCodes, sourceCase.comment)
    }

    @Test
    func unterminatedInterpolationStopsAtEndOfInput() throws {
        let lexed = lex("\"${value}\"")
        var tokens = Array(lexed.tokens.dropLast())
        let endMarker = try #require(tokens.firstIndex { $0.kind == .templateExprEnd })
        tokens.remove(at: endMarker)
        let slice = tokens[...]
        let opening = try #require(slice.first)

        let scan = try #require(
            LeanParser.scanStringLiteral(in: slice, from: slice.startIndex + 1, opening: opening.kind)
        )
        #expect(scan.stop == .unterminatedInterpolation)
        #expect(scan.endIndex == slice.endIndex)
    }
}

extension BuildASTPhase.ExpressionParser {
    func parseLegacyStringLiteral() -> ExprID? {
        guard let open = consume() else { return nil }
        var end = open.range.end
        let closingKind = open.kind
        let shouldDecodeEscapes: Bool
        switch open.kind {
        case .stringQuote, .multiDollarStringQuote:
            shouldDecodeEscapes = true
        default:
            shouldDecodeEscapes = false
        }

        var hasTemplate = false
        var scanIdx = index
        while scanIdx < tokens.endIndex {
            let token = tokens[scanIdx]
            if token.kind == closingKind { break }
            if case .templateExprStart = token.kind { hasTemplate = true; break }
            if case .templateSimpleNameStart = token.kind { hasTemplate = true; break }
            scanIdx += 1
        }

        if !hasTemplate {
            var pieces: [String] = []
            while let token = current() {
                if token.kind == closingKind {
                    _ = consume()
                    end = token.range.end
                    break
                }
                if case let .stringSegment(segment) = token.kind {
                    let segmentText = interner.resolve(segment)
                    pieces.append(shouldDecodeEscapes
                        ? decodeKotlinStringEscapes(segmentText)
                        : KotlinStringSurrogateEncoding.encode(normalizeKotlinRawStringLineEndings(segmentText)))
                }
                end = token.range.end
                _ = consume()
            }
            let id = interner.intern(pieces.joined())
            return astArena.appendExpr(.stringLiteral(id, SourceRange(start: open.range.start, end: end)))
        }

        var parts: [StringTemplatePart] = []
        while let token = current() {
            if token.kind == closingKind {
                _ = consume()
                end = token.range.end
                break
            }
            if case let .stringSegment(segment) = token.kind {
                let text = interner.resolve(segment)
                let effectiveSegment = shouldDecodeEscapes
                    ? interner.intern(decodeKotlinStringEscapes(text))
                    : interner.intern(KotlinStringSurrogateEncoding.encode(normalizeKotlinRawStringLineEndings(text)))
                parts.append(.literal(effectiveSegment))
                end = token.range.end
                _ = consume()
                continue
            }
            if case .templateSimpleNameStart = token.kind {
                _ = consume()
                if let nameToken = current(), let name = tokenText(nameToken) {
                    _ = consume()
                    let expression: Expr = interner.resolve(name) == "this"
                        ? .thisRef(label: nil, nameToken.range) : .nameRef(name, nameToken.range)
                    parts.append(.expression(astArena.appendExpr(expression)))
                    end = nameToken.range.end
                }
                continue
            }
            if case .templateExprStart = token.kind {
                _ = consume()
                if let exprID = parseExpression(minPrecedence: 0) {
                    parts.append(.expression(exprID))
                    if let exprRange = astArena.exprRange(exprID) { end = exprRange.end }
                    if let unexpected = current(), unexpected.kind != .templateExprEnd {
                        diagnostics?.error(
                            "KSWIFTK-PARSE-0018", "Unexpected token after expression.", range: unexpected.range
                        )
                    }
                } else {
                    diagnostics?.error(
                        "KSWIFTK-PARSE-0004", "Expected expression.", range: current()?.range ?? token.range
                    )
                }
                if let closeToken = current(), case .templateExprEnd = closeToken.kind {
                    end = closeToken.range.end
                    _ = consume()
                }
                continue
            }
            end = token.range.end
            _ = consume()
        }
        return astArena.appendExpr(
            .stringTemplate(parts: parts, range: SourceRange(start: open.range.start, end: end))
        )
    }
}
#endif
