#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NothingTypeFlowTests {

    // MARK: - Consolidated Sema tests

    @Test
    func testNothingTypeFlowSema() throws {
        let sources: [String] = [
            // testControlFlowTerminalsBindNothingType
            """
            package sample0

                    class E : RuntimeException()

                    fun f(flag: Boolean): Int {
                        var x = 0
                        while (x < 5) {
                            x = x + 1
                            if (x == 2) continue
                            if (x == 4) break
                        }
                        if (flag) return x
                        throw E()
                    }

            """,
            // testNothingParticipatesAsBottomInIfWhenTryLUB
            """
            package sample1

                    class E : RuntimeException()

                    fun ifCase(flag: Boolean): Int {
                        val x: Int = if (flag) 1 else throw E()
                        return x
                    }

                    fun whenCase(flag: Boolean): Int = when (flag) {
                        true -> 1
                        false -> throw E()
                    }

                    fun tryCase(flag: Boolean): Int = try {
                        if (flag) 1 else throw E()
                    } catch (e: E) {
                        2
                    }

            """,
            // testNullLiteralUsesNullableNothingAndLubWithIntBecomesNullableInt
            """
            package sample2

                    fun f(): Int? {
                        val x = null
                        return x
                    }

            """,
            // testUnreachableAfterNothingEmitsDiagnostic
            """
            package sample3

                    class E : RuntimeException()

                    fun f(): Int {
                        throw E()
                        return 1
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            let ast = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            // === testControlFlowTerminalsBindNothingType ===

            do {

                let sample0Path = paths[0]


                let returnExprs = allExprIDs(in: ast, path: sample0Path, ctx: ctx) { _, expr in
                    if case .returnExpr = expr { return true }
                    return false
                }
                let breakExprs = allExprIDs(in: ast, path: sample0Path, ctx: ctx) { _, expr in
                    if case .breakExpr = expr { return true }
                    return false
                }
                let continueExprs = allExprIDs(in: ast, path: sample0Path, ctx: ctx) { _, expr in
                    if case .continueExpr = expr { return true }
                    return false
                }
                let throwExprs = allExprIDs(in: ast, path: sample0Path, ctx: ctx) { _, expr in
                    if case .throwExpr = expr { return true }
                    return false
                }

                #expect(!returnExprs.isEmpty)
                #expect(!breakExprs.isEmpty)
                #expect(!continueExprs.isEmpty)
                #expect(!throwExprs.isEmpty)

                for exprID in returnExprs + breakExprs + continueExprs + throwExprs {
                    #expect(
                        sema.bindings.exprType(for: exprID) == sema.types.nothingType,
                        "Expected terminal control-flow expression to be typed as Nothing."
                    )
                }

            }

            // === testNothingParticipatesAsBottomInIfWhenTryLUB ===

            do {

                let sample1Path = paths[1]

                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                let allIfExprIDs = allExprIDs(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                    guard case .ifExpr = expr else { return false }
                    return true
                }
                let ifExprIDs = allIfExprIDs.filter {
                    sema.bindings.exprType(for: $0) == sema.types.intType
                }
                let whenExprIDs = allExprIDs(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                    guard case .whenExpr = expr else { return false }
                    return true
                }
                let tryExprIDs = allExprIDs(in: ast, path: sample1Path, ctx: ctx) { _, expr in
                    guard case .tryExpr = expr else { return false }
                    return true
                }

                // 2 user if-expressions (ifCase + tryCase), both merged to Int via
                // Nothing-as-bottom LUB.
                #expect(ifExprIDs.count == 2, "Expected 2 user if-expressions typed as Int via Nothing-as-bottom LUB")
                #expect(!whenExprIDs.isEmpty)
                #expect(!tryExprIDs.isEmpty)

                for exprID in ifExprIDs + whenExprIDs + tryExprIDs {
                    #expect(
                        sema.bindings.exprType(for: exprID) == sema.types.intType,
                        "Expected control-flow merge with Nothing branch to infer Int."
                    )
                }

                #expect(!sample1Diagnostics.contains { $0.severity == .error }, "Unexpected diagnostics: \(sample1Diagnostics.map { "\($0.code): \($0.message)" })")

            }

            // === testNullLiteralUsesNullableNothingAndLubWithIntBecomesNullableInt ===

            do {

                let sample2Path = paths[2]

                let sample2Diagnostics = diagnosticsForPath(sample2Path, in: ctx)

                let nullExprID = try #require(firstExprID(in: ast, path: sample2Path, ctx: ctx) { _, expr in
                    guard case .nullLiteral = expr else { return false }
                    return true
                })
                #expect(sema.bindings.exprType(for: nullExprID) == sema.types.nullableNothingType)

                let nullableInt = sema.types.makeNullable(sema.types.intType)
                #expect(
                    sema.types.lub([sema.types.intType, sema.types.nullableNothingType]) == nullableInt
                )
                #expect(!sample2Diagnostics.contains { $0.severity == .error })

            }

            // === testUnreachableAfterNothingEmitsDiagnostic ===

            do {

                let sample3Path = paths[3]

                let sample3Diagnostics = diagnosticsForPath(sample3Path, in: ctx)

                assertHasDiagnostic("KSWIFTK-SEMA-0096", in: sample3Diagnostics)

            }

        }
    }

}

@Suite
struct NothingOperandPrimitiveMemberCallTests {

    // KUU-4015: a non-null `Nothing` operand makes every primitive overload
    // applicable; kotlinc then selects the most specific via its numeric
    // widening priority (Int > Short > Byte, UInt > UShort > UByte,
    // Double > Float, with Long/ULong and Char incomparable to the rest).

    @Test
    func nothingOperandResolvesUniquePrimitiveOverloads() throws {
        let ctx = try semaContext(from: """
        fun sample(
            b: Byte, s: Short, i: Int, l: Long,
            f: Float, d: Double, c: Char,
            ub: UByte, us: UShort, ui: UInt, ul: ULong
        ) {
            // mod: signed receivers pick the Int-parameter overload (Int result);
            // unsigned receivers pick the UInt-parameter overload (UInt result);
            // floating receivers pick the Double-parameter overload (Double result).
            val m1: Int = i.mod(TODO())
            val m2: Int = l.mod(TODO())
            val m3: Int = b.mod(TODO())
            val m4: Int = s.mod(TODO())
            val m5: UInt = ui.mod(TODO())
            val m6: UInt = ul.mod(TODO())
            val m7: UInt = ub.mod(TODO())
            val m8: UInt = us.mod(TODO())
            val m9: Double = f.mod(TODO())
            val m10: Double = d.mod(TODO())

            // floorDiv follows the same parameter winner; only the
            // Long/ULong receivers widen the result to Long/ULong.
            val fd1: Int = i.floorDiv(TODO())
            val fd2: Long = l.floorDiv(TODO())
            val fd3: Int = b.floorDiv(TODO())
            val fd4: Int = s.floorDiv(TODO())
            val fd5: UInt = ui.floorDiv(TODO())
            val fd6: ULong = ul.floorDiv(TODO())
            val fd7: UInt = ub.floorDiv(TODO())
            val fd8: UInt = us.floorDiv(TODO())

            // Char.plus(Int) is the only member overload, so it wins over the
            // Char.plus(String) extension.
            val p1: Char = c.plus(TODO())

            // Bitwise ops take the receiver-typed operand (or Int bitCount for
            // shifts) and return the receiver type.
            val a1: Int = i.and(TODO())
            val a2: Int = i.or(TODO())
            val a3: Int = i.xor(TODO())
            val a4: Long = l.and(TODO())
            val a5: UInt = ui.and(TODO())
            val a6: ULong = ul.xor(TODO())
            val a7: UByte = ub.and(TODO())
            val a8: UShort = us.or(TODO())
            val sh1: Int = i.shl(TODO())
            val sh2: Long = l.shr(TODO())
            val sh3: UInt = ui.shl(TODO())
            val sh4: ULong = ul.shr(TODO())
            val ush1: Int = i.ushr(TODO())
            val ush2: Long = l.ushr(TODO())
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")
    }

    @Test
    func nothingOperandKeepsAmbiguousPrimitiveCallsRejected() throws {
        let ctx = try semaContext(from: """
        fun reject(
            b: Byte, s: Short, i: Int, l: Long,
            f: Float, d: Double, c: Char
        ) {
            i.plus(TODO())
            l.minus(TODO())
            b.times(TODO())
            s.div(TODO())
            i.rem(TODO())
            f.plus(TODO())
            f.minus(TODO())
            f.times(TODO())
            f.div(TODO())
            f.rem(TODO())
            d.plus(TODO())
            d.minus(TODO())
            c.minus(TODO())
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.count >= 13,
            "Expected ambiguous primitive calls with Nothing operands to be rejected, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

    @Test
    func nullableNothingOperandStillRejected() throws {
        let ctx = try semaContext(from: """
        fun reject(i: Int, ui: UInt) {
            i.mod(null)
            ui.plus(null)
            i.floorDiv(null)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.count >= 3,
            "Expected nullable Nothing operands to stay rejected, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

    // KUU-4351: operator syntax follows the same most-specific rules as the
    // member-call path — the unsigned receivers and Char's plus/compareTo
    // have a unique winner for a Nothing operand.

    @Test
    func nothingOperandResolvesUniqueOperatorOverloads() throws {
        let ctx = try semaContext(from: """
        fun n(): Nothing = TODO()
        fun sample(c: Char, ub: UByte, us: UShort, ui: UInt, ul: ULong, s: String) {
            val p1: Char = c + n()
            val p2: UInt = ub + n()
            val p3: UInt = us + n()
            val p4: UInt = ui + n()
            val p5: ULong = ul + n()
            val p6: UInt = ui - n()
            val p7: ULong = ul * n()
            val p8: String = s + n()
            val c1: Boolean = c < n()
            val c2: Boolean = c >= n()
            val c3: Boolean = ui < n()
            val c4: Boolean = ul <= n()
            val m1: Int = c.compareTo(n())
            val m2: Int = ui.compareTo(n())
            val m3: Int = ul.compareTo(n())
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")
    }

    @Test
    func nothingOperandKeepsAmbiguousOperatorCallsRejected() throws {
        let ctx = try semaContext(from: """
        fun n(): Nothing = TODO()
        fun reject(i: Int, l: Long, f: Float, d: Double, b: Byte, s: Short, c: Char) {
            i + n()
            d + n()
            i - n()
            d - n()
            c - n()
            b * n()
            s / n()
            i % n()
            c * n()
            c / n()
            i < n()
            d <= n()
            n() + 1
            n() * 2
            n() - 1
            i.compareTo(n())
            d.compareTo(n())
            l.compareTo(n())
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.count >= 18,
            "Expected ambiguous operator calls with Nothing operands to be rejected, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}

@Suite
struct NothingOperandOperatorTests {
    // KUU-4351: a `Nothing` operand is a subtype of every parameter type, so
    // kotlinc keeps primitive `x + TODO()` ambiguous among the operator
    // overloads unless a single member applies (`Char.plus(Int)` for `+`,
    // or the unsigned operators for every arithmetic op).
    @Test
    func ambiguousNothingOperandsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun signed(i: Int, b: Byte, s: Short, l: Long, f: Float, d: Double, c: Char) {
            i + TODO()
            b + TODO()
            s + TODO()
            l + TODO()
            f + TODO()
            d + TODO()
            c - TODO()
            TODO() + 1
            TODO() + 'a'
            TODO() + TODO()
            TODO() - 1
        }
        """, expecting: [.error(count: 11)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 11, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func uniqueNothingOperandOverloadsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun unique(c: Char, u: UInt, ul: ULong, ub: UByte, us: UShort) {
            val charResult: Char = c + TODO()
            val uintResult: UInt = u + TODO()
            val ulongResult: ULong = ul + TODO()
            val ubyteResult: UInt = ub + TODO()
            val ushortResult: UInt = us + TODO()
            val stringResult: String = "x" + TODO()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4593: a `!!` on a definitely-null reference types the expression
    // itself as `Nothing`, but kotlinc resolves an arithmetic operator on that
    // receiver against the asserted type — the operand's declared type made
    // non-null. `nn!! + 1` therefore compiles (and throws NPE at runtime)
    // instead of being rejected as ambiguous, while `TODO() + 1` stays
    // ambiguous (KUU-4351).
    @Test
    func nullAssertReceiverArithmeticResolvesAgainstAssertedType() throws {
        let ctx = try semaContext(from: """
        fun add() {
            var nn: Int? = 5
            nn = null
            val sum: Int = nn!! + 1
        }
        fun subtract() {
            var nn: Int? = 5
            nn = null
            val diff: Int = nn!! - 1
        }
        fun multiply() {
            var nn: Int? = 5
            nn = null
            val prod: Int = nn!! * 2
        }
        fun divide() {
            var nn: Int? = 5
            nn = null
            val quot: Int = nn!! / 2
        }
        fun modulo() {
            var nn: Int? = 5
            nn = null
            val rem: Int = nn!! % 2
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4593: only the `!!` *receiver* is special. A `!!` operand on the
    // right — or on both sides — stays `Nothing`-typed, so `1 + nn!!` and
    // `nn!! + nn!!` remain rejected exactly as `1 + TODO()` does. The exact
    // diagnostic differs (right-position reports no viable overload, both-`!!`
    // reports ambiguity), but both compilers reject these, so only the
    // acceptance is locked here.
    @Test
    func nullAssertOperandOnRightStaysAmbiguous() throws {
        let ctx = try semaContext(from: """
        fun rightPosition() {
            var nn: Int? = 5
            nn = null
            1 + nn!!
        }
        fun bothSides() {
            var nn: Int? = 5
            nn = null
            nn!! + nn!!
        }
        """, expecting: [.error(count: 2)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4351: kotlinc exposes six `compareTo` overloads on each signed
    // primitive receiver, so `i.compareTo(TODO())` is ambiguous there. KSwiftK
    // binds the single `Comparable<T>` member and reports the ambiguity
    // itself; unsigned primitives, Char and String keep their unique
    // resolution, matching kotlinc.
    @Test
    func nothingArgumentCompareToIsAmbiguousOnSignedPrimitives() throws {
        let ctx = try semaContext(from: """
        fun ambiguous(i: Int, b: Byte, s: Short, l: Long, f: Float, d: Double) {
            i.compareTo(TODO())
            b.compareTo(TODO())
            s.compareTo(TODO())
            l.compareTo(TODO())
            f.compareTo(TODO())
            d.compareTo(TODO())
        }
        fun accepted(u: UInt, c: Char, str: String) {
            u.compareTo(TODO())
            c.compareTo(TODO())
            str.compareTo(TODO())
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0003"
        }
        #expect(errors.count == 6, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct NothingNullAssertMemberTests {
    // KUU-4593: a `!!` on a definitely-null reference types the receiver
    // itself as `Nothing`, but kotlinc resolves member accesses on that
    // receiver against the asserted declared type — the operand's declared
    // type made non-null.
    @Test
    func memberAccessOnDefinitelyNullNullAssertResolvesAgainstAssertedType() throws {
        _ = try semaContext(from: """
        class Box(val foo: Int) {
            fun bar(): Int = foo
        }
        fun property() {
            var b: Box? = Box(1)
            b = null
            val x: Int = b!!.foo
        }
        fun function() {
            var b: Box? = Box(1)
            b = null
            val y: Int = b!!.bar()
        }
        fun parameter(b: Box?) {
            val p: Int = b!!.foo
            val q: Int = b!!.bar()
        }
        """, includeStdlib: false)
    }

    // KUU-4593: the asserted-type receiver rule applies to direct member
    // access only. kotlinc still rejects `(b!!)?.foo` on a definitely-null
    // `b`, so the safe-call path keeps the `Nothing` receiver.
    @Test
    func safeCallOnDefinitelyNullNullAssertStaysUnresolved() throws {
        _ = try semaContext(from: """
        class Box(val foo: Int) {
            fun bar(): Int = foo
        }
        fun property() {
            var b: Box? = Box(1)
            b = null
            val x: Int? = (b!!)?.foo
        }
        fun function() {
            var b: Box? = Box(1)
            b = null
            val y: Int? = (b!!)?.bar()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'foo'"),
            .error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'bar'"),
        ], includeStdlib: false)
    }

    // KUU-4593: kotlinc keeps a bare `Nothing`-typed `!!` result ambiguous
    // when it is passed to an overloaded call (`println(nn!!)`,
    // `val y = nn!!; println(y)`), exactly as it does for `println(TODO())`.
    // Only the member and arithmetic receiver positions use the asserted type.
    @Test
    func nullAssertResultPassedToOverloadedCallStaysAmbiguous() throws {
        _ = try semaContext(from: """
        fun show(a: Any?) {}
        fun show(a: Int) {}
        fun show(a: String) {}
        fun direct() {
            var nn: String? = "x"
            nn = null
            show(nn!!)
        }
        fun viaVal() {
            var nn: String? = "x"
            nn = null
            val y = nn!!
            show(y)
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution", count: 2),
            .warning("KSWIFTK-SEMA-0096", containing: "Unreachable code"),
        ], includeStdlib: false)
    }
}
#endif
