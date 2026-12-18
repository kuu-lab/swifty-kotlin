import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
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

}
