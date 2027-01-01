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

@Suite
struct PrimitiveOuterReceiverScopeTests {
    enum Expected: Equatable, Sendable {
        case primitiveDirect
        case primitiveOuter
        case primitiveExplicit
        case innerMember
        case innerExtension
        case localFunction
    }

    @Test(arguments: [
        ("fun Int.probe(): Int = shl(bitCount = 1)", Expected.primitiveDirect),
        ("fun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .primitiveOuter),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .primitiveOuter),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Int.probe(): Inner.() -> Int = { shl(bitCount = 1) }", .innerMember),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Empty.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .innerExtension),
        ("fun Int.probe(): Empty.() -> Int = { this@probe.shl(bitCount = 1) }", .primitiveExplicit),
        ("fun Int.probe(): Inner.() -> Int = { shl(bitCount = 1) }", .innerMember),
        ("fun Empty.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .innerExtension),
        ("fun Int.probe(): Empty.() -> Int = {\nfun shl(bitCount: Int): Int = 9\nshl(bitCount = 1)\n}", .localFunction),
    ])
    func ordinaryPrimitiveOuterReceiverDoesNotDisturbNearerScopes(probe: String, expected: Expected) throws {
        let ctx = try semaContext(from: """
            package receiverprobe
            class Empty
            class Other
            class Inner { fun shl(bitCount: Int): Int = 7 }
            \(probe)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        // No package-level synthetic conversion adapter can rescue this call.
        #expect(sema.symbols.lookupAll(fqName: ["kotlin", "shl"].map(ctx.interner.intern)).isEmpty)
        let call: ExprID
        if expected == .primitiveExplicit {
            call = try #require(memberCallExprIDs(named: "shl", in: ast, interner: ctx.interner).first)
        } else {
            call = try #require(nameRefCallExprID(named: "shl", in: ast, interner: ctx.interner))
        }
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        switch expected {
        case .primitiveDirect, .primitiveOuter, .primitiveExplicit:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Int", "shl"])
            #expect(symbol.flags.contains(.compilerDefinedMember))
            #expect(sema.symbols.functionSignature(for: callee)?.receiverType == sema.types.intType)
        case .innerMember:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "Inner", "shl"])
        case .innerExtension:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "shl"])
        case .localFunction:
            #expect(symbol.flags.contains(.localFunction))
        }
        if expected == .primitiveOuter {
            let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
            #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
        }
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func aliasedExtensionAndPrimitiveCallableReferenceRemainAvailable() throws {
        let ctx = try semaContext(from: [
            """
            package aliases
            fun Int.shift(): Int = this.shl(1)
            """,
            """
            package receiverprobe
            import aliases.shift as renamed
            class Empty
            fun Int.aliased(): Empty.() -> Int = { renamed() }
            fun reference(): (Int, Int) -> Int = Int::shl
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "renamed", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["aliases", "shift"])
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func inapplicableAliasedExtensionDoesNotHideOuterPrimitiveMember() throws {
        let ctx = try semaContext(from: [
            """
            package aliases
            class Other
            fun Other.shift(bitCount: Int): Int = 99
            """,
            """
            package receiverprobe
            import aliases.shift as shl
            class Empty
            fun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "shl", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Int", "shl"])
        let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
    }

    @Test(arguments: [
        """
        class Empty
        class Other
        fun Other.route(): Int = 1
        fun Int.probe(): Empty.() -> Int = { route() }
        """,
        """
        class Empty
        class Other
        class Outer { fun route(): Int = 2 }
        fun Other.route(): Int = 1
        fun Outer?.probe(): Empty.() -> Int = { route() }
        """,
    ])
    func incompatibleExtensionCannotAdmitAbsentOrUnsafeOuterMember(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func incompatibleExtensionMustNotSupplyOuterMemberLambdaInputTypes() throws {
        // The ordinary late fallback cannot recover once the wrong extension
        // has supplied String as the implicit lambda input type.
        let ctx = try semaContext(from: """
            package receiverprobe
            class Empty
            class Other
            class Outer { fun route(block: (Int) -> Int): Int = block(1) }
            fun Other.route(block: (String) -> String): String = block("x")
            fun Outer.probe(): Empty.() -> Int = { route { it + 1 } }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "route", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "Outer", "route"])
        let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
    }
}

@Suite
struct ImplicitMemberWithLexicalFunctionTests {
    @Test
    func incompatibleExtensionDoesNotBecomeAFunctionValue() throws {
        let ctx = try kirContext(from: """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.implicitGet(): Int = get(0)
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let listGet = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "List", "get"].map(ctx.interner.intern)))
        let selected = sema.bindings.callBindings
        #expect(selected.values.contains { $0.chosenCallee == listGet })
        let listCall = try #require(selected.first { $0.value.chosenCallee == listGet }?.key)
        #expect(sema.bindings.exprType(for: listCall) == sema.types.intType)
        #expect(sema.bindings.implicitReceiverMemberNames[listCall] == ctx.interner.intern("get"))
        #expect(ast.arena.expr(listCall) != nil)
        let function = try #require(ctx.kir?.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(value) = declaration else { return nil }
            return value
        }.first { ctx.interner.resolve($0.name) == "implicitGet" })
        let selectedLink = try #require(sema.symbols.externalLinkName(for: listGet))
        #expect(function.body.filter {
            if case let .call(_, name, args, _, _, _, _, _) = $0 {
                return ctx.interner.resolve(name) == selectedLink && args.count == 2
            }
            return false
        }.count == 1)
    }

    @Test
    func applicableExtensionAndOrdinaryUserMemberRemainSelectable() throws {
        let ctx = try kirContext(from: """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.implicitExtension(): String = get(Key())
        class UserBox<T>(val item: T) { fun get(index: Int): T = item }
        fun UserBox<String>.get(key: Key): Int = 1
        fun UserBox<String>.implicitUserGet(): String = get(0)
        """)
        let sema = try #require(ctx.sema)
        let userGet = try #require(sema.symbols.lookup(fqName: ["UserBox", "get"].map(ctx.interner.intern)))
        let listExtension = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("get")]).first {
            sema.symbols.functionSignature(for: $0)?.returnType == sema.types.stringType
        })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == userGet })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == listExtension })
    }

    @Test
    func callableValueAndCallablePropertyStillOwnTheirCalls() throws {
        let ctx = try semaContext(from: """
        class Key
        class User(val get: (Int) -> Int)
        fun User.get(key: Key): String = "extension"
        fun User.memberValue(): Int = get(0)
        fun User.localValue(): String {
            val get: (Int) -> String = { "local" }
            return get(0)
        }
        class Token(val value: Int)
        fun Token(key: Key): String = "factory"
        fun ctor(): Token = Token(5)
        fun factory(): String = Token(Key())
        val route: (Int) -> String = { "value" }
        fun route(key: Key): Int = 1
        fun mixedValue(): String = route(0)
        """)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func bareFunctionReferenceStillRequiresInvocation() throws {
        let ctx = try semaContext(from: """
        fun ordinary(): Int = 1
        fun bad(): Any = ordinary
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0309", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" })
    }

    @Test(arguments: [
        """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.bad(): Int = get("not an index")
        """,
        """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>?.bad(): Int = get(0)
        """,
        """
        fun ordinary(value: Int): Int = value
        fun bad(): Int = ordinary("not an Int")
        """
    ])
    func invalidCallsAndBareFunctionValuesStayInvalid(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.hasError)
    }
}
