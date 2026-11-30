#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LambdaParameterLeanMigrationTests {
    @Test
    func rangePoliciesMatchThePreviousSwiftScan() throws {
        for source in [
            "first, second",
            "first: Map<String, Pair<Int, String>>, second",
            "callback: (Int, String) -> Pair<Int, String>, tail",
            "(first, second), tail",
            ", first,, second,",
        ] {
            let tokens = Array(lex(source).tokens.dropLast())
            let expectedValidationRanges = previousSwiftRanges(in: tokens, preservingEmptyRanges: true)
            let expectedConstructionRanges = expectedValidationRanges.filter { !$0.isEmpty }
            let validationRanges = try #require(LeanParser.lambdaParameterRanges(
                in: tokens, preservingEmptyRanges: true, diagnostics: DiagnosticEngine()
            ))
            let constructionRanges = try #require(LeanParser.lambdaParameterRanges(
                in: tokens, preservingEmptyRanges: false, diagnostics: DiagnosticEngine()
            ))

            #expect(validationRanges == expectedValidationRanges, Comment(rawValue: source.debugDescription))
            #expect(constructionRanges == expectedConstructionRanges, Comment(rawValue: source.debugDescription))
        }
    }

    @Test
    func parsesLambdaParametersAcrossNestedTypeCommas() throws {
        let source = "fun demo() = { first: Map<String, Pair<Int, String>>, mapper: (Int, String) -> Pair<Int, String> -> first }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.diagnostics.diagnostics.isEmpty)

        let lambdaIndex = try #require(ast.arena.exprs.indices.first {
            if case .lambdaLiteral = ast.arena.exprs[$0] { return true }
            return false
        })
        let lambdaID = ExprID(rawValue: Int32(lambdaIndex))
        guard case let .lambdaLiteral(params, body, _, _) = ast.arena.expr(lambdaID),
              case let .nameRef(bodyName, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected the nested-type lambda with a name-reference body")
            return
        }

        #expect(params.map { context.interner.resolve($0) } == ["first", "mapper"])
        #expect(context.interner.resolve(bodyName) == "first")
        let typeRefs = try #require(ast.arena.lambdaParamTypeRefs(for: lambdaID))
        #expect(typeRefs.count == 2)
        let genericType = try #require(typeRefs[0])
        let functionType = try #require(typeRefs[1])
        #expect(renderTypeRef(genericType, in: ast, interner: context.interner) == "Map<String, Pair<Int, String>>")
        #expect(renderTypeRef(functionType, in: ast, interner: context.interner) == "(Int, String) -> Pair<Int, String>")
        let end = try #require(ast.arena.exprRange(lambdaID)?.end)
        let expectedEnd = try #require(lex(source).tokens.dropLast().last?.range.end)
        #expect(end == expectedEnd)
    }

    private func renderTypeRef(_ typeRefID: TypeRefID, in ast: ASTModule, interner: StringInterner) -> String {
        guard let typeRef = ast.arena.typeRef(typeRefID) else { return "<missing>" }
        switch typeRef {
        case let .named(path, args, nullable):
            return path.map(interner.resolve).joined(separator: ".")
                + renderTypeArguments(args, in: ast, interner: interner)
                + (nullable ? "?" : "")
        case let .qualifiedNamed(segments, nullable):
            let path = segments.map { segment in
                interner.resolve(segment.name) + renderTypeArguments(segment.args, in: ast, interner: interner)
            }.joined(separator: ".")
            return path + (nullable ? "?" : "")
        case let .functionType(contextReceivers, receiver, params, returnType, isSuspend, nullable):
            let context = contextReceivers.isEmpty
                ? ""
                : "context(" + contextReceivers.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ") + ") "
            let suspend = isSuspend ? "suspend " : ""
            let receiver = receiver.map { renderTypeRef($0, in: ast, interner: interner) + "." } ?? ""
            let parameters = params.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: ", ")
            return context + suspend + receiver + "(\(parameters)) -> "
                + renderTypeRef(returnType, in: ast, interner: interner)
                + (nullable ? "?" : "")
        case let .intersection(parts):
            return parts.map { renderTypeRef($0, in: ast, interner: interner) }.joined(separator: " & ")
        case let .annotated(base, _):
            return renderTypeRef(base, in: ast, interner: interner)
        }
    }

    private func renderTypeArguments(_ args: [TypeArgRef], in ast: ASTModule, interner: StringInterner) -> String {
        guard !args.isEmpty else { return "" }
        let rendered = args.map { arg in
            switch arg {
            case let .invariant(typeRef): renderTypeRef(typeRef, in: ast, interner: interner)
            case let .out(typeRef): "out " + renderTypeRef(typeRef, in: ast, interner: interner)
            case let .in(typeRef): "in " + renderTypeRef(typeRef, in: ast, interner: interner)
            case .star: "*"
            }
        }.joined(separator: ", ")
        return "<\(rendered)>"
    }

    private func previousSwiftRanges(in tokens: [Token], preservingEmptyRanges: Bool) -> [Range<Int>] {
        guard !tokens.isEmpty else { return [] }
        var ranges: [Range<Int>] = []
        var segmentStart = tokens.startIndex
        var depth = BuildASTPhase.BracketDepth()
        for index in tokens.indices {
            if tokens[index].kind == .symbol(.comma), depth.isAtTopLevel {
                if preservingEmptyRanges || segmentStart < index {
                    ranges.append(segmentStart ..< index)
                }
                segmentStart = index + 1
                continue
            }
            depth.track(tokens[index].kind)
        }
        if preservingEmptyRanges || segmentStart < tokens.endIndex {
            ranges.append(segmentStart ..< tokens.endIndex)
        }
        return ranges
    }
}
#endif
