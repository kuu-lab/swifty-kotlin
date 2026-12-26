@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
@Suite
struct CoroutineCaptureDeclarationTests {
    @Test
    func testUserTimeoutAndContextFunctionsDoNotReceiveFlattenedCaptures() throws {
        let ctx = try kirContext(from: """
        package sample
        fun withContext(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeout(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeoutOrNull(marker: Int, block: () -> Int): Int = marker + block()
        fun userContext(x: Int): Int = sample.withContext(1) { x }
        fun userTimeout(x: Int): Int = sample.withTimeout(1) { x }
        fun userTimeoutNull(x: Int): Int = sample.withTimeoutOrNull(1) { x }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (function, selectedName) in [
            ("userContext", "withContext"), ("userTimeout", "withTimeout"),
            ("userTimeoutNull", "withTimeoutOrNull"),
        ] {
            let selected = try #require(sema.symbols.lookup(
                fqName: ["sample", selectedName].map(ctx.interner.intern)
            ))
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { $0.symbol == selected })
            #expect(call.arguments.count == 2)
            #expect(kirCalls(in: body).contains {
                ctx.interner.resolve($0.callee) == "kk_function_create_0"
                    && $0.result == call.arguments.last
            })
        }
    }

}
