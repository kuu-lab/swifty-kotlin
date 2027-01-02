#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct WideDefaultMaskMemberCallTests {
    enum Callee: CaseIterable {
        case member, interfaceMember, memberExtension

        var source: String {
            let required = (0 ..< 64).map { "p\($0): Int" }.joined(separator: ", ")
            let parameters = "\(required), p64: Int = 7"
            let arguments = Array(repeating: "0", count: 64).joined(separator: ", ")
            switch self {
            case .member:
                return """
                class C { fun f(\(parameters)) = p64 }
                fun probe(c: C) = c.f(\(arguments))
                """
            case .interfaceMember:
                return """
                interface I { fun f(\(parameters)): Int }
                fun probe(i: I) = i.f(\(arguments))
                """
            case .memberExtension:
                return """
                class C {
                    fun Int.f(\(parameters)) = p64
                    fun probe() = 1.f(\(arguments))
                }
                """
            }
        }
    }

    @Test(arguments: Callee.allCases)
    func omittingOnlyAParameterPastTheFirstMaskWordCallsTheDefaultStub(callee: Callee) throws {
        let ctx = try kirContext(from: callee.source, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("f$default"), "\(callees)")
    }
}
#endif
