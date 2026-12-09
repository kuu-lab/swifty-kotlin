#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite("Indexed integer literal expected-type Lean migration")
struct IndexedLiteralExpectedTypeLeanMigrationTests {
    private typealias Planner = LeanIndexedLiteralExpectedTypePlanner

    private func row(primitiveTag: UInt8, hasSignature: Bool = true, parameterCount: Int = 1) -> UInt64 {
        Planner.packCandidateRow(primitiveTag: primitiveTag, hasSignature: hasSignature, parameterCount: parameterCount)
    }

    @Test("Contextual adaptation narrows to exactly the proved primitive set")
    func contextualPrimitiveSet() {
        let narrowing: [(PrimitiveType, UInt8)] = [(.long, 4), (.uint, 7), (.ulong, 8), (.byte, 11), (.short, 12)]
        let rejected: [PrimitiveType] = [.boolean, .char, .int, .float, .double, .ubyte, .ushort]
        for (primitive, tag) in narrowing {
            #expect(Planner.tag(of: primitive) == tag)
            #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 0, rows: [row(primitiveTag: tag)]) == tag,
                    "\(primitive) must narrow the literal")
        }
        for primitive in rejected {
            let tag = Planner.tag(of: primitive)
            #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 0, rows: [row(primitiveTag: tag)]) == 0,
                    "\(primitive) must not narrow the literal")
        }
    }

    @Test("Contextual adaptation requires a literal, eligibility, and uniqueness")
    func contextualGates() {
        let longRow = row(primitiveTag: Planner.tag(of: .long))
        #expect(Planner.contextualExpectedTag(isLiteral: false, parameterIndex: 0, rows: [longRow]) == 0)
        #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 0, rows: []) == 0)
        #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 0, rows: [longRow, longRow]) == 0)
        #expect(Planner.contextualExpectedTag(
            isLiteral: true, parameterIndex: 0,
            rows: [row(primitiveTag: 0, hasSignature: false, parameterCount: 1), longRow]
        ) == Planner.tag(of: .long))
        #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 1, rows: [longRow]) == 0)
        #expect(Planner.contextualExpectedTag(
            isLiteral: true, parameterIndex: 1,
            rows: [row(primitiveTag: Planner.tag(of: .long), parameterCount: 2)]
        ) == Planner.tag(of: .long))
        #expect(Planner.contextualExpectedTag(isLiteral: true, parameterIndex: 0, rows: [row(primitiveTag: 0)]) == 0)
    }

    @Test("Unchecked view adaptation narrows to byte, short, int, long and requires every gate")
    func viewPrimitiveSetAndGates() {
        func decide(
            valueIsLiteral: Bool = true,
            receiverIsUnsafeCast: Bool = true,
            castOperandHasType: Bool = true,
            sourceIsKotlinArray: Bool = true,
            sourcePrimitiveTag: UInt8,
            viewIsKotlinArray: Bool = true,
            viewElementIsNonNullAny: Bool = true
        ) -> UInt8 {
            Planner.uncheckedViewExpectedTag(
                valueIsLiteral: valueIsLiteral,
                receiverIsUnsafeCast: receiverIsUnsafeCast,
                castOperandHasType: castOperandHasType,
                sourceIsKotlinArray: sourceIsKotlinArray,
                sourcePrimitiveTag: sourcePrimitiveTag,
                viewIsKotlinArray: viewIsKotlinArray,
                viewElementIsNonNullAny: viewElementIsNonNullAny
            )
        }
        for primitive: PrimitiveType in [.byte, .short, .int, .long] {
            #expect(decide(sourcePrimitiveTag: Planner.tag(of: primitive)) == Planner.tag(of: primitive),
                    "\(primitive) must narrow through the view")
        }
        for primitive: PrimitiveType in [.boolean, .char, .float, .double, .uint, .ulong, .ubyte, .ushort] {
            #expect(decide(sourcePrimitiveTag: Planner.tag(of: primitive)) == 0,
                    "\(primitive) must not narrow through the view")
        }
        let longTag = Planner.tag(of: .long)
        #expect(decide(valueIsLiteral: false, sourcePrimitiveTag: longTag) == 0)
        #expect(decide(receiverIsUnsafeCast: false, sourcePrimitiveTag: longTag) == 0)
        #expect(decide(castOperandHasType: false, sourcePrimitiveTag: longTag) == 0)
        #expect(decide(sourceIsKotlinArray: false, sourcePrimitiveTag: longTag) == 0)
        #expect(decide(sourcePrimitiveTag: 0) == 0)
        #expect(decide(sourcePrimitiveTag: longTag, viewIsKotlinArray: false) == 0)
        #expect(decide(sourcePrimitiveTag: longTag, viewElementIsNonNullAny: false) == 0)
    }

    @Test("Missing scalar symbol disables only the view feature")
    func missingSymbolResolution() {
        let unavailable = UncheckedArrayViewLiteralScalar { _ in nil }
        #expect(unavailable == nil)
        let present = UncheckedArrayViewLiteralScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(present != nil)
    }

    @Test("Production Sema: bare literal index adapts to the get(Long) parameter")
    func semaGetLongIndex() throws {
        let ctx = try semaContext(from: """
        class Buf {
            operator fun get(position: Long): Byte = 0
        }
        fun f(b: Buf) {
            val x = b[0]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access) else {
            Issue.record("Expected indexed access")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
    }

    @Test("Production Sema: multi-index position adapts only the in-range narrowing parameter")
    func semaGetMultiIndexPosition() throws {
        let ctx = try semaContext(from: """
        class Grid {
            operator fun get(row: Int, column: Long): Byte = 0
        }
        fun f(g: Grid) {
            val x = g[0, 1]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access), indices.count == 2 else {
            Issue.record("Expected two-index access")
            return
        }
        #expect(sema.bindings.exprType(for: indices[0]) == sema.types.intType)
        #expect(sema.bindings.exprType(for: indices[1]) == sema.types.longType)
    }

    @Test("Production Sema: bare literal index and value adapt to the set(Long, Byte) parameters")
    func semaSetLongIndexByteValue() throws {
        let ctx = try semaContext(from: """
        class Box {
            operator fun set(position: Long, value: Byte) {}
        }
        fun f(b: Box) {
            b[0] = 7
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAssign = expr { return true }
            return false
        })
        guard case let .indexedAssign(_, indices, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected indexed assignment")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
        #expect(sema.bindings.exprType(for: value) == sema.types.byteType)
    }

    @Test("Production Sema: overloads leave the literal at Int and resolve the Int candidate")
    func semaOverloadedCandidatesDoNotAdapt() throws {
        let ctx = try semaContext(from: """
        class Pair {
            operator fun get(position: Long): Byte = 0
            operator fun get(position: Int): Int = 0
        }
        fun f(p: Pair) {
            val x = p[0]
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let access = try #require(firstExprID(in: ast) { _, expr in
            if case .indexedAccess = expr { return true }
            return false
        })
        guard case let .indexedAccess(_, indices, _) = ast.arena.expr(access) else {
            Issue.record("Expected indexed access")
            return
        }
        let literal = try #require(indices.first)
        #expect(sema.bindings.exprType(for: literal) == sema.types.intType)
        let chosen = try #require(sema.bindings.callBinding(for: access)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.parameterTypes == [sema.types.intType])
    }

    @Test("Production Sema: literal written through an unchecked Array view keeps the source element type")
    func semaUncheckedCastViewAssignment() throws {
        let ctx = try semaContext(from: """
        package kotlin

        fun assign(bytes: Array<Byte>, longs: Array<Long>, doubles: Array<Double>) {
            (bytes as Array<Any?>)[0] = 7
            (longs as Array<Any?>)[0] = 7
            (doubles as Array<Any?>)[0] = 7
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var assignments: [(String, ExprID)] = []
        for expr in ast.arena.exprs {
            guard case let .indexedAssign(receiver, _, value, _) = expr,
                  case let .asCast(operand, _, _, _) = ast.arena.expr(receiver),
                  case let .nameRef(name, _) = ast.arena.expr(operand)
            else { continue }
            assignments.append((ctx.interner.resolve(name), value))
        }
        #expect(assignments.count == 3)
        let expectations: [(String, TypeID)] = [
            ("bytes", sema.types.byteType),
            ("longs", sema.types.longType),
            ("doubles", sema.types.intType),
        ]
        for (name, expectedType) in expectations {
            let entry = try #require(assignments.first { $0.0 == name })
            #expect(sema.bindings.exprType(for: entry.1) == expectedType, "\(name)")
        }
    }
}
#endif
