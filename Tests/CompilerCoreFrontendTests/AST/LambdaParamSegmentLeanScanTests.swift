@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LambdaParamSegmentLeanScanTests {
    @Test(arguments: [
        "fun demo() = { a: Int -> a }",
        "fun demo() = { (a, b) -> a }",
        "fun demo() = { a: () -> Int -> a }",
        "fun demo() = { a: List<Int> -> a }",
    ])
    func wellFormedLambdasStayLambdas(source: String) throws {
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        let hasLambda = ast.arena.exprs.contains {
            if case .lambdaLiteral = $0 { return true }
            return false
        }
        #expect(hasLambda)
    }

    @Test
    func bridgeReturnsTypeRanges() throws {
        let name: UInt64 = 16 | (1 << 5)
        // name colon ty ty — type range (2, 4)
        let scan = try #require(LeanParser.lambdaParamSegmentScan(
            tokenWords: [name, 13, name, name],
            annotationEnds: [0, 0, 0, 0]
        ))
        #expect(scan.structuralValid)
        #expect(scan.typeRanges.count == 1)
        #expect(scan.typeRanges[0].start == 2)
        #expect(scan.typeRanges[0].end == 4)
    }

    @Test
    func bridgeRejectsMissingType() throws {
        let name: UInt64 = 16 | (1 << 5)
        let scan = try #require(LeanParser.lambdaParamSegmentScan(
            tokenWords: [name, 13],
            annotationEnds: [0, 0]
        ))
        #expect(!scan.structuralValid)
    }

    @Test
    func bridgeOffsetsNestedTypeRanges() throws {
        let name: UInt64 = 16 | (1 << 5)
        // lparen name colon ty rparen — inner type range (3, 4) in outer frame
        let scan = try #require(LeanParser.lambdaParamSegmentScan(
            tokenWords: [4, name, 13, name, 5],
            annotationEnds: [0, 0, 0, 0, 0]
        ))
        #expect(scan.structuralValid)
        #expect(scan.typeRanges.count == 1)
        #expect(scan.typeRanges[0].start == 3)
        #expect(scan.typeRanges[0].end == 4)
    }
}
