@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LexicalCallableReceiverApplicabilityTests {
    @Test(arguments: [
        """
        fun bad(): Int {
            val f: (String) -> Int = { 1 }
            return "x".f()
        }
        """,
        """
        fun bad(g: (String, Int) -> Int): Int = "x".g(7)
        """,
    ])
    func aRegularFunctionValueIsNotAnExtensionCallable(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ["f", "g"].contains(ctx.interner.resolve(name))
        })
        #expect(sema.bindings.callableValueCalls[id] == nil)
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func declaredReceiverFunctionValuesUseOrdinaryExtensionCallableResolution() throws {
        let ctx = try semaContext(from: """
        typealias ReceiverFn = String.(Int) -> Int
        fun ordinary(f: (String, Int) -> Int): Int = f("a", 1)
        fun local(): Int { val f: String.() -> Int = { 1 }; return "x".f() }
        fun alias(f: ReceiverFn): Int = "x".f(3)
        fun <T> generic(x: T, f: T.() -> Int): Int = x.f()
        fun safe(x: String?, f: String.() -> Int): Int? = x?.f()
        fun refFn(x: String): Int = 2
        fun adapted(): Int { val f: String.() -> Int = ::refFn; return "x".f() }
        fun nullableReceiver(x: String?, f: String?.() -> Int): Int = x.f()
        fun two(f: String.(Int) -> Int): Int = "x".f(5)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callableValueCalls.values.filter { $0.extensionCallableExpr != nil }
        #expect(bindings.count == 7)
        for binding in bindings {
            guard case let .functionType(function) = sema.types.kind(of: binding.functionType) else {
                Issue.record("Expected receiver function type")
                continue
            }
            #expect(function.receiver != nil)
        }
    }

    @Test
    func lexicalCallableValuesPrecedeCollectionRecovery() throws {
        let ctx = try semaContext(from: """
        fun local(xs:Sequence<Int>):String {
            val reduce: Sequence<Int>.((Int,Int)->Int)->String = { "local" }
            return xs.reduce { a,b -> a+b }
        }
        fun parameter(xs:Sequence<Int>, reduce:Sequence<Int>.((Int,Int)->Int)->String, f:(Int,Int)->Int):String =
            xs.reduce(f)
        fun safe(xs:Sequence<Int>?, reduce:Sequence<Int>.((Int,Int)->Int)->String):String? =
            xs?.reduce { a,b -> a+b }
        fun nullableReceiver(xs:Sequence<Int>?, reduce:Sequence<Int>?.((Int,Int)->Int)->String):String =
            xs.reduce { a,b -> a+b }
        fun nullableValue(xs:Sequence<Int>, reduce:(Sequence<Int>.((Int,Int)->Int)->String)?):Int =
            xs.reduce { a,b -> a+b }
        fun mapped(xs:List<Int>):String {
            val map: List<Int>.((Int)->Int)->String = { "mapped" }
            return xs.map { n -> n+1 }
        }
        fun zero(xs:Sequence<Int>):String {
            val sum: Sequence<Int>.()->String = { "sum" }
            return xs.sum()
        }
        fun unrelated(xs:Sequence<Int>):Int {
            val reduce: List<Int>.((Int,Int)->Int)->String = { "wrong" }
            return xs.reduce { a,b -> a+b }
        }
        fun wrongShape(xs:Sequence<Int>):Int {
            val reduce: Sequence<Int>.(Int)->String = { "wrong" }
            return xs.reduce { a,b -> a+b }
        }
        fun noncallable(xs:Sequence<Int>):Int {
            val reduce = 7
            return xs.reduce { a,b -> a+b }
        }
        fun wrongAnnotated(xs:Sequence<Int>):Int {
            val reduce: Sequence<Int>.((String,String)->String)->String = { "wrong" }
            return xs.reduce { a:Int,b:Int -> a+b }
        }
        fun correctAnnotated(xs:Sequence<Int>):String {
            val reduce: Sequence<Int>.((Int,Int)->Int)->String = { "right" }
            return xs.reduce { a:Int,b:Int -> a+b }
        }
        fun declaration(xs:Sequence<Int>, reduce:Sequence<Int>.((Int,Int)->Int)->String, operation:(Int,Int)->Int):Int {
            fun Sequence<Int>.reduce(op:(Int,Int)->Int):Int = op(1,2)
            return xs.reduce(operation)
        }
        class RealMember {
            fun reduce(op:(Int,Int)->Int):Int=op(2,3)
        }
        fun realMember(xs:RealMember):Int {
            val reduce: RealMember.((Int,Int)->Int)->String = { "wrong" }
            return xs.reduce { a,b -> a+b }
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var lexicalCalls = 0
        var ordinaryCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(_, n, _, _, sr): (name, range, safe) = (n, sr, false)
            case let .safeMemberCall(_, n, _, _, sr): (name, range, safe) = (n, sr, true)
            default: continue
            }
            let member = ctx.interner.resolve(name)
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["reduce", "map", "sum"].contains(member)
            else { continue }
            let result = try #require(sema.bindings.exprType(for: id))
            if let binding = sema.bindings.callableValueCallBinding(for: id) {
                let callee = try #require(binding.extensionCallableExpr)
                let symbol = try #require(sema.bindings.identifierSymbol(for: callee))
                let info = try #require(sema.symbols.symbol(symbol))
                #expect(info.kind == .local || info.kind == .valueParameter)
                #expect(info.name == name)
                #expect(binding.receiverArgumentOffset == 1)
                #expect(binding.parameterMapping == (member == "sum" ? [:] : [1: 0]))
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(result == (safe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
                guard case let .functionType(function) = sema.types.kind(of: binding.functionType) else {
                    Issue.record("Expected extension-function value")
                    continue
                }
                #expect(function.receiver != nil)
                if member != "sum" {
                    guard let parameter = function.params.first,
                          case let .functionType(callback) = sema.types.kind(of: parameter)
                    else {
                        Issue.record("Expected declared contextual callback")
                        continue
                    }
                    #expect(callback.params == (member == "map" ? [sema.types.intType] : [sema.types.intType, sema.types.intType]))
                    #expect(callback.returnType == sema.types.intType)
                }
                lexicalCalls += 1
            } else {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.name == name)
                #expect(member == "reduce")
                #expect(result == sema.types.intType)
                ordinaryCalls += 1
            }
        }
        #expect(lexicalCalls == 7)
        #expect(ordinaryCalls == 7)
    }

}
