@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct KCallableBootstrapCallTests {
    @Test
    func bootstrapCallableOwnsVarargMappingAndRejectsInvalidArguments() throws {
        let context = makeContextFromSource("""
        import kotlin.reflect.KFunction

        fun positional(fn: KFunction<Int>): Int = fn.call(42, "argument")
        fun nullable(fn: KFunction<Int>?): Int? = fn?.call(42)
        fun spread(fn: KFunction<Int>, values: Array<Any?>): Int = fn.call(*values)
        fun empty(fn: KFunction<Int>): Int = fn.call()
        fun badLabel(fn: KFunction<Int>) = fn.call(wrong = 42)
        fun badSpread(fn: KFunction<Int>) = fn.call(*42)
        """, includeStdlib: false)
        try runSema(context)
        let lines = Set(context.errorDiagnostics.compactMap { diagnostic -> Int? in
            guard let location = diagnostic.primaryRange?.start,
                  context.sourceManager.origin(of: location.file) == .user
            else { return nil }
            return context.sourceManager.lineColumn(of: location).line
        })
        #expect(lines == [7, 8])

        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let fqName = ["kotlin", "reflect", "KCallable", "call"].map(context.interner.intern)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == context.interner.intern("call")
            default:
                return false
            }
        }
        #expect(calls.count == 6)
        let bindings = calls.compactMap { sema.bindings.callBinding(for: $0) }
        #expect(bindings.count == 4)
        #expect(bindings.map(\.parameterMapping.count).sorted() == [0, 1, 1, 2])
        for binding in bindings {
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == fqName)
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.valueParameterIsVararg == [true])
            #expect(binding.parameterMapping.values.allSatisfy { $0 == 0 })
        }
    }


    @Test
    func nativeCallableDispatchPacksVarargAndPreservesThrowingABI() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        fun positional(fn: KFunction<Int>): Int = fn.call(42, "argument")
        fun nullable(fn: KFunction<Int>?): Int? = fn?.call(42)
        fun spread(fn: KCallable<Int>, values: Array<Any?>): Int = fn.call(*values)
        fun empty(fn: KCallable<Int>): Int = fn.call()
        """)
        let sema = try #require(context.sema)
        let fqName = ["kotlin", "reflect", "KCallable", "call"].map(context.interner.intern)
        let declaration = try #require(sema.symbols.lookup(fqName: fqName))
        let kir = try #require(context.kir)
        for name in ["positional", "nullable", "spread", "empty"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: context.interner)
            let invocations = body.compactMap { instruction -> KIRDispatchKind? in
                guard case let .virtualCall(symbol, _, _, arguments, _, true, _, dispatch) = instruction,
                      symbol == declaration else { return nil }
                #expect(arguments.count == 1, "One packed vararg operand: \(name)")
                return dispatch
            }
            let dispatch = try #require(invocations.first, "Missing throwing callable invocation: \(name)")
            #expect(invocations.count == 1)
            if case let .itableDynamic(_, slot) = dispatch {
                #expect(slot == 0)
            } else {
                Issue.record("Expected KCallable interface dispatch: \(name)")
            }
        }
    }

    @Test
    func userImplementationOverridesTheBootstrapDeclaration() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KType
        class UserCallable(override val returnType: KType) : KCallable<Int> {
            override val name: String get() = "user"
            override fun call(vararg args: Any?): Int = 42
        }
        fun dispatch(value: KCallable<Int>): Int = value.call("argument")
        """)
        let sema = try #require(context.sema)
        let target = try #require(context.symbol("UserCallable.call"))
        let owner = try #require(context.symbol("kotlin.reflect.KCallable"))
        let declaration = try #require(context.symbol("kotlin.reflect.KCallable.call"))
        let nominal = try #require(context.symbol("UserCallable"))
        let layout = try #require(sema.symbols.nominalLayout(for: nominal))
        #expect(layout.itableSlots[owner] != nil)
        #expect(target != declaration)
        let kir = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "dispatch", in: kir, interner: context.interner)
        #expect(body.contains {
            if case let .virtualCall(symbol, _, _, _, _, true, _, _) = $0 { return symbol == declaration }
            return false
        })
    }
}
