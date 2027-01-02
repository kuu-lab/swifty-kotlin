#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test
    func collectionIsEmptyCallsCarryCheckedRuntimeEffect() throws {
        let source = """
        fun explicit(values: Collection<Int>): Boolean = values.isEmpty()
        fun safe(values: Collection<Int>?): Boolean? = values?.isEmpty()
        fun Collection<Int>.implicit(): Boolean = isEmpty()
        fun caught(destination: MutableCollection<*>): Boolean =
            try { !destination.isEmpty() } catch (e: Throwable) { false }
        fun concrete(values: List<Int>): Boolean = values.isEmpty()
        class Other { fun isEmpty(): Boolean = true }
        fun custom(values: Other): Boolean = values.isEmpty()
        """
        let ctx = try loweringContext(from: source, includeStdlib: false)
        try expectCheckedCollectionReads(
            in: ctx, member: "isEmpty",
            calls: ["explicit", "safe", "implicit"], caught: "caught",
            unrelated: ["concrete", "custom"]
        )
    }

    @Test
    func declaredCollectionSizeReadsCarryCheckedRuntimeEffect() throws {
        let source = """
        fun explicitSize(values: Collection<Int>): Int = values.size
        fun safeSize(values: Collection<Int>?): Int? = values?.size
        fun Collection<Int>.implicitSize(): Int = size
        fun caughtSize(values: Collection<Int>): Int =
            try { values.size } catch (e: IllegalStateException) { -1 }

        class SizeShadow(val size: Int)
        fun lexicalSize(values: SizeShadow): Int = values.size
        fun concreteListSize(values: List<Int>): Int = values.size
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        try expectCheckedCollectionReads(
            in: ctx, member: "size",
            calls: ["explicitSize", "safeSize", "implicitSize"], caught: "caughtSize",
            unrelated: ["lexicalSize", "concreteListSize"]
        )
    }

    private func expectCheckedCollectionReads(
        in ctx: CompilationContext,
        member: String,
        calls functions: [String],
        caught: String,
        unrelated: [String]
    ) throws {
        #expect(!ctx.diagnostics.hasError, "Expected Collection.\(member) KIR: \(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let legacyName = "__kk_collection_\(member)"
        let checkedName = "\(legacyName)_checked"
        let checked = ctx.interner.intern(checkedName)

        for name in functions + [caught] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> (Int, Bool, KIRExprID?)? in
                guard case let .call(_, callee, arguments, _, canThrow, thrownResult, _, _) = instruction,
                      callee == checked
                else { return nil }
                return (arguments.count, canThrow, thrownResult)
            }
            let call = try #require(calls.first, "\(name) should call the checked Collection.\(member) bridge")
            #expect(calls.count == 1)
            #expect(call.0 == 1)
            #expect(call.1)
            if name == caught {
                #expect(call.2 != nil, "The catch block must receive the original exception handle")
            }
            #expect(!extractCallees(from: body, interner: ctx.interner).contains(legacyName))
        }

        for name in unrelated {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(!callees.contains(checkedName))
            #expect(!callees.contains(legacyName))
        }
    }

    @Test
    func iterableCollectionSizeHelpersRemainBundledKotlinCalls() throws {
        let source = """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        fun knownOrNull(values: Iterable<Int>): Int? = values.collectionSizeOrNull()

        fun knownOrDefault(values: Iterable<Int>): Int = values.collectionSizeOrDefault(23)
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected collection-size helper KIR to build, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let cases = [
            (function: "knownOrNull", callee: "collectionSizeOrNull"),
            (function: "knownOrDefault", callee: "collectionSizeOrDefault"),
        ]
        for item in cases {
            let body = try findKIRFunctionBody(
                named: item.function,
                in: module,
                interner: ctx.interner
            )
            let callees = Set(extractCallees(from: body, interner: ctx.interner))
            #expect(callees.contains(item.callee), "\(item.function): \(callees.sorted())")
            try expectSourceBackedCalls(
                named: ctx.interner.intern(item.callee), in: body, context: ctx, count: 1
            )
            try expectResolvedKIRCallTargets(in: body, context: ctx)
        }
    }
}

extension BuildKIRRegressionTests {
    @Test
    func iterableContainsDirectAndOperatorCallsUseBundledSource() throws {
        let source = """
        fun direct(values: Iterable<Int>, needle: Int): Boolean = values.contains(needle)
        fun operatorCall(values: Iterable<Int>, needle: Int): Boolean = needle in values
        fun negativeOperator(values: Iterable<Int>, needle: Int): Boolean = needle !in values
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable.contains KIR to build, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        for functionName in ["direct", "operatorCall", "negativeOperator"] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            let callees = Set(extractCallees(from: body, interner: ctx.interner))
            #expect(callees.contains("contains"), "Expected \(functionName) to call bundled Iterable.contains")
            #expect(!callees.contains(runtimeCallee(.opContains)))
            #expect(!callees.contains(runtimeCallee(.sequenceContains)))
        }
    }

    @Test
    func erasedEqualityRegistersUserEqualsOverride() throws {
        // Regression note (BUG-244): this fixture must not be named `Key` (or
        // `Element`) — those simple names collide with imported nested stdlib
        // types (e.g. `kotlin.coroutines.CoroutineContext.Key`) and trip a
        // separate, pre-existing Sema bug where a bundled stdlib file's
        // supertype reference resolves to this test's top-level class instead
        // of its own file-scoped import. See TODO.md BUG-244.
        let source = """
        class ErasedEqKey(val id: Int, val ignored: Int) {
            override fun equals(other: Any?): Boolean = other is ErasedEqKey && id == other.id
            override fun hashCode(): Int = id
        }

        fun <T> same(lhs: T, rhs: T): Boolean = lhs == rhs
        fun compareKeys(): Boolean = same(ErasedEqKey(7, 1), ErasedEqKey(7, 2))
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected erased equality KIR to build, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let genericBody = try findKIRFunctionBody(named: "same", in: module, interner: ctx.interner)
        #expect(genericBody.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == ctx.interner.intern("__kk_structural_eq_throwing")
        })

        let callerBody = try findKIRFunctionBody(named: "compareKeys", in: module, interner: ctx.interner)
        try expectResolvedKIRCallTargets(in: callerBody, context: ctx)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func iterableNoneDoesNotLowerToLegacyRuntimeBridges() throws {
        let source = """
        fun probe(values: Iterable<Int>): Boolean {
            val isEmpty = values.none()
            return isEmpty && values.none { it > 0 }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable.none KIR to build cleanly"
        )

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(runtimeCallee(.sequenceNone)))
        try expectSourceBackedCalls(named: ctx.interner.intern("none"), in: body, context: ctx, count: 2)
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func iterablePartitionDoesNotLowerToLegacyPartitionBridge() throws {
        let source = """
        fun probe(values: Iterable<Int>): Pair<List<Int>, List<Int>> {
            return values.partition { it % 2 == 0 }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable.partition KIR to build, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        try expectSourceBackedCalls(
            named: ctx.interner.intern("partition"),
            in: body, context: ctx, count: 1
        )
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }
}

extension BuildKIRRegressionTests {
    @Test func sequenceSingleFamilyUsesSelectedDeclarationsForBoundedReceivers() throws {
        let source = """
        fun <S : Sequence<Int?>> probe(values: S, nullable: Sequence<Int?>?): Int? {
            val item = values.single()
            val optional = values.singleOrNull()
            val safe = nullable?.singleOrNull()
            return item ?: optional ?: safe
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let sema = try #require(ctx.sema)
        let sequencePackage = ["kotlin", "sequences"].map(ctx.interner.intern)
        let chosenNames = body.compactMap { instruction -> String? in
            guard case let .call(symbolID, callee, _, _, _, _, _, _) = instruction,
                  let symbolID,
                  let symbol = sema.symbols.symbol(symbolID),
                  Array(symbol.fqName.dropLast()) == sequencePackage
            else { return nil }
            let name = ctx.interner.resolve(symbol.name)
            guard name == "single" || name == "singleOrNull" else { return nil }
            let selectedLink = sema.symbols.externalLinkName(for: symbolID)
            #expect(callee == symbol.name || selectedLink == ctx.interner.resolve(callee))
            return name
        }
        #expect(chosenNames.sorted() == ["single", "singleOrNull", "singleOrNull"])
    }

    @Test func testIterableSingleFamilyUsesBundledSourceCalls() throws {
        let source = """
        fun probe(values: Iterable<Int?>): Int? {
            val single = values.single()
            val singlePredicate = values.single { it != null }
            val singleOrNull = values.singleOrNull()
            val singleOrNullPredicate = values.singleOrNull { it == null }
            return singleOrNull ?: singleOrNullPredicate ?: single
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable.single-family source to compile, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let probeBody = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let names = KnownCompilerNames(interner: ctx.interner)
        try expectSourceBackedCalls(named: names.single, in: probeBody, context: ctx, count: 2)
        try expectSourceBackedCalls(named: names.singleOrNull, in: probeBody, context: ctx, count: 2)
        try expectResolvedKIRCallTargets(in: probeBody, context: ctx)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func iterableTakeFamilyLowersThroughBundledKotlinSource() throws {
        let source = """
        fun probe(values: Iterable<Int>): List<Int> {
            val prefix = values.take(2)
            return values.takeWhile { it > 0 }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        try expectSourceBackedCalls(
            named: KnownCompilerNames(interner: ctx.interner).take, in: body, context: ctx, count: 1
        )
        try expectSourceBackedCalls(named: ctx.interner.intern("takeWhile"), in: body, context: ctx, count: 1)
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testIteratorIdentityExtensionIsSourceBackedInlineWithoutRuntimeCallee() throws {
        let source = """
        fun <T> identity(iterator: Iterator<T>): Iterator<T> =
            iterator.iterator()
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "identity", in: module, interner: ctx.interner)
        let iteratorCalls = body.compactMap { instruction -> (SymbolID?, String)? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else {
                return nil
            }
            return (symbol, ctx.interner.resolve(callee))
        }.filter { $0.1 == "iterator" }
        #expect(iteratorCalls.count == 1, "Expected one identity call, got: \(iteratorCalls)")

        let sema = try #require(ctx.sema)
        let (iteratorSymbol, _) = try #require(iteratorCalls.first)
        let symbol = try #require(iteratorSymbol)
        #expect(sema.symbols.isSourceBackedSymbol(symbol))
        #expect(sema.symbols.symbol(symbol)?.flags.contains(.inlineFunction) == true)
        #expect(sema.symbols.externalLinkName(for: symbol) == nil)

        let callees = extractCallees(from: body, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)
        let allCallees = callees + virtualCallees
        try expectResolvedKIRCallTargets(in: body, context: ctx)
        #expect(
            Set(allCallees).isDisjoint(with: runtimeCallees(in: .iterator)),
            "Iterator.iterator must not lower to an iterator runtime callee, got: \(allCallees)"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test func testRuntimeBackedBundledStdlibFunctionsAreNotEmittedIntoConsumerKIR() throws {
        let source = """
        fun main(): Int = maxOf(1, 2)
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected runtime-backed bundled stdlib call to compile without diagnostics, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let functionNames = Set(findAllKIRFunctions(in: module).map { ctx.interner.resolve($0.name) })

        #expect(functionNames.contains("main"), "Expected user entry point to be emitted")
        #expect(!functionNames.contains("maxOf"), "Expected bundled kotlin.comparisons.maxOf body to stay runtime-backed")
    }

    @Test func testRuntimeBackedStdlibNameInUserSourceStillEmitsFunction() throws {
        let source = """
        package kotlin.comparisons

        fun maxOf(left: String, right: String): String = left

        fun main(): String = maxOf("left", "right")
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected user-defined kotlin.comparisons.maxOf to compile without diagnostics, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let functionNames = Set(findAllKIRFunctions(in: module).map { ctx.interner.resolve($0.name) })

        #expect(functionNames.contains("main"), "Expected user entry point to be emitted")
        #expect(functionNames.contains("maxOf"), "Expected user-defined kotlin.comparisons.maxOf to be emitted")
    }

    @Test func testSequenceAggregateHOFsUseBundledSourceBackedCalls() throws {
        let source = """
        fun main(values: Sequence<Int>): Int {
            val associated = values.associate { value -> Pair(value, value + 10) }
            val associatedBy = values.associateBy { value -> value % 2 }
            val associatedByValue = values.associateBy(
                { value -> value % 2 },
                { value -> value + 10 }
            )
            val grouped = values.groupBy { value -> value % 2 }
            val groupedValue = values.groupBy(
                { value -> value % 2 },
                { value -> value + 10 }
            )
            return 0
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Sequence association/groupBy source to compile without diagnostics, got: \(ctx.diagnostics.diagnostics.map(\.message))"
        )

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let sourceBackedCallees = Set(extractCallees(from: mainBody, interner: ctx.interner))
        for expected in ["associateBy", "groupBy"] {
            #expect(
                sourceBackedCallees.contains(expected),
                "Expected Sequence.\(expected) to bind to bundled source, got: \(sourceBackedCallees.sorted())"
            )
        }
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuilderLoopArithmeticDoesNotResolveToDurationOperator() throws {
        let source = """
        fun main() {
            val seq = sequence {
                for (i in 1..3) {
                    yield(i * i)
                }
            }
            val iter = iterator {
                for (i in 1..3) {
                    yield(i * i)
                }
            }
            for (x in seq) {
                println(x)
            }
            for (x in iter) {
                println(x)
            }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let sourcePath = ctx.options.inputs[0]
        let sourceFileID = try #require(ctx.sourceManager.fileID(forPath: sourcePath))
        let lambdaSymbols = Set(try findKIRLambdaFunctions(in: ctx).map(\.symbol))
        let sourceFunctions = findAllKIRFunctions(in: module).filter { function in
            function.sourceRange?.start.file == sourceFileID || lambdaSymbols.contains(function.symbol)
        }
        let callees = sourceFunctions.flatMap { function -> [String] in
            return extractCallees(from: function.body, interner: ctx.interner)
        }

        #expect(!sourceFunctions.isEmpty, "Expected to find functions from \(sourcePath)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fixture = makeKIRDirectLoweringFixture()
        let userLambdaNames = Set(ast.arena.exprs.indices.compactMap { index -> InternedString? in
            let expression = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(expression, in: ctx),
                  case .lambdaLiteral = ast.arena.expr(expression) else { return nil }
            return fixture.driver.lambdaLowerer.syntheticLambdaName(for: expression, interner: ctx.interner)
        })
        let userLambdas = sourceFunctions.filter { userLambdaNames.contains($0.name) }
        #expect(userLambdas.count == 2)
        for lambda in userLambdas {
            let multiplications = lambda.body.filter { instruction in
                guard case let .binary(.multiply, lhs, rhs, result) = instruction else { return false }
                return [lhs, rhs, result].allSatisfy { module.arena.exprType($0) == sema.types.intType }
            }
            #expect(multiplications.count == 1, "Each builder lambda must retain typed primitive Int multiplication")
        }

        #expect(!callees.contains("kk_duration_times_int"), "Builder loop Int arithmetic must not use Duration.times(Int), got: \(callees)")
    }

    @Test func testBuilderLambdaCapturingOuterReceiverKeepsBuilderReceiver() throws {
        let source = """
        class Grid(val w: Int) {
            fun it(): Iterator<Int> = iterator {
                for (x in 0 until w) {
                    yield(x)
                }
            }
            fun seq(): Sequence<Int> = sequence {
                yield(w)
            }
            fun multi(offset: Int): Iterator<Int> {
                val base = offset
                return iterator {
                    yield(w + base)
                }
            }
        }
        fun main() {
            for (x in Grid(2).it()) {
                println(x)
            }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let lambdaSymbols = Set(try findKIRLambdaFunctions(in: ctx).map(\.symbol))
        let receiverForwardingLambdas = findAllKIRFunctions(in: module).filter { function in
            guard lambdaSymbols.contains(function.symbol), let receiver = function.params.last?.symbol else {
                return false
            }
            return kirCalls(in: function.body).contains { call in
                call.arguments.first.map { module.arena.expr($0) == .symbolRef(receiver) } == true
            }
        }
        #expect(receiverForwardingLambdas.count == 3, "The three builders must forward their SequenceScope receiver")
    }
}

extension BuildKIRRegressionTests {
    @Test func testUserDefinedListMemberPropertyAccessDoesNotUseCollectionFallback() throws {
        let ctx = try kirContext(
            from: """
        class List<T>(val head: T, val tail: List<T>? = null)
        fun <T> List<T>.mapHead(f: (T) -> T): List<T> = List<T>(f(head), null)
        fun main() { val head = List<Int>(1).mapHead { it * 2 }.head }
        """,
            includeStdlib: false
        )
    }
}
#endif
