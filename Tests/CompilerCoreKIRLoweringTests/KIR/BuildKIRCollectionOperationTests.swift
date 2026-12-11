#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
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
        for (name, writeCount) in [("canonicalWrite", 3), ("erasedWrite", 1)] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(callees.filter { $0 == runtimeCallee(.arraySet) }.count == writeCount)
            #expect(!callees.contains("set"))
        }
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testCharArrayLambdaConstructorLowersToArrayNewAndArraySet() throws {
        let source = """
        fun make(size: Int): CharArray = CharArray(size) { Char(it + 65) }
        """

        let ctx = try loweringContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        let callNames = extractCallees(from: body, interner: ctx.interner)

        #expect(
            callNames.contains(runtimeCallee(.arrayNewChecked)),
            "CharArray(n) { init } must emit checked primitive-array allocation; got: \(callNames)"
        )
        #expect(
            callNames.contains(runtimeCallee(.arraySet)),
            "CharArray(n) { init } must emit primitive-array stores; got: \(callNames)"
        )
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
    @Test
    func genericArrayConstructorsLowerToCheckedAllocation() throws {
        let sources = [
            """
            package genericarray
            fun initialized() = Array(3) { it * 2 }
            fun sized(): Array<String?> = Array(2)
            """
        ]
        let ctx = try loweringContext(from: sources, includeStdlib: true)
        let module = try #require(ctx.kir)

        let initializedBody = try findKIRFunctionBody(
            named: "initialized", in: module, interner: ctx.interner
        )
        let sizedBody = try findKIRFunctionBody(
            named: "sized", in: module, interner: ctx.interner
        )

        let initializedCallees = extractCallees(from: initializedBody, interner: ctx.interner)
        let sizedCallees = extractCallees(from: sizedBody, interner: ctx.interner)
        #expect(initializedCallees.contains(runtimeCallee(.arrayNewChecked)))
        #expect(initializedCallees.contains(runtimeCallee(.arraySet)))
        #expect(sizedCallees == [
            runtimeCallee(.arrayNewChecked),
            runtimeCallee(.arrayTagType),
            "kk_type_register_iface",
            "kk_type_register_super",
            runtimeCallee(.arrayTagType),
            "__kk_array_component_type",
            "__kk_array_tag_component",
        ])

        let throwFlags = extractThrowFlags(from: sizedBody, interner: ctx.interner)
        #expect(throwFlags[runtimeCallee(.arrayNewChecked)]?.allSatisfy { $0 } == true)
        #expect(throwFlags[runtimeCallee(.arrayTagType)]?.allSatisfy { !$0 } == true)
    }
}

extension BuildKIRRegressionTests {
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

        #expect(callees.contains("minus"), "Expected Map.minus(key) to lower to bundled source minus, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.mapMinus)), "Map.minus(key) must not use legacy kk_map_minus, got: \(callees)")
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

        #expect(sourceMinusCalls.count >= 2, "Expected Sequence and Array Map.minus calls to remain source-backed, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.mapMinus)), "Map.minus(Sequence/Array) must not use legacy kk_map_minus, got: \(callees)")
    }
}

extension BuildKIRRegressionTests {

    private func mainCallees(_ source: String) throws -> [String] {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let readIndex = try #require(callees.firstIndex(of: runtimeCallee(.arrayGet)), "got: \(callees)")
        return Array(callees[readIndex...])
    }

    @Test func testIndexedStringPlusAssignConvertsPrimitiveRHS() throws {
        let callees = try mainCallees("""
        fun main() { val a = arrayOf("x"); a[0] += 1 }
        """)
        let conversion = try #require(callees.firstIndex(of: runtimeCallee(.anyToString)))
        let concat = try #require(callees.firstIndex(of: "__kk_string_concat_flat"))
        #expect(conversion < concat)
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
        let getIndex = try #require(callees.firstIndex(of: runtimeCallee(.arrayGet)), "got: \(callees)")
        let plusIndex = try #require(callees.firstIndex(of: "plus"), "Expected V.plus, got: \(callees)")
        let setIndex = try #require(callees.firstIndex(of: runtimeCallee(.arraySet)), "got: \(callees)")
        #expect(getIndex < plusIndex && plusIndex < setIndex, "got: \(callees)")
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
        #expect(callees.contains("plusAssign"), "Expected Acc.plusAssign, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.arraySet)), "An in-place plusAssign must not write the element back, got: \(callees)")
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

    @Test func testIndexedStringPlusAssignUsesStringConcatWithTopLevelMapSet() throws {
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

        #expect(callees.contains("__kk_string_concat_flat"), "Expected nullable String concatenation, got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.opAdd)), "String aggregates must not use integer addition, got: \(callees)")
    }

    @Test func testIndexedNonNullableStringPlusAssignUsesStringConcat() throws {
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

        #expect(callees.contains("__kk_string_concat_flat"), "Expected String concatenation, got: \(callees)")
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
        let incIndex = try #require(callees.firstIndex(of: "inc"), "Expected C.inc, got: \(callees)")
        let setIndex = try #require(callees.firstIndex(of: runtimeCallee(.arraySet)), "got: \(callees)")
        #expect(incIndex < setIndex, "got: \(callees)")
        #expect(!callees.contains(runtimeCallee(.opAdd)), "got: \(callees)")
    }

    @Test func testIndexedCompoundAssignReadsElementBeforeRightHandSide() throws {
        let callees = try mainCallees("""
        fun v(): Int = 1
        fun main() {
            val a = intArrayOf(10)
            a[0] += v()
        }
        """)
        let getIndex = try #require(callees.firstIndex(of: runtimeCallee(.arrayGet)), "got: \(callees)")
        let valueIndex = try #require(callees.firstIndex(of: "v"), "got: \(callees)")
        #expect(getIndex < valueIndex, "Kotlin evaluates get() before the right-hand side, got: \(callees)")
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testLongRangeExpressionIteratorUsesDirectDispatch() throws {
        let ctx = try kirContext(from: """
        fun rangeIterator(): LongIterator =
            (Long.MAX_VALUE - 1L..Long.MAX_VALUE).iterator()

        fun typedRangeIterator(range: LongRange): LongIterator = range.iterator()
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
        """, allowDefaultStdlibLibrary: true)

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
        let body = try #require(
            findAllKIRFunctions(in: module).first { function in
                function.body.contains { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(callee) == "__kk_floating_range_contains_or_null"
                }
            },
            "the unqualified `contains` call on the implicit range receiver must emit the runtime probe"
        ).body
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
        """, allowDefaultStdlibLibrary: true)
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
        """, allowDefaultStdlibLibrary: true)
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
    func constructorsLowerToSharedArrayRuntimeCalls() throws {
        let ctx = try loweringContext(from: """
        fun initialize(): FloatArray = FloatArray(4) { index ->
            if (index == 0) 1.5f else 2.5f
        }
        fun allocate(): FloatArray = FloatArray(3)
        """, includeStdlib: true)

        let module = try #require(ctx.kir)
        let initializedBody = try findKIRFunctionBody(named: "initialize", in: module, interner: ctx.interner)
        let initializedCalls = kirCalls(in: initializedBody)
        let allocations = kirCalls(to: .arrayNewChecked, in: initializedBody, interner: ctx.interner)
        #expect(!allocations.isEmpty)
        #expect(!kirCalls(to: .arraySet, in: initializedBody, interner: ctx.interner).isEmpty)
        #expect(!initializedCalls.contains { $0.callee == KnownCompilerNames(interner: ctx.interner).floatArray })

        #expect(allocations.allSatisfy { $0.canThrow })

        let sizeOnlyBody = try findKIRFunctionBody(named: "allocate", in: module, interner: ctx.interner)
        let sizeOnlyCalls = kirCalls(in: sizeOnlyBody)
        #expect(!kirCalls(to: .arrayNewChecked, in: sizeOnlyBody, interner: ctx.interner).isEmpty)
        #expect(kirCalls(to: .arraySet, in: sizeOnlyBody, interner: ctx.interner).isEmpty)
        #expect(!sizeOnlyCalls.contains { $0.callee == KnownCompilerNames(interner: ctx.interner).floatArray })
    }
}
#endif
