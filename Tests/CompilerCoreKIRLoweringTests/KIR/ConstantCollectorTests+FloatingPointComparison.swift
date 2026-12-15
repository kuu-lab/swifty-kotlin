@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ConstantCollectorTests {
    @Test
    func kirReadsOfFoldedFloatingPointPropertiesUseIEEE754() throws {
        let ctx = try kirContext(from: """
        val zeroEquality = -0.0f == 0.0f
        val zeroOrder = -0.0 < 0.0
        val nanInequality = (0.0f / 0.0f) != (0.0f / 0.0f)
        val nanOrder = (0.0 / 0.0) >= (0.0 / 0.0)
        val infinityOrder = (-1.0f / 0.0f) < -1.0f

        fun readZeroEquality() = zeroEquality
        fun readZeroOrder() = zeroOrder
        fun readNaNInequality() = nanInequality
        fun readNaNOrder() = nanOrder
        fun readInfinityOrder() = infinityOrder
        """, includeStdlib: false)
        let kir = try #require(ctx.kir)
        for (name, expected) in [
            ("readZeroEquality", true),
            ("readZeroOrder", false),
            ("readNaNInequality", true),
            ("readNaNOrder", false),
            ("readInfinityOrder", true),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let result = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .returnValue(value) = instruction else { return nil }
                return value
            }.first)
            #expect(kir.arena.expr(result) == .boolLiteral(expected), "Incorrect folded return value for \(name)")
        }
    }
}
