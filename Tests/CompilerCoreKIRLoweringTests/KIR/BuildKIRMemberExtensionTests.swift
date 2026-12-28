#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func importedCompanionExtensionGetterSuppliesSingletonReceiver() throws {
        let ctx = try kirContext(from: """
        import Factory.Companion.scaled
        class Factory {
            companion object {
                val Long.scaled: Long get() = this * 1000000L
            }
        }
        fun read(): Long = 1L.scaled
        fun readNullable(value: Long?): Long? = value?.scaled
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let getter = try #require(findAllKIRFunctions(in: module).first {
            $0.name == KnownCompilerNames(interner: ctx.interner).get
        })
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: getter.symbol))
        #expect(getter.params.count == 2)
        for name in ["read", "readNullable"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let call = try #require(body.first {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                    return symbol == getter.symbol
                }
                return false
            })
            if case let .call(_, _, arguments, _, _, _, _, _) = call {
                #expect(arguments.count == 2)
                if let dispatch = arguments.first {
                    #expect(module.arena.exprType(dispatch) == getter.params[0].type)
                    #expect(body.contains {
                        if case let .constValue(result, .symbolRef(symbol)) = $0 {
                            return result == dispatch && symbol == owner
                        }
                        return false
                    })
                }
            }
        }
    }

    @Test
    func importedCompanionExtensionPropertyCarriesSingletonReceiver() throws {
        let ctx = try kirContext(from: [
            """
            package factories
            class Factory {
                companion object {
                    val Int.score: Int get() = this + 10
                }
            }
            """,
            """
            import factories.Factory.Companion.score
            fun main() { println(2.score) }
            """,
        ], includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let getter = try #require(findAllKIRFunctions(in: module).first {
            $0.name == KnownCompilerNames(interner: ctx.interner).get
                && sema.symbols.memberExtensionOwnerSymbol(for: $0.symbol) != nil
        })
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let call = try #require(body.first {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 {
                return symbol == getter.symbol
            }
            return false
        })
        if case let .call(_, _, arguments, _, _, _, _, _) = call {
            #expect(arguments.count == getter.params.count)
            #expect(arguments.count == 2)
            let receiver = try #require(arguments.first)
            #expect(module.arena.exprType(receiver) == getter.params[0].type)
        }
    }

    @Test
    func memberExtensionPropertyAccessorsCarryBothReceivers() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            var stored: Int = 0
            var Int.score: Int
                get() = this + offset + stored
                set(value) { stored = value - this - offset }
            fun use() { 2.score = 10; 2.score += 3; println(2.score) }
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        let getter = try #require(functions.first { $0.name == KnownCompilerNames(interner: ctx.interner).get })
        let setter = try #require(functions.first { $0.name == KnownCompilerNames(interner: ctx.interner).sbSet })
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: getter.symbol))
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: setter.symbol) == owner)
        #expect(getter.params.count == 2)
        #expect(setter.params.count == 3)
        #expect(sema.types.kind(of: getter.params[0].type) == .classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        #expect(sema.types.kind(of: getter.params[1].type) == .primitive(.int, .nonNull))
        let body = try findKIRFunctionBody(named: "use", in: module, interner: ctx.interner)
        var getterCalls = 0
        var setterCalls = 0
        for instruction in body {
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction {
                if symbol == getter.symbol {
                    getterCalls += 1
                    #expect(arguments.count == 2)
                }
                if symbol == setter.symbol {
                    setterCalls += 1
                    #expect(arguments.count == 3)
                }
            }
        }
        #expect(getterCalls == 2)
        #expect(setterCalls == 2)
    }

    @Test
    func memberExtensionPropertyLambdaCapturesDispatchReceiver() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            val Int.score: Int get() = this + offset
            fun use(): Int { val block = { 3.score }; return block() }
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let getter = try #require(functions.first { $0.name == KnownCompilerNames(interner: ctx.interner).get })
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first)
        #expect(lambda.params.count == 1)
        #expect(lambda.body.contains { instruction in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction {
                return symbol == getter.symbol && arguments.count == 2
            }
            return false
        })
    }


    @Test
    func localObjectMemberExtensionPropertyReadUsesRegisteredAccessor() throws {
        let ctx = try kirContext(from: """
        object O
        fun main() {
            val oo = object {
                var O.e: String
                    get() = "ge"
                    set(v) {}
                fun probe() {
                    O.e = "c"
                    println(O.e)
                }
            }
            oo.probe()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let functions = findAllKIRFunctions(in: module)
        let getter = try #require(functions.first {
            $0.name == KnownCompilerNames(interner: ctx.interner).get
                && sema.symbols.memberExtensionOwnerSymbol(for: $0.symbol) != nil
        })
        #expect(getter.params.count == 2)
        let getterCalls = functions.flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == getter.symbol
            else { return nil }
            return arguments
        }
        #expect(!getterCalls.isEmpty, "expected a .call getter invocation")
        #expect(getterCalls.allSatisfy { $0.count == 2 })
        #expect(!functions.flatMap(\.body).contains { instruction in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == KnownCompilerNames(interner: ctx.interner).get && symbol == nil
        })
    }

    @Test
    func memberExtensionPropertyVirtualGetterUsesDispatchReceiver() throws {
        let ctx = try kirContext(from: """
        open class Base {
            open val Int.score: Int get() = this + 10
            open val count: Int get() = 11
            val exact: Int get() = 13
            fun use(): Int = 2.score
            fun readCount(): Int = count
            fun readExact(): Int = exact
        }
        class Derived : Base() {
            override val Int.score: Int get() = this + 20
            override val count: Int get() = 21
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "use", in: module, interner: ctx.interner)
        let call = try #require(body.first { instruction in
            if case .virtualCall = instruction { return true }
            return false
        })
        if case let .virtualCall(symbol, _, receiver, arguments, _, _, _, _) = call {
            let accessor = try #require(symbol)
            let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: accessor))
            #expect(sema.types.kind(of: try #require(module.arena.exprType(receiver))) == .classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            )))
            #expect(arguments.count == 1)
            #expect(sema.types.kind(of: try #require(module.arena.exprType(arguments[0]))) == .primitive(.int, .nonNull))
        }
        let base = try #require(ctx.symbol("Base"))
        let count = try #require(ctx.symbol("Base.count"))
        let exact = try #require(ctx.symbol("Base.exact"))
        let virtualGetter = sema.symbols.extensionPropertyGetterAccessor(for: count)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: count)
        let directGetter = sema.symbols.extensionPropertyGetterAccessor(for: exact)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: exact)
        let countBody = try findKIRFunctionBody(named: "readCount", in: module, interner: ctx.interner)
        let exactBody = try findKIRFunctionBody(named: "readExact", in: module, interner: ctx.interner)
        #expect(countBody.contains { instruction in
            guard case let .virtualCall(symbol, _, receiver, args, _, canThrow, _, dispatch) = instruction,
                  case .vtable = dispatch,
                  let receiverType = module.arena.exprType(receiver)
            else { return false }
            return symbol == virtualGetter && args.isEmpty && !canThrow
                && sema.types.kind(of: receiverType) == .classType(ClassType(classSymbol: base, args: [], nullability: .nonNull))
        })
        #expect(kirCalls(in: exactBody).contains { call in
            call.symbol == directGetter && call.arguments.count == 1 && !call.canThrow
        })
    }

}

extension BuildKIRRegressionTests {
    @Test
    func memberExtensionHasDispatchAndExtensionReceiverParameters() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            fun Int.plusOffset(): Int = this + offset
            fun use(n: Int): Int = n.plusOffset()
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let function = try #require(findAllKIRFunctions(in: module).first {
            $0.name == ctx.interner.intern("plusOffset")
        })
        #expect(function.params.count == 2)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.symbol(function.symbol)?.flags.contains(.localFunction) == false)
        #expect(sema.types.kind(of: function.params[1].type) == .primitive(.int, .nonNull))
        let owner = try #require(sema.symbols.parentSymbol(for: function.symbol))
        #expect(sema.types.kind(of: function.params[0].type) == .classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        let body = try findKIRFunctionBody(named: "use", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction {
                return symbol == function.symbol && arguments.count == 2
            }
            return false
        })
    }

    @Test
    func memberExtensionDefaultStubForwardsBothReceivers() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            fun Int.plusOffset(extra: Int = offset): Int = this + offset + extra
            fun use(n: Int): Int = n.plusOffset()
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let original = try findKIRFunction(named: "plusOffset", in: module, interner: ctx.interner)
        let stub = try #require(findAllKIRFunctions(in: module).first {
            $0.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: original.symbol)
        })
        try #require(stub.params.count == 4)
        let forwarding = try #require(kirCalls(in: stub.body).first { $0.symbol == original.symbol })
        try #require(forwarding.arguments.count == 3)
        let receivers = zip(forwarding.arguments.prefix(2), stub.params.prefix(2))
        let prologue = receivers.map { KIRInstruction.constValue(result: $0.0, value: .symbolRef($0.1.symbol)) }
        #expect(Array(stub.body.prefix(3)) == [.beginBlock] + prologue && prologue.allSatisfy { entry in stub.body.filter { $0 == entry }.count == 1 })
        #expect(receivers.allSatisfy { module.arena.expr($0.0) == .symbolRef($0.1.symbol) && module.arena.exprType($0.0) == $0.1.type })
    }

    @Test
    func memberExtensionCallInsideLambdaCapturesDispatchReceiver() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            fun Int.plusOffset(): Int = this + offset
            fun use(n: Int): Int {
                val block = { n.plusOffset() }
                return block()
            }
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let member = try #require(functions.first {
            $0.name == ctx.interner.intern("plusOffset")
        })
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first)
        #expect(lambda.params.count == 2)
        #expect(lambda.body.contains { instruction in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction {
                return symbol == member.symbol && arguments.count == 2
            }
            return false
        })
    }

    @Test
    func memberExtensionReturnedLambdaCapturesBothReceivers() throws {
        let ctx = try kirContext(from: """
        class C(private var offset: Int) {
            fun Int.capture(): () -> Int = { this + offset }
        }
        """, includeStdlib: true)
        _ = try #require(ctx.kir)
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first)
        #expect(lambda.params.count == 2)
        let sema = try #require(ctx.sema)
        #expect(lambda.params.contains {
            if case .classType = sema.types.kind(of: $0.type) { return true }
            return false
        })
        #expect(lambda.params.contains {
            sema.types.kind(of: $0.type) == .primitive(.int, .nonNull)
        })
    }

    @Test
    func memberExtensionLambdaKeepsSameTypedReceiversDistinct() throws {
        let ctx = try kirContext(from: """
        class C(private val offset: Int) {
            fun C.capture(): () -> Int = { offset + this@C.offset }
        }
        """, includeStdlib: true)
        _ = try #require(ctx.kir)
        let lambda = try #require(findKIRLambdaFunctions(in: ctx).first)
        #expect(lambda.params.count == 2)
        let propertyReceivers = lambda.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                  let receiver = arguments.first,
                  let module = ctx.kir,
                  resolveForwardedSymbolRef(receiver, in: lambda.body, module: module)
                      .map({ symbol in lambda.params.contains { $0.symbol == symbol } }) == true
            else { return nil }
            return receiver
        }
        #expect(Set(propertyReceivers).count == 2)
    }

    @Test
    func memberExtensionOnOwnerTypeIsNotAnOrdinaryMember() throws {
        let ctx = try kirContext(from: """
        class C(val offset: Int) {
            fun C.sum(): Int = offset + this@C.offset
            fun use(other: C): Int = other.sum()
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let function = try #require(findAllKIRFunctions(in: module).first {
            $0.name == KnownCompilerNames(interner: ctx.interner).sum
        })
        #expect(function.params.count == 2)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.memberExtensionOwnerSymbol(for: function.symbol) != nil)
    }

    @Test
    func localExtensionCallPassesReceiverArgument() throws {
        let ctx = try kirContext(from: """
        class Scope {
            fun localCaller(): Int {
                fun Scope.helper(): Int = 42
                return helper()
            }
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let helper = try #require(findAllKIRFunctions(in: module).first {
            $0.name == ctx.interner.intern("helper")
        })
        let caller = try #require(findAllKIRFunctions(in: module).first {
            $0.name == ctx.interner.intern("localCaller")
        })
        #expect(caller.body.contains { instruction in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction {
                return symbol == helper.symbol && !arguments.isEmpty
            }
            return false
        })
    }
}

extension BuildKIRRegressionTests {
    @Test func testMemberExtensionFunctionArgumentIsMaterializedPastBothReceivers() throws {
        let source = """
        class Box
        class Outer<R> {
            fun <E> Box.onThing(block: suspend (E) -> R) {}
            fun test(b: Box, r: R) {
                b.onThing<Int> { r }
            }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let module = try #require(ctx.kir)
        let testBody = try findKIRFunctionBody(named: "test", in: module, interner: ctx.interner)
        var memberCallArguments: [KIRExprID]?
        for instruction in testBody {
            switch instruction {
            case let .call(_, callee, arguments, _, _, _, _, _)
                where callee == ctx.interner.intern("onThing"):
                memberCallArguments = arguments
            case let .virtualCall(_, callee, _, arguments, _, _, _, _)
                where callee == ctx.interner.intern("onThing"):
                memberCallArguments = arguments
            default:
                continue
            }
        }
        let callArgs = try #require(memberCallArguments, "expected an onThing call in test")
        #expect(callArgs.count == 3, "member-extension call args must be [dispatch, extension, block]")
        let block = try #require(callArgs.last)
        #expect(testBody.contains { instruction in
            guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                  result == block, let entry = arguments.first
            else { return false }
            return (try? referencedKIRFunction(entry, in: module)) != nil
        }, "block argument must come from the materialized function value")
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testNoStdlibDoesNotInventNonCancellableObject() throws {
        let ctx = try semaContext(from: "class Ordinary", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let owner = ["kotlinx", "coroutines", "NonCancellable"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupNominal(fqName: owner) == nil)
        #expect(sema.symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "Job"].map(ctx.interner.intern)) != nil)
    }

    @Test
    func testSyntheticReceiverExtensionPropertiesCaptureBoundReceiver() throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.test.*

        class Other
        val Other.probe: Long
            get() = 17L
        val TestScope.probe: Long
            get() = this.currentTime
        val CoroutineScope.scopeProbe: Boolean
            get() = coroutineContext != null

        fun sourceSingleton(): Job = NonCancellable

        @OptIn(ExperimentalCoroutinesApi::class)
        fun main() {
            runTest {
                println(coroutineContext)
                println(testScheduler)
                println(probe)
                println(scopeProbe)
                listOf(1).forEach {
                    println(probe)
                    println(scopeProbe)
                }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let singleton = try #require(ctx.symbol("kotlinx.coroutines.NonCancellable"))
        let singletonInfo = try #require(sema.symbols.symbol(singleton))
        #expect(singletonInfo.kind == .object)
        #expect(singletonInfo.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == "__bundled_kotlinx/coroutines/NonCancellable.kt")
        #expect(sema.symbols.externalLinkName(for: singleton) == "kk_non_cancellable_instance")
        let singletonFunction = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "sourceSingleton"
            else { return nil }
            return function
        }.first)
        let singletonCalls = singletonFunction.body.filter {
            guard case let .call(symbol, name, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
            return symbol == singleton && ctx.interner.resolve(name) == "kk_non_cancellable_instance"
                && arguments.isEmpty && !canThrow && thrown == nil
        }
        #expect(singletonCalls.count == 1)
        #expect(!singletonFunction.body.contains {
            guard case let .call(_, name, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(name) == "kk_object_new"
        })

        let scope = try #require(ctx.symbol("kotlinx.coroutines.test.TestScope"))
        let properties = ["probe", "scopeProbe"].flatMap { name in
            sema.symbols.lookupAll(fqName: [ctx.interner.intern(name)])
        }
        let getters = properties.compactMap { property -> SymbolID? in
            guard let receiver = sema.symbols.extensionPropertyReceiverType(for: property),
                  let scopeType = sema.symbols.propertyType(for: scope),
                  sema.types.isSubtype(scopeType, receiver)
            else { return nil }
            return sema.symbols.extensionPropertyGetterAccessor(for: property)
        }
        #expect(getters.count == 2)
        let lambdas = try findKIRLambdaFunctions(in: ctx).filter { function in
            function.body.contains { instruction in
                    guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
                    return getters.contains(symbol)
                }
        }
        #expect(lambdas.count == 2, "Both direct and nested property reads must invoke getters")
        for lambda in lambdas {
            #expect(lambda.params.contains { parameter in
                guard case let .classType(type) = sema.types.kind(of: parameter.type) else { return false }
                return type.classSymbol == scope
            }, "The nested lambda must capture the TestScope receiver")
            for getter in getters {
                #expect(lambda.body.contains { instruction in
                    guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                          symbol == getter, arguments.count == 1,
                          let receiverType = module.arena.exprType(arguments[0]),
                          case let .classType(type) = sema.types.kind(of: receiverType)
                    else { return false }
                    return type.classSymbol == scope
                })
            }
            #expect(!lambda.body.contains { instruction in
                guard case let .loadGlobal(_, symbol) = instruction else { return false }
                return properties.contains(symbol)
            })
        }
    }
}

extension BuildKIRRegressionTests {
    @Test func testImplicitReceiverSyntheticMemberPropertyLowersToReceiverCall() throws {
        let ctx = try kirContext(from: KotlinSourceFixtures.implicitReceiverSyntheticMemberProperty, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let collections = [ctx.interner.intern("kotlin"), ctx.interner.intern("collections")]
        let functions = findAllKIRFunctions(in: module)
        for member in ["lastIndex", "indices"] {
            let memberSymbols = sema.symbols.lookupAll(fqName: collections + [ctx.interner.intern(member)])
            #expect(!memberSymbols.isEmpty, "expected kotlin.collections.\(member) symbols")
            #expect(functions.contains { function in
                function.body.contains { instruction in
                    guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
                    return arguments.count == 1 && symbol.map { memberSymbols.contains($0) } == true
                }
            }, "expected a one-argument call to kotlin.collections.\(member) with the implicit receiver")
            #expect(!functions.contains { function in
                function.body.contains { instruction in
                    guard case let .constValue(_, value) = instruction,
                          case let .symbolRef(symbol) = value
                    else { return false }
                    return memberSymbols.contains(symbol)
                }
            }, "\(member) must not lower to a raw symbolRef of the function")
        }
    }

    @Test func testImplicitReceiverOrdinaryFunctionsAreNotInvoked() throws {
        _ = try semaContext(from: """
        fun <T> List<T>.myProp(): Int = 99

        fun main() {
            val user: List<Int>.() -> Int = { myProp }
            val stdlib: List<Int>.() -> Int = { first }
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0309", containing: "function invocation 'myProp()' expected"),
            .error("KSWIFTK-SEMA-0309", containing: "function invocation 'first()' expected"),
        ], includeStdlib: true)
    }
}
#endif
