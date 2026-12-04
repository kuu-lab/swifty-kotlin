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
    func bridgeClassifiesConsistentAndMixedForms() throws {
        // (val a, val b): tokens val a , val b — classes 2,16|text,0,2,16|text
        let name: UInt64 = 16 | (1 << 5)
        let scan = try #require(LeanParser.lambdaDestructuringScan(
            tokenWords: [2, name, 0, 2, name],
            annotationEnds: [0, 0, 0, 0, 0],
            typeBits: [UInt64](repeating: 0, count: 30)
        ))
        #expect(scan.valid)
        #expect(scan.entries.count == 2)
        #expect(scan.entries[0].nameIndex == 1)
        #expect(scan.entries[0].hasValVar)
        #expect(scan.entries[1].nameIndex == 4)

        let mixed = try #require(LeanParser.lambdaDestructuringScan(
            tokenWords: [2, name, 0, name],
            annotationEnds: [0, 0, 0, 0],
            typeBits: [UInt64](repeating: 0, count: 20)
        ))
        #expect(!mixed.valid)
    }

    @Test
    func bridgeSplitsOnlyAtTopLevelCommas() throws {
        // a: Pair<Int, Int> — the comma inside angle brackets is at depth 1
        // and must not split the entry list.
        let name: UInt64 = 16 | (1 << 5)
        // tokens: name colon name lessThan name comma name greaterThan
        let words: [UInt64] = [name, 13, name, 10, name, 0, name, 11]
        var typeBits = [UInt64](repeating: 0, count: 72)
        // type range (2, 8) well-formed: index 2*9+8 = 26
        typeBits[26] = 1
        let scan = try #require(LeanParser.lambdaDestructuringScan(
            tokenWords: words,
            annotationEnds: [UInt64](repeating: 0, count: 8),
            typeBits: typeBits
        ))
        #expect(scan.valid)
        #expect(scan.entries.count == 1)
        #expect(scan.entries[0].nameIndex == 0)
    }
}
