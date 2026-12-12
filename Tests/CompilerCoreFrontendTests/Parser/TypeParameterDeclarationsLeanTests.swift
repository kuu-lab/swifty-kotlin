#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct TypeParameterDeclarationsLeanTests {
    private static let oraclePath = ProcessInfo.processInfo.environment["KSWIFTK_TYPE_PARAMETER_ORACLE"]

    private struct OracleBound: Decodable {
        let start: Int
        let end: Int
    }

    private struct OracleParameter: Decodable {
        let nameIndex: Int
        let bound: OracleBound?
        let variance: String
        let isReified: Bool
    }

    private struct OracleAnnotation: Decodable {
        let start: Int
        let end: Int
    }

    private struct OracleCase: Decodable {
        let source: String
        let tokenCount: Int
        let finalIndex: Int
        let parameters: [OracleParameter]
        let annotations: [OracleAnnotation]
    }

    private struct DiagnosticSnapshot: Equatable {
        let code: String
        let severity: DiagnosticSeverity
        let range: SourceRange?
    }

    @Test(.enabled(if: oraclePath != nil))
    func matchesLeanOracleAndLegacySwiftAcross791Cases() throws {
        let path = try #require(Self.oraclePath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = try JSONDecoder().decode([OracleCase].self, from: data)
        try #require(cases.count == 791)

        for oracleCase in cases {
            try compareWithLegacySwift(oracleCase)
        }
        print("Compared \(cases.count) Lean type-parameter oracle cases with legacy Swift parsing.")
    }

    @Test
    func inlineBoundLookaheadStopsAtTopLevelCommaAndGreaterThan() throws {
        let fixtures = [
            ("<T: Map<K, V>, U>", "Map<K, V>"),
            ("<T: (A, B) -> C, U>", "(A, B) -> C"),
            ("<T: [A, B], U>", "[A, B]"),
            ("<T: { A, B }, U>", "{ A, B }"),
            ("<T: Map<K, V>>", "Map<K, V>")
        ]
        for (source, expectedBound) in fixtures {
            let lexed = lex(source)
            let colon = try #require(lexed.tokens.firstIndex { $0.kind == .symbol(.colon) })
            let end = try #require(LeanParser.inlineTypeParameterUpperBoundEnd(
                in: lexed.tokens, from: colon, diagnostics: lexed.diagnostics
            ))
            let diagnostics = DiagnosticEngine()
            let phase = BuildASTPhase(diagnostics: diagnostics)
            var legacyEnd = colon
            _ = legacyParseInlineUpperBound(
                lexed.tokens, tokenIndex: &legacyEnd, phase: phase,
                interner: lexed.interner, astArena: ASTArena()
            )
            #expect(end == legacyEnd, "\(source): expected boundary after \(expectedBound)")
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }

    private func compareWithLegacySwift(_ oracleCase: OracleCase) throws {
        let lexed = lex(oracleCase.source)
        let source = Comment(rawValue: oracleCase.source.debugDescription)
        try #require(lexed.diagnostics.diagnostics.isEmpty, source)
        let tokens = Array(lexed.tokens.dropLast())
        try #require(tokens.count == oracleCase.tokenCount, source)
        #expect(oracleCase.finalIndex == oracleCase.tokenCount, source)

        let leanDiagnostics = DiagnosticEngine()
        let leanArena = ASTArena()
        let leanPhase = BuildASTPhase(diagnostics: leanDiagnostics)
        let actual = leanPhase.parseTypeParamTokens(
            tokens, interner: lexed.interner, astArena: leanArena
        )

        let legacyDiagnostics = DiagnosticEngine()
        let legacyArena = ASTArena()
        let legacy = legacyParseTypeParamTokens(
            tokens,
            interner: lexed.interner,
            astArena: legacyArena,
            diagnostics: legacyDiagnostics
        )
        #expect(actual == legacy, source)
        #expect(leanArena.snapshot().typeRefs == legacyArena.snapshot().typeRefs, source)
        #expect(diagnosticSnapshots(leanDiagnostics) == diagnosticSnapshots(legacyDiagnostics), source)
        #expect(actual.count == oracleCase.parameters.count, source)
        #expect(actual.reduce(0) { $0 + $1.annotations.count } == oracleCase.annotations.count, source)

        for (parameter, expected) in zip(actual, oracleCase.parameters) {
            try #require(tokens.indices.contains(expected.nameIndex), source)
            let token = tokens[expected.nameIndex]
            let name: InternedString?
            switch token.kind {
            case let .identifier(value), let .backtickedIdentifier(value): name = value
            default: name = nil
            }
            #expect(name == parameter.name, source)
            #expect(varianceName(parameter.variance) == expected.variance, source)
            #expect(parameter.isReified == expected.isReified, source)
            if let bound = expected.bound {
                let colonIndex = expected.nameIndex + 1
                let stop = try #require(LeanParser.inlineTypeParameterUpperBoundEnd(
                    in: tokens, from: colonIndex, diagnostics: leanDiagnostics
                ), source)
                #expect(bound.start == colonIndex + 1, source)
                #expect(stop == bound.end, source)
            }
        }
    }

    private func diagnosticSnapshots(_ engine: DiagnosticEngine) -> [DiagnosticSnapshot] {
        engine.diagnostics.map { DiagnosticSnapshot(code: $0.code, severity: $0.severity, range: $0.primaryRange) }
    }

    private func varianceName(_ variance: TypeVariance) -> String {
        switch variance {
        case .invariant: "invariant"
        case .in: "in"
        case .out: "out"
        }
    }

    private func legacyParseTypeParamTokens(
        _ tokens: [Token],
        interner: StringInterner,
        astArena: ASTArena,
        diagnostics: DiagnosticEngine
    ) -> [TypeParamDecl] {
        let phase = BuildASTPhase(diagnostics: diagnostics)
        var result: [TypeParamDecl] = []
        var angleDepth = 0
        var pendingVariance: TypeVariance = .invariant
        var pendingReified = false
        var pendingAnnotations: [AnnotationNode] = []
        var tokenIndex = 0

        while tokenIndex < tokens.count {
            let token = tokens[tokenIndex]
            switch token.kind {
            case .symbol(.lessThan):
                angleDepth += 1
                tokenIndex += 1
                continue
            case .symbol(.greaterThan):
                angleDepth = max(0, angleDepth - 1)
                pendingVariance = .invariant
                pendingReified = false
                tokenIndex += 1
                continue
            case .symbol(.comma):
                pendingVariance = .invariant
                pendingReified = false
                tokenIndex += 1
                continue
            default:
                break
            }
            guard angleDepth == 1 else {
                tokenIndex += 1
                continue
            }
            if token.kind == .symbol(.at),
               let annotation = AnnotationParsingSupport.parseAnnotation(
                   from: tokens, start: tokenIndex, interner: interner, allowUseSiteTarget: false
               )
            {
                pendingAnnotations.append(annotation.annotation)
                tokenIndex = annotation.nextIndex
                continue
            }
            switch token.kind {
            case .softKeyword(.out): pendingVariance = .out
            case .keyword(.in): pendingVariance = .in
            case .keyword(.reified): pendingReified = true
            default:
                if TypeRefParserCore.isTypeLikeNameToken(token.kind),
                   let name = phase.internedIdentifier(from: token, interner: interner)
                {
                    tokenIndex += 1
                    let upperBound = legacyParseInlineUpperBound(
                        tokens, tokenIndex: &tokenIndex, phase: phase, interner: interner, astArena: astArena
                    )
                    result.append(TypeParamDecl(
                        name: name,
                        variance: pendingVariance,
                        isReified: pendingReified,
                        upperBounds: upperBound.map { [$0] } ?? [],
                        annotations: pendingAnnotations
                    ))
                    pendingVariance = .invariant
                    pendingReified = false
                    pendingAnnotations = []
                    continue
                }
            }
            tokenIndex += 1
        }
        return result
    }

    private func legacyParseInlineUpperBound(
        _ tokens: [Token],
        tokenIndex: inout Int,
        phase: BuildASTPhase,
        interner: StringInterner,
        astArena: ASTArena
    ) -> TypeRefID? {
        guard tokenIndex < tokens.count, tokens[tokenIndex].kind == .symbol(.colon) else { return nil }
        let colon = tokens[tokenIndex]
        tokenIndex += 1
        var boundTokens: [Token] = []
        var depth = BuildASTPhase.BracketDepth()
        while tokenIndex < tokens.count {
            let token = tokens[tokenIndex]
            if depth.isAtTopLevel,
               token.kind == .symbol(.comma) || token.kind == .symbol(.greaterThan)
            {
                break
            }
            depth.track(token.kind)
            boundTokens.append(token)
            tokenIndex += 1
        }
        guard let bound = phase.parseTypeRef(from: boundTokens, interner: interner, astArena: astArena) else {
            let following = tokenIndex < tokens.count ? tokens[tokenIndex] : nil
            diagnosticsFrom(phase)?.error(
                "KSWIFTK-PARSE-0020",
                "Expected type after ':'.",
                range: following?.range ?? colon.range
            )
            return nil
        }
        return bound
    }

    private func diagnosticsFrom(_ phase: BuildASTPhase) -> DiagnosticEngine? {
        phase.diagnostics
    }
}
#endif
