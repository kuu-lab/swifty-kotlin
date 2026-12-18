import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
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

}
