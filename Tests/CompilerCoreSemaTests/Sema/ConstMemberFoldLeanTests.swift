@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstMemberFoldLeanTests {
    @Test
    func rejectsSourceOperatorsEvenWhenOperandTypesPermitArithmetic() throws {
        let context = try semaContext(from: """
            package customConstOperators
            operator fun Char.times(other: Int): Int = 999
            const val explicitCall = 'A'.times(2)
            const val builtinCall = 3.times(2)
            """, expecting: [
                .error("KSWIFTK-SEMA-0083", containing: "must be a compile-time constant expression"),
            ], includeStdlib: false)

        let sema = try #require(context.sema)
        let interner = context.interner
        let builtin = try #require(sema.symbols.lookup(
            fqName: ["customConstOperators", "builtinCall"].map(interner.intern)
        ))
        #expect(sema.symbols.constValueExprKind(for: builtin) == .intLiteral(6))
    }
}
