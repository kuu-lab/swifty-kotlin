@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LambdaDestructuringLeanScanTests {
    private func hasDestructuringParameter(_ parameters: String) throws -> Bool {
        let (ast, _) = try buildASTModule(
            from: "fun demo() = { \(parameters) -> 0 }",
            includeStdlib: false
        )
        return ast.arena.exprs.contains {
            if case .lambdaLiteral = $0 { return true }
            return false
        } && ast.arena.exprs.contains {
            if case .destructuringDecl = $0 { return true }
            return false
        }
    }

    @Test(arguments: [
        "(a, b)",
        "(a, b,)",
        "(val a, val b)",
        "(var a, var b)",
        "(val a, val b,)",
    ])
    func validFormsProduceDestructuringParameters(parameters: String) throws {
        #expect(try hasDestructuringParameter(parameters))
    }

    @Test(arguments: [
        "(val a, b)",
        "(a, val b)",
        "(,)",
        "(a,, b)",
        "()",
    ])
    func invalidFormsDoNotProduceDestructuringParameters(parameters: String) throws {
        #expect(try !hasDestructuringParameter(parameters))
    }

    @Test
    func bridgeIdentifiesNamedEntries() throws {
        // (val a, val b): tokens val a , val b — classes 2,16|text,0,2,16|text
        let name: UInt64 = 16 | (1 << 5)
        let entries = try #require(LeanParser.lambdaDestructuringEntries([2, name, 0, 2, name]))
        #expect(entries.count == 2)
        #expect(entries[0].nameIndex == 1)
        #expect(entries[0].hasValVar)
        #expect(entries[1].nameIndex == 4)
    }

    @Test
    func largeDestructuringGroupUsesLean() throws {
        let parameters = (0..<40).map { "p\($0)" }.joined(separator: ", ")
        #expect(try hasDestructuringParameter("(\(parameters))"))
    }

    @Test
    func bridgeSplitsOnlyAtTopLevelCommas() throws {
        // a: Pair<Int, Int> — the comma inside angle brackets is at depth 1
        // and must not split the entry list.
        let name: UInt64 = 16 | (1 << 5)
        // tokens: name colon name lessThan name comma name greaterThan
        let words: [UInt64] = [name, 13, name, 10, name, 0, name, 11]
        let entries = try #require(LeanParser.lambdaDestructuringEntries(words))
        #expect(entries.count == 1)
        #expect(entries[0].nameIndex == 0)
        #expect(try hasDestructuringParameter("(a: Pair<Int, Int>, b)"))
    }
}
