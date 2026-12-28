@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

#if canImport(Testing)
@Suite
struct ConstantCollectorTests {
    let collector = ConstantCollector()
    let interner = StringInterner()

    private static let sharedPosSources: [String] = [
            """
            package sample13
            val answer = 42
            """,
            """
            package sample14
            val flag = true
            """,
            """
            package sample16
            val neg = -100
            """,
            """
            package sample17
            val flag = !false
            """
    ]

    private static let sharedNegSources: [String] = [
            """
            package sample18
            fun compute() = 42
            val x = compute()
            """
    ]

    private static let _sharedPosCtx = Result<CompilationContext, any Error> {
        let ctx = try semaContext(from: Self.sharedPosSources, includeStdlib: true)
        return ctx
    }

    private func sharedPosCtx() throws -> CompilationContext {
        try Self._sharedPosCtx.get()
    }

    private func sharedNegCtx() throws -> CompilationContext {
        let ctx = try semaContext(from: Self.sharedNegSources, includeStdlib: true)
        return ctx
    }

    private func buildSourceByFileID(ctx: CompilationContext) -> [Int32: String] {
        var result: [Int32: String] = [:]
        for fileID in ctx.sourceManager.fileIDs() {
            let data = ctx.sourceManager.contents(of: fileID)
            result[fileID.rawValue] = String(decoding: data, as: UTF8.self)
        }
        return result
    }

    @Test func constantStringIndexAndGetPreserveUTF16Units() {
        let fixture = makeKIRDirectLoweringFixture()
        var evaluator = ConstantCollector()
        evaluator.canFoldMemberCall = { _ in true }
        let range = makeRange()
        let cases: [(String, [UInt32])] = [
            ("A😀e\u{301}", [65, 0xD83D, 0xDE00, 101, 0x301]),
            ("", []),
            ("xyz", [120, 121, 122]),
        ]
        for (text, units) in cases {
            let receiver = fixture.astArena.appendExpr(.stringLiteral(fixture.interner.intern(text), range))
            let indices = units.indices.map { Int64($0) } + [Int64.min, -1, Int64(units.count), Int64.max]
            for index in indices {
                let argument = fixture.astArena.appendExpr(.intLiteral(index, range))
                let indexed = fixture.astArena.appendExpr(.indexedAccess(receiver: receiver, indices: [argument], range: range))
                let get = fixture.astArena.appendExpr(.memberCall(
                    receiver: receiver, callee: fixture.interner.intern("get"), typeArgs: [],
                    args: [CallArgument(expr: argument)], range: range
                ))
                let expected: KIRExprKind? = index >= 0 && index < Int64(units.count)
                    ? .charLiteral(units[Int(index)]) : nil
                #expect(evaluator.literalConstantExpr(indexed, ast: fixture.ast, interner: fixture.interner) == expected)
                #expect(evaluator.literalConstantExpr(get, ast: fixture.ast, interner: fixture.interner) == expected)
            }
        }
    }

    @Test func testInlineGetterExtractsIntegerLiteral() {
        let source = "val x: Int\n    get() = 42"
        let result = collector.inlineGetterConstantExpr(propertyName: "x", source: source, interner: interner)
        #expect(result == .intLiteral(42))
    }

    @Test func testInlineGetterExtractsNegativeIntegerLiteral() {
        let source = "val x: Int\n    get() = -100"
        let result = collector.inlineGetterConstantExpr(propertyName: "x", source: source, interner: interner)
        #expect(result == .intLiteral(-100))
    }

    @Test func testInlineGetterExtractsIntLiteralWithUnderscores() {
        let source = "val MAX: Int\n    get() = 1_000_000"
        let result = collector.inlineGetterConstantExpr(propertyName: "MAX", source: source, interner: interner)
        #expect(result == .intLiteral(1_000_000))
    }

    @Test func testInlineGetterExtractsBoolTrue() {
        let source = "val flag: Boolean\n    get() = true"
        let result = collector.inlineGetterConstantExpr(propertyName: "flag", source: source, interner: interner)
        #expect(result == .boolLiteral(true))
    }

    @Test func testInlineGetterExtractsBoolFalse() {
        let source = "val flag: Boolean\n    get() = false"
        let result = collector.inlineGetterConstantExpr(propertyName: "flag", source: source, interner: interner)
        #expect(result == .boolLiteral(false))
    }

    @Test func testInlineGetterExtractsStringLiteral() {
        let source = "val name: String\n    get() = \"hello\""
        let result = collector.inlineGetterConstantExpr(propertyName: "name", source: source, interner: interner)
        let expected = interner.intern("hello")
        #expect(result == .stringLiteral(expected))
    }

    @Test func testInlineGetterExtractsEmptyStringLiteral() {
        let source = "val empty: String\n    get() = \"\""
        let result = collector.inlineGetterConstantExpr(propertyName: "empty", source: source, interner: interner)
        let expected = interner.intern("")
        #expect(result == .stringLiteral(expected))
    }

    @Test func constantTrimIndentAndMarginPreserveUTF16LinePolicy() {
        let fixture = makeKIRDirectLoweringFixture()
        var evaluator = ConstantCollector()
        evaluator.canFoldMemberCall = { _ in true }
        let range = makeRange()
        func trim(_ name: String, _ text: String, prefix: String? = nil) -> KIRExprKind? {
            let receiver = fixture.astArena.appendExpr(.stringLiteral(fixture.interner.intern(text), range))
            let args = prefix.map {
                [CallArgument(expr: fixture.astArena.appendExpr(.stringLiteral(fixture.interner.intern($0), range)))]
            } ?? []
            let call = fixture.astArena.appendExpr(.memberCall(
                receiver: receiver, callee: fixture.interner.intern(name), typeArgs: [], args: args, range: range
            ))
            return evaluator.literalConstantExpr(call, ast: fixture.ast, interner: fixture.interner)
        }
        let indentCases = [
            ("\r\n  α\r    β\n \r\n  γ\r\n", "α\n  β\n\nγ"),
            ("\n\n  x\n\n", "\nx\n"),
            ("\u{00A0}a\n\u{001C}\u{001C}b", "a\n\u{001C}b"),
            ("\n  \n", "  "),
            ("", ""),
        ]
        for (input, expected) in indentCases {
            #expect(trim("trimIndent", input) == .stringLiteral(fixture.interner.intern(expected)))
        }
        #expect(trim("trimMargin", " \r\n\t😀|x\r  😀|😀\n no prefix\n \n😀\n", prefix: "😀|")
            == .stringLiteral(fixture.interner.intern("x\n😀\n no prefix\n \n😀")))
        #expect(trim("trimMargin", "\n  |a\n |b\nbad\n\n")
            == .stringLiteral(fixture.interner.intern("a\nb\nbad\n")))
        #expect(trim("trimMargin", "|a", prefix: "") == nil)
        #expect(trim("trimMargin", "|a", prefix: "\u{00A0}") == nil)
    }

    @Test func testInlineGetterReturnsNilForEmptyPropertyName() {
        let source = "val x: Int\n    get() = 42"
        let result = collector.inlineGetterConstantExpr(propertyName: "", source: source, interner: interner)
        #expect(result == nil)
    }

    @Test func testInlineGetterReturnsNilForComplexExpression() {
        let source = "val x: Int\n    get() = someFunction()"
        let result = collector.inlineGetterConstantExpr(propertyName: "x", source: source, interner: interner)
        #expect(result == nil)
    }

    @Test func testCollectIntLiteralFromTopLevelVal() throws {
        let ctx = try sharedPosCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        #expect(!mapping.isEmpty, "Should have collected at least one constant")
        let hasIntLiteral = mapping.values.contains { if case .intLiteral(42) = $0 { return true }; return false }
        #expect(hasIntLiteral, "Expected intLiteral(42) in mapping, got: \(mapping.values)")
    }

    @Test func testCollectBoolLiteralFromTopLevelVal() throws {
        let ctx = try sharedPosCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        let hasBoolLiteral = mapping.values.contains { if case .boolLiteral(true) = $0 { return true }; return false }
        #expect(hasBoolLiteral, "Expected boolLiteral(true) in mapping")
    }

    @Test func testCollectStringLiteralFromTopLevelVal() throws {
        let ctx = try sharedPosCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        let hasStringLiteral = mapping.values.contains {
            if case .stringLiteral = $0 { return true }; return false
        }
        #expect(hasStringLiteral, "Expected stringLiteral in mapping")
    }

    @Test func testCollectNegativeIntLiteralViaUnaryMinus() throws {
        let ctx = try sharedPosCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        let hasNegInt = mapping.values.contains { if case .intLiteral(-100) = $0 { return true }; return false }
        #expect(hasNegInt, "Expected intLiteral(-100) in mapping")
    }

    @Test func testCollectBoolNegationViaUnaryNot() throws {
        let ctx = try sharedPosCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        let hasBoolTrue = mapping.values.contains { if case .boolLiteral(true) = $0 { return true }; return false }
        #expect(hasBoolTrue, "Expected boolLiteral(true) for !false")
    }

    @Test func floatingPromotionPreservesWidthAndUnsignedCompareOnly() {
        let fixture = makeKIRDirectLoweringFixture()
        var evaluator = ConstantCollector()
        evaluator.canFoldMemberCall = { _ in true }
        let range = makeRange()
        func eval(_ lhs: Expr, _ rhs: Expr, compare: Bool = false) -> KIRExprKind? {
            let left = fixture.astArena.appendExpr(lhs)
            let right = fixture.astArena.appendExpr(rhs)
            let expr: Expr = compare
                ? .memberCall(receiver: left, callee: fixture.interner.intern("compareTo"), typeArgs: [],
                              args: [CallArgument(expr: right)], range: range)
                : .binary(op: .add, lhs: left, rhs: right, range: range)
            return evaluator.literalConstantExpr(fixture.astArena.appendExpr(expr), ast: fixture.ast, interner: fixture.interner)
        }
        let long = Expr.longLiteral(Int64.max, range)
        let rounded = Double(Float(Int64.max))
        #expect(eval(long, .floatLiteral(0, range)) == .floatLiteral(rounded))
        #expect(eval(.floatLiteral(0, range), long) == .floatLiteral(rounded))
        #expect(eval(long, .floatLiteral(rounded, range), compare: true) == .intLiteral(0))
        #expect(eval(.floatLiteral(rounded, range), long, compare: true) == .intLiteral(0))
        let directRoundingWitness = Expr.longLiteral((Int64(1) << 62) + (Int64(1) << 38) + 1, range)
        let directRounded = Double(Float(bitPattern: 0x5e80_0001))
        #expect(eval(directRoundingWitness, .floatLiteral(0, range)) == .floatLiteral(directRounded))
        #expect(eval(.floatLiteral(0, range), directRoundingWitness) == .floatLiteral(directRounded))
        let nonCanonicalFloat = Expr.floatLiteral(16_777_217, range)
        #expect(eval(nonCanonicalFloat, .doubleLiteral(1, range)) == .doubleLiteral(16_777_217))
        #expect(eval(.doubleLiteral(1, range), nonCanonicalFloat) == .doubleLiteral(16_777_217))
        #expect(eval(.intLiteral(1, range), .doubleLiteral(0.5, range)) == .doubleLiteral(1.5))
        for unsigned in [Expr.uintLiteral(UInt64(UInt32.max), range), .ulongLiteral(UInt64.max, range)] {
            for floating in [Expr.floatLiteral(1, range), .doubleLiteral(1, range)] {
                #expect(eval(unsigned, floating) == nil)
                #expect(eval(floating, unsigned) == nil)
                #expect(eval(unsigned, floating, compare: true) == .intLiteral(1))
                #expect(eval(floating, unsigned, compare: true) == .intLiteral(-1))
            }
        }
        #expect(eval(.charLiteral(65, range), .floatLiteral(1, range)) == nil)
        #expect(eval(.boolLiteral(true, range), .doubleLiteral(1, range), compare: true) == nil)
    }

    @Test func testRawScalarLiteralFoldRequiresRawScalarStorage() throws {
        let sources = [
            """
            package negzero
            val anyDouble: Any = -0.0
            val anyInt: Any = 5
            val nullableDouble: Double? = -0.0
            val nullableLong: Long? = 5L
            val nullableFloat: Float? = -0.0f
            val nullableULong: ULong? = 5uL
            val nullableInt: Int? = 5
            val plainDouble: Double = -0.0
            val plainLong: Long = 5L
            val anyString: Any = "hi"
            private const val fileLocalConstant = 13
            class Outer {
                val outerMember = 21
                class NestedClass { val nestedClassMember = 22 }
                object NestedObject { const val nestedObjectMember = 23 }
            }
            object Root {
                const val objectMember = 24
                class InnerClass { val innerClassMember = 25 }
                object InnerObject { const val innerObjectMember = 26; var mutableMember = 27 }
            }
            """,
            """
            package negzero
            private val fileLocalConstant = 37
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: try #require(ctx.ast),
            sema: sema,
            interner: ctx.interner,
            sourceByFileID: [:]
        )
        func propertySymbol(_ name: String) throws -> SymbolID {
            try #require(sema.symbols.lookupByShortName(ctx.interner.intern(name)).first {
                sema.symbols.symbol($0)?.kind == .property
            })
        }
        #expect(mapping[try propertySymbol("anyDouble")] == nil)
        #expect(mapping[try propertySymbol("anyInt")] == nil)
        #expect(mapping[try propertySymbol("nullableDouble")] == nil)
        #expect(mapping[try propertySymbol("nullableLong")] == nil)
        #expect(mapping[try propertySymbol("nullableFloat")] == nil)
        #expect(mapping[try propertySymbol("nullableULong")] == nil)
        #expect(mapping[try propertySymbol("nullableInt")] == .intLiteral(5))
        #expect(mapping[try propertySymbol("plainDouble")] == .doubleLiteral(-0.0))
        #expect(mapping[try propertySymbol("plainLong")] == .longLiteral(5))
        #expect(mapping[try propertySymbol("anyString")] == .stringLiteral(ctx.interner.intern("hi")))
        for (name, value) in [("outerMember", 21), ("nestedClassMember", 22), ("nestedObjectMember", 23),
                              ("objectMember", 24), ("innerClassMember", 25), ("innerObjectMember", 26)] {
            #expect(mapping[try propertySymbol(name)] == .intLiteral(Int64(value)))
        }
        #expect(mapping[try propertySymbol("mutableMember")] == nil)
        let fileLocals = sema.symbols.lookupByShortName(ctx.interner.intern("fileLocalConstant"))
            .filter { sema.symbols.symbol($0)?.kind == .property }
        #expect(fileLocals.count == 2)
        let fileValues = fileLocals.compactMap { mapping[$0] }
        #expect(fileValues.contains(.intLiteral(13)))
        #expect(fileValues.contains(.intLiteral(37)))
    }

    @Test func testNonLiteralInitializerNotCollected() throws {
        let ctx = try sharedNegCtx()
        guard let ast = ctx.ast, let sema = ctx.sema else {
            Issue.record("AST/Sema module not available")
            return
        }
        let sourceByFileID = buildSourceByFileID(ctx: ctx)
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast, sema: sema, interner: ctx.interner, sourceByFileID: sourceByFileID
        )
        let hasIntLiteral42 = mapping.values.contains { if case .intLiteral(42) = $0 { return true }; return false }
        #expect(!hasIntLiteral42, "Function call result should not be collected as constant")
    }

    @Test func testCustomGetterFoldsItsLiteralBodyInsteadOfItsInitializer() throws {
        let ctx = try semaContext(from: [
            """
            val answer: Int = 42
                get() = 7
            """
        ], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputFile = try #require(ast.sortedFiles.first { ctx.sourceManager.origin(of: $0.fileID) == .user })
        let declID = try #require(inputFile.topLevelDecls.first)
        let propertySymbol = try #require(sema.bindings.declSymbols[declID])
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            sourceByFileID: buildSourceByFileID(ctx: ctx)
        )

        #expect(mapping[propertySymbol] == .intLiteral(7))
    }

    @Test func testCustomGetterWithNonLiteralBodyIsNotFoldedToInitializer() throws {
        let ctx = try semaContext(from: [
            """
            val answer: Int = 42
                get() = compute()
            fun compute() = 7
            """
        ], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputFile = try #require(ast.sortedFiles.first { ctx.sourceManager.origin(of: $0.fileID) == .user })
        let declID = try #require(inputFile.topLevelDecls.first)
        let propertySymbol = try #require(sema.bindings.declSymbols[declID])
        let mapping = collector.collectPropertyConstantInitializers(
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            sourceByFileID: buildSourceByFileID(ctx: ctx)
        )

        #expect(mapping[propertySymbol] == nil)
    }
}
#endif

extension ConstantCollectorTests {
    @Test
    func kirReadsOfFoldedFloatingPointPropertiesUseIEEE754() throws {
        let ctx = try kirContext(from: """
        val zeroEquality = -0.0f == 0.0f
        val zeroOrder = -0.0 < 0.0
        val nanInequality = (0.0f / 0.0f) != (0.0f / 0.0f)
        val nanOrder = (0.0 / 0.0) >= (0.0 / 0.0)
        val infinityOrder = (-1.0f / 0.0f) < -1.0f

        fun readZeroEquality() = zeroEquality
        fun readZeroOrder() = zeroOrder
        fun readNaNInequality() = nanInequality
        fun readNaNOrder() = nanOrder
        fun readInfinityOrder() = infinityOrder
        """, includeStdlib: false)
        let kir = try #require(ctx.kir)
        for (name, expected) in [
            ("readZeroEquality", true),
            ("readZeroOrder", false),
            ("readNaNInequality", true),
            ("readNaNOrder", false),
            ("readInfinityOrder", true),
        ] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            let result = try #require(body.compactMap { instruction -> KIRExprID? in
                guard case let .returnValue(value) = instruction else { return nil }
                return value
            }.first)
            #expect(kir.arena.expr(result) == .boolLiteral(expected), "Incorrect folded return value for \(name)")
        }
    }
}
