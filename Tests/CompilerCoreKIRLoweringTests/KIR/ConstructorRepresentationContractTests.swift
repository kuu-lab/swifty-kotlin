@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorNominalIdentityTests {
    @Test
    func allocationAndReflectionUseTheSameNominalIdentity() throws {
        let ctx = try kirContext(from: """
        interface Marker
        open class Base(val n: Int)
        class Plain(n: Int) : Base(n), Marker
        data class Data(val n: Int) : Marker
        class Outer(val seed: Int) {
            inner class Inner(val value: Int = seed + 3) : Marker
        }
        fun regular(): Plain = Plain(5)
        fun data(): Data = Data(6)
        fun defaulted(o: Outer): Outer.Inner = o.Inner()
        fun safe(o: Outer?): Outer.Inner? = o?.Inner()
        fun explicit(o: Outer): Outer.Inner = o.Inner(7)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let arena = module.arena
        let interner = ctx.interner
        for (function, owner) in [
            ("regular", ["Plain"]), ("data", ["Data"]),
            ("defaulted", ["Outer", "Inner"]), ("safe", ["Outer", "Inner"]),
            ("explicit", ["Outer", "Inner"])
        ] {
            let ownerSymbol = try #require(sema.symbols.lookup(fqName: owner.map(interner.intern)))
            let identity = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: ownerSymbol, sema: sema, interner: interner
            )
            let encoded = RuntimeTypeCheckToken.encode(
                base: RuntimeTypeCheckToken.nominalBase, nullable: false, payload: identity
            )
            let body = try findKIRFunctionBody(named: function, in: module, interner: interner)
            let allocations = body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_object_new" else { return nil }
                return arguments
            }
            try #require(allocations.count == 1)
            try #require(allocations[0].count == 2)
            #expect(arena.expr(allocations[0][1]) == .intLiteral(identity))
            let metadata = body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "__kk_kclass_register_metadata" else { return nil }
                return arguments.first
            }
            #expect(metadata.filter { arena.expr($0) == .intLiteral(encoded) }.count == 1)
        }
    }
}

@Suite
struct ConstructorVarargStorageTypeTests {
    @Test
    func actualConstructorVarargsUsePrimitiveAndProjectedReferenceStorage() throws {
        let context = try kirContext(from: """
        class Ints(vararg val values: Int)
        class Strings(vararg val values: String)
        class Nullable(vararg val values: Int?)
        class Generic<T>(vararg val values: T)
        class Plain(val value: Int)
        class Secondary(val number: Int) {
            constructor(vararg values: String) : this(values.size)
        }
        enum class Choice(vararg val values: Int) { A(1, 2), B() }
        fun ints(): Ints = Ints(1, 2)
        fun strings(): Strings = Strings("a", "b")
        fun nullable(): Nullable = Nullable(1, null)
        fun generic(): Generic<String> = Generic<String>("x", "y")
        fun plain(): Plain = Plain(7)
        fun secondary(): Secondary = Secondary("a", "b")
        fun enumValue(): Choice = Choice.A
        fun refs(): (IntArray) -> Ints = ::Ints
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let interner = context.interner
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let intArray = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "IntArray"].map(interner.intern)))
        let array = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Array"].map(interner.intern)))
        let primitive = types.make(.classType(ClassType(classSymbol: intArray, args: [])))
        let nullableInt = types.makeNullable(types.intType)
        func expectedReference(_ element: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: array, args: [.out(element)])))
        }
        func storage(_ element: TypeID, flags: [Bool]) -> TypeID {
            driver.constructorParameterStorageType(
                at: 0, signature: FunctionSignature(
                    parameterTypes: [element], returnType: types.unitType, valueParameterIsVararg: flags
                ), sema: sema, interner: interner
            )
        }
        #expect(storage(types.intType, flags: [true]) == primitive)
        #expect(storage(types.stringType, flags: [true]) == expectedReference(types.stringType))
        #expect(storage(nullableInt, flags: [true]) == expectedReference(nullableInt))
        #expect(storage(types.intType, flags: [false]) == types.intType)
        #expect(storage(types.intType, flags: []) == types.intType)
        let generic = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: -1234), nullability: .nonNull)))
        #expect(storage(generic, flags: [true]) == expectedReference(generic))
        // No array declarations available: preserve the original element type.
        let (emptySema, _, emptyTypes, emptyInterner) = makeSemaModule()
        for element in [emptyTypes.intType, emptyTypes.stringType, emptyTypes.makeNullable(emptyTypes.intType)] {
            #expect(driver.constructorParameterStorageType(
                at: 0, signature: FunctionSignature(
                    parameterTypes: [element], returnType: emptyTypes.unitType, valueParameterIsVararg: [true]
                ), sema: emptySema, interner: emptyInterner
            ) == element)
        }
    }
}

@Suite
struct ConstructorLambdaEmissionIdentityTests {
    @Test
    func repeatedInitializerBodiesRetainDistinctCallableSymbols() throws {
        let context = try kirContext(from: """
        inline fun perform(block: () -> Unit) { block() }
        class Plain {
            val callback: () -> Int = { 42 }
            constructor()
            constructor(x: Int)
        }
        class Captured {
            val seed: Int = 42
            val callback: () -> Int = { this.seed }
            constructor()
            constructor(x: Int)
        }
        class Nested {
            val callback: () -> Int = outer@{
                perform { return@outer 42 }
                0
            }
            constructor()
            constructor(x: Int)
        }
        class Companion {
            val callback: () -> Int = { 42 }
            constructor(x: Int)
            constructor(x: Long)
            companion object { val callback: () -> Int = { 43 } }
        }
        fun seed(callback: () -> Int = { 42 }): Int = callback()
        fun one(): Int = seed()
        fun two(): Int = seed()
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let lambdas = functions.filter { context.interner.resolve($0.name).hasPrefix("kk_lambda_") }
        let groups = Dictionary(grouping: lambdas, by: \.name)
        #expect(groups.values.map(\.count).sorted() == [1, 1, 2, 2, 2, 2, 2])
        #expect(Set(lambdas.map(\.symbol)).count == lambdas.count)
        let lambdaSymbols = Set(lambdas.map(\.symbol))
        let allTargets = lambdas.flatMap { function in
            function.body.compactMap { instruction -> SymbolID? in
                guard case let .nonLocalReturn(_, .function(symbol)) = instruction else { return nil }
                return symbol
            }
        }
        #expect(allTargets.count == 2)
        #expect(Set(allTargets).count == 2)
        #expect(Set(allTargets).isSubset(of: lambdaSymbols))
    }

    @Test
    func emissionReservationAndNestedTargetRestore() {
        let context = KIRLoweringContext()
        let expression = ExprID(rawValue: 10)
        let reserved = context.syntheticLambdaSymbol(for: expression)
        let first = context.beginSyntheticLambdaEmission(for: expression)
        #expect(first.symbol == reserved)
        context.endSyntheticLambdaEmission(for: expression, previous: first.previous)
        let second = context.beginSyntheticLambdaEmission(for: expression)
        #expect(second.symbol != reserved)
        #expect(context.syntheticLambdaSymbol(for: expression) == second.symbol)
        let nested = context.beginSyntheticLambdaEmission(for: expression)
        #expect(nested.symbol != second.symbol && nested.symbol != reserved)
        #expect(context.syntheticLambdaSymbol(for: expression) == nested.symbol)
        context.endSyntheticLambdaEmission(for: expression, previous: nested.previous)
        #expect(context.syntheticLambdaSymbol(for: expression) == second.symbol)
        context.endSyntheticLambdaEmission(for: expression, previous: second.previous)
        #expect(context.syntheticLambdaSymbol(for: expression) == reserved)
        context.resetModuleState()
        let next = context.syntheticLambdaSymbol(for: expression)
        let afterReset = context.beginSyntheticLambdaEmission(for: expression)
        #expect(afterReset.symbol == next)
        context.endSyntheticLambdaEmission(for: expression, previous: afterReset.previous)
    }
}
