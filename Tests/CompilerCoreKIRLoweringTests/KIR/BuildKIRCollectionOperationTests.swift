#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import RuntimeABI
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testBuildKIRPreservesArrayOperatorSetBindings() throws {
        let source = """
        data class Point(val x: Int, val y: Int)
        operator fun Array<CharArray>.set(at: Point, value: Char) {
            this[at.y][at.x] = value
        }
        operator fun Array<CharArray>.set(x: Int, y: Int, value: Char) {
            this[y][x] = value
        }
        operator fun IntArray.set(at: Long, value: Int) { this[at.toInt()] = value }
        fun pointWrite(grid: Array<CharArray>, at: Point) { grid[at] = '.' }
        fun multiWrite(grid: Array<CharArray>) { grid[0, 0] = '.' }
        fun longWrite(array: IntArray) { array[0L] = 7 }
        fun canonicalWrite(array: Array<Int>, ints: IntArray, chars: CharArray, index: Int) {
            array[index] = 3
            ints[index] = 4
            chars[index] = '.'
        }
        fun erasedWrite(array: Array<*>) {
            val erased = array as Array<Any?>
            erased[0] = 42
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        for (name, argumentCount) in [("pointWrite", 3), ("multiWrite", 4), ("longWrite", 3)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> (SymbolID?, Int)? in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "set" else { return nil }
                return (symbol, arguments.count)
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(call.0 != nil, "User operator set must retain its chosen symbol")
            #expect(call.1 == argumentCount)
            #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.arraySet)))
        }
        for name in ["canonicalWrite", "erasedWrite"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(!callees.contains("set"))
        }
    }
}

extension BuildKIRRegressionTests {
    @Test
    func charArrayLambdaConstructorDoesNotBoxOrLeaveUnresolvedCalls() throws {
        let source = """
        fun make(size: Int): CharArray = CharArray(size) { Char(it + 65) }
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: body, interner: ctx.interner)

        #expect(
            !callNames.contains("CharArray"),
            "CharArray initializer must be inlined rather than left as a call; got: \(callNames)"
        )
        #expect(
            !callNames.contains(runtimeCallee(.boxChar)),
            "CharArray initializer must keep Char elements unboxed; got: \(callNames)"
        )
    }
}

extension BuildKIRRegressionTests {
    private func expectMapMinusSelections(
        in body: [KIRInstruction], context ctx: CompilationContext, keyOnly: Bool
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func nominalName(_ type: TypeID) -> String? {
            guard case let .classType(nominal) = sema.types.kind(of: type) else { return nil }
            return sema.symbols.symbol(nominal.classSymbol)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        let expressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(expression, in: ctx),
                  case let .binary(op, _, _, _) = ast.arena.expr(expression), op == .subtract
            else { return nil }
            return expression
        }
        try #require(expressions.count == 2)
        var expectedCallees: [SymbolID: Int] = [:]
        var overloadKinds: [String] = []
        var actualTypeArguments: Set<[TypeID]> = []
        for expression in expressions {
            let binding = try #require(sema.bindings.callBinding(for: expression))
            let selected = binding.chosenCallee
            let declaration = try #require(sema.symbols.symbol(selected))
            let signature = try #require(sema.symbols.functionSignature(for: selected))
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "minus"])
            #expect(sema.symbols.isSourceBackedSymbol(selected))
            #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            let receiver = try #require(signature.receiverType)
            #expect(nominalName(receiver) == "kotlin.collections.Map")
            #expect(nominalName(signature.returnType) == "kotlin.collections.Map")
            try #require(signature.parameterTypes.count == 1)
            let parameter = try #require(signature.parameterTypes.first)
            if case let .typeParam(key) = sema.types.kind(of: parameter) {
                #expect(key.symbol == signature.typeParameterSymbols.first)
                overloadKinds.append("key")
            } else {
                overloadKinds.append(try #require(nominalName(parameter)))
            }
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments.count == 2)
            actualTypeArguments.insert(binding.substitutedTypeArguments)
            let resultType = try #require(sema.bindings.exprType(for: expression))
            #expect(nominalName(resultType) == "kotlin.collections.Map")
            if case let .classType(result) = sema.types.kind(of: resultType) {
                #expect(result.args == binding.substitutedTypeArguments.map(TypeArg.invariant))
            }
            expectedCallees[selected, default: 0] += 1
        }
        let stringInt = [sema.types.stringType, sema.types.intType]
        let intString = [sema.types.intType, sema.types.stringType]
        #expect(overloadKinds.sorted() == (keyOnly ? ["key", "key"] : ["kotlin.Array", "kotlin.sequences.Sequence"]))
        #expect(actualTypeArguments == (keyOnly ? Set([stringInt, intString]) : Set([stringInt])))
        #expect(expectedCallees.count == (keyOnly ? 1 : 2))
        var actualCallees: [SymbolID: Int] = [:]
        for instruction in body {
            guard case let .call(symbol?, _, arguments, result, _, _, _, _) = instruction,
                  expectedCallees[symbol] != nil else { continue }
            #expect(arguments.count == 2)
            #expect(result != nil)
            actualCallees[symbol, default: 0] += 1
        }
        #expect(actualCallees == expectedCallees)
    }

    @Test func testMapMinusKeyLowersToMapRuntimeOperator() throws {
        let source = """
        fun main() {
            val map = mapOf("a" to 1, "b" to 2, "c" to 3)
            val map2 = map - "a"
            println(map2)

            val intMap = mapOf(1 to "one", 2 to "two", 3 to "three")
            val intMap2 = intMap - 1
            println(intMap2)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        try expectMapMinusSelections(in: body, context: ctx, keyOnly: true)
        #expect(callees.contains("minus"), "Expected Map.minus(key) to lower to bundled source minus, got: \(callees)")
        #expect(!callees.contains("kk_map_minus"), "Map.minus(key) must not use legacy kk_map_minus, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.opSub)), "Map.minus(key) must not fall back to generic subtraction, got: \(callees)")
    }

    @Test func testMapMinusSequenceAndArrayLowerToBundledSource() throws {
        let source = """
        fun main() {
            val map = mapOf("a" to 1, "b" to 2, "c" to 3)
            println(map - sequenceOf("a"))
            println(map - arrayOf("b"))
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let sourceMinusCalls = callees.filter { $0 == "minus" }

        try expectMapMinusSelections(in: body, context: ctx, keyOnly: false)
        #expect(sourceMinusCalls.count >= 2, "Expected Sequence and Array Map.minus calls to remain source-backed, got: \(callees)")
        #expect(!callees.contains("kk_map_minus"), "Map.minus(Sequence/Array) must not use legacy kk_map_minus, got: \(callees)")
    }
}

extension BuildKIRRegressionTests {

    private func mainCallees(_ source: String) throws -> [String] {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        return extractCallees(from: body, interner: ctx.interner)
    }

    @Test func indexedStringPlusAssignDoesNotUseIntegerAdditionForPrimitiveRHS() throws {
        let callees = try mainCallees("""
        fun main() { val a = arrayOf("x"); a[0] += 1 }
        """)
        #expect(!callees.contains(runtimeCallee(.opAdd)))
    }

    @Test func testIndexedCompoundAssignCallsElementPlusOperator() throws {
        let callees = try mainCallees("""
        class V(val x: Int) { operator fun plus(o: V) = V(x + o.x) }
        fun main() {
            val a = arrayOf(V(1))
            a[0] += V(2)
        }
        """)
        #expect(callees.contains("plus"), "Expected V.plus, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.opAdd)), "The builtin add must not be applied to a class element, got: \(callees)")
    }

    @Test func testIndexedPlusAssignElementOperatorSkipsWriteBack() throws {
        let callees = try mainCallees("""
        class Acc { var s = 0; operator fun plusAssign(n: Int) { s += n } }
        fun main() {
            val a = arrayOf(Acc())
            a[0] += 5
        }
        """)
        let plusAssign = try #require(callees.firstIndex(of: "plusAssign"), "Expected Acc.plusAssign, got: \(callees)")
        #expect(!callees[(plusAssign + 1)...].contains(runtimeCallee(.arraySet)), "An in-place plusAssign must not write the element back, got: \(callees)")
    }

    @Test func testIndexedPlusAssignSkipsTopLevelSetExtensionWriteBack() throws {
        let callees = try mainCallees("""
        class Acc { operator fun plusAssign(n: Int) {} }
        class AccBox { operator fun get(index: Int): Acc = Acc() }
        operator fun AccBox.set(index: Int, value: Acc) {}
        fun main() {
            val anchor = intArrayOf(1)
            val ignored = anchor[0]
            val box = AccBox()
            box[0] += 5
        }
        """)
        #expect(callees.contains("plusAssign"), "Expected Acc.plusAssign, got: \(callees)")
        #expect(!callees.contains("set"), "An in-place plusAssign must not call the top-level set extension, got: \(callees)")
    }

    @Test func indexedStringPlusAssignDoesNotUseIntegerAdditionWithTopLevelMapSet() throws {
        let ctx = try kirContext(from: """
        operator fun <K, V> MutableMap<K, V>.set(key: K, value: V) = put(key, value)
        fun main() {
            val commands: MutableMap<String, String> = HashMap()
            commands["c1"] += "932"
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains(runtimeCallee(.opAdd)), "String aggregates must not use integer addition, got: \(callees)")
    }

    @Test func indexedNonNullableStringPlusAssignDoesNotUseIntegerAddition() throws {
        let ctx = try kirContext(from: """
        class Box { operator fun get(index: Int): String = "239" }
        operator fun Box.set(index: Int, value: String) {}
        fun main() {
            val box = Box()
            box[0] += "932"
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains(runtimeCallee(.opAdd)), "String aggregates must not use integer addition, got: \(callees)")
    }

    @Test func testIndexedIncrementCallsElementIncOperator() throws {
        let callees = try mainCallees("""
        class C(val n: Int) { operator fun inc() = C(n + 1) }
        fun main() {
            val a = arrayOf(C(1))
            a[0]++
        }
        """)
        #expect(callees.contains("inc"), "Expected C.inc, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.opAdd)), "got: \(callees)")
    }

}

extension BuildKIRRegressionTests {
    @Test
    func testLongRangeExpressionIteratorUsesDirectDispatch() throws {
        let ctx = try kirContext(from: """
        fun rangeIterator(): Iterator<Long> =
            (Long.MAX_VALUE - 1L..Long.MAX_VALUE).iterator()

        fun typedRangeIterator(range: LongRange): Iterator<Long> = range.iterator()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for name in ["rangeIterator", "typedRangeIterator"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let directIteratorCalls = body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      sema.symbols.symbol(symbol)?.name == ctx.interner.intern("iterator")
                else { return nil }
                return symbol
            }
            #expect(directIteratorCalls.count == 1, "\(name) must call the source iterator directly")
            for symbol in directIteratorCalls {
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
            #expect(!body.contains { instruction in
                if case .virtualCall = instruction { return true }
                return false
            }, "A runtime range box has no Kotlin dispatch table")
        }
    }
}

extension BuildKIRRegressionTests {
    @Test
    func customClosedRangeDoubleIteratorDrivesForIn() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        operator fun ClosedRange<Double>.iterator() = object : Iterator<Double> {
            private var cur = start
            override fun hasNext() = cur <= endInclusive
            override fun next(): Double { val n = cur; cur += 0.1; return n }
        }

        fun main() {
            var sum = 0.0
            for (value in 0.0..1.0) sum += value
            println(sum)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let rangeLoopCallees = mainBody.compactMap { instruction -> String? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            let name = ctx.interner.resolve(callee)
            return name == "iterator" || name.hasPrefix("__kk_range_for_in_") ? name : nil
        }
        #expect(rangeLoopCallees.contains("iterator"), "Expected the user-defined iterator call, got: \(rangeLoopCallees)")
        #expect(
            !rangeLoopCallees.contains("__kk_range_for_in_iterator"),
            "Floating-point for-in must not use the integer range iterator: \(rangeLoopCallees)"
        )
    }

    @Test
    func testImplicitRangeReceiverMemberCallProbesBeforeInterfaceDispatch() throws {
        let ctx = try loweringContext(from: """
        fun ClosedRange<Float>.crossContains(v: Double): Boolean = contains(v.toFloat())
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try #require(findAllKIRFunctions(in: module).first { function in
            ctx.interner.resolve(function.name).contains("crossContains")
        }).body
        let dispatchIndex = try #require(body.firstIndex { instruction in
            guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                  ctx.interner.resolve(callee) == "contains" else { return false }
            if case .itableDynamic = dispatch { return true }
            return false
        })
        #expect(body[..<dispatchIndex].contains { if case .jumpIfEqual = $0 { true } else { false } })
        #expect(body[(dispatchIndex + 1)...].contains { if case .label = $0 { true } else { false } })
    }

    @Test
    func testClosedRangeInterfaceDefaultsRegisterOnUserImplementation() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        class IntBounds(override val start: Int, override val endInclusive: Int) : ClosedRange<Int>
        fun make(): ClosedRange<Int> = IntBounds(1, 4)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let registered = itableRegisteredMemberNames(in: module, sema: sema, interner: ctx.interner)
        #expect(registered.contains("contains"), "registered: \(registered)")
        #expect(registered.contains("isEmpty"), "registered: \(registered)")
    }

    @Test
    func testClosedRangeInterfaceDefaultsRegisterOnEnumBox() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try loweringContext(from: """
        enum class Color(override val start: Int, override val endInclusive: Int) : ClosedRange<Int> {
            R(1, 5), G(6, 9), B(10, 14);
        }
        fun make(): ClosedRange<Int> = Color.R
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let registered = itableRegisteredMemberNames(in: module, sema: sema, interner: ctx.interner)
        #expect(registered.contains("contains"), "registered: \(registered)")
        #expect(registered.contains("isEmpty"), "registered: \(registered)")
    }

    private func itableRegisteredMemberNames(
        in module: KIRModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Set<String> {
        var names: Set<String> = []
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      interner.resolve(callee) == "kk_object_register_itable_method",
                      let fnExpr = arguments.last,
                      case let .symbolRef(symbol) = module.arena.expr(fnExpr),
                      let name = sema.symbols.symbol(symbol)?.name
                else { continue }
                names.insert(interner.resolve(name))
            }
        }
        return names
    }
}

@Suite
struct FloatArrayConstructorLoweringTests {
    @Test
    func floatArrayConstructorsDoNotLeaveUnresolvedCalls() throws {
        let ctx = try loweringContext(from: """
        fun initialize(): FloatArray = FloatArray(4) { index ->
            if (index == 0) 1.5f else 2.5f
        }
        fun allocate(): FloatArray = FloatArray(3)
        """, includeStdlib: true)

        let module = try #require(ctx.kir)
        let initializedBody = try findKIRFunctionBody(named: "initialize", in: module, interner: ctx.interner)
        let initializedCalls = kirCalls(in: initializedBody)
        #expect(!initializedCalls.contains { $0.callee == KnownCompilerNames(interner: ctx.interner).floatArray })

        let sizeOnlyBody = try findKIRFunctionBody(named: "allocate", in: module, interner: ctx.interner)
        let sizeOnlyCalls = kirCalls(in: sizeOnlyBody)
        #expect(kirCalls(to: .arraySet, in: sizeOnlyBody, interner: ctx.interner).isEmpty)
        #expect(!sizeOnlyCalls.contains { $0.callee == KnownCompilerNames(interner: ctx.interner).floatArray })
    }
}

extension BuildKIRRegressionTests {
    @Test func testBareReduceRightOrNullCallbackABI() throws {
        let ctx = try kirContext(from: """
        fun direct(v: List<Int>): Int? = v.reduceRightOrNull { a, b -> a + b }
        fun directCaptured(v: List<Int>, offset: Int): Int? = v.reduceRightOrNull { a, b -> a + b + offset }
        fun directOpaque(v: List<Int>, op: (Int, Int) -> Int): Int? = v.reduceRightOrNull(op)
        fun safe(v: List<Int>?): Int? = v?.reduceRightOrNull { a, b -> a + b }
        fun safeCaptured(v: List<Int>?, offset: Int): Int? = v?.reduceRightOrNull { a, b -> a + b + offset }
        fun safeOpaque(v: List<Int>?, op: (Int, Int) -> Int): Int? = v?.reduceRightOrNull(op)
        fun subtractPair(a: Int, b: Int): Int = a - b
        fun directRef(v: List<Int>): Int? = v.reduceRightOrNull(::subtractPair)
        fun safeRef(v: List<Int>?): Int? = v?.reduceRightOrNull(::subtractPair)
        fun directMulti(v: List<Int>, x: Int, y: Int): Int? = v.reduceRightOrNull { a,b -> a+b+x+y }
        fun safeMulti(v: List<Int>?, x: Int, y: Int): Int? = v?.reduceRightOrNull { a,b -> a+b+x+y }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        // This is an ABI contract test for the bootstrap bridge, not a
        // source-backed stdlib implementation-name assertion.
        let abi = try #require(RuntimeABISpec.byName["kk_sequence_reduceRightOrNull"])
        #expect(abi.isThrowing)
        #expect(abi.parameters.last?.isThrownResult == true)
        for name in ["direct", "directCaptured", "directOpaque", "safe", "safeCaptured", "safeOpaque",
                     "directRef", "safeRef", "directMulti", "safeMulti"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.enumerated().compactMap { index, instruction -> (Int, [KIRExprID], Bool)? in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == abi.name else { return nil }
                return (index, arguments, canThrow)
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(call.1.count == abi.parameters.count - 1)
            #expect(call.2)
            if name.hasPrefix("safe") {
                let check = try #require(body.firstIndex(where: {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                }))
                #expect(check < call.0)
            }
            if name.hasSuffix("Opaque"), call.1.count == 3 {
                let extraction = body.compactMap { instruction -> (String, KIRExprID)? in
                    guard case let .call(_, callee, _, result?, _, _, _, _) = instruction else { return nil }
                    return (ctx.interner.resolve(callee), result)
                }
                #expect(extraction.contains { $0.0 == "kk_function_value_fn_ptr" && $0.1 == call.1[1] })
                #expect(extraction.contains { $0.0 == "kk_function_value_closure_raw" && $0.1 == call.1[2] })
            }
            if (name.hasSuffix("Captured") || name.hasSuffix("Multi")), call.1.count == 3 {
                #expect(!body.contains { instruction in
                    if case let .constValue(result, .intLiteral(value)) = instruction {
                        return result == call.1[2] && value == 0
                    }
                    return false
                }, "Captured callback must retain its environment")
            }
        }
    }
}


extension BuildKIRRegressionTests {
    @Test func testBuildKIRKeepsCustomRangeToCallInIntRangeForLoop() throws {
        let ranges = """
        package kotlin.ranges

        class IntRange(val first: Int, val last: Int) {
            operator fun iterator(): RangeIterator = RangeIterator()
        }

        class RangeIterator {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 0
        }
        """
        let source = """
        import kotlin.ranges.IntRange

        operator fun Int.rangeTo(end: String): IntRange = IntRange(3, 5)

        fun iterate(start: Int, end: String) {
            for (item in start..end) {}
        }
        """
        let ctx = try kirContext(from: [ranges, source], includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "iterate", in: module, interner: ctx.interner)
        let rangeToCalls = kirCalls(in: body).filter { $0.callee == ctx.interner.intern("rangeTo") }
        #expect(rangeToCalls.count == 1)
        let rangeTo = try #require(rangeToCalls.first)
        let range = try #require(rangeTo.result)
        let boundReads = kirCalls(in: body).filter { call in
            call.index > rangeTo.index && call.arguments == [range] && call.result != nil
        }
        #expect(boundReads.count == 2)
        #expect(Set(boundReads.compactMap(\.result)).count == 2)
    }
}

extension BuildKIRRegressionTests {
    @Test func testIndexedBuiltinCompoundOperationsEmitPlannedCalls() throws {
        let ctx = try kirContext(from: """
        class Slots {
            operator fun get(index: Int): Double = 2.5
            operator fun set(index: Int, value: Double) {}
        }

        fun custom(slots: Slots, value: Float) {
            slots[0] *= value
        }

        fun mixedArray(doubles: DoubleArray, floats: Array<Float>, int: Int, long: Long) {
            doubles[0] += int
            floats[0] *= long
            doubles[0]++
        }

        fun arrayOps(unsigned: UIntArray, bytes: ByteArray) {
            unsigned[0] /= 2u
            unsigned[0] %= 3u
            bytes[0]++
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let custom = try findKIRFunctionBody(named: "custom", in: module, interner: ctx.interner)
        let customCallees = extractCallees(from: custom, interner: ctx.interner)
        let getter = try #require(customCallees.firstIndex(of: "get"))
        let setter = try #require(customCallees.firstIndex(of: "set"))
        #expect(getter < setter)
        #expect(customCallees.count(where: { $0 == "get" }) == 1)
        #expect(customCallees.count(where: { $0 == "set" }) == 1)
        _ = try findKIRFunctionBody(named: "mixedArray", in: module, interner: ctx.interner)
        _ = try findKIRFunctionBody(named: "arrayOps", in: module, interner: ctx.interner)
    }
}

extension BuildKIRRegressionTests {
    @Test func testBareSortedByCallbackABI() throws {
        let ctx = try kirContext(from: """
        fun direct(v: List<String>): List<String> = v.sortedBy { it }
        fun directCaptured(v: List<String>, prefix: String): List<String> = v.sortedBy { it + prefix }
        fun directOpaque(v: List<String>, op: (String) -> String): List<String> = v.sortedBy(op)
        fun safe(v: List<String>?): List<String>? = v?.sortedBy { it }
        fun safeCaptured(v: List<String>?, prefix: String): List<String>? = v?.sortedBy { it + prefix }
        fun safeOpaque(v: List<String>?, op: (String) -> String): List<String>? = v?.sortedBy(op)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let abi = try #require(RuntimeABISpec.byName["kk_list_sortedBy"])
        #expect(abi.isThrowing)
        #expect(abi.parameters.last?.isThrownResult == true)
        for name in ["direct", "directCaptured", "directOpaque", "safe", "safeCaptured", "safeOpaque"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.enumerated().compactMap { index, instruction -> (Int, [KIRExprID], Bool)? in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == abi.name else { return nil }
                return (index, arguments, canThrow)
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(call.1.count == abi.parameters.count - 1)
            #expect(call.2)
            if name.hasPrefix("safe") {
                let check = try #require(body.firstIndex(where: {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                }))
                #expect(check < call.0)
            }
            if name.hasSuffix("Opaque"), call.1.count == 3 {
                let extraction = body.compactMap { instruction -> (String, KIRExprID)? in
                    guard case let .call(_, callee, _, result?, _, _, _, _) = instruction else { return nil }
                    return (ctx.interner.resolve(callee), result)
                }
                #expect(extraction.contains { $0.0 == "kk_function_value_fn_ptr" && $0.1 == call.1[1] })
                #expect(extraction.contains { $0.0 == "kk_function_value_closure_raw" && $0.1 == call.1[2] })
            }
            if name.hasSuffix("Captured"), call.1.count == 3 {
                #expect(!body.contains { instruction in
                    if case let .constValue(result, .intLiteral(value)) = instruction {
                        return result == call.1[2] && value == 0
                    }
                    return false
                })
            }
        }
    }
}


extension BuildKIRRegressionTests {
    @Test func testBareSequenceReductionReceiverAndCallbackABI() throws {
        let ctx = try kirContext(from: """
        fun reduceDirect(v: Sequence<Int>): Int = v.reduce { a,b -> a+b }
        fun reduceCaptured(v: Sequence<Int>, x:Int): Int = v.reduce { a,b -> a+b+x }
        fun reduceOpaque(v: Sequence<Int>, op:(Int,Int)->Int): Int = v.reduce(op)
        fun reduceSafe(v: Sequence<Int>?): Int? = v?.reduce { a,b -> a+b }
        fun reduceSafeCaptured(v: Sequence<Int>?, x:Int): Int? = v?.reduce { a,b -> a+b+x }
        fun reduceSafeOpaque(v: Sequence<Int>?, op:(Int,Int)->Int): Int? = v?.reduce(op)
        fun nullableDirect(v: Sequence<Int>): Int? = v.reduceOrNull { a,b -> a+b }
        fun nullableCaptured(v: Sequence<Int>, x:Int): Int? = v.reduceOrNull { a,b -> a+b+x }
        fun nullableOpaque(v: Sequence<Int>, op:(Int,Int)->Int): Int? = v.reduceOrNull(op)
        fun nullableSafe(v: Sequence<Int>?): Int? = v?.reduceOrNull { a,b -> a+b }
        fun nullableSafeCaptured(v: Sequence<Int>?, x:Int): Int? = v?.reduceOrNull { a,b -> a+b+x }
        fun nullableSafeOpaque(v: Sequence<Int>?, op:(Int,Int)->Int): Int? = v?.reduceOrNull(op)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for (prefix, abiName) in [("reduce", "kk_sequence_reduce"),
                                  ("nullable", "kk_sequence_reduceOrNull")] {
            let abi = try #require(RuntimeABISpec.byName[abiName])
            #expect(abi.isThrowing)
            #expect(abi.parameters.last?.isThrownResult == true)
            for suffix in ["Direct", "Captured", "Opaque", "Safe", "SafeCaptured", "SafeOpaque"] {
                let name = prefix + suffix
                let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
                let calls = body.enumerated().compactMap { index, instruction -> (Int, [KIRExprID], Bool)? in
                    guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == abi.name else { return nil }
                    return (index, arguments, canThrow)
                }
                #expect(calls.count == 1)
                let call = try #require(calls.first)
                #expect(call.1.count == abi.parameters.count - 1)
                #expect(call.2)
                if suffix.hasPrefix("Safe") {
                    let check = try #require(body.firstIndex(where: {
                        if case .jumpIfNotNull = $0 { return true }
                        return false
                    }))
                    #expect(check < call.0)
                    if case let .jumpIfNotNull(value, _) = body[check] {
                        #expect(call.1.first == value, "Receiver must be the value guarded by the safe call")
                    }
                }
                if suffix.hasSuffix("Opaque"), call.1.count == 3 {
                    let extraction = body.compactMap { instruction -> (String, KIRExprID)? in
                        guard case let .call(_, callee, _, result?, _, _, _, _) = instruction else { return nil }
                        return (ctx.interner.resolve(callee), result)
                    }
                    #expect(extraction.contains { $0.0 == "kk_function_value_fn_ptr" && $0.1 == call.1[1] })
                    #expect(extraction.contains { $0.0 == "kk_function_value_closure_raw" && $0.1 == call.1[2] })
                }
                if suffix.hasSuffix("Captured"), call.1.count == 3 {
                    #expect(!body.contains { instruction in
                        if case let .constValue(result, .intLiteral(value)) = instruction {
                            return result == call.1[2] && value == 0
                        }
                        return false
                    })
                }
            }
        }
    }
}

#endif
