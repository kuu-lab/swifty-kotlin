#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceLazyEdgeCasesTests {

    @Test
    func testSequenceOrEmptyUsesBundledSourceCall() throws {
        let source = """
        fun normalize(input: Sequence<Int>?): Sequence<Int> = input.orEmpty()
        """

        let ctx = try loweringContext(from: source, moduleName: "SequenceRegistrationKIR", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "normalize", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        try expectDeclaredRuntimeCalls(in: body, ctx: ctx)
        try expectSourceBackedCall("orEmpty", in: ctx)
        #expect(callees.contains("orEmpty"), "Expected the bundled orEmpty call, got: \(callees)")
    }
}
#endif
