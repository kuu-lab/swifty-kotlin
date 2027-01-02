#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct NumericModMemberCallTests {

    @Test
    func bareSignedModUsesTheDivisorWidthInDirectNamedAndSafeCalls() throws {
        let widths = ["Byte", "Short", "Int", "Long"]
        let functions = widths.flatMap { receiver in
            widths.flatMap { divisor in
                [
                    "fun direct\(receiver)\(divisor)(x: \(receiver), y: \(divisor)): \(divisor) = x.mod(y)",
                    "fun named\(receiver)\(divisor)(x: \(receiver), y: \(divisor)): \(divisor) = x.mod(other=y)",
                    "fun safe\(receiver)\(divisor)(x: \(receiver)?, y: \(divisor)): \(divisor)? = x?.mod(y)",
                ]
            }
        }
        let ctx = makeContextFromSource((functions + [
            "fun floor(x: Long, y: Byte): Long = x.floorDiv(y)",
            "fun unsigned(x: UInt, y: UByte): UByte = x.mod(y)",
            "fun floating(x: Float, y: Double): Double = x.mod(y)",
        ]).joined(separator: "\n"), includeStdlib: false)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let typeByWidth = [
            "Byte": sema.types.byteType, "Short": sema.types.shortType,
            "Int": sema.types.intType, "Long": sema.types.longType,
        ]
        var observed = 0
        for decl in kir.arena.declarations {
            guard case let .function(fn) = decl else { continue }
            let name = ctx.interner.resolve(fn.name)
            guard let prefix = ["direct", "named", "safe"].first(where: { name.hasPrefix($0) }),
                  let width = widths.first(where: { name.hasSuffix($0) }),
                  let type = typeByWidth[width] else { continue }
            observed += 1
            #expect(fn.returnType == (prefix == "safe" ? sema.types.makeNullable(type) : type))
        }
        #expect(observed == 48)
        #expect(KIRVerifier.verify(module: kir, symbols: sema.symbols, interner: ctx.interner).isEmpty)
    }

    @Test
    func bareSignedModStillRejectsMixedSignedness() throws {
        _ = try semaContext(from: """
        fun signed(x: Int, y: UInt) = x.mod(y)
        fun unsigned(x: UInt, y: Int) = x.mod(y)
        fun safe(x: Long?, y: ULong) = x?.mod(y)
        fun safeUnsigned(x: ULong?, y: Long) = x?.mod(y)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            // testNumericModMemberCallsInferKotlinReturnMatrix
            """
            package sample0

                    fun sample(b: Byte, s: Short, i: Int, l: Long, ub: UByte, us: UShort, ui: UInt, ul: ULong, f: Float, d: Double) {
                        l.mod(i)
                        i.mod(l)
                        b.mod(s)
                        i.mod(b)
                        ul.mod(ub)
                        ui.mod(us)
                        ub.mod(ul)
                        f.mod(1.5f)
                        f.mod(d)
                        d.mod(f)
                    }

            """,
            // testNumericModRejectsMixedSignedness
            """
            package sample1

                    fun sample(i: Int, l: Long, ui: UInt, ul: ULong) {
                        i.mod(ui)
                        ui.mod(i)
                        l.mod(ul)
                        ul.mod(l)
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            let ast = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            let interner = ctx.interner

            // === testNumericModMemberCallsInferKotlinReturnMatrix ===

            do {

                let sample0Path = paths[0]

                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                #expect(!sample0Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample0Diagnostics)")

                let modCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                    let exprID = ExprID(rawValue: Int32(index))
                    guard let expr = ast.arena.expr(exprID),
                          case let .memberCall(_, callee, _, _, range) = expr,
                          ctx.sourceManager.path(of: range.start.file) == sample0Path,
                          callee == interner.intern("mod")
                    else {
                        return nil
                    }
                    return exprID
                }

                #expect(modCalls.count == 10, "Expected all mod calls to be present")
                let expectedTypes: [TypeID] = [
                    sema.types.intType,
                    sema.types.longType,
                    sema.types.shortType,
                    sema.types.byteType,
                    sema.types.ubyteType,
                    sema.types.ushortType,
                    sema.types.ulongType,
                    sema.types.floatType,
                    sema.types.doubleType,
                    sema.types.doubleType,
                ]

                for (exprID, expectedType) in zip(modCalls, expectedTypes) {
                    #expect(sema.bindings.exprTypes[exprID] == expectedType)
                }
                for exprID in modCalls.prefix(7) {
                    let callee = try #require(sema.bindings.callBinding(for: exprID)?.chosenCallee)
                    let symbol = try #require(sema.symbols.symbol(callee))
                    #expect(symbol.fqName.map(interner.resolve) == ["kotlin", "mod"])
                    #expect(sema.symbols.isSourceBackedSymbol(callee))
                }

            }

            // === testNumericModRejectsMixedSignedness ===

            do {

                let sample1Path = paths[1]

                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                let errors = sample1Diagnostics.filter { $0.severity == .error }
                #expect(errors.count >= 4, "Expected mixed signedness mod calls to be rejected, got: \(sample1Diagnostics)")

            }

        }
    }

}

@Suite
struct IntegerFloorDivMemberCallTests {

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            // testSignedAndUnsignedFloorDivMemberCallsInferExpectedTypes
            """
            package sample0

                    fun sample(b: Byte, s: Short, i: Int, l: Long, ub: UByte, us: UShort, ui: UInt, ul: ULong) {
                        val byteShort: Int = b.floorDiv(s)
                        val intLong: Long = i.floorDiv(l)
                        val longByte: Long = l.floorDiv(b)
                        val ubyteUshort: UInt = ub.floorDiv(us)
                        val uintUbyte: UInt = ui.floorDiv(ub)
                        val ulongUInt: ULong = ul.floorDiv(ui)
                        val uintULong: ULong = ui.floorDiv(ul)
                    }

            """,
            // testFloorDivRejectsFloatingAndMixedSignednessReceivers
            """
            package sample1

                    fun sample(i: Int, ui: UInt, d: Double) {
                        i.floorDiv(ui)
                        ui.floorDiv(i)
                        d.floorDiv(2.0)
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            let ast = try #require(ctx.ast)

            let sema = try #require(ctx.sema)
            let floorDivName = ctx.interner.intern("floorDiv")

            // === testSignedAndUnsignedFloorDivMemberCallsInferExpectedTypes ===

            do {

                let sample0Path = paths[0]

                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                #expect(sample0Diagnostics.isEmpty, "Expected floorDiv overload matrix to type-check cleanly")
                let flooringCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                    let id = ExprID(rawValue: Int32(index))
                    guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                          ctx.sourceManager.path(of: range.start.file) == sample0Path,
                          name == floorDivName
                    else { return nil }
                    return id
                }
                #expect(flooringCalls.count == 7)
                for id in flooringCalls {
                    let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                    let symbol = try #require(sema.symbols.symbol(callee))
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "floorDiv"])
                    #expect(sema.symbols.isSourceBackedSymbol(callee))
                }

            }

            // === testFloorDivRejectsFloatingAndMixedSignednessReceivers ===

            do {

                let sample1Path = paths[1]

                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                #expect(
                    sample1Diagnostics.count >= 3,
                    "Expected floorDiv to reject mixed signedness and floating receivers"
                )

            }

        }
    }

}

@Suite
struct IntegerLiteralRangeTests {
    private func buildFrontend(_ source: String) throws -> (CompilationContext, ASTModule, FileID) {
        var result: (CompilationContext, ASTModule, FileID)?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runFrontend(ctx)
            result = (ctx, try #require(ctx.ast), try #require(ctx.sourceManager.fileIDs().first))
        }
        return try #require(result)
    }

    private func localInitializers(
        in ast: ASTModule,
        fileID: FileID,
        interner: StringInterner
    ) -> [String: ExprID] {
        Dictionary(uniqueKeysWithValues: ast.arena.exprs.enumerated().compactMap { (index, expr) -> (String, ExprID)? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, initializer?, _, _, _) = expr,
                  ast.arena.exprRange(exprID)?.start.file == fileID
            else {
                return nil
            }
            return (interner.resolve(name), initializer)
        })
    }

    @Test
    func unsuffixedLiteralsWidenAtInt32Boundary() throws {
        let source = """
        fun probe() {
            val decimal = 4294967296
            val hexadecimal = 0x80000000
            val unsigned = 4294967296u
            val small = 2147483647
        }
        """
        let (ctx, ast, fileID) = try buildFrontend(source)
        let initializers = localInitializers(in: ast, fileID: fileID, interner: ctx.interner)

        guard let decimal = initializers["decimal"],
              let hexadecimal = initializers["hexadecimal"],
              let unsigned = initializers["unsigned"],
              let small = initializers["small"]
        else {
            Issue.record("Expected all integer literal local declarations in the user source")
            return
        }

        guard case .longLiteral(4294967296, _) = ast.arena.expr(decimal) else {
            Issue.record("4294967296 must be represented as a Long literal in the AST")
            return
        }
        guard case .longLiteral(2147483648, _) = ast.arena.expr(hexadecimal) else {
            Issue.record("0x80000000 must be represented as a Long literal in the AST")
            return
        }
        guard case .ulongLiteral(4294967296, _) = ast.arena.expr(unsigned) else {
            Issue.record("4294967296u must be represented as a ULong literal in the AST")
            return
        }
        guard case .intLiteral(2147483647, _) = ast.arena.expr(small) else {
            Issue.record("2147483647 must remain an Int literal in the AST")
            return
        }

        try SemaPhase().run(ctx)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.exprType(for: decimal) == sema.types.longType)
        #expect(sema.bindings.exprType(for: hexadecimal) == sema.types.longType)
        #expect(sema.bindings.exprType(for: unsigned) == sema.types.ulongType)
        #expect(sema.bindings.exprType(for: small) == sema.types.intType)
    }

    @Test
    func smallUnsignedRangeFallbackPromotesToUInt() throws {
        let source = """
        fun iterateSmallUnsignedRanges(
            byteLower: UByte,
            byteUpper: UByte,
            shortLower: UShort,
            shortUpper: UShort
        ) {
            for (byteValue in byteLower..byteUpper) {
                val promotedByte: UInt = byteValue
            }
            for (shortValue in shortLower..shortUpper) {
                val promotedShort: UInt = shortValue
            }
        }
        """
        let (ctx, ast, fileID) = try buildFrontend(source)

        try SemaPhase().run(ctx)

        let sema = try #require(ctx.sema)
        let rangeExprIDs = ast.arena.exprs.enumerated().compactMap { (index, expr) -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .binary(op, _, _, _) = expr,
                  op == .rangeTo,
                  ast.arena.exprRange(exprID)?.start.file == fileID
            else {
                return nil
            }
            return exprID
        }
        let loopIDsByName = Dictionary(uniqueKeysWithValues: ast.arena.exprs.enumerated().compactMap { (index, expr) -> (String, ExprID)? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .forExpr(loopVariable?, _, _, _, _) = expr,
                  ast.arena.exprRange(exprID)?.start.file == fileID
            else {
                return nil
            }
            return (ctx.interner.resolve(loopVariable), exprID)
        })

        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error },
                "Small unsigned ranges must allow UInt-valued loop elements: \(ctx.diagnostics.diagnostics)")
        #expect(rangeExprIDs.count == 2)
        for rangeExpr in rangeExprIDs {
            let rangeType = try #require(sema.bindings.exprType(for: rangeExpr))
            guard case let .classType(rangeClass) = sema.types.kind(of: rangeType) else {
                Issue.record("Expected a nominal range type")
                continue
            }
            #expect(sema.symbols.symbol(rangeClass.classSymbol)?.fqName
                == ["kotlin", "ranges", "UIntRange"].map(ctx.interner.intern))
            #expect(sema.bindings.isUIntRangeExpr(rangeExpr))
        }
        for loopVariable in ["byteValue", "shortValue"] {
            let forExpr = try #require(loopIDsByName[loopVariable])
            let loopVariableSymbol = try #require(sema.bindings.identifierSymbol(for: forExpr))
            #expect(sema.symbols.propertyType(for: loopVariableSymbol) == sema.types.uintType)
        }
    }

    @Test
    func signedLiteralsBeyondInt64DoNotWrapToNegativeValues() throws {
        let source = """
        val hexadecimal = 0xFFFFFFFFFFFFFFFF
        val decimal = 9223372036854775808
        val suffixed = 9223372036854775808L
        """
        let (ctx, _, _) = try buildFrontend(source)
        let overflowDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-LEX-0002")
        #expect(overflowDiagnostics.count == 3, "Expected one overflow diagnostic per out-of-range literal, got: \(overflowDiagnostics)")
    }

    @Test
    func minimumIntLiteralsRemainValidAcrossRadices() throws {
        let source = """
        fun probe() {
            val decimal: Int = -2147483648
            val hexadecimal: Int = -0x80000000
            val binary: Int = -0b10000000000000000000000000000000
        }
        """
        let (ctx, ast, fileID) = try buildFrontend(source)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error })

        let initializers = localInitializers(in: ast, fileID: fileID, interner: ctx.interner)
        for name in ["decimal", "hexadecimal", "binary"] {
            let initializer = try #require(initializers[name])
            guard case .intLiteral(Int64(Int32.min), _) = ast.arena.expr(initializer) else {
                Issue.record("Expected \(name) to fold to Int.MIN_VALUE")
                continue
            }
        }

        try SemaPhase().run(ctx)
        let sema = try #require(ctx.sema)
        for name in ["decimal", "hexadecimal", "binary"] {
            let initializer = try #require(initializers[name])
            #expect(sema.bindings.exprType(for: initializer) == sema.types.intType)
        }
    }

    @Test
    func integerConstantBinaryExpressionAdaptsToExpectedLong() throws {
        let source = """
        fun value(): Long = 2147483647 + 1
        fun probe() {
            val a: Long = 2147483647 + 1
            val b: Long = 1 + 2
            val c: Long = (10 - 3) * 2
            val d: Long = 10 / 2
            val e: Long = 10 % 3
        }
        """
        let (ctx, _, _) = try buildFrontend(source)
        try SemaPhase().run(ctx)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.severity == .error },
                "Expected all integer constant binary expressions to typecheck as Long: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nonConstantIntegerBinaryExpressionRejectedForExpectedLong() throws {
        let source = """
        fun probe() {
            val x = 1
            val a: Long = x + 1
        }
        """
        let (ctx, _, _) = try buildFrontend(source)
        try SemaPhase().run(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0468" },
                "Expected non-constant Int expression to be rejected with KSWIFTK-TYPE-0001")
    }

    @Test
    func intConstantExpressionsWidenToLongArgumentsAndInitializers() throws {
        let source = """
        class Box(val a: Long)
        fun take(x: Long) = x
        fun probe(n: Int) {
            Box(1 shl 31)
            take(1 shl 16)
            take(2 * 3 + 1)
            take(-(1 shl 3))
            take(-(1 shl 31))
            take(7 and 3 xor 1)
            val x: Long = 1 shl 31
        }
        """
        let (ctx, ast, fileID) = try buildFrontend(source)
        try SemaPhase().run(ctx)
        let sema = try #require(ctx.sema)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Int literal-only constant expressions must coerce to Long: \(errors)")

        // kotlinc evaluates the expression with Int semantics, then widens it.
        let expected: [Int64] = [-2147483648, 65536, 7, -8, -2147483648, 2, -2147483648]
        let widened = ast.arena.exprs.enumerated().compactMap { (index, expr) -> Int64? in
            let exprID = ExprID(rawValue: Int32(index))
            switch expr {
            case .binary, .memberCall, .unaryExpr:
                guard ast.arena.exprRange(exprID)?.start.file == fileID,
                      sema.bindings.exprType(for: exprID) == sema.types.longType,
                      case let .longLiteral(value)? = sema.bindings.constExprValue(for: exprID)
                else { return nil }
                return value
            default:
                return nil
            }
        }
        #expect(widened.sorted() == expected.sorted(), "Widened constant values: \(widened)")
    }

    @Test
    func nonLiteralIntConstantExpressionStillRejectedForLongArgument() throws {
        let source = """
        fun take(x: Long) = x
        fun probe(n: Int) {
            take(n shl 2)
            take(Int.MAX_VALUE + 1)
        }
        """
        let (ctx, _, _) = try buildFrontend(source)
        try SemaPhase().run(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0473" },
                "Non-literal Int expressions must not be widened to Long: \(errors)")
    }
}

@Suite
struct BootstrapFlooringArgumentLabelTests {
    @Test
    func bareFlooringAcceptsTheDeclaredLabelAndPositionalOperands() throws {
        let ctx = makeContextFromSource("""
        fun floor(x: Int): Int = x.floorDiv(other=3)
        fun mod(x: Int): Int = x.mod(other=3)
        fun safeFloor(x: Long?): Long? = x?.floorDiv(other=3)
        fun safeMod(x: Long?): Int? = x?.mod(other=3)
        fun positional(x: Long): Long = x.floorDiv(3)
        fun unsigned(x: UInt): UInt = x.floorDiv(other=3u)
        fun unsignedMod(x: UInt): UInt = x.mod(other=3u)
        fun floating(x: Double): Double = x.mod(other=3.0)
        """, includeStdlib: false)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        #expect(KIRVerifier.verify(module: kir, symbols: sema.symbols, interner: ctx.interner).isEmpty)
    }

    @Test
    func bareFlooringRejectsUnknownLabelsBeforeLowering() throws {
        _ = try semaContext(from: """
        fun floor(x: Int) = x.floorDiv(wrong=3)
        fun mod(x: Int) = x.mod(wrong=3)
        fun safeFloor(x: Long?) = x?.floorDiv(wrong=3)
        fun safeMod(x: Long?) = x?.mod(wrong=3)
        fun unsigned(x: UInt) = x.floorDiv(wrong=3u)
        fun unsignedMod(x: UInt) = x.mod(wrong=3u)
        fun floating(x: Double) = x.mod(wrong=3.0)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 7)], includeStdlib: false)
    }

    @Test
    func userAlternateLabelsStillSelectOrdinaryDeclarations() throws {
        let ctx = try semaContext(from: """
        fun Int.mod(wrong:Int):String = "mod"
        fun Long.floorDiv(wrong:Int):String = "floor"
        fun user(x:Int):String=x.mod(wrong=3)
        fun safe(x:Long?):String?=x?.floorDiv(wrong=3)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _)?, let .safeMemberCall(_, name, _, _, _)?:
                guard ["mod", "floorDiv"].contains(ctx.interner.resolve(name)) else { continue }
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
                observed += 1
            default: continue
            }
        }
        #expect(observed == 2)
    }
    private func flooringSources(_ withSource: Bool) -> [String] {
        withSource ? [
            "kotlin/SignedIntegralFlooring.kt",
            "kotlin/UnsignedFlooring.kt",
            "kotlin/FloatingFlooring.kt",
        ] : []
    }

    @Test(arguments: [false, true])
    func nonGenericFlooringRejectsExplicitTypeArguments(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun floor(x: Int): Int = x.floorDiv<String>(3)
        fun safeFloor(x: Long?): Long? = x?.floorDiv<Long>(other = 3)
        fun mod(x: Int): Int = x.mod<Int>(3)
        fun safeMod(x: Long?): Int? = x?.mod<String>(other = 3)
        fun unsigned(x: UInt): UInt = x.floorDiv<Int>(3u)
        fun unsignedMod(x: UInt?): UInt? = x?.mod<String>(other = 3u)
        fun floating(x: Float): Double = x.mod<Int>(3.0)
        fun floatingSafe(x: Double?): Double? = x?.mod<String>(other = 3.0)
        """, expecting: [.error(withSource ? "KSWIFTK-SEMA-0002" : "KSWIFTK-SEMA-0024", count: 8)],
        bundledStdlibFiles: flooringSources(withSource))
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, range)?, let .safeMemberCall(_, name, _, _, range)?:
                guard ["mod", "floorDiv"].contains(ctx.interner.resolve(name)),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { continue }
                #expect(sema.bindings.callBinding(for: id) == nil)
                observed += 1
            default: continue
            }
        }
        #expect(observed == 8)
    }

    @Test(arguments: [false, true])
    func flooringTypeArgumentsPreserveOrdinaryGenericLexicalCalls(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun floor(x: Int): Int = x.floorDiv(other = 3)
        fun safeFloor(x: Long?): Long? = x?.floorDiv(3)
        fun mod(x: Int): Int = x.mod(other = 3)
        fun safeMod(x: Long?): Int? = x?.mod(3)
        fun unsigned(x: UInt): UInt = x.floorDiv(other = 3u)
        fun unsignedMod(x: UInt?): UInt? = x?.mod(3u)
        fun floating(x: Float): Double = x.mod(other = 3.0)
        fun floatingSafe(x: Double?): Double? = x?.mod(3.0)
        fun genericFloor(x: Int): String {
            fun <T> Int.floorDiv(other: Int): String = "generic-floor"
            return x.floorDiv<String>(other = 3)
        }
        fun genericSafeFloor(x: Long?): String? {
            fun <T> Long.floorDiv(other: Int): String = "generic-safe-floor"
            return x?.floorDiv<String>(other = 3)
        }
        fun genericMod(x: Int): String {
            fun <T> Int.mod(other: Int): String = "generic-mod"
            return x.mod<String>(other = 3)
        }
        fun genericSafeMod(x: Long?): String? {
            fun <T> Long.mod(other: Int): String = "generic-safe-mod"
            return x?.mod<String>(other = 3)
        }
        """, bundledStdlibFiles: flooringSources(withSource))
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var bootstrap = 0
        var declared = 0
        var lexical = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, range)?, let .safeMemberCall(_, name, _, _, range)?:
                guard ["mod", "floorDiv"].contains(ctx.interner.resolve(name)),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { continue }
                guard let binding = sema.bindings.callBinding(for: id) else {
                    bootstrap += 1
                    continue
                }
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                if symbol.flags.contains(.localFunction) {
                    #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                    lexical += 1
                } else {
                    #expect(symbol.fqName == ["kotlin", ctx.interner.resolve(name)].map(ctx.interner.intern))
                    #expect(binding.substitutedTypeArguments.isEmpty)
                    declared += 1
                }
            default: continue
            }
        }
        #expect(lexical == 4)
        #expect(declared == (withSource ? 8 : 0))
        #expect(bootstrap == (withSource ? 0 : 8))
    }

}
#endif
