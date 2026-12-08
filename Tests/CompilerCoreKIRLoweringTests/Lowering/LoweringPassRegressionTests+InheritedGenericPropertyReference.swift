#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testInheritedGenericPropertyReferenceTagsSubstitutedReturnType() throws {
        let source = """
        interface H<T> { val parent: T? }
        interface A : H<A>

        fun main() {
            println(A::parent.returnType.toString())
            println(H<A>::parent.returnType.toString())
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "InheritedGenericPropRef", emit: .kirDump)
        #expect(
            !ctx.diagnostics.hasError,
            "inherited generic property reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let taggedReturnTypes = findAllKIRFunctions(in: module).flatMap { function in
            function.body.flatMap { instruction -> [String] in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_callable_ref_tag_kproperty",
                      arguments.count >= 3
                else { return [] }
                return function.body.compactMap { def in
                    guard case let .constValue(result, value) = def,
                          result == arguments[2],
                          case let .stringLiteral(name) = value
                    else { return nil }
                    return ctx.interner.resolve(name)
                }
            }
        }
        #expect(taggedReturnTypes.contains("A?"), "A::parent must tag the substituted return type")
        #expect(taggedReturnTypes.contains("T?"), "H<A>::parent must keep the declared return type")
    }
}
#endif
