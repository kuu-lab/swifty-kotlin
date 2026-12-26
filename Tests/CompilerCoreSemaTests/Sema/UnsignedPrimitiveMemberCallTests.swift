@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct UnsignedPrimitiveMemberCallTests {

    // KUU-3289: Keep explicit compareTo calls resolvable for inferred unsigned locals.
    @Test
    func testUIntAndULongCompareToMemberCallsResolve() throws {
        let source = """
        fun inferredUnsignedValues() {
            val uintLeft = 1u
            val uintRight = 2u
            val ulongLeft = 1uL
            val ulongRight = 2uL
            uintLeft.compareTo(uintRight)
            ulongLeft.compareTo(ulongRight)
        }

        fun typedUnsignedValues(uintLeft: UInt, uintRight: UInt, ulongLeft: ULong, ulongRight: ULong) {
            uintLeft.compareTo(uintRight)
            ulongLeft.compareTo(ulongRight)
        }
        """
        try withTemporaryFile(contents: source) { path in
            TestStdlibCache.shared.prepare()
            let ctx = makeCompilationContext(
                inputs: [path],
                emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
            )
            try runSema(ctx)
            let diagnostics = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            var checkedCalls = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                guard case let .memberCall(_, callee, _, args, range) = expr,
                      callee == ctx.interner.intern("compareTo"),
                      args.count == 1,
                      ctx.sourceManager.path(of: range.start.file) == path
                else { continue }
                let id = ExprID(rawValue: Int32(index))
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                #expect(sema.bindings.callBindings[id] != nil)
                checkedCalls += 1
            }
            #expect(checkedCalls == 4)
        }
    }

    @Test
    func testUnsignedUshrIsRejected() throws {
        let source = """
        fun rejected(ui: UInt, ul: ULong, ni: UInt?, nl: ULong?) {
            1u ushr 4
            1uL ushr 4
            0xFFFFFFFFu ushr 28
            ui ushr 1
            ul ushr 1
            ui.ushr(1)
            ul.ushr(1)
            ni?.ushr(1)
            nl?.ushr(1)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 9)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 9, "Expected every unsigned ushr call to fail: \(errors)")
        #expect(errors.allSatisfy { $0.message.contains("ushr") })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var checked = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            switch expr {
            case let .memberCall(_, callee, _, _, callRange),
                 let .safeMemberCall(_, callee, _, _, callRange):
                name = callee
                range = callRange
            default:
                continue
            }
            guard name == ctx.interner.intern(BinaryOp.ushr.kotlinFunctionName),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            #expect(sema.bindings.exprType(for: ExprID(rawValue: Int32(index))) == sema.types.errorType)
            checked += 1
        }
        #expect(checked == 9)
    }

    @Test
    func testUnsignedUshrExtensionsResolve() throws {
        let source = """
        infix fun UInt.ushr(bits: Int): Int = 42
        infix fun ULong.ushr(bits: Int): Int = 43
        fun sample(ui: UInt, ul: ULong, ni: UInt?, nl: ULong?) {
            ui ushr 1
            ul ushr 1
            ui.ushr(1)
            ul.ushr(1)
            ni?.ushr(1)
            nl?.ushr(1)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var checked = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            switch expr {
            case let .memberCall(_, callee, _, _, callRange),
                 let .safeMemberCall(_, callee, _, _, callRange):
                name = callee
                range = callRange
            default:
                continue
            }
            guard name == ctx.interner.intern(BinaryOp.ushr.kotlinFunctionName),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBindings[id])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == sema.types.intType)
            #expect(sema.types.makeNonNullable(try #require(sema.bindings.exprType(for: id))) == sema.types.intType)
            checked += 1
        }
        #expect(checked == 6)
    }

    @Test
    func testUnsignedUnarySignsRequireAnOperator() throws {
        let source = """
        fun rejected(ub: UByte, us: UShort, ui: UInt, ul: ULong,
                     nb: UByte?, ns: UShort?, ni: UInt?, nl: ULong?) {
            -1u
            -1uL
            -4294967296u
            -0xFFFFFFFFu
            -(1u)
            -1u.toUByte()
            -1u.toUShort()
            -ub
            -us
            -ui
            -ul
            -nb
            -ns
            -ni
            -nl
            +1u
            +1uL
            +ub
            +us
            +ui
            +ul
            val narrowByte: UByte = -1u
            val narrowShort: UShort = -1u
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let diagnostics = diagnosticsForPath(path, in: ctx)
            var checkedExpressions = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                guard case let .unaryExpr(_, operand, range) = expr,
                      ctx.sourceManager.path(of: range.start.file) == path
                else { continue }
                let id = ExprID(rawValue: Int32(index))
                #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
                // KUU-3756: a failed unary operator on a nullable receiver
                // reports SEMA-0026 (kotlinc UNSAFE_CALL) rather than the
                // generic no-viable-overload SEMA-0002.
                let operandIsNullable = sema.bindings.exprType(for: operand)
                    .map { sema.types.nullability(of: $0) == .nullable } ?? false
                let expectedCode = operandIsNullable ? "KSWIFTK-SEMA-0026" : "KSWIFTK-SEMA-0002"
                #expect(diagnostics.contains {
                    $0.code == expectedCode && $0.severity == .error && $0.primaryRange == range
                })
                checkedExpressions += 1
            }
            #expect(checkedExpressions == 23)
        }
    }

    @Test
    func testUnsignedUnaryExtensionOperatorsResolve() throws {
        let source = """
        operator fun UByte.unaryMinus(): Int = 1
        operator fun UShort.unaryMinus(): Int = 2
        operator fun UInt.unaryMinus(): Int = 3
        operator fun ULong.unaryMinus(): Int = 4
        operator fun UInt.unaryPlus(): Int = 5
        fun sample(ub: UByte, us: UShort, ui: UInt, ul: ULong) {
            -ub
            -us
            -ui
            -ul
            -1u
            -1uL
            +ui
            +1u
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var checkedExpressions = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .unaryExpr(op, _, _) = expr else { continue }
            let id = ExprID(rawValue: Int32(index))
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            let call = try #require(sema.bindings.callBindings[id])
            let symbol = try #require(sema.symbols.symbol(call.chosenCallee))
            #expect(ctx.interner.resolve(symbol.name) == op.kotlinFunctionName)
            checkedExpressions += 1
        }
        #expect(checkedExpressions == 8)
    }

    @Test
    func testUnsignedUnaryExtensionWithoutOperatorIsRejected() throws {
        let source = """
        fun UInt.unaryMinus(): Int = 1
        fun rejected() { -1u }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002" && $0.severity == .error
        })
    }

    @Test
    func testUnsignedArithmeticOperatorsMatchMemberCallPromotion() throws {
        let operands = ["ub", "us", "ui", "ul"]
        let operations = [("+", "plus"), ("-", "minus"), ("*", "times"), ("/", "div"), ("%", "rem")]
        var statements: [String] = []
        for lhs in operands {
            for rhs in operands {
                for (op, member) in operations {
                    statements.append("\(lhs) \(op) \(rhs)")
                    statements.append("\(lhs).\(member)(\(rhs))")
                }
            }
        }
        let source = """
        fun sample(ub: UByte, us: UShort, ui: UInt, ul: ULong) {
            \(statements.joined(separator: "\n"))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let diagnostics = diagnosticsForPath(path, in: ctx)
            #expect(!diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(diagnostics)")

            var checkedExpressions = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard let expr = ast.arena.expr(id),
                      let range = ast.arena.exprRange(id),
                      ctx.sourceManager.path(of: range.start.file) == path
                else { continue }
                let lhs: ExprID
                let rhs: ExprID
                switch expr {
                case let .binary(_, left, right, _):
                    lhs = left
                    rhs = right
                case let .memberCall(receiver, _, _, args, _) where args.count == 1:
                    lhs = receiver
                    rhs = args[0].expr
                default:
                    continue
                }
                let hasULong = sema.bindings.exprTypes[lhs] == sema.types.ulongType
                    || sema.bindings.exprTypes[rhs] == sema.types.ulongType
                let expectedType = hasULong ? sema.types.ulongType : sema.types.uintType
                #expect(sema.bindings.exprTypes[id] == expectedType, "Unsigned arithmetic must promote to UInt or ULong")
                checkedExpressions += 1
            }
            #expect(checkedExpressions == operands.count * operands.count * operations.count * 2)
        }
    }

    private func nominalRangeType(
        named name: String,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> TypeID {
        let fqName = ["kotlin", "ranges", name].map { interner.intern($0) }
        let symbol = try #require(
            sema.symbols.lookup(fqName: fqName),
            "Expected synthetic range type \(name)"
        )
        return sema.types.make(.classType(ClassType(
            classSymbol: symbol,
            args: [],
            nullability: .nonNull
        )))
    }
    // MARK: - Consolidated Sema tests

    @Test
    func testUnsignedPrimitiveMemberCallSema() throws {
        let sources: [String] = [
            // testUnsignedMemberCallsInferExpectedTypes
            """
            package sample0

                    fun sample(ub: UByte, us: UShort, ui: UInt, ul: ULong) {
                        ub.and(ub)
                        us.xor(us)
                        ui.shl(1)
                        ul.shr(1)
                    }

            """,
            // testUnsignedCoercionMemberCallsInferExpectedTypes
            """
            package sample1

                    fun sample(ub: UByte, us: UShort, ui: UInt, ul: ULong) {
                        ub.coerceAtLeast(1u)
                        us.coerceAtMost(2u)
                        ui.coerceIn(1u, 3u)
                        ui.coerceIn(1u..3u)
                        ul.coerceIn(1uL, 3uL)
                        ul.coerceIn(1uL..3uL)
                    }

            """,
            // testUnsignedCoercionMemberCallsAcceptRangeTypedParameters
            """
            package sample2

                    import kotlin.ranges.UIntRange
                    import kotlin.ranges.ULongRange

                    fun sample(ui: UInt, ul: ULong, ur: UIntRange, lr: ULongRange) {
                        ui.coerceIn(ur)
                        ul.coerceIn(lr)
                    }

            """,
            // testUnsignedCoercionMemberCallsRejectScalarRangeArguments
            """
            package sample3

                    fun sample(ui: UInt, ul: ULong) {
                        ui.coerceIn(5u)
                        ul.coerceIn(5uL)
                    }

            """,
            // testUnsignedSafeInvCallsCompile
            """
            package sample4

                    fun sample(ub: UByte?, us: UShort?) {
                        ub?.inv()
                        us?.inv()
                    }

            """,
            // testUnsignedMemberCallsRejectMixedWidths
            """
            package sample5

                    fun sample(ub: UByte, us: UShort) {
                        ub.and(us)
                    }

            """,
            // testUnsignedMemberCallsRejectNullableRhs
            """
            package sample6

                    fun sample(ub: UByte, rhs: UByte?) {
                        ub.and(rhs)
                    }

            """,
            // testUnsignedMemberCallsRejectShiftOnUByte
            """
            package sample7

                    fun sample(ub: UByte) {
                        ub.shl(1)
                    }

            """,
            // testUnsignedMemberCallsRejectShiftOnUShort
            """
            package sample8

                    fun sample(us: UShort) {
                        us.shr(1)
                    }

            """,
            // testUnsignedToCharIsUnresolved (KSP-1533): unsigned types don't
            // extend kotlin.Number and never declared toChar(), so this must
            // stay unresolved. Locks in the audit finding that kk_ulong_to_char
            // (and its UInt/UByte/UShort siblings) was dead lowering code.
            """
            package sample9

                    fun sample(ul: ULong) {
                        ul.toChar()
                    }

            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner

        // === testUnsignedMemberCallsInferExpectedTypes ===

        do {

            let sample0Path = ctx.inputPath()


            let expectedTypes: [String: TypeID] = [
                "and": sema.types.ubyteType,
                "xor": sema.types.ushortType,
                "shl": sema.types.uintType,
                "shr": sema.types.ulongType,
            ]

            for (memberName, expectedType) in expectedTypes {
                let callExpr = try #require(
                    firstExprID(in: ast, path: sample0Path, ctx: ctx) { _, expr in
                        guard case let .memberCall(_, callee, _, _, _) = expr else {
                            return false
                        }
                        return interner.resolve(callee) == memberName
                    },
                    "Expected a call expression for \(memberName)"
                )
                #expect(
                    sema.bindings.exprTypes[callExpr] == expectedType,
                    "\(memberName) should infer expected type"
                )
            }

        }

        // === testUnsignedCoercionMemberCallsInferExpectedTypes ===

        do {

            let sample1Path = ctx.inputPath(1)


            let checks: [(member: String, receiverType: TypeID, argumentCount: Int)] = [
                ("coerceAtLeast", sema.types.ubyteType, 1),
                ("coerceAtMost", sema.types.ushortType, 1),
                ("coerceIn", sema.types.uintType, 2),
                ("coerceIn", sema.types.uintType, 1),
                ("coerceIn", sema.types.ulongType, 2),
                ("coerceIn", sema.types.ulongType, 1),
            ]

            for check in checks {
                let callExpr = try #require(
                    firstExprID(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                        guard case let .memberCall(receiver, callee, _, args, _) = expr else {
                            return false
                        }
                        return interner.resolve(callee) == check.member
                            && args.count == check.argumentCount
                            && sema.bindings.exprTypes[receiver] == check.receiverType
                    },
                    "Expected a call expression for \(check.member)"
                )
                #expect(
                    sema.bindings.exprTypes[callExpr] == check.receiverType,
                    "\(check.member) should infer the unsigned receiver type"
                )
            }

        }

        // === testUnsignedCoercionMemberCallsAcceptRangeTypedParameters ===

        do {

            let sample2Path = ctx.inputPath(2)


            let uintRangeType = try nominalRangeType(named: "UIntRange", sema: sema, interner: interner)
            let ulongRangeType = try nominalRangeType(named: "ULongRange", sema: sema, interner: interner)

            let checks: [(receiverType: TypeID, argumentType: TypeID)] = [
                (sema.types.uintType, uintRangeType),
                (sema.types.ulongType, ulongRangeType),
            ]

            for check in checks {
                let callExpr = try #require(
                    firstExprID(in: ast, path: sample2Path, ctx: ctx) { _, expr in
                        guard case let .memberCall(receiver, callee, _, args, _) = expr else {
                            return false
                        }
                        return callee == KnownCompilerNames(interner: interner).coerceIn
                            && args.count == 1
                            && sema.bindings.exprTypes[receiver] == check.receiverType
                    },
                    "Expected a range-typed coerceIn call"
                )
                guard case let .memberCall(receiver, _, _, args, _) = ast.arena.expr(callExpr) else {
                    Issue.record("Expected member call expression")
                    continue
                }
                #expect(sema.bindings.exprTypes[receiver] == check.receiverType)
                #expect(sema.bindings.exprTypes[args[0].expr] == check.argumentType)
                #expect(sema.bindings.exprTypes[callExpr] == check.receiverType)
            }

        }

        // === testUnsignedCoercionMemberCallsRejectScalarRangeArguments ===

        do {



            // The bundled-source stdlib exposes a generic range overload.
            // Kotlin reports scalar arguments as argument type mismatches,
            // so these calls produce SEMA-0473 rather than a bound failure.
            let sample3Diagnostics = diagnosticsForPath(ctx.inputPath(3), in: ctx)
            assertDiagnosticCount("KSWIFTK-SEMA-0473", expected: 2, in: sample3Diagnostics)

        }

        // === testUnsignedSafeInvCallsCompile ===

        do {

            let sample4Path = ctx.inputPath(4)

            let sample4Diagnostics = diagnosticsForPath(sample4Path, in: ctx)

            #expect(sample4Diagnostics.isEmpty, "Expected unsigned safe inv calls to compile cleanly, got: \(sample4Diagnostics)")

        }

        // === testUnsignedMemberCallsRejectMixedWidths ===

        do {

            let sample0Path = ctx.inputPath(5)

            let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

            assertDiagnosticCount("KSWIFTK-SEMA-0473", expected: 1, in: sample0Diagnostics)

        }

        // === testUnsignedMemberCallsRejectNullableRhs ===

        do {

            let sample1Path = ctx.inputPath(6)

            let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

            assertDiagnosticCount("KSWIFTK-SEMA-0473", expected: 1, in: sample1Diagnostics)

        }

        // === testUnsignedMemberCallsRejectShiftOnUByte ===

        do {

            let sample2Path = ctx.inputPath(7)

            let sample2Diagnostics = diagnosticsForPath(sample2Path, in: ctx)

            assertHasDiagnostic("KSWIFTK-SEMA-0024", in: sample2Diagnostics)

        }

        // === testUnsignedMemberCallsRejectShiftOnUShort ===

        do {

            let sample3Path = ctx.inputPath(8)

            let sample3Diagnostics = diagnosticsForPath(sample3Path, in: ctx)

            assertHasDiagnostic("KSWIFTK-SEMA-0024", in: sample3Diagnostics)

        }

        // === testUnsignedToCharIsUnresolved (KSP-1533) ===

        do {

            let ulongToCharPath = ctx.inputPath(9)

            let ulongToCharDiagnostics = diagnosticsForPath(ulongToCharPath, in: ctx)

            assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ulongToCharDiagnostics)

        }
    }

    /// KUU-919: a bare conversion call such as `toShort()` inside an unsigned
    /// extension body resolves through the implicit `this` receiver. The
    /// conversion overloads resolve through ordinary native `kotlin.toX`
    /// extensions when supplied, retaining synthetic stubs for bare clients.
    @Test
    func testUnsignedConversionCallsResolveOnImplicitReceiver() throws {
        let source = """
            package sample_implicit

            fun UByte.toShortViaImplicit(): Short = toShort()
            fun UShort.toShortViaImplicit(): Short = toShort()
            fun UShort.toIntViaImplicit(): Int = toInt()
            fun UInt.toLongViaImplicit(): Long = toLong()
            fun ULong.toUIntViaImplicit(): UInt = toUInt()
            fun ULong.toShortViaImplicit(): Short = toShort()

            """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let diagnostics = diagnosticsForPath(path, in: ctx)
            #expect(
                diagnostics.isEmpty,
                "Expected implicit-receiver unsigned conversions to compile cleanly, got: \(diagnostics)"
            )
        }
    }

    @Test(arguments: [false, true])
    func implicitULongToUIntUsesBundledDeclarationWhenPresent(bundled: Bool) throws {
        let usage = "fun ULong.narrow(): UInt = toUInt()"
        try withTemporaryFile(contents: usage) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let bridgePath = "__bundled_native/UnsignedConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath] {
                    let declaration = try #require(sources.first { $0.path == name })
                    _ = ctx.sourceManager.addFile(
                        path: declaration.path,
                        contents: declaration.contents,
                        origin: .bundledStdlib
                    )
                }
            }

            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let id = try #require(firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
                if case .call = expr { return true }
                return false
            })
            let binding = try #require(sema.bindings.callBindings[id])
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: selected.id))
            #expect(signature.receiverType == sema.types.ulongType)
            #expect(signature.returnType == sema.types.uintType)
            #expect(selected.flags.contains(.synthetic) != bundled)
            let matchingOverloads = sema.symbols.lookupAll(fqName: selected.fqName).filter { id in
                guard let signature = sema.symbols.functionSignature(for: id) else { return false }
                return signature.receiverType == sema.types.ulongType && signature.parameterTypes.isEmpty
            }
            #expect(matchingOverloads == [selected.id])
            let declarationPath = selected.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
            #expect(declarationPath == (bundled ? bridgePath : nil))
            let owners = ["kotlin", "ULong"].map(ctx.interner.intern)
            #expect(sema.bundledIndex.contains(owner: owners, name: ctx.interner.intern("toUInt"), arity: 0) == bundled)
        }
    }
}
