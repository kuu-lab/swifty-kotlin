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
    @Test
    func selectedFunctionValuedTransformPropertyUsesOrdinaryInvocation() throws {
        let ctx = try kirContext(from: """
        package sample
        import kotlinx.coroutines.flow.*
        val Flow<Int>.transform: (Int) -> String
            get() = { "property" }
        fun direct(source: Flow<Int>): String = source.transform(7)
        fun marked(): String = flow { emit(1) }.transform(7)
        fun local(): String {
            val source = flow { emit(1) }
            return source.transform(7)
        }
        fun safe(source: Flow<Int>?): String? = source?.transform(7)
        fun safeLocal(): String? {
            val source: Flow<Int>? = flow { emit(1) }
            return source?.transform(7)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(
            fqName: ["sample", "transform"].map(ctx.interner.intern)
        ))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        for name in ["direct", "marked", "local", "safe", "safeLocal"] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: function.body)
            let reads = calls.filter { $0.symbol == getter && $0.arguments.count == 1 }
            let invocations = calls.filter {
                $0.symbol == property && ctx.interner.resolve($0.callee) == "kk_function_invoke"
            }
            #expect(reads.count == 1)
            #expect(invocations.count == 1)
            let read = try #require(reads.first)
            let invoke = try #require(invocations.first)
            #expect(invoke.arguments.count == 2)
            #expect(invoke.arguments.first == read.result)
            #expect(read.index < invoke.index)
            #expect(!calls.contains { ctx.interner.resolve($0.callee) == "kk_flow_emit" })
        }
    }

}
