@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func bracketLiteralModesBuildTheExpectedCalls() {
        let cases: [(source: String, annotationArray: Bool, callee: String, arguments: Int)] = [
            ("[]", false, "listOf", 0),
            ("[1, 2]", false, "listOf", 2),
            ("[1,]", false, "listOf", 1),
            ("[]", true, "$annotationArrayLiteral", 0),
            ("[1, 2]", true, "$annotationArrayLiteral", 2),
            ("[1,]", true, "$annotationArrayLiteral", 1),
        ]

        for fixture in cases {
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray)
            #expect(snapshot.callee == fixture.callee, "\(fixture.source)")
            #expect(snapshot.argumentCount == fixture.arguments, "\(fixture.source)")
            #expect(snapshot.diagnostics.isEmpty, "\(fixture.source)")
        }
    }

    @Test
    func bracketLiteralFailuresKeepTheLegacyStopToken() {
        let cases: [(source: String, annotationArray: Bool, offset: Int)] = [
            ("[1,,]", false, 3),
            ("[,1]", false, 1),
            ("[1 2]", false, 3),
            ("[1, 2", false, 5),
            ("[1,,]", true, 3),
            ("[,1]", true, 1),
            ("[1 2]", true, 3),
            ("[1, 2", true, 5),
        ]

        for fixture in cases {
            let snapshot = bracketSnapshot(fixture.source, annotationArray: fixture.annotationArray)
            #expect(snapshot.expression == nil, "\(fixture.source)")
            #expect(snapshot.stoppedAtOffset == fixture.offset, "\(fixture.source)")
        }
    }
}

private struct BracketSnapshot {
    let expression: Int32?
    let stoppedAtOffset: Int?
    let diagnostics: [String]
    let callee: String?
    let argumentCount: Int?
}

private func bracketSnapshot(_ source: String, annotationArray: Bool) -> BracketSnapshot {
    let lexed = lex(source)
    let arena = ASTArena()
    let parser = BuildASTPhase.ExpressionParser(
        tokens: lexed.tokens, interner: lexed.interner, astArena: arena, diagnostics: lexed.diagnostics
    )
    parser.allowAnnotationArrayLiterals = annotationArray
    let expression = parser.parsePrimary()
    let call: (callee: String, count: Int)? = expression.flatMap { id in
        guard case let .call(callee, _, arguments, _) = arena.expr(id),
              case let .nameRef(name, _) = arena.expr(callee)
        else { return nil }
        return (lexed.interner.resolve(name), arguments.count)
    }
    return BracketSnapshot(
        expression: expression?.rawValue,
        stoppedAtOffset: parser.current()?.range.start.offset,
        diagnostics: lexed.diagnostics.diagnostics.map {
            "\($0.code)|\($0.severity)|\($0.message)|\(String(describing: $0.primaryRange))"
        },
        callee: call?.callee,
        argumentCount: call?.count
    )
}
