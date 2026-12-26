@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowTransformSelectedDeclarationTests {
    @Test
    func selectedUserTransformRetainsCallForFlowBuilderAndLocalFlow() throws {
        let ctx = try kirContext(from: """
        package sample
        import kotlinx.coroutines.flow.*
        fun Flow<Int>.transform(value: Int): String = "user"
        fun user(value: Flow<Int>): String = value.transform(7)
        fun userFlow(): String = flow { emit(1) }.transform(7)
        fun userLocal(): String {
            val source = flow { emit(1) }
            return source.transform(7)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selected = try #require(sema.symbols.lookup(
            fqName: ["sample", "transform"].map(ctx.interner.intern)
        ))
        for name in ["user", "userFlow", "userLocal"] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                return symbol == selected && args.count == 2
            })
        }
    }
}
