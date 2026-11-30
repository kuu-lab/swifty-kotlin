#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FunctionParameterBoundariesLeanParityTests {
    private struct Boundary: Equatable {
        let separator: Int
        let typeStart: Int
        let hasComma: Bool
    }

    private struct OracleCase: Decodable {
        let source: String
        let tokenCount: Int
        let separator: Int
        let typeStart: Int
        let hasComma: Bool
    }

    private static let oraclePath = ProcessInfo.processInfo.environment[
        "KSWIFTK_FUNCTION_PARAMETER_BOUNDARIES_ORACLE"
    ]

    @Test(.enabled(if: oraclePath != nil))
    func matchesLeanOracleAndLegacySwift() throws {
        let path = try #require(Self.oraclePath)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let cases = try JSONDecoder().decode([OracleCase].self, from: data)
        try #require(cases.count == 791)

        for oracleCase in cases {
            let lexed = lex(oracleCase.source)
            let source = Comment(rawValue: oracleCase.source.debugDescription)
            try #require(lexed.diagnostics.diagnostics.isEmpty, source)
            try #require(lexed.tokens.count == oracleCase.tokenCount, source)
            let end = try #require(lexed.tokens.firstIndex { $0.kind == .eof }, source)
            let expected = Boundary(
                separator: oracleCase.separator,
                typeStart: oracleCase.typeStart,
                hasComma: oracleCase.hasComma
            )
            let legacy = Self.legacyBoundary(in: lexed.tokens, range: 0 ..< end)
            let lean = try #require(
                LeanParser.nextFunctionParameterBoundary(in: lexed.tokens, from: 0, to: end), source
            )

            #expect(legacy == expected, source)
            #expect(lean.separator == expected.separator, source)
            #expect(lean.typeStart == expected.typeStart, source)
            #expect(lean.hasComma == expected.hasComma, source)
        }
    }

    @Test
    func matchesEveryBoundaryAcrossNestedAndTrailingCommaParameters() throws {
        let source = "(label: Map<A, B>, callback: (C, D) -> E, tail: F,) -> G"
        let lexed = lex(source)
        let tokens = lexed.tokens
        let opening = try #require(tokens.firstIndex { $0.kind == .symbol(.lParen) })
        var depth = 0
        var closing: Int?
        for index in opening ..< tokens.count {
            switch tokens[index].kind {
            case .symbol(.lParen): depth += 1
            case .symbol(.rParen):
                depth -= 1
                if depth == 0 {
                    closing = index
                }
            default: break
            }
            if closing != nil { break }
        }
        let parameterRange = (opening + 1) ..< (try #require(closing))
        let legacy = Self.legacyBoundaries(in: tokens, range: parameterRange)
        let lean = try #require(Self.leanBoundaries(in: tokens, range: parameterRange))

        #expect(lean == legacy)
        #expect(lean.count == 3)
        #expect(lean.map(\.hasComma) == [true, true, true])
        #expect(lean.allSatisfy { $0.typeStart < $0.separator })
    }

    @Test(arguments: [
        ("() -> Unit", 0, false, nil, 0),
        ("(Int,) -> Unit", 1, false, nil, 0),
        ("(Map<A, B>, Pair<C, D>) -> Unit", 2, false, nil, 0),
        ("(callback: (A, B) -> C, result: Map<K, V>) -> Unit", 2, false, 0, 2),
        ("Array<Int>.(left: Pair<A, B>, callback: (C, D) -> E,) -> Unit", 2, true, 1, 2),
    ])
    func preservesFunctionTypeAST(
        source: String,
        parameterCount: Int,
        expectsReceiver: Bool,
        nestedFunctionParameterIndex: Int?,
        nestedParameterCount: Int
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parsed = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(parsed.consumed == lexed.tokens.count - 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)

        guard case let .functionType(_, receiver, parameters, _, _, _) = arena.typeRef(parsed.ref) else {
            Issue.record("Expected a function type for \(source)")
            return
        }
        #expect(parameters.count == parameterCount)
        #expect((receiver != nil) == expectsReceiver)
        if let nestedFunctionParameterIndex {
            try #require(parameters.indices.contains(nestedFunctionParameterIndex))
            let nestedParameter = parameters[nestedFunctionParameterIndex]
            guard case let .functionType(_, _, nestedParameters, _, _, _) = arena.typeRef(nestedParameter) else {
                Issue.record("Expected a nested function parameter for \(source)")
                return
            }
            #expect(nestedParameters.count == nestedParameterCount)
        }
    }

    @Test(arguments: [
        "(, Int) -> Unit",
        "(Int,, String) -> Unit",
        "(label:) -> Unit",
        "(label: Int,, String) -> Unit",
    ])
    func preservesRejectionAndDiagnosticsForEmptyParameterSegments(_ source: String) {
        let lexed = lex(source)
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            options: .declaration,
            diagnostics: lexed.diagnostics
        )

        #expect(result.map(\.consumed) == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    private static func legacyBoundaries(in tokens: [Token], range: Range<Int>) -> [Boundary] {
        var result: [Boundary] = []
        var segmentStart = range.lowerBound
        while segmentStart < range.upperBound {
            let boundary = legacyBoundary(in: tokens, range: segmentStart ..< range.upperBound)
            result.append(boundary)
            segmentStart = boundary.hasComma ? boundary.separator + 1 : range.upperBound
        }
        return result
    }

    private static func legacyBoundary(in tokens: [Token], range: Range<Int>) -> Boundary {
        var labelColonIndex: Int?
        var depth = BuildASTPhase.BracketDepth()

        for index in range {
            let token = tokens[index]
            if token.kind == .symbol(.comma), depth.isAtTopLevel {
                return Boundary(
                    separator: index,
                    typeStart: legacyTypeStart(
                        in: tokens,
                        segmentStart: range.lowerBound,
                        segmentEnd: index,
                        labelColonIndex: labelColonIndex
                    ),
                    hasComma: true
                )
            }
            if token.kind == .symbol(.colon), depth.isAtTopLevel, labelColonIndex == nil {
                labelColonIndex = index
            }
            depth.track(token.kind)
        }

        return Boundary(
            separator: range.upperBound,
            typeStart: legacyTypeStart(
                in: tokens,
                segmentStart: range.lowerBound,
                segmentEnd: range.upperBound,
                labelColonIndex: labelColonIndex
            ),
            hasComma: false
        )
    }

    private static func legacyTypeStart(
        in tokens: [Token],
        segmentStart: Int,
        segmentEnd: Int,
        labelColonIndex: Int?
    ) -> Int {
        guard let colonIndex = labelColonIndex,
              colonIndex > segmentStart,
              colonIndex < segmentEnd
        else {
            return segmentStart
        }
        return tokens[colonIndex - 1].kind.isLabelName ? colonIndex + 1 : segmentStart
    }

    private static func leanBoundaries(in tokens: [Token], range: Range<Int>) -> [Boundary]? {
        var result: [Boundary] = []
        var segmentStart = range.lowerBound
        while segmentStart < range.upperBound {
            guard let boundary = LeanParser.nextFunctionParameterBoundary(
                in: tokens, from: segmentStart, to: range.upperBound
            ) else {
                return nil
            }
            result.append(Boundary(
                separator: boundary.separator,
                typeStart: boundary.typeStart,
                hasComma: boundary.hasComma
            ))
            segmentStart = boundary.hasComma ? boundary.separator + 1 : range.upperBound
        }
        return result
    }
}
#endif
