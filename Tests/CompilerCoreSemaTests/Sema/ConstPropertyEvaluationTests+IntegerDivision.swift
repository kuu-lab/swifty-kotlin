#if canImport(Testing)
import Testing
@testable import CompilerTestSupport

extension ConstPropertyEvaluationTests {
    @Test(arguments: ["7 / 0", "7 % 0", "7L / 0", "7 % 0L"])
    func rejectsIntegerConstantDivisionAndRemainderByZero(expression: String) throws {
        _ = try semaContext(
            from: "const val VALUE = \(expression)",
            expecting: [.error("KSWIFTK-SEMA-0083", containing: "must be a compile-time constant expression")],
            includeStdlib: false
        )
    }
}
#endif
