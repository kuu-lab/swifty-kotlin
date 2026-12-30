@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeMembershipOverloadResolutionTests {
    @Test
    func closedFloatingMarkerCannotInventMissingSourceMembers() throws {
        let ctx = try semaContext(from: """
        package kotlin.ranges
        interface ClosedFloatingPointRange<T>
        fun absentContains(): Boolean = (1.0..2.0).contains(1.5)
        fun absentEmpty(): Boolean = (1f..2f).isEmpty()
        """, expecting: [.error(count: 2, atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func declarationValueMarkPropagationRetainsIndividualFacts() {
        let bindings = BindingTable()
        let types = TypeSystem()
        let complete = ExprID(rawValue: 0)
        let symbol = SymbolID(rawValue: 1)
        bindings.markRangeExpr(complete)
        bindings.markCharRangeExpr(complete)
        bindings.markUIntRangeExpr(complete)
        bindings.markULongRangeExpr(complete)
        bindings.bindFloatingPointRangeElementType(types.doubleType, forExpr: complete, endExclusive: true)
        bindings.markCollectionExpr(complete)
        bindings.bindFlowElementType(types.intType, forExpr: complete)
        bindings.bindDeferredElementType(types.stringType, forExpr: complete)

        bindings.propagateValueMarks(from: complete, to: symbol)
        #expect(bindings.isRangeSymbol(symbol))
        #expect(bindings.isCharRangeSymbol(symbol))
        #expect(bindings.isUIntRangeSymbol(symbol))
        #expect(bindings.isULongRangeSymbol(symbol))
        #expect(bindings.isFloatingPointRangeSymbol(symbol))
        #expect(bindings.isOpenFloatingPointRangeSymbol(symbol))
        #expect(bindings.floatingPointRangeElementType(forSymbol: symbol) == types.doubleType)
        #expect(bindings.isCollectionSymbol(symbol))
        #expect(bindings.isFlowSymbol(symbol))
        #expect(bindings.flowElementType(forSymbol: symbol) == types.intType)
        #expect(bindings.deferredElementType(forSymbol: symbol) == types.stringType)

        let incomplete = ExprID(rawValue: 2)
        let unmarked = SymbolID(rawValue: 3)
        bindings.markCharRangeExpr(incomplete)
        bindings.markFloatingPointRangeExpr(incomplete)
        bindings.markFlowExpr(incomplete)
        bindings.propagateValueMarks(from: incomplete, to: unmarked)
        #expect(!bindings.isRangeSymbol(unmarked))
        #expect(!bindings.isCharRangeSymbol(unmarked))
        #expect(!bindings.isFloatingPointRangeSymbol(unmarked))
        #expect(bindings.isFlowSymbol(unmarked))
        #expect(bindings.flowElementType(forSymbol: unmarked) == nil)
        #expect(!bindings.isCollectionSymbol(unmarked))
        #expect(bindings.deferredElementType(forSymbol: unmarked) == nil)

        bindings.propagateValueMarks(from: incomplete, to: unmarked, treatAsRange: true)
        #expect(bindings.isRangeSymbol(unmarked))
        #expect(bindings.isCharRangeSymbol(unmarked))
        #expect(bindings.isFloatingPointRangeSymbol(unmarked))
        #expect(bindings.floatingPointRangeElementType(forSymbol: unmarked) == nil)

        bindings.propagateValueMarks(from: incomplete, to: symbol, treatAsRange: true)
        #expect(bindings.isOpenFloatingPointRangeSymbol(symbol))
        #expect(bindings.floatingPointRangeElementType(forSymbol: symbol) == types.doubleType)
        #expect(bindings.flowElementType(forSymbol: symbol) == types.intType)
        #expect(bindings.deferredElementType(forSymbol: symbol) == types.stringType)

        bindings.bindFloatingPointRangeElementType(types.floatType, forExpr: incomplete)
        bindings.propagateValueMarks(from: incomplete, to: symbol, treatAsRange: true)
        #expect(!bindings.isOpenFloatingPointRangeSymbol(symbol))
        #expect(bindings.floatingPointRangeElementType(forSymbol: symbol) == types.floatType)
    }

    @Test
    func contextualizesUnsignedLiteralsForTheNominalMemberWithoutDiscardingCrossWidthOverloads() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class ULongRange {
                operator fun contains(value: ULong): Boolean = true
            }
            operator fun ULongRange.contains(value: UInt): Boolean = false
            """,
            """
            private fun ULongRange.contains(marker: UInt): Boolean = true
            fun lexical(): Boolean = (1UL..4UL).contains(marker = 7u)
            fun literal(): Boolean = (1UL..4UL).contains(value = 3u)
            fun safe(range: ULongRange?): Boolean? = range?.contains(value = 3u)
            fun typed(range: ULongRange, value: UInt): Boolean = range.contains(value = value)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("contains")
        var parameterTypes: [TypeID] = []
        var parameterNames: [String] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                guard callee == name else { continue }
            default:
                continue
            }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameterType = try #require(signature.parameterTypes.first)
            #expect(binding.parameterMapping == [0: 0])
            #expect(signature.returnType == sema.types.booleanType)
            let expectedResult: TypeID
            if case .safeMemberCall = expression {
                expectedResult = sema.types.makeNullable(sema.types.booleanType)
            } else {
                expectedResult = sema.types.booleanType
            }
            #expect(sema.bindings.exprType(for: id) == expectedResult)
            parameterTypes.append(parameterType)
            let parameterSymbol = try #require(signature.valueParameterSymbols.first)
            let parameter = try #require(sema.symbols.symbol(parameterSymbol))
            parameterNames.append(ctx.interner.resolve(parameter.name))
        }
        #expect(parameterTypes.count == 4)
        #expect(parameterTypes.filter { $0 == sema.types.ulongType }.count == 2)
        #expect(parameterTypes.filter { $0 == sema.types.uintType }.count == 2)
        #expect(parameterNames.filter { $0 == "marker" }.count == 1)
    }

    @Test
    func contextualizesSignedLiteralsOnlyAfterMatchingTheMemberArgumentLabel() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class LongRange {
                operator fun contains(value: Long): Boolean = true
            }
            """,
            """
            private fun LongRange.contains(marker: Int): Boolean = true
            fun lexical(): Boolean = (1L..4L).contains(marker = 7)
            fun literal(): Boolean = (-4L..-1L).contains(value = -3)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("contains")
        var boundParameters: [String: TypeID] = [:]
        var boundCount = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, _, _) = expression, callee == name else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameterType = try #require(signature.parameterTypes.first)
            let parameterSymbol = try #require(signature.valueParameterSymbols.first)
            let parameter = try #require(sema.symbols.symbol(parameterSymbol))
            #expect(binding.parameterMapping == [0: 0])
            #expect(signature.returnType == sema.types.booleanType)
            boundParameters[ctx.interner.resolve(parameter.name)] = parameterType
            #expect(signature.parameterTypes == [parameterType])
            #expect(sema.bindings.exprType(for: id) == sema.types.booleanType)
            boundCount += 1
        }
        #expect(boundCount == 2)
        #expect(boundParameters == ["marker": sema.types.intType, "value": sema.types.longType])
    }

    @Test
    func selectsTheOrdinaryUIntRangeDeclarationByArgumentLabel() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            interface ClosedRange<T> {
                operator fun contains(element: T): Boolean = false
            }
            class UIntRange : ClosedRange<UInt>
            operator fun UIntRange.contains(value: UInt): Boolean = true
            """,
            """
            private fun UIntRange.contains(marker: UInt): Boolean = true
            fun canonical(r: UIntRange, n: UInt): Boolean = r.contains(value = n)
            fun safe(r: UIntRange?, n: UInt): Boolean? = r?.contains(value = n)
            fun lexical(r: UIntRange, n: UInt): Boolean = r.contains(marker = n)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let contains = ctx.interner.intern("contains")
        var labels: [String] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                guard callee == contains else { continue }
            default:
                continue
            }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameterSymbol = try #require(signature.valueParameterSymbols.first)
            let parameter = try #require(sema.symbols.symbol(parameterSymbol))
            #expect(signature.parameterTypes == [sema.types.uintType])
            #expect(binding.parameterMapping == [0: 0])
            labels.append(ctx.interner.resolve(parameter.name))
        }
        #expect(labels.sorted() == ["marker", "value", "value"])
    }

    @Test
    func rejectsTypeArgumentsOnNongenericWideRangeMembership() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class LongRange {
                operator fun contains(value: Long): Boolean = true
            }
            class ULongRange {
                operator fun contains(value: ULong): Boolean = true
            }
            """,
            """
            fun signed(r: LongRange, n: Long): Boolean = r.contains<String>(n)
            fun unsigned(r: ULongRange, n: ULong): Boolean = r.contains<String>(n)
            fun safe(r: ULongRange?, n: ULong): Boolean? = r?.contains<String>(n)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 3)])
    }

    @Test
    func rejectsTypeArgumentsOnNongenericCrossWidthExtensions() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class LongRange
            class ULongRange
            operator fun LongRange.contains(value: Short): Boolean = true
            operator fun ULongRange.contains(value: UByte): Boolean = true
            """,
            """
            fun signed(r: LongRange, n: Short): Boolean = r.contains<String>(value = n)
            fun unsigned(r: ULongRange, n: UByte): Boolean = r.contains<String>(value = n)
            fun safe(r: ULongRange?, n: UByte): Boolean? = r?.contains<String>(value = n)
            fun markedSigned(n: Short): Boolean = (1L..4L).contains<String>(value = n)
            fun markedUnsigned(n: UByte): Boolean = (1UL..4UL).contains<String>(value = n)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 5)])
    }

    @Test
    func rejectsAnUnknownUnsignedMembershipLabel() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class ULongRange {
                operator fun contains(value: ULong): Boolean = true
            }
            """,
            """
            fun unknown(): Boolean = (1UL..4UL).contains(missing = 3u)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002")])
    }

    @Test
    func diagnosesAmbiguousImportedRangeOperatorExtensions() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class ULongRange
            operator fun ULongRange.contains(value: UInt): Boolean = false
            """,
            """
            package alpha
            operator fun ULongRange.contains(value: UInt): Boolean = true
            """,
            """
            package beta
            operator fun ULongRange.contains(value: UInt): Boolean = true
            """,
            """
            import alpha.contains
            import beta.contains
            fun ambiguous(range: ULongRange, element: UInt): Boolean = element in range
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")])
    }

}
