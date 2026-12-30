@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct UIntArrayExtensionTests {
    @Test
    func extensionsBindToBundledSourceWithExactReturnTypes() throws {
        let source = """
        fun copy(a: UIntArray): UIntArray = a.toUIntArray()
        fun convert(a: IntArray): UIntArray = a.toUIntArray()
        fun convert(a: Array<out UInt>): UIntArray = a.toUIntArray()
        fun convert(a: Collection<UInt>): UIntArray = a.toUIntArray()
        fun convert(a: List<UInt>): UIntArray = a.toUIntArray()
        fun indices(a: UIntArray): IntRange = a.indices
        fun lastIndex(a: UIntArray): Int = a.lastIndex
        fun sum(a: UIntArray): UInt = a.sum()
        fun max(a: UIntArray): UInt? = a.maxOrNull()
        fun min(a: UIntArray): UInt? = a.minOrNull()
        fun sorted(a: UIntArray): List<UInt> = a.sorted()
        fun element(a: UIntArray): UInt = a.elementAt(1)
        fun index(a: UIntArray): Int = a.indexOf(3u)
        fun visit(a: UIntArray) { a.forEachIndexed { i, v -> println(i); println(v) } }
        fun sumDouble(a: UIntArray): Double = a.sumOf { it.toDouble() }
        fun sumInt(a: UIntArray): Int = a.sumOf { it.toInt() }
        fun sumLong(a: UIntArray): Long = a.sumOf { it.toLong() }
        fun sumUInt(a: UIntArray): UInt = a.sumOf { it }
        fun sumULong(a: UIntArray): ULong = a.sumOf { it.toULong() }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = [
            "toUIntArray", "indices", "lastIndex", "sum", "maxOrNull", "minOrNull",
            "sorted", "elementAt", "indexOf", "forEachIndexed", "sumOf",
        ]
        var observed: [String: Int] = [:]
        var sumOfReturns: Set<TypeID> = []
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  names.contains(ctx.interner.resolve(callee))
            else { continue }
            let name = ctx.interner.resolve(callee)
            let chosen = try #require(
                sema.bindings.callBinding(for: exprID)?.chosenCallee
                    ?? sema.bindings.identifierSymbol(for: exprID),
                "Missing source binding for \(name)"
            )
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(sema.symbols.externalLinkName(for: chosen) == nil)
            observed[name, default: 0] += 1
            if name == "sumOf" {
                let signature = try #require(sema.symbols.functionSignature(for: chosen))
                sumOfReturns.insert(signature.returnType)
                #expect(sema.symbols.symbol(chosen)?.flags.contains(.inlineFunction) == true)
            }
        }
        #expect(Set(observed.keys) == names)
        #expect(observed["toUIntArray"] == 5)
        #expect(observed["sumOf"] == 5)
        #expect(observed.values.reduce(0, +) == 19)
        #expect(sumOfReturns == Set([
            sema.types.doubleType, sema.types.intType, sema.types.longType,
            sema.types.uintType, sema.types.ulongType,
        ]))
    }

    @Test
    func unsignedArrayAverageRemainsUnsupported() throws {
        let ctx = try semaContext(from: "fun invalid(a: UIntArray) = a.average()", expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

/// KSP-1532: `UInt.toChar()` does not exist in Kotlin (verified against
/// kotlinc 2.4.20 and the v2.3.10 stdlib source, and by reflecting
/// `UInt::class.members`), so it must stay unresolved rather than being
/// source-backed. The dead `kk_uint_to_char` bridge (Runtime/RuntimeABI/
/// CallLowerer) has been removed; the other 9 UInt numeric conversions keep
/// their compiler-provided explicit member path and use native ordinary
/// extension declarations for implicit receivers when source is present.
@Suite
struct UIntConversionMemberCallTests {
    @Test
    func uintResidualConversionsTypeCheck() throws {
        let ctx = try semaContext(from: """
        fun probe(u: UInt) {
            val a: Int = u.toInt()
            val b: Double = u.toDouble()
            val c: Long = u.toLong()
        }
        """, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected UInt.toInt()/toDouble()/toLong() to type-check, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func uintToCharIsUnresolved() throws {
        let ctx = try semaContext(from: """
        fun probe(u: UInt) = u.toChar()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.hasError,
            "Expected UInt.toChar() to be rejected: Kotlin has no such member"
        )
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
            "Expected unresolved-member diagnostic KSWIFTK-SEMA-0024, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }
}

@Suite
struct LongLiteralOverloadResolutionTests {
    // KUU-1240: preserve Byte member resolution after get(Long) adapts its index.
    @Test(arguments: [false, true])
    func testLongIndexedByteResultSupportsToInt(useCache: Bool) throws {
        let source = """
            class Buf {
                operator fun get(position: Long): Byte = 0
            }
            fun f(b: Buf) {
                val x = b[0].toInt()
                val y = b[0L].toInt()
            }
            """
        let ctx = try semaContext(from: source, frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let fileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.path(of: $0) == ctx.inputPath()
        })
        var indexedAccessCount = 0
        var conversionCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard ast.arena.exprRange(id)?.start.file == fileID else { continue }
            switch expr {
            case let .indexedAccess(_, indices, _):
                indexedAccessCount += 1
                let literal = try #require(indices.first)
                #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
                #expect(sema.bindings.exprType(for: id) == sema.types.byteType)
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                let signature = try #require(sema.symbols.functionSignature(for: chosen))
                #expect(signature.parameterTypes == [sema.types.longType])
                #expect(signature.returnType == sema.types.byteType)
            case let .memberCall(_, name, _, _, _) where name == ctx.interner.intern("toInt"):
                conversionCount += 1
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            default:
                continue
            }
        }
        #expect(indexedAccessCount == 2)
        #expect(conversionCount == 2)
    }

    @Test func testLiteralsBindToSelectedLongParameters() throws {
        let source = """
            fun g(): Long = 0
            fun g(l: Long): Long = l
            class X {
                fun f(): Long = 0
                fun f(l: Long): Long = l
                fun f(a: Long, b: Long): Long = a + b
            }
            fun X.extension(): Long = 0
            fun X.extension(value: Long): Long = value
            fun defaulted(tag: String = "tag", value: Long): Long = value
            fun defaulted(value: String): Long = 0
            fun nullable(value: Long?): Long? = value
            fun nullable(value: String): Long? = null
            fun main() {
                g(101)
                g(l = 102)
                g(-103)
                g(+104)
                X().f(105)
                X().f(106, 107)
                X().f(b = 108, a = 109)
                X().extension(110)
                defaulted(value = 111)
                nullable(112)
            }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in [101, 102, 105, 106, 107, 108, 109, 110, 111, 112] {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.longType)
        }
        for op in [UnaryOp.unaryMinus, .unaryPlus] {
            let unary = try #require(firstExprID(in: ast) { _, expr in
                if case let .unaryExpr(actual, _, _) = expr { return actual == op }
                return false
            })
            #expect(sema.bindings.exprType(for: unary) == sema.types.longType)
        }
    }

    @Test func testIntOverloadRemainsPreferredForUnsuffixedLiteral() throws {
        let source = """
            fun pick(value: Int, tag: String): Int = value
            fun pick(value: Long, tag: String): Long = value
            class X {
                fun pick(value: Int): Int = value
                fun pick(value: Long): Long = value
            }
            fun main() {
                pick(201, "int")
                X().pick(202)
                pick(203L, "long")
                X().pick(204L)
            }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in [201, 202] {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(actual, _) = expr { return actual == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.intType)
        }
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let args: [CallArgument]
            switch expr {
            case let .call(_, _, arguments, _): args = arguments
            case let .memberCall(_, _, _, arguments, _): args = arguments
            default: continue
            }
            guard let first = args.first,
                  case .longLiteral = ast.arena.expr(first.expr)
            else { continue }
            #expect(sema.bindings.exprType(for: id) == sema.types.longType)
        }
    }

    @Test(arguments: [false, true])
    func testIntVariablesAreNotAdaptedEvenAfterCachedLiteralCall(useCache: Bool) throws {
        let source = """
            fun g(): Long = 0
            fun g(l: Long): Long = l
            fun main() {
                g(100)
                val value: Int = 100
                g(value)
            }
            """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], frontendFlags: useCache ? ["sema-cache"] : [], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0002").count == 1)
    }

    @Test func testRandomNextLongAcceptsIntegerLiterals() throws {
        let source = """
            fun main() {
                val random = kotlin.random.Random(42)
                random.nextLong(100)
                random.nextLong(50, 60)
                random.nextLong(until = 100)
                random.nextLong(until = 60, from = 50)
                random.nextLong(100L)
            }
            """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
    }
}

@Suite
struct BooleanOperatorOperandTests {
    @Test
    func booleanBinaryArithmeticIsRejected() throws {
        for op in ["+", "-", "*", "/", "%"] {
            let source = """
            fun probe(): Int = true \(op) true
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
            #expect(ctx.diagnostics.hasError, "true \(op) true should be rejected")
        }
    }

    @Test
    func mixedBooleanNumericArithmeticIsRejected() throws {
        for expr in ["true + 1", "1 + true", "1L + true", "1.5 + true", "true + 1.5"] {
            let source = """
            fun probe() = \(expr)
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
            #expect(ctx.diagnostics.hasError, "\(expr) should be rejected")
        }
    }

    @Test
    func nonArithmeticOperandIsRejected() throws {
        for expr in ["1 + Foo()", "Foo() + 1", "1 - \"x\"", "1 * \"x\""] {
            let source = """
            class Foo
            fun probe() = \(expr)
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
            #expect(ctx.diagnostics.hasError, "\(expr) should be rejected")
        }
    }

    @Test(arguments: [("true..1", "KSWIFTK-SEMA-BOUND"), ("true downTo false", "KSWIFTK-SEMA-0002")])
    func booleanRangeOperatorsAreRejected(expression: String, diagnostic: String) throws {
        _ = try semaContext(from: "fun probe() = \(expression)", expecting: [.error(diagnostic)], includeStdlib: true)
    }

    @Test
    func booleanSameTypeRangeIsAccepted() throws {
        let source = """
        fun probe() = true..true
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unaryMinusPlusOnBooleanIsRejected() throws {
        for op in ["-", "+"] {
            let source = """
            fun probe() = \(op)true
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
            #expect(ctx.diagnostics.hasError, "\(op)true should be rejected")
        }
    }

    @Test
    func unaryMinusPlusOnCharIsRejected() throws {
        for op in ["-", "+"] {
            let source = """
            fun probe() = \(op)'a'
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
            #expect(ctx.diagnostics.hasError, "\(op)'a' should be rejected")
        }
    }

    @Test
    func booleanEqualityLogicAndNotStayLegal() throws {
        let source = """
        fun probe(): Boolean {
            val a = true == true
            val b = true != false
            val c = true && false || true
            return !a || b && c
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func builtinNumericArithmeticAndRangesStayLegal() throws {
        let source = """
        fun probe(): Int {
            val x = 1 + 2 - 3 * 4 / 5 % 6
            val c = 'a' + 1
            val s = "s" + true
            val neg = -x
            val pos = +x
            val r = 1..5
            val cr = 'a'..'z'
            val dr = 1.0..2.0
            val d = 5 downTo 1
            val st = r step 2
            return x + neg + pos
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unsignedAndFloatArithmeticStayLegal() throws {
        let source = """
        fun probe() {
            val u: UInt = 1u + 2u
            val l: ULong = 1uL + 2u
            val d = 1.5 + 2.0f
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct NarrowPrimitiveCompareToTests {
    @Test
    func byteAndShortResolveAllSignedNumericArgumentsAndComparableBounds() throws {
        let ctx = try semaContext(from: """
        fun <T : Comparable<T>> compare(a: T, b: T): Int = a.compareTo(b)
        fun parity(b: Byte, s: Short, i: Int, l: Long, f: Float, d: Double) {
            val results: List<Int> = listOf(
                b.compareTo(b), b.compareTo(s), b.compareTo(i),
                b.compareTo(l), b.compareTo(f), b.compareTo(d),
                s.compareTo(b), s.compareTo(s), s.compareTo(i),
                s.compareTo(l), s.compareTo(f), s.compareTo(d),
                compare(b, b), compare(s, s)
            )
            val byteComparable: Comparable<Byte> = b
            val shortComparable: Comparable<Short> = s
            byteComparable.compareTo(b)
            shortComparable.compareTo(s)
            val nullableByte: Byte? = b
            val nullableShort: Short? = s
            val byteResult: Int? = nullableByte?.compareTo(d)
            val shortResult: Int? = nullableShort?.compareTo(l)
            val comparator: (Byte, Double) -> Int = { a, b -> a.compareTo(b) }
            val lambdaResult: Int = comparator(-128, -127.5)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nonNumericArgumentsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun invalid(b: Byte, s: Short, u: UByte, us: UShort, nullable: Int?) {
            b.compareTo("1")
            s.compareTo(true)
            b.compareTo('a')
            s.compareTo(nullable)
            b.compareTo(1u)
            s.compareTo(null)
            u.compareTo(1)
            us.compareTo(1)
        }
        """, expecting: [.error(count: 8)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 8, "\(errors)")
    }

    @Test
    func userDefinedNonNumericCompareToExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun Byte.compareTo(other: String): Int = 0
        fun Short.compareTo(other: Boolean): Int = 0
        fun parity(b: Byte, s: Short) {
            b.compareTo("1")
            s.compareTo(true)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func narrowUnsignedCompareToSelectsLexicalSignedExtensions() throws {
        let ctx = makeContextFromSource("""
        fun UByte.compareTo(other: Int): Int = 123
        fun UShort.compareTo(other: Int): Int = 124
        fun mixed(b: UByte, s: UShort, nullable: UByte?): Int {
            val first = b.compareTo(1)
            val second = s.compareTo(2)
            val third = nullable?.compareTo(3)
            return first + second
        }
        """, includeStdlib: false)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let comparable = try #require(sources.first { $0.path == "__bundled_kotlin/Comparable.kt" })
        _ = ctx.sourceManager.addFile(path: comparable.path, contents: comparable.contents, origin: .bundledStdlib)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let local = sema.symbols.lookupAll(fqName: [ctx.interner.intern("compareTo")])
        #expect(local.count == 2)
        #expect(sema.bindings.callBindings.values.filter { local.contains($0.chosenCallee) }.count == 3)
    }

    /// KUU-3143: `kotlin.UInt`/`ULong`/`UByte`/`UShort` FQ names collide with
    /// the bundled `fun UInt(data: Int)`-style constructor helpers. On the
    /// precompiled stdlib artifact path the imported index materializes the
    /// function ahead of the class, so primitive member lookup must prefer the
    /// nominal class symbol rather than the first entry at the FQ name.
    @Test
    func unsignedPrimitiveMemberCallsResolve() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun checkUnsignedMembers() {
            val r1: Int = 1u.compareTo(2u)
            val r2: Int = 1uL.compareTo(2uL)
            val r3: Int = 1.toUByte().compareTo(2.toUByte())
            val r4: Int = 1.toUShort().compareTo(2.toUShort())
            val m: UInt = uintArrayOf(1u, 2u).max()
            val n: UInt = uintArrayOf(1u, 2u).min()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite(.serialized)
struct FloatingPointCompanionConstantTests {
    @Test(arguments: ["Float", "Double"])
    func directAndExplicitCompanionAccessSelectTheSameTypedProperty(_ primitive: String) throws {
        let valueNames = ["MIN_VALUE", "MAX_VALUE", "POSITIVE_INFINITY", "NEGATIVE_INFINITY", "NaN"]
        let sizeNames = ["SIZE_BYTES", "SIZE_BITS"]
        let names = valueNames + sizeNames
        let lines = names.enumerated().flatMap { index, name -> [String] in
            let type = sizeNames.contains(name) ? "Int" : primitive
            return [
                "val direct\(index): \(type) = \(primitive).\(name)",
                "val explicit\(index): \(type) = \(primitive).Companion.\(name)",
            ]
        }
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(
            from: "package golden.sema\nfun probe() {\n\(lines.joined(separator: "\n"))\n}",
            includeStdlib: true,
            stdlibLibraryPath: artifact
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let companion = try #require(ctx.symbol("kotlin.\(primitive).Companion"))

        for name in names {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == 2)
            let callees = try calls.map { id in
                try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            }
            #expect(callees[0] == callees[1])
            let getter = try #require(sema.symbols.symbol(callees[0]))
            #expect(getter.fqName.dropLast().map(ctx.interner.resolve) == ["kotlin", name])
            let signature = try #require(sema.symbols.functionSignature(for: callees[0]))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected \(primitive).Companion receiver for \(name)")
                continue
            }
            let expectedType = sizeNames.contains(name) ? sema.types.intType :
                (primitive == "Float" ? sema.types.floatType : sema.types.doubleType)
            #expect(owner.classSymbol == companion)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == expectedType)
            for id in calls {
                #expect(sema.bindings.exprType(for: id) == expectedType)
            }
        }
    }
}
