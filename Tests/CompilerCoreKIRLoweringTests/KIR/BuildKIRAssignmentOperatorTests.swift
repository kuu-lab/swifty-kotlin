#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {

    @Test func testCompoundAssignOnInstanceFieldEmitsFieldLoadAndStore() throws {
        let source = """
        class Counter(private var addend: Int) {
            fun bump(): Int {
                addend += 362437
                return addend
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "bump", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(runtimeCallee(.arrayGetInbounds)), "Expected a field load before the compound assign, got: \(callees)")
        #expect(callees.contains(runtimeCallee(.arraySet)), "Expected the compound assign to write back through the field offset, got: \(callees)")

        let getIndex = callees.firstIndex(of: runtimeCallee(.arrayGetInbounds))
        let setIndex = callees.firstIndex(of: runtimeCallee(.arraySet))
        #expect(getIndex != nil && setIndex != nil && getIndex! < setIndex!, "Expected the field load to precede the field store, got: \(callees)")
    }

    @Test func testIncrementOnInstanceFieldEmitsFieldLoadAndStore() throws {
        let source = """
        class Holder(private var n: Int) {
            fun bump(): Int {
                n++
                return n
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "bump", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(runtimeCallee(.arrayGetInbounds)), "Expected a field load before the increment, got: \(callees)")
        #expect(callees.contains(runtimeCallee(.arraySet)), "Expected the increment to write back through the field offset, got: \(callees)")
    }

    @Test func testCompoundAssignOnMultipleInstanceFieldsUsesDistinctOffsets() throws {
        let source = """
        class Pair(private var a: Int, private var b: Int) {
            fun bump(): Int {
                a += 1
                b += 2
                return a + b
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "bump", in: module, interner: ctx.interner)

        var intLiteralByResult: [KIRExprID: Int64] = [:]
        for instruction in body {
            if case let .constValue(result, .intLiteral(value)) = instruction {
                intLiteralByResult[result] = value
            }
        }
        let storeOffsets = body.compactMap { instruction -> Int64? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == ctx.interner.intern(runtimeCallee(.arraySet)),
                  arguments.count == 3
            else { return nil }
            return intLiteralByResult[arguments[1]]
        }

        #expect(storeOffsets.count == 2, "Expected two field stores (one per field), got \(storeOffsets.count)")
        #expect(Set(storeOffsets).count == 2, "Expected the two field stores to target distinct offsets, got \(storeOffsets)")
    }

    @Test func testCompoundAssignOnInterfacePropertyDispatchesThroughItable() throws {
        let source = """
        interface Counter {
            var count: Int
            fun inc() { count++ }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "inc", in: module, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.filter { $0 == "get" }.count == 1,
                "Expected the compound assign to read through the itable getter, got: \(virtualCallees)")
        #expect(virtualCallees.filter { $0 == "set" }.count == 1,
                "Expected the compound assign to write through the itable setter, got: \(virtualCallees)")
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.arraySet)),
                "An interface property has no field offset to store through")
    }

    @Test func testCompoundAssignOnAbstractClassPropertyDispatchesThroughVtable() throws {
        let source = """
        abstract class Counter {
            abstract var count: Int
            fun inc() { count += 1 }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "inc", in: module, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.filter { $0 == "get" }.count == 1,
                "Expected the compound assign to read through the vtable getter, got: \(virtualCallees)")
        #expect(virtualCallees.filter { $0 == "set" }.count == 1,
                "Expected the compound assign to write through the vtable setter, got: \(virtualCallees)")
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.arraySet)),
                "An abstract property has no field offset to store through")
    }

    @Test func testAssignOnAbstractClassPropertyDispatchesThroughVtableSetter() throws {
        let source = """
        abstract class Counter {
            abstract var count: Int
            fun reset() { count = 0 }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "reset", in: module, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.filter { $0 == "set" }.count == 1,
                "Expected the assignment to write through the vtable setter, got: \(virtualCallees)")
    }

    @Test func testCompoundAssignOnOpenPropertyWithOverrideDispatchesVirtually() throws {
        let source = """
        open class Base {
            open var count = 0
            fun inc() { count++ }
        }
        class Sub : Base() { override var count = 100 }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "inc", in: module, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.filter { $0 == "get" }.count == 1,
                "Expected the compound assign to read through the vtable getter, got: \(virtualCallees)")
        #expect(virtualCallees.filter { $0 == "set" }.count == 1,
                "Expected the compound assign to write through the vtable setter, got: \(virtualCallees)")
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.arraySet)),
                "An overridable property must not store at the declaring class's field offset")
    }

    @Test func testAssignOnOpenPropertyWithOverrideDispatchesThroughVtableSetter() throws {
        let source = """
        open class Base {
            open var count = 0
            fun reset() { count = 0 }
        }
        class Sub : Base() { override var count = 100 }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "reset", in: module, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.filter { $0 == "set" }.count == 1,
                "Expected the assignment to write through the vtable setter, got: \(virtualCallees)")
        #expect(!extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.arraySet)),
                "An overridable property must not store at the declaring class's field offset")
    }
}

extension BuildKIRRegressionTests {

    private func mainCalleeNames(_ source: String) throws -> (callees: [String], virtualCallees: [String], calls: [(SymbolID?, String)], ctx: CompilationContext) {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        var calls: [(SymbolID?, String)] = []
        var virtualCallees: [String] = []
        for instruction in body {
            switch instruction {
            case let .call(symbol, callee, _, _, _, _, _, _):
                calls.append((symbol, ctx.interner.resolve(callee)))
            case let .virtualCall(_, callee, _, _, _, _, _, _):
                virtualCallees.append(ctx.interner.resolve(callee))
            default:
                break
            }
        }
        return (calls.map(\.1), virtualCallees, calls, ctx)
    }

    @Test func testCompoundAssignOnCustomSetterOnlyPropertyLoadsFieldAndCallsSetter() throws {
        let result = try mainCalleeNames("""
        class A {
            var total: Int = 0
                set(v) { field = v * 2 }
        }
        fun main() {
            val a = A()
            a.total += 1
        }
        """)
        #expect(result.callees.contains(runtimeCallee(.arrayGetInbounds)), "default getter half must read the backing field, got: \(result.callees)")
        #expect(result.callees.contains("set"), "custom setter half must call the setter accessor, got: \(result.callees)")
        #expect(!result.callees.contains("get"), "no getter accessor exists for a default getter, got: \(result.callees)")
    }

    @Test func testCompoundAssignOnCustomGetterOnlyPropertyCallsGetterAndStoresField() throws {
        let result = try mainCalleeNames("""
        class A {
            var total: Int = 0
                get() = field + 100
        }
        fun main() {
            val a = A()
            a.total += 1
        }
        """)
        #expect(result.callees.contains("get"), "custom getter half must call the getter accessor, got: \(result.callees)")
        #expect(result.callees.contains(runtimeCallee(.arraySet)), "default setter half must write the backing field, got: \(result.callees)")
        #expect(!result.callees.contains("set"), "no setter accessor exists for a default setter, got: \(result.callees)")
    }

    @Test func testCompoundAssignThroughInterfaceTypedVarUsesItableGetterAndSetter() throws {
        let result = try mainCalleeNames("""
        interface IntBox { var n: Int }
        class IB(override var n: Int) : IntBox
        fun main() {
            val b: IntBox = IB(1)
            b.n += 2
            b.n++
        }
        """)
        #expect(result.virtualCallees.filter { $0 == "get" }.count == 2, "each read-modify-write must read via the itable getter, got: \(result.virtualCallees)")
        #expect(result.virtualCallees.filter { $0 == "set" }.count == 2, "each read-modify-write must write via the itable setter, got: \(result.virtualCallees)")
        #expect(!result.callees.contains("n"), "must not call the bare property name, got: \(result.callees)")
    }

    @Test func testAssignToExtensionVarCallsSetterAccessor() throws {
        let result = try mainCalleeNames("""
        class Foo(val v: Int)
        var Foo.tag: String
            get() = "tag$v"
            set(value) { println(value) }
        fun main() {
            val f = Foo(5)
            f.tag = "zz"
        }
        """)
        let symbols = try #require(result.ctx.sema?.symbols)
        let setters = Set(symbols.allSymbols().compactMap { symbol -> SymbolID? in
            guard symbol.kind == .property, symbol.name == result.ctx.interner.intern("tag") else { return nil }
            return symbols.extensionPropertySetterAccessor(for: symbol.id)
        })
        #expect(!setters.isEmpty)
        #expect(result.calls.contains { call in
            guard let symbol = call.0 else { return false }
            return call.1 == "set" && setters.contains(symbol)
        }, "expected a call to the extension setter accessor, got: \(result.callees)")
        #expect(!result.callees.contains("tag"), "must not call the bare property name, got: \(result.callees)")
    }

    @Test(arguments: [false, true])
    func testExtensionVarAssignmentSelectsMostSpecificReceiver(specificFirst: Bool) throws {
        try checkExtensionVarReceiverSelection(specificFirst: specificFirst, assignment: "\"x\".tag = 1", getterCount: 0)
    }

    @Test(arguments: [false, true])
    func testExtensionVarCompoundAssignmentSelectsMostSpecificReceiver(specificFirst: Bool) throws {
        try checkExtensionVarReceiverSelection(specificFirst: specificFirst, assignment: "\"x\".tag += 1\n\"x\".tag++", getterCount: 2)
    }

    @Test(arguments: [false, true])
    func testImportedObjectPropertyCompoundAssignmentsWriteBack(usesAlias: Bool) throws {
        let importedName = usesAlias ? "count" : "x"
        let importDecl = usesAlias ? "import Host.x as count" : "import Host.x"
        let ctx = try kirContext(from: """
        \(importDecl)
        object Host { var x: Int = 0 }
        fun main() {
            \(importedName) += 1
            \(importedName)++
            ++\(importedName)
            println(\(importedName))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        _ = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(ctx.symbol("Host.x"))
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let writes = body.filter { instruction in
            if case let .storeGlobal(_, symbol) = instruction {
                return symbol == property
            }
            if case let .copy(_, target) = instruction,
               case let .symbolRef(symbol) = module.arena.expr(target)
            {
                return symbol == property
            }
            return false
        }
        #expect(writes.count == 3, "Expected all three mutations to write the object property, got \(writes)")
    }

    private func checkExtensionVarReceiverSelection(specificFirst: Bool, assignment: String, getterCount: Int) throws {
        let general = """
        var Any.tag: Int
            get() = 100
            set(value) { println("Any") }
        """
        let specific = """
        var String.tag: Int
            get() = 10
            set(value) { println("String") }
        """
        let declarations = specificFirst ? "\(specific)\n\(general)" : "\(general)\n\(specific)"
        let result = try mainCalleeNames("""
        \(declarations)
        fun main() {
            \(assignment)
        }
        """)
        let sema = try #require(result.ctx.sema)
        let property = try #require(sema.symbols.allSymbols().first { symbol in
            symbol.kind == .property
                && symbol.name == result.ctx.interner.intern("tag")
                && sema.symbols.extensionPropertyReceiverType(for: symbol.id) == sema.types.stringType
        })
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property.id))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property.id))
        let getterCalls = result.calls.filter { $0.1 == "get" }
        let setterCalls = result.calls.filter { $0.1 == "set" }
        #expect(getterCalls.count == getterCount)
        #expect(getterCalls.allSatisfy { $0.0 == getter })
        #expect(setterCalls.count == (getterCount == 0 ? 1 : getterCount))
        #expect(setterCalls.allSatisfy { $0.0 == setter })
    }
}

extension BuildKIRRegressionTests {
    @Test func testNullableIntIncDecExtensionsResolveForPrefixAndPostfix() throws {
        let source = """
        operator fun Int?.inc(): Int? = (this ?: 0) + 1
        operator fun Int?.dec(): Int? = (this ?: 0) - 1
        fun main() {
            var i: Int? = 10
            val postIncrement = i++
            val preIncrement = ++i
            val postDecrement = i--
            val preDecrement = --i
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let incrementExpressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            return ast.arena.isIncrementDecrement(expression) ? expression : nil
        }
        #expect(incrementExpressions.count == 4)

        let bindings = incrementExpressions.compactMap { sema.bindings.callBindings[$0] }
        #expect(bindings.count == 4)
        let operatorNames = bindings.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) }
        }
        #expect(operatorNames.filter { $0 == "inc" }.count == 2)
        #expect(operatorNames.filter { $0 == "dec" }.count == 2)

        let receiverTypes = bindings.compactMap { binding in
            sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType
        }
        #expect(receiverTypes.count == 4)
        #expect(receiverTypes.allSatisfy { sema.types.nullability(of: $0) == .nullable })
    }
}

extension BuildKIRRegressionTests {
    @Test
    func labeledRepeatReturnInsideRunInSuspendLambdaHasInlineExternalJump() throws {
        let source = """
        package kotlin

        inline fun run(block: () -> Unit) { block() }
        inline fun repeat(times: Int, action: (Int) -> Unit) {
            var index = 0
            while (index < times) {
                action(index)
                index++
            }
        }
        suspend fun use(block: suspend () -> Unit) { block() }

        suspend fun whatever() {
            use {
                repeat(10) {
                    run {
                        return@repeat
                    }
                }
            }
        }
        """

        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let module = try #require(ctx.kir)
        let functions = module.arena.declarations.compactMap(\.function)
        let externalLoopJumpFunctions = functions.filter { function in
            function.body.contains { instruction in
                guard case let .jump(target) = instruction else { return false }
                return KIRExternalLoopJump.label(for: target) != nil
            }
        }
        #expect(!externalLoopJumpFunctions.isEmpty)
        #expect(externalLoopJumpFunctions.allSatisfy { $0.isInlineOnly })

        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

extension BuildKIRRegressionTests {
    @Test func testBuildKIRSnapshotsForLoopRangeBoundAndArrayIterable() throws {
        let source = """
        fun rangeLoop(): Int {
            var n = 5
            for (i in 0..n) { n-- }
            return n
        }

        fun arrayLoop(): Int {
            var arr = intArrayOf(1, 2, 3)
            var sum = 0
            for (x in arr) { arr = intArrayOf(10, 20); sum += x }
            return sum
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)

        func copyTargets(_ body: [KIRInstruction]) -> Set<KIRExprID> {
            var targets = Set<KIRExprID>()
            for case let .copy(_, to) in body { targets.insert(to) }
            return targets
        }

        let rangeBody = try findKIRFunctionBody(named: "rangeLoop", in: module, interner: ctx.interner)
        let rangeTargets = copyTargets(rangeBody)
        var sawInductionCompare = false
        for case let .call(_, callee, arguments, _, _, _, _, _) in rangeBody
            where callee == ctx.interner.intern(runtimeCallee(.intRangeInductionLe))
        {
            sawInductionCompare = true
            #expect(rangeTargets.contains(arguments[1]), "range upper bound must be a snapshot temporary, not the variable's storage")
        }
        #expect(sawInductionCompare)

        let arrayBody = try findKIRFunctionBody(named: "arrayLoop", in: module, interner: ctx.interner)
        let arrayTargets = copyTargets(arrayBody)
        var sawArrayGet = false
        for case let .call(_, callee, arguments, _, _, _, _, _) in arrayBody
            where callee == ctx.interner.intern(runtimeCallee(.arrayGetInbounds))
        {
            sawArrayGet = true
            #expect(arrayTargets.contains(arguments[0]), "iterated array must be a snapshot temporary, not the variable's storage")
        }
        #expect(sawArrayGet)
    }
}

/// `++` / `--` on Byte / Short / UByte / UShort must wrap to the operand's width, and
/// explicit `inc()` / `dec()` / `plus()` / `minus()` member calls on primitives must resolve.
@Suite
struct SmallIntegerIncrementWrapTests {
    private func loweredCalls(_ source: String, function: String = "main") throws -> (StringInterner, [KIRCallSite]) {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToLowering(ctx)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
        return (ctx.interner, kirCalls(in: body))
    }

    @Test func testByteAndShortIncrementWrapToTheirWidth() throws {
        let (interner, calls) = try loweredCalls("""
        fun main() {
            var b: Byte = 127
            b++
            var s: Short = -32768
            s--
        }
        """)
        #expect(calls.contains { $0.callee == KIRRuntimeFunction.intToByte.name(in: interner) })
        #expect(calls.contains { $0.callee == KIRRuntimeFunction.intToShort.name(in: interner) })
    }

    @Test func testUnsignedSmallIncrementWrapToTheirWidth() throws {
        let (interner, calls) = try loweredCalls("""
        fun main() {
            var ub: UByte = 255u
            ub++
            var us: UShort = 0u
            us--
        }
        """)
        #expect(calls.contains { $0.callee == KIRRuntimeFunction.intToUByte.name(in: interner) })
        #expect(calls.contains { $0.callee == KIRRuntimeFunction.intToUShort.name(in: interner) })
    }

    @Test func testIntIncrementStaysOnBuiltinPath() throws {
        let (interner, calls) = try loweredCalls("""
        fun main() {
            var i = 1
            i++
            println(i)
        }
        """)
        #expect(!calls.contains { $0.callee == interner.intern("inc") })
        #expect(!calls.contains { $0.callee == KIRRuntimeFunction.intToByte.name(in: interner) })
    }

    @Test func testCharPlusIntWrapsToSixteenBits() throws {
        let (interner, calls) = try loweredCalls("""
        fun shift(c: Char, d: Int): Char = c + d
        fun main() { println(shift('a', 1)) }
        """, function: "shift")
        #expect(calls.contains { $0.callee == KIRRuntimeFunction.intToChar.name(in: interner) })
    }

    @Test func testExplicitIncDecMemberCallsResolveWithoutDiagnostics() throws {
        let ctx = try kirContext(from: """
        fun main() {
            println(Int.MAX_VALUE.inc())
            println(5.dec())
            println(5L.inc())
            val m: Int? = 4
            println(m?.inc())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })
    }

    @Test func testExplicitCharAndDoubleOperatorMemberCallsLowerToBinary() throws {
        let ctx = try loweringContext(from: """
        fun main() {
            println('A'.plus(2))
            println('C'.minus('A'))
            println(2.0.times(4))
        }
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let calls = kirCalls(in: body)
        #expect(!calls.contains { $0.callee == ctx.interner.intern("plus") })
        #expect(!calls.contains { $0.callee == ctx.interner.intern("minus") })
        #expect(!calls.contains { $0.callee == ctx.interner.intern("times") })
    }
}
#endif
