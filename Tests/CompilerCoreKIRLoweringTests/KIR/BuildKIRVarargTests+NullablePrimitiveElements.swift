#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test(arguments: [
        ("Int", "1"), ("Long", "1L"), ("Double", "1.5"), ("Boolean", "true"), ("Char", "'a'"), ("UInt", "1u"),
    ])
    func nullablePrimitiveVarargElementsAreStoredBoxed(element: String, literal: String) throws {
        let ctx = try kirContext(from: """
        fun count(vararg xs: \(element)?) = xs.size
        fun probe(): Int = count(\(literal), \(literal))
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)

        let boxed = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee).hasPrefix("kk_box_")
            else { return nil }
            return result
        })
        let stored = body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_array_set"
            else { return nil }
            return arguments.last
        }
        #expect(stored.count == 2 && stored.allSatisfy(boxed.contains), "\(body)")
    }
}
#endif
