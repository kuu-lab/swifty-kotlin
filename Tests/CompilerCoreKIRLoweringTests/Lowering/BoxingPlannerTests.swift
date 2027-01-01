@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BoxingCalleeTableTests {
    private let primitives: [PrimitiveType] = [
        .int, .byte, .short, .uint, .ubyte, .ushort,
        .long, .ulong, .boolean, .float, .double, .char,
    ]

    @Test(arguments: [0, 7], [false, true])
    func loweringContextReusesOnlyLocalInternedBoxingCallees(offset: Int, parallel: Bool) throws {
        let interner = StringInterner()
        for i in 0..<offset { _ = interner.intern("unrelated_\(i)") }
        let ctx = makeKIRContext(interner: interner)
        let before = interner.snapshotValues()
        let arena = KIRArena()
        arena.isParallelTransformActive = parallel
        let first = ctx.boxingCallees(in: arena)
        let initial = interner.snapshotValues()
        #expect(initial.starts(with: before))
        #expect(initial.count > before.count)
        let marker = interner.intern("after-boxing-table")
        let after = interner.snapshotValues()
        for _ in 0..<8 {
            let reused = ctx.boxingCallees(in: arena)
            let original = BoxingCalleeTable(interner: interner)
            for primitive in primitives {
                #expect(reused.requiredBoxCallee(for: primitive) == first.requiredBoxCallee(for: primitive))
                #expect(reused.requiredUnboxCallee(for: primitive) == original.requiredUnboxCallee(for: primitive))
                for nullability in [Nullability.nonNull, .nullable] {
                    let kind = TypeKind.primitive(primitive, nullability)
                    for staticPrimitive in [false, true] {
                        #expect(reused.boxCallee(for: kind, requireNonNull: false, preferStaticPrimitive: staticPrimitive)
                            == original.boxCallee(for: kind, requireNonNull: false, preferStaticPrimitive: staticPrimitive))
                        #expect(reused.unboxCallee(for: kind, requireNonNull: false, preferStaticPrimitive: staticPrimitive)
                            == original.unboxCallee(for: kind, requireNonNull: false, preferStaticPrimitive: staticPrimitive))
                    }
                }
            }
            #expect(interner.snapshotValues() == after)
            #expect(interner.resolve(marker) == "after-boxing-table")
        }
        var lateCreations = 0
        _ = interner.cachedBoxingCallees {
            lateCreations += 1
            return BoxingCalleeTable(interner: interner)
        }
        // The explicit parallel path still bypasses shared cache mutation.
        #expect(lateCreations == (parallel ? 1 : 0))
    }

    @Test
    func cachedBoxingCalleesFollowOnlyExactWorkerInternerSnapshots() throws {
        let interner = StringInterner()
        let earlyWorker = interner.makeWorkerInterner()
        var parentCreations = 0
        func parentTable() -> BoxingCalleeTable {
            interner.cachedBoxingCallees {
                parentCreations += 1
                return BoxingCalleeTable(interner: interner)
            }
        }
        let first = parentTable()
        #expect(parentTable().requiredBoxCallee(for: .int) == first.requiredBoxCallee(for: .int))
        #expect(parentCreations == 1)
        let lateWorker = interner.makeWorkerInterner()
        var lateCreations = 0
        let shared = lateWorker.cachedBoxingCallees {
            lateCreations += 1
            return BoxingCalleeTable(interner: lateWorker)
        }
        #expect(lateCreations == 0)
        #expect(lateWorker.snapshotValues() == interner.snapshotValues())
        #expect(shared.requiredUnboxCallee(for: .double) == first.requiredUnboxCallee(for: .double))
        _ = earlyWorker.intern("early-worker-only")
        var earlyCreations = 0
        let own = earlyWorker.cachedBoxingCallees {
            earlyCreations += 1
            return BoxingCalleeTable(interner: earlyWorker)
        }
        #expect(earlyCreations == 1)
        #expect(own.requiredBoxCallee(for: .int) != first.requiredBoxCallee(for: .int))
        #expect(earlyWorker.resolve(own.requiredBoxCallee(for: .int)) == interner.resolve(first.requiredBoxCallee(for: .int)))
        #expect(interner.resolve(first.requiredBoxCallee(for: .int)) == "kk_box_int")
        #expect(!interner.snapshotValues().contains("early-worker-only"))
    }

    @Test
    func concurrentWorkerSnapshotsKeepTheLocalBoxingCalleeIDs() {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func increment() { lock.lock(); value += 1; lock.unlock() }
            func count() -> Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        let interner = StringInterner()
        let constructions = Counter()
        DispatchQueue.concurrentPerform(iterations: 24) { index in
            if index.isMultiple(of: 2) {
                let table = interner.cachedBoxingCallees {
                    constructions.increment()
                    return BoxingCalleeTable(interner: interner)
                }
                #expect(interner.resolve(table.requiredBoxCallee(for: .long)) == "kk_box_long")
            } else {
                let worker = interner.makeWorkerInterner()
                _ = worker.intern("worker-\(index)")
                let table = worker.cachedBoxingCallees {
                    return BoxingCalleeTable(interner: worker)
                }
                #expect(worker.resolve(table.requiredUnboxCallee(for: .char)) == "kk_unbox_char")
                #expect(worker.resolve(table.requiredBoxCallee(for: .double)) == "kk_box_double")
            }
        }
        #expect(constructions.count() == 1)
        #expect(!interner.snapshotValues().contains { $0.hasPrefix("worker-") })
    }

    @Test(arguments: [false, true], [false, true])
    func anySlotBoxingReusesAtActualFallbackOnly(parallel: Bool, provided: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        arena.isParallelTransformActive = parallel
        let name = interner.intern("NullablePayload")
        let owner = symbols.define(kind: .class, name: name, fqName: [name],
                                   declSite: nil, visibility: .public, flags: [.valueType])
        symbols.setValueClassUnderlyingType(types.makeNullable(types.intType), for: owner)
        let nominal = types.make(.classType(ClassType(classSymbol: owner)))
        let nominalValue = arena.appendTemporary(type: nominal)
        var body: [KIRInstruction] = []
        _ = boxValueForAnySlot(
            nominalValue, sourceType: nominal, types: types, symbols: symbols,
            interner: interner, arena: arena, into: &body
        )
        #expect(loweringCalls(in: body).map { interner.resolve($0.callee) } == ["kk_value_class_box"])
        // The nominal wrapper returns before any primitive table is needed.
        #expect(!interner.snapshotValues().contains("kk_box_int"))
        let supplied = provided ? BoxingCalleeTable(interner: interner) : nil
        let scalar = arena.appendTemporary(type: types.longType)
        body.removeAll()
        let boxed = boxValueForAnySlot(
            scalar, sourceType: types.longType, types: types, symbols: symbols,
            interner: interner, arena: arena, requireNonNull: true, boxingCalleeTable: supplied,
            into: &body
        )
        #expect(arena.exprType(boxed) == types.anyType)
        let abi = try loweringBoxingABI(.box, for: .long, nonNull: true)
        #expect(loweringCalls(in: body).map { interner.resolve($0.callee) } == [abi.name])
        var lateCreations = 0
        _ = interner.cachedBoxingCallees {
            lateCreations += 1
            return BoxingCalleeTable(interner: interner)
        }
        // Explicit supplied table and parallel path both bypass the memo.
        #expect(lateCreations == (parallel || provided ? 1 : 0))
    }

    @Test
    func testPrimitiveNameLookupUsesRuntimeTable() throws {
        for primitive in primitives {
            let box = try loweringBoxingABI(.box, for: primitive)
            let unbox = try loweringBoxingABI(.unbox, for: primitive)
            #expect(BoxingCalleeTable.boxCalleeName(for: primitive) == box.name)
            #expect(BoxingCalleeTable.unboxCalleeName(for: primitive) == unbox.name)
            for abi in [box, unbox] {
                #expect(abi.parameters.count == 1 && abi.parameters.first?.type == .intptr)
                #expect(abi.returnType == .intptr)
                #expect(!abi.isThrowing)
            }
        }
    }

    @Test
    func testInternedTypeLookupUsesSharedTable() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let table = BoxingCalleeTable(interner: interner)

        for primitive in primitives {
            let type = types.make(.primitive(primitive, .nonNull))
            let box = try loweringBoxingABI(.box, for: primitive, nonNull: true)
            let unbox = try loweringBoxingABI(.unbox, for: primitive, nonNull: true)
            #expect(table.boxCallee(for: type, types: types, requireNonNull: true) == interner.intern(box.name))
            #expect(table.unboxCallee(for: type, types: types, requireNonNull: true) == interner.intern(unbox.name))
        }

        // Nullable Long/ULong/Double must keep the null-aware box variant:
        // their raw bits can collide with the runtime null sentinel.
        for primitive in [PrimitiveType.long, .ulong, .double] {
            let nullableType = types.make(.primitive(primitive, .nullable))
            let box = try loweringBoxingABI(.box, for: primitive)
            #expect(table.boxCallee(for: nullableType, types: types, requireNonNull: false) == interner.intern(box.name))
        }

        let nullableInt = types.make(.primitive(.int, .nullable))
        #expect(table.boxCallee(for: nullableInt, types: types, requireNonNull: true) == nil)
        #expect(table.unboxCallee(for: nullableInt, types: types, requireNonNull: true) == nil)

        let stringType = types.make(.stringStruct(.nonNull))
        let stringBox = try loweringRuntimeABI("string_from_flat")
        let stringUnbox = try loweringRuntimeABI("string_to_flat")
        #expect(table.boxCallee(for: stringType, types: types, requireNonNull: true) == interner.intern(stringBox.name))
        #expect(table.unboxCallee(for: stringType, types: types, requireNonNull: true) == interner.intern(stringUnbox.name))

        let nullableString = types.make(.stringStruct(.nullable))
        #expect(table.boxCallee(for: nullableString, types: types, requireNonNull: true) == nil)
        #expect(table.unboxCallee(for: nullableString, types: types, requireNonNull: true) == nil)
    }

    @Test
    func testStaticPrimitiveLookupUsesTaggedHandleABI() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let table = BoxingCalleeTable(interner: interner)

        for primitive in primitives {
            let type = types.make(.primitive(primitive, .nonNull))
            let box = try loweringBoxingABI(.box, for: primitive, nonNull: true, staticPrimitive: true)
            let unbox = try loweringBoxingABI(.unbox, for: primitive, nonNull: true, staticPrimitive: true)
            #expect(
                table.boxCallee(for: type, types: types, requireNonNull: true, preferStaticPrimitive: true)
                    == interner.intern(box.name)
            )
            #expect(
                table.unboxCallee(for: type, types: types, requireNonNull: true, preferStaticPrimitive: true)
                    == interner.intern(unbox.name)
            )
        }
    }

    @Test(arguments: [false, true])
    func testNullableDoubleUnboxingKeepsNullAwareCallee(preferStaticPrimitive: Bool) throws {
        let interner = StringInterner()
        let table = BoxingCalleeTable(interner: interner)
        let callee = table.unboxCallee(
            for: .primitive(.double, .nullable),
            requireNonNull: false,
            preferStaticPrimitive: preferStaticPrimitive
        )
        let abi = try loweringBoxingABI(.unbox, for: .double, staticPrimitive: preferStaticPrimitive)
        #expect(callee == interner.intern(abi.name))
    }
}

@Suite
struct ImplicitPrimitiveConversionTests {
    @Test
    func testImplicitCharCodeUsesTheSameBridgeAsExplicitReceiverReads() throws {
        let source = """
        fun Char.implicitCode(): Int = code
        fun Char.explicitCode(): Int = this.code
        operator fun Char.times(other: Int): Int = code * other
        val Char.codeProperty: Int get() = code
        fun Char.parameterCode(code: Int): Int = code
        fun Char.localCode(): Int { val code = 7; return code }
        class CodeOwner(val code: Int) {
            fun memberCode(): Int = code
        }
        """

        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let code = try #require(ctx.symbol("kotlin.code"))
        let codeGetter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: code))
        let propertySymbol = try #require(ctx.symbol("codeProperty"))
        let getterSymbol = sema.symbols.extensionPropertyGetterAccessor(for: propertySymbol)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propertySymbol)
        let getter = try #require(findAllKIRFunctions(in: module).first { $0.symbol == getterSymbol })
        var functions = try ["implicitCode", "explicitCode", "times"].map {
            try findKIRFunction(named: $0, in: module, interner: ctx.interner)
        }
        functions.append(getter)

        for function in functions {
            let name = ctx.interner.resolve(function.name)
            let reads = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == codeGetter
                else { return nil }
                return arguments
            }
            #expect(reads.count == 1, "\(name) must read the selected Char.code getter exactly once")
            let arguments = try #require(reads.first)
            #expect(arguments.count == 1)
            let receiver = try #require(arguments.first)
            #expect(module.arena.exprType(receiver) == sema.types.charType)
        }

        for name in ["parameterCode", "localCode", "memberCode"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(!body.contains {
                if case let .call(symbol, callee, _, _, _, _, _, _) = $0 {
                    return symbol == codeGetter || callee == LoweringTestRuntime.callee("char_code", interner: ctx.interner)
                }
                return false
            }, "\(name) must preserve the shadowing declaration")
        }
    }

    @Test
    func testSmallSignedIntegerToUShortCallsUseExistingRuntimeBridge() throws {
        let source = """
        fun byteExplicit(value: Byte): UShort = value.toUShort()
        fun shortExplicit(value: Short): UShort = value.toUShort()
        fun byteSafe(value: Byte?): UShort? = value?.toUShort()
        fun shortSafe(value: Short?): UShort? = value?.toUShort()
        fun intSafe(value: Int?): UShort? = value?.toUShort()
        fun Byte.byteImplicit(): UShort = toUShort()
        fun Short.shortImplicit(): UShort = toUShort()
        fun Byte.byteThis(): UShort = this.toUShort()
        fun Short.shortThis(): UShort = this.toUShort()
        """

        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        for name in [
            "byteExplicit", "shortExplicit", "byteSafe", "shortSafe",
            "byteImplicit", "shortImplicit", "byteThis", "shortThis",
            "intSafe",
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(!calls.contains("toUShort"), "\(name) must not emit an unresolved conversion")
            if name.hasSuffix("Safe") {
                let guardIndex = try #require(body.firstIndex { if case .jumpIfNotNull = $0 { return true }; return false })
                let callIndex = try #require(body.firstIndex {
                    if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                        return callee == LoweringTestRuntime.callee("int_to_ushort", interner: ctx.interner)
                    }
                    return false
                })
                #expect(guardIndex < callIndex, "\(name) must guard the conversion")
                #expect(body.contains { if case .constValue(_, .null) = $0 { return true }; return false })
            }
        }
    }

    @Test
    func testImplicitSmallIntegerConversionsBindAndLowerToRealBridgesOrCopies() throws {
        let source = """
        fun Byte.byteInt(): Int = toInt()
        fun Byte.byteShort(): Short = toShort()
        fun Byte.byteUnsigned(): UInt = toUInt()
        fun Byte.byteFloat(): Float = toFloat()
        fun Short.shortInt(): Int = toInt()
        fun Short.shortByte(): Byte = toByte()
        fun Short.shortDouble(): Double = toDouble()
        fun Short.shortUByte(): UByte = toUByte()
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let identityConversions = ["byteInt", "byteShort", "shortInt"]
        let otherConversions = ["byteUnsigned", "byteFloat", "shortByte", "shortDouble", "shortUByte"]
        for function in identityConversions + otherConversions {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let links = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(!LoweringTestRuntime.operations(in: links).contains("primitive_identity"), "\(function) must never call a missing ABI symbol")
            if identityConversions.contains(function) {
                #expect(body.contains { if case .copy = $0 { return true }; return false }, "\(function) must copy its receiver")
            }
        }
    }

    @Test
    func testImplicitPrimitiveIdentitiesNeverEmitRuntimeCalls() throws {
        let source = """
        fun Byte.idByte(): Byte = toByte()
        fun Short.idShort(): Short = toShort()
        fun Int.idInt(): Int = toInt()
        fun Long.idLong(): Long = toLong()
        fun Float.idFloat(): Float = toFloat()
        fun Double.idDouble(): Double = toDouble()
        fun Char.idChar(): Char = toChar()
        fun UByte.idUByte(): UByte = toUByte()
        fun UShort.idUShort(): UShort = toUShort()
        fun UInt.idUInt(): UInt = toUInt()
        fun ULong.idULong(): ULong = toULong()
        """

        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for name in [
            "idByte", "idShort", "idInt", "idLong", "idFloat", "idDouble",
            "idChar", "idUByte", "idUShort", "idUInt", "idULong",
        ] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            #expect(calls.isEmpty, "\(name) must be an identity copy; calls: \(calls)")
            #expect(body.contains { if case .copy = $0 { return true }; return false }, "\(name) must copy its receiver")
        }
    }

    @Test
    func testImplicitConversionRejectsInvalidReceiverAndArguments() throws {
        for source in [
            "fun Boolean.invalid(): Int = toInt()",
            "fun Byte.invalidArity(): UInt = toUInt(1)",
        ] {
            let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError, "\(source) must remain invalid")
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(!errors.isEmpty, "\(source) must be rejected")
        }
    }
}

struct IntroducedAtVersionComparisonTests {
    @Test
    func equivalentSpellingsNumericLengthsAndQualifierRanksDriveWrapperSets() throws {
        let source = """
        @file:OptIn(ExperimentalVersionOverloading::class)

        fun sameRank(
            value: Int = 0,
            @IntroducedAt("1rc1") first: Int = 1,
            @IntroducedAt("1cr1") second: Int = 2,
        ): Int = value + first + second

        fun numericLengths(
            value: Int = 0,
            @IntroducedAt("0000000000000000000000000000000000000002") two: Int = 2,
            @IntroducedAt("10") ten: Int = 10,
        ): Int = value + two + ten

        fun unknownQualifier(
            value: Int = 0,
            @IntroducedAt("1zz") unknown: Int = 1,
            @IntroducedAt("1") release: Int = 2,
        ): Int = value + unknown + release

        fun releaseCandidate(
            value: Int = 0,
            @IntroducedAt("1rc1") rc: Int = 1,
            @IntroducedAt("1ga") release: Int = 2,
        ): Int = value + rc + release

        fun unicodeQualifier(
            value: Int = 0,
            @IntroducedAt("1é") unknown: Int = 1,
            @IntroducedAt("1") release: Int = 2,
        ): Int = value + unknown + release
        """
        let ctx = try withTemporaryFile(contents: source) { path in
            let context = try makeCompilationContext(
                inputs: [path], bundledStdlibFiles: ["kotlin/IntroducedAt.kt", "kotlin/ExperimentalVersionOverloading.kt"],
                moduleName: "IntroducedAtVersionComparison"
            )
            try runToLowering(context)
            return context
        }
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)

        func syntheticParameterCounts(_ name: String) -> [Int] {
            module.arena.declarations.compactMap { declaration in
                guard case let .function(function) = declaration,
                      function.name == ctx.interner.intern(name),
                      let sema = ctx.sema,
                      sema.symbols.symbol(function.symbol)?.flags.contains(.synthetic) == true,
                      let signature = sema.symbols.functionSignature(for: function.symbol)
                else { return nil }
                return signature.parameterTypes.count
            }.sorted()
        }

        #expect(syntheticParameterCounts("sameRank") == [1])
        #expect(syntheticParameterCounts("numericLengths") == [1, 2])
        #expect(syntheticParameterCounts("unknownQualifier") == [1, 2])
        #expect(syntheticParameterCounts("releaseCandidate") == [1, 2])
        #expect(syntheticParameterCounts("unicodeQualifier") == [1, 2])
    }
}
