#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct RepeatFunctionValueLoweringTests {
    @Test
    func actionsOfUnknownOriginAreInvokedThroughTheirFunctionValue() throws {
        let source = """
        package kotlin

        fun repeat(times: Int, action: (Int) -> Unit) {}
        fun make(): (Int) -> Unit = {}
        class Holder(val action: (Int) -> Unit) {
            fun viaProperty() { repeat(3, action) }
        }
        fun viaParameter(action: (Int) -> Unit) { repeat(3, action) }
        fun viaContravariantParameter(action: (Any) -> Unit) { repeat(3, action) }
        fun viaReturnedFunction() { repeat(3, make()) }
        fun viaUnwrapped(action: ((Int) -> Unit)?) { if (action != null) repeat(3, action) }
        fun viaNotNullAssertion(action: ((Int) -> Unit)?) { repeat(3, action!!) }
        """
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], emit: .kirDump, includeStdlib: false)
            try runToKIR(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let module = try #require(context.kir)
            for name in [
                "viaProperty", "viaParameter", "viaContravariantParameter",
                "viaReturnedFunction", "viaUnwrapped", "viaNotNullAssertion",
            ] {
                let body = try findKIRFunctionBody(named: name, in: module, interner: context.interner)
                let callees = extractCallees(from: body, interner: context.interner)
                #expect(callees.filter { $0 == "kk_function_invoke" }.count == 1, "\(name): \(callees)")
            }
        }
    }
}
#endif
