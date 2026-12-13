#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LazyDelegateLockTests {
    @Test
    func selectsRightmostEligibleArgumentEvenWithoutAType() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = ASTArena()
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let range = makeRange()
        let modeName = interner.intern("LazyThreadSafetyMode")
        let modeSymbol = symbols.define(
            kind: .enumClass, name: modeName, fqName: [interner.intern("kotlin"), modeName],
            declSite: nil, visibility: .public
        )
        let modeType = types.make(.classType(ClassType(classSymbol: modeSymbol)))
        let callee = arena.appendExpr(.nameRef(interner.intern("lazy"), range))
        let mode = arena.appendExpr(.nameRef(interner.intern("mode"), range))
        let lock = arena.appendExpr(.nameRef(interner.intern("lock"), range))
        let untyped = arena.appendExpr(.nameRef(interner.intern("untyped"), range))
        let initializer = arena.appendExpr(.nameRef(interner.intern("initialize"), range))
        sema.bindings.bindExprType(mode, type: modeType)
        sema.bindings.bindExprType(lock, type: types.anyType)

        func select(_ args: [ExprID]) -> ExprID? {
            let call = arena.appendExpr(.call(
                callee: callee, typeArgs: [], args: args.map { CallArgument(expr: $0) }, range: range
            ))
            return LazyThreadSafetyModeLowering.lockExpression(from: call, ast: ast, sema: sema, interner: interner)
        }

        #expect(LazyThreadSafetyModeLowering.lockExpression(from: nil, ast: ast, sema: sema, interner: interner) == nil)
        #expect(LazyThreadSafetyModeLowering.lockExpression(from: callee, ast: ast, sema: sema, interner: interner) == nil)
        #expect(select([]) == nil)
        #expect(select([initializer]) == nil)
        #expect(select([mode, mode, initializer]) == nil)
        #expect(select([untyped, lock, mode, initializer]) == lock)
        #expect(select([lock, untyped, mode, initializer]) == untyped)
        #expect(select(Array(repeating: mode, count: 8) + [untyped, mode, initializer]) == untyped)
    }

    @Test
    func passesLockToTopLevelAndMemberDelegateConstructors() throws {
        let source = """
        fun topLock(): Any = "top"
        fun memberLock(): Any = "member"
        val topWithLock: Int by lazy(topLock(), { 1 })
        val topWithMode: Int by lazy(LazyThreadSafetyMode.NONE, { 2 })
        class Holder {
            val memberWithLock: Int by lazy(memberLock(), { 3 })
            val memberWithMode: Int by lazy(LazyThreadSafetyMode.NONE, { 4 })
        }
        fun main() {}
        """
        let lazyDeclarations = """
        package kotlin
        enum class LazyThreadSafetyMode { SYNCHRONIZED, PUBLICATION, NONE }
        interface Lazy<out T> {
            operator fun getValue(thisRef: Any?, property: Any?): T
        }
        class LazyImpl<T>(
            private val initializer: () -> T, mode: LazyThreadSafetyMode, lock: Any?,
            initialValue: Any?, initialComputed: Boolean
        ) : Lazy<T> {
            override operator fun getValue(thisRef: Any?, property: Any?): T = initializer()
        }
        fun <T> lazy(lock: Any?, initializer: () -> T): Lazy<T> =
            LazyImpl(initializer, LazyThreadSafetyMode.SYNCHRONIZED, lock, null, false)
        fun <T> lazy(mode: LazyThreadSafetyMode, initializer: () -> T): Lazy<T> =
            LazyImpl(initializer, mode, null, null, false)
        """
        let ctx = try kirContext(from: [source, lazyDeclarations], includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let lazyConstructors = sema.symbols.lookupAll(fqName: ["kotlin", "LazyImpl", "<init>"].map(interner.intern))
        let topBody = try findKIRFunctionBody(named: "main", in: module, interner: interner)
        let memberConstructorName = ["Holder", "<init>"].map(interner.intern)
        let memberBody = try #require(findAllKIRFunctions(in: module).first {
            sema.symbols.symbol($0.symbol)?.fqName == memberConstructorName
        }).body

        for (body, producer) in [(topBody, "topLock"), (memberBody, "memberLock")] {
            let lock = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                      interner.resolve(callee) == producer else { return nil }
                return result
            }.first)
            let lockArguments = body.compactMap { instruction -> KIRExprID? in
                guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction,
                      lazyConstructors.contains(symbol), arguments.count == 6 else { return nil }
                return arguments[3]
            }
            try #require(lockArguments.count == 2)
            #expect(lockArguments[0] == lock)
            #expect(module.arena.expr(lockArguments[1]) == .null)
        }
    }
}
#endif
