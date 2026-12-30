@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct SignedPrimitiveRangeToTests {
    @Test
    func signedPrimitiveRangeToOverloadsMatchRangeOperatorTypes() throws {
        let ctx = try semaContext(from: """
        fun byteToByte(start: Byte, end: Byte): IntRange = start.rangeTo(end)
        fun byteToShort(start: Byte, end: Short): IntRange = start.rangeTo(end)
        fun byteToInt(start: Byte, end: Int): IntRange = start.rangeTo(end)
        fun byteToLong(start: Byte, end: Long): LongRange = start.rangeTo(end)
        fun shortToByte(start: Short, end: Byte): IntRange = start.rangeTo(end)
        fun shortToShort(start: Short, end: Short): IntRange = start.rangeTo(end)
        fun shortToInt(start: Short, end: Int): IntRange = start.rangeTo(end)
        fun shortToLong(start: Short, end: Long): LongRange = start.rangeTo(end)
        fun intToByte(start: Int, end: Byte): IntRange = start.rangeTo(end)
        fun intToShort(start: Int, end: Short): IntRange = start.rangeTo(end)
        fun intToInt(start: Int, end: Int): IntRange = start.rangeTo(end)
        fun intToLong(start: Int, end: Long): LongRange = start.rangeTo(end)
        fun longToByte(start: Long, end: Byte): LongRange = start.rangeTo(end)
        fun longToShort(start: Long, end: Short): LongRange = start.rangeTo(end)
        fun longToInt(start: Long, end: Int): LongRange = start.rangeTo(end)
        fun longToLong(start: Long, end: Long): LongRange = start.rangeTo(end)

        fun operatorByteToShort(start: Byte, end: Short): IntRange = start..end
        fun operatorByteToLong(start: Byte, end: Long): LongRange = start..end
        fun operatorShortToInt(start: Short, end: Int): IntRange = start..end
        fun operatorShortToLong(start: Short, end: Long): LongRange = start..end
        fun operatorIntToByte(start: Int, end: Byte): IntRange = start..end
        fun operatorIntToLong(start: Int, end: Long): LongRange = start..end
        fun operatorLongToShort(start: Long, end: Short): LongRange = start..end
        fun operatorLongToInt(start: Long, end: Int): LongRange = start..end
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func signedPrimitiveRangeToRejectsUnrelatedArgumentTypes() throws {
        let ctx = try semaContext(from: """
        fun invalid(start: Byte) = start.rangeTo("not a number")
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected Byte.rangeTo(String) to be rejected")
    }

    @Test(arguments: [
        "'a'..1.5",
        "'a'..1",
        "1..'a'",
        "1..1.5",
        "1.0..2f",
        "1f..2",
        "1u..5uL",
        "'a' downTo 1",
        "1.0 downTo 0.5",
    ])
    func rangeOperatorRejectsMismatchedOperandPair(expr: String) throws {
        let ctx = try semaContext(from: """
        fun invalid() = \(expr)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected `\(expr)` to be rejected")
    }

    // KUU-4141: the expected type must not steer range-call overload
    // resolution. `1..10` always resolves to `Int.rangeTo(Int): IntRange`;
    // kotlinc then reports the range-type mismatch at the enclosing context
    // instead of retargeting the literal argument into `Int.rangeTo(Long)`.
    @Test
    func expectedTypeDoesNotSteerRangeOverloadSelection() throws {
        let ctx = try semaContext(from: """
        val r1: LongRange = 1..10
        val r2: LongRange = 1.rangeTo(10)
        val r3: LongRange = 1 until 10
        val r4: LongRange = 1..<10
        val r5: ClosedRange<Long> = 1..10
        val r6: CharRange = 1..10
        val r7: UIntRange = 1..10
        val p1: LongProgression = 1 downTo 10
        val p2: LongProgression = (1..10) step 2
        val r8: IntRange = 1L..10L
        fun f(): LongRange = 1..10
        fun take(r: LongRange) {}
        fun arg() { take(1..10) }
        val a: Int = 1
        val b: Int = 10
        val r9: LongRange = a..b
        """, expecting: [.error(count: 13)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 13, "\(errors)")
        #expect(errors.allSatisfy {
            ["KSWIFTK-SEMA-0468", "KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0473"].contains($0.code)
        }, "\(errors)")
    }

    // KUU-4141: operand-driven overload selection keeps accepting the shapes
    // where a range overload genuinely produces the expected type.
    @Test
    func expectedTypeKeepsMatchingRangeOverloads() throws {
        let ctx = try semaContext(from: """
        val ok1: IntRange = 1..10
        val ok2: LongRange = 1..10L
        val ok3: LongRange = 1L..10
        val ok4: LongRange = 1L..10L
        val ok5: ClosedRange<Int> = 1..10
        val ok6: LongProgression = (1L..10L) step 2L
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rangeOperatorAcceptsMatchingOperandPairs() throws {
        let ctx = try semaContext(from: """
        fun ok() {
            val a = 'a'..'z'
            val b = 1..10
            val c = 1..10L
            val d = 1L..5
            val e = 1.0..5.0
            val f = 1f..5f
            val g = 1u..10u
            val h = 5 downTo 1
            val i = 'z' downTo 'a'
            val j = 1..<10
            val k = 'a'..<'z'
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    // KUU-4056: kotlin.ranges declares `step` only on the progression/range
    // classes, so kotlinc reports "unresolved reference 'step'" on plain
    // scalar receivers. The builtin infix path used to type `i step 2` as an
    // Int progression anyway.
    @Test(arguments: [
        "5",
        "5L",
        "'a'",
        "1.5",
        "5u",
    ])
    func infixStepRejectsScalarReceivers(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun test() {
            val p = \(receiver) step 2
            println(p)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")
    }

    @Test
    func infixStepRejectsScalarVariableReceivers() throws {
        let ctx = try semaContext(from: """
        fun test(i: Int, l: Long, c: Char, d: Double) {
            val a = i step 2
            val b = l step 2L
            val cc = c step 2
            val dd = d step 2
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 4, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")
    }

    @Test
    func infixStepKeepsRangeAndProgressionReceivers() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun test() {
            val stepped = 1..10 step 2
            val down = 10 downTo 1 step 2
            val until = 1 until 10 step 2
            val open = 1..<10 step 2
            val uint = 1u..10u step 2
            val ulong = 1uL..10uL step 2
            val chars = 'a'..'z' step 2
            val longs = 1L..10L step 2L
            val held = 1..10
            val heldStep = held step 2
            var heldVar = 1..10
            val heldVarStep = heldVar step 2
            val progression: IntProgression = 1..10 step 2
            val restep = progression step 3
            for (x in 1..10 step 2) {
                println(x)
            }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ClosedRangeCrossTypeContainsTests {
    private let primitiveNames = ["Byte", "Short", "Int", "Long", "Float", "Double"]

    @Test
    func allThirtyUpstreamOverloadsAreSourceBacked() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected bundled source diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let overloads = sema.symbols.lookupAll(
            fqName: ["kotlin", "ranges", "contains"].map(ctx.interner.intern)
        ).filter { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let receiver = signature.receiverType,
                  case let .classType(receiverClass) = sema.types.kind(of: receiver)
            else {
                return false
            }
            return sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve)
                == ["kotlin", "ranges", "ClosedRange"]
                && signature.parameterTypes.count == 1
                && signature.typeParameterSymbols.isEmpty
        }

        #expect(overloads.count == 30)
        var pairs: Set<String> = []
        for overload in overloads {
            let signature = try #require(sema.symbols.functionSignature(for: overload))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver),
                  case let .invariant(receiverElementType) = receiverClass.args.first,
                  case let .primitive(receiverPrimitive, .nonNull) = sema.types.kind(of: receiverElementType),
                  case let .primitive(argumentPrimitive, .nonNull) = sema.types.kind(of: signature.parameterTypes[0])
            else {
                Issue.record("Expected primitive ClosedRange contains overload")
                continue
            }

            #expect(signature.returnType == sema.types.booleanType)
            #expect(receiverClass.args.count == 1)
            #expect(receiverPrimitive != argumentPrimitive)
            #expect(sema.symbols.isSourceBackedSymbol(overload))
            let sourceFile = try #require(sema.symbols.sourceFileID(for: overload))
            #expect(ctx.sourceManager.path(of: sourceFile) == "__bundled_kotlin/ranges/ClosedRange.kt")
            pairs.insert("\(receiverPrimitive.kotlinName):\(argumentPrimitive.kotlinName)")
        }

        let expectedPairs = Set(primitiveNames.flatMap { receiver in
            primitiveNames.filter { $0 != receiver }.map { "\(receiver):\($0)" }
        })
        #expect(pairs == expectedPairs)
    }

    @Test
    func visibleCrossTypeCallsBindToSourceOverloads() throws {
        let ctx = try semaContext(from: """
        fun byteShort(range: ClosedRange<Byte>, value: Short) = range.contains(value)
        fun byteInt(range: ClosedRange<Byte>, value: Int) = range.contains(value)
        fun byteLong(range: ClosedRange<Byte>, value: Long) = range.contains(value)
        fun shortByte(range: ClosedRange<Short>, value: Byte) = range.contains(value)
        fun shortInt(range: ClosedRange<Short>, value: Int) = range.contains(value)
        fun shortLong(range: ClosedRange<Short>, value: Long) = range.contains(value)
        fun intByte(range: ClosedRange<Int>, value: Byte) = range.contains(value)
        fun intShort(range: ClosedRange<Int>, value: Short) = range.contains(value)
        fun intLong(range: ClosedRange<Int>, value: Long) = range.contains(value)
        fun longByte(range: ClosedRange<Long>, value: Byte) = range.contains(value)
        fun longShort(range: ClosedRange<Long>, value: Short) = range.contains(value)
        fun longInt(range: ClosedRange<Long>, value: Int) = range.contains(value)
        fun floatDouble(range: ClosedRange<Float>, value: Double) = range.contains(value)
        fun doubleFloat(range: ClosedRange<Double>, value: Float) = range.contains(value)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected Sema diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var selectedPairs: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.name == KnownCompilerNames(interner: ctx.interner).contains
            else { continue }

            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver),
                  case let .invariant(receiverElementType) = receiverClass.args.first,
                  case let .primitive(receiverPrimitive, .nonNull) = sema.types.kind(of: receiverElementType),
                  case let .primitive(argumentPrimitive, .nonNull) = sema.types.kind(of: signature.parameterTypes[0])
            else {
                Issue.record("Expected a primitive ClosedRange source overload")
                continue
            }

            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "contains"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            selectedPairs.insert("\(receiverPrimitive.kotlinName):\(argumentPrimitive.kotlinName)")
        }

        let expectedPairs: Set<String> = [
            "Byte:Short", "Byte:Int", "Byte:Long",
            "Short:Byte", "Short:Int", "Short:Long",
            "Int:Byte", "Int:Short", "Int:Long",
            "Long:Byte", "Long:Short", "Long:Int",
            "Float:Double", "Double:Float",
        ]
        #expect(selectedPairs == expectedPairs)
    }
}

@Suite
struct FloatingPointRangeCollectionTests {
    @Test(arguments: ["1.0..3.0", "1f..3f", "1.0..<3.0", "1f..<3f"])
    func rejectsCollectionOperationsOnFloatingPointRanges(range: String) throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun test() {
            (\(range)).toList()
            val range = \(range)
            range.toList()
            range.map { 1 }
            range.step(1)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 4, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")
    }

    // KUU-4039: kotlin.ranges.step exists only on the integral ranges and
    // progressions; kotlinc reports "unresolved reference 'step'" for
    // floating-point receivers. The infix `step` operator used to bypass
    // member resolution, type as IntProgression, and lower `__kk_op_step`
    // onto a floating-point range box, panicking at runtime.
    @Test(arguments: ["1.0..3.0", "1f..3f", "1.0..<3.0", "1f..<3f"])
    func rejectsInfixStepOnFloatingPointRanges(range: String) throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun test() {
            val stepped = \(range) step 2
            val range = \(range)
            val steppedVar = range step 2
            for (x in \(range) step 2) {
                println(x)
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 3, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")
    }

    @Test
    func keepsInfixStepOnIntegralRanges() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun test() {
            println((1..10 step 2).toList())
            println((10 downTo 1 step 3).toList())
            println((1L..10L step 3L).toList())
            println(('a'..'z' step 2).toList())
            println((1u..10u step 2).toList())
            println((1uL..10uL step 2).toList())
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func preservesFloatingPointRangeMembersAndUserExtensions() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlin.ranges.ClosedFloatingPointRange
        fun ClosedFloatingPointRange<Double>.toList(): List<Double> = listOf(start, endInclusive)
        fun test() {
            val range = 1.0..3.0
            val start: Double = range.start
            val end: Double = range.endInclusive
            val contains: Boolean = range.contains(2.0)
            val empty: Boolean = range.isEmpty()
            val member: Boolean = 2.0 in range
            val values: List<Double> = range.toList()
            val direct: List<Double> = (1.0..3.0).toList()
            val ints: List<Int> = (1..3).toList()
            val longs: List<Long> = (1L..3L).toList()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func keepsUserRangeToExtensionForDifferentRightOperand() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        operator fun Double.rangeTo(end: String): String = end
        fun test(): String = 1.0.."custom"
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct IntRangeDotStepTests {
    @Test func rangeMarkerCannotInventMissingSourceStepDeclarations() throws {
        let ctx = try semaContext(from: """
        package kotlin.ranges
        class IntRange
        class LongRange
        class CharRange
        fun signedInt(): Any? = (1..3).step(1)
        fun signedLong(): Any? = (1L..3L).step(1L)
        fun character(): Any? = ('a'..'c').step(1)
        """, expecting: [.error(count: 3, atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 3)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func dotStepInfersProgressionType() throws {
        let ctx = try semaContext(from: """
        fun probe(range: IntRange) {
            (1..10).step(3)
            range.step(3)
            (1..10).step(3).step(2)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .memberCall(_, callee, _, _, _) = ast.arena.expr(id),
                  callee == KnownCompilerNames(interner: ctx.interner).step
            else { continue }
            let type = try #require(sema.bindings.exprType(for: id))
            let (_, symbol) = try #require(resolveClassTypeSymbol(type, sema: sema))
            #expect(symbol.fqName == ["kotlin", "ranges", "IntProgression"].map(ctx.interner.intern))
            calls += 1
        }
        #expect(calls == 4)
    }

    @Test func longRangeDotStepInfersLongProgressionType() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val stepped: LongProgression = (1L..10L).step(3)
            val steppedByLong: LongProgression = (1L..10L).step(3L)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
