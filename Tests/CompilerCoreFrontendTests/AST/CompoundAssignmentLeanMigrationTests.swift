@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompoundAssignmentLeanMigrationTests {
    @Test
    func scansOperatorsInStatementSlices() throws {
        let cases: [(statement: String, offset: Int?, op: CompoundAssignOp?)] = [
            ("a += b", 2, .plusAssign),
            ("a -= b", 2, .minusAssign),
            ("a *= b", 2, .timesAssign),
            ("a /= b", 2, .divAssign),
            ("a %= b", 2, .modAssign),
            ("a[key = 0] += b", 11, .plusAssign),
            ("f(key = 0).value -= b", 17, .minusAssign),
            ("f { x += 1 }.value *= b", 19, .timesAssign),
            ("a[if (i < 0) 0 else i] %= b", 23, .modAssign),
            ("a += b = c", 2, .plusAssign),
            ("a = b += c", nil, nil),
            ("f(key = 0)", nil, nil),
            ("f { x += 1 }", nil, nil),
            ("(a %= b)", nil, nil),
        ]
        let prefix = "prefix "
        for (statement, offset, op) in cases {
            let lexed = lex(prefix + statement)
            let tokens = lexed.tokens.dropFirst().dropLast()
            let result = LeanParser.scanCompoundAssignment(tokens, diagnostics: lexed.diagnostics)
            #expect(result?.op == op, "Operator for \(statement)")
            if let offset {
                let match = try #require(result, "Operator for \(statement)")
                try #require(tokens.indices.contains(match.index))
                #expect(tokens[match.index].range.start.offset == offset + prefix.utf8.count)
            } else {
                #expect(result == nil, "Unexpected operator in \(statement)")
            }
            #expect(!lexed.diagnostics.hasError)
        }
    }

    @Test
    func indexedAssignmentPreservesLHSAndRHSBoundaries() throws {
        let source = "fun probe(a: IntArray, i: Int) { a[if (i < 0) 0 else i] %= 3; }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(context.errorDiagnostics.isEmpty)
        let function = try #require(topLevelFunction(named: "probe", in: ast, interner: context.interner))
        guard case let .block(body, _) = function.body,
              let statement = body.first,
              case let .indexedCompoundAssign(.modAssign, receiver, indices, value, range) = ast.arena.expr(statement),
              case .nameRef = ast.arena.expr(receiver),
              case .intLiteral(3, _) = ast.arena.expr(value)
        else {
            Issue.record("Expected indexed compound assignment with the receiver, index and value")
            return
        }
        #expect(indices.count == 1)
        #expect(range.start.offset == source.utf8.count - "a[if (i < 0) 0 else i] %= 3; }".utf8.count)
        #expect(range.end.offset == source.utf8.count - "; }".utf8.count)
    }

    @Test(arguments: ["1 += 2", "x += y = 3"])
    func rejectedAssignmentsReportTheUnexpectedOperator(statement: String) throws {
        let prefix = "fun probe() { "
        let (_, context) = try buildASTModule(from: prefix + statement + " }", includeStdlib: false)
        let errors = context.errorDiagnostics
        let diagnostic = try #require(errors.first)
        #expect(errors.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0018")
        let unexpectedOperatorOffset = statement == "1 += 2" ? 2 : 7
        #expect(diagnostic.primaryRange?.start.offset == prefix.utf8.count + unexpectedOperatorOffset)
    }
}
