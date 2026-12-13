import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Enum entry constructor initialization lowering")
struct EnumEntryConstructorInitializationLoweringTests {
    @Test
    func loweringUsesLeanPlanForWideNamedDefaultsAndEarlierReferences() throws {
        var parameters = (0 ..< 63).map { index in
            switch index {
            case 1: "val p1: Int = next()"
            default: "val p\(index): Int = \(index)"
            }
        }
        parameters.append("vararg val items: Int")
        parameters.append("val linked: Int = p1")
        let source = """
        fun next(): Int = 1
        enum class E(\(parameters.joined(separator: ", "))) {
            A(p62 = next(), p0 = next())
        }
        """

        let ctx = try loweringContext(from: source, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Unexpected diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let nextSymbol = ctx.interner.intern("next")
        let ensureInit = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "$enumEnsureInit$"
        })
        let nextCalls = ensureInit.body.filter { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == nextSymbol
        }
        #expect(nextCalls.count == 3)
    }
}
