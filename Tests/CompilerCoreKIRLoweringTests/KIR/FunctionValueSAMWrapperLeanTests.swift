#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FunctionValueSAMWrapperLeanTests {

    @Test
    func missingSuspendInvokeLeavesNoWrapperInstructions() throws {
        let context = try kirContext(from: """
        fun interface Action {
            suspend fun run(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int)
        }

        fun take(action: Action?) {}
        fun forward(action: (suspend (Int, Int, Int, Int, Int, Int, Int) -> Unit)?) {
            take(action)
        }
        """, includeStdlib: false)

        let sema = try #require(context.sema)
        #expect(sema.bindings.samConversionExprs.count == 1)
        let kir = try #require(context.kir)
        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let forward = try #require(functions.first { context.interner.resolve($0.name) == "forward" })
        #expect(forward.body.contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                return context.interner.resolve(callee) == "take"
            }
            return false
        })
        #expect(!forward.body.contains {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        #expect(!functions.contains { context.interner.resolve($0.name).hasPrefix("kk_sam_value_thunk_") })
    }
}
#endif
