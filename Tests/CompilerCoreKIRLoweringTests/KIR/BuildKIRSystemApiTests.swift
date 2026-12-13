#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testSystemObjectMembersLowerToBundledKotlinCallees() throws {
        let source = """
        import kotlin.system.System

        fun main(): Long {
            val millis = System.currentTimeMillis()
            val nanos = System.nanoTime()
            val startedAt = System.processStartNanos()
            return millis + nanos + startedAt
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("currentTimeMillis"), "Expected System.currentTimeMillis bundled call")
        #expect(callees.contains("nanoTime"), "Expected System.nanoTime bundled call")
        #expect(
            callees.contains("processStartNanos"),
            "Expected System.processStartNanos bundled call"
        )
        for bridge in [
            runtimeCallee(.systemCurrentTimeMillis),
            runtimeCallee(.systemNanoTime),
            runtimeCallee(.systemProcessStartNanos),
        ] {
            #expect(!callees.contains(bridge), "User KIR must not call \(bridge) directly")
        }
    }

    @Test func testDefaultSystemProcessStartNanosLowersThroughBundledMember() throws {
        let source = """
        fun main(): Long {
            return System.processStartNanos()
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Default System.processStartNanos() must type-check")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("processStartNanos"))
        #expect(
            !callees.contains(runtimeCallee(.systemProcessStartNanos)),
            "User KIR must call the bundled System member instead of the runtime bridge directly"
        )
    }

    @Test func testMeasureTimeCallsLowerToBundledKotlinCallees() throws {
        let source = """
        import kotlin.system.measureNanoTime
        import kotlin.system.measureTimeMicros
        import kotlin.system.measureTimeMillis

        fun main(): Long {
            val millis = measureTimeMillis { }
            val micros = measureTimeMicros { }
            val nanos = measureNanoTime { }
            return millis + micros + nanos
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        for callee in ["measureTimeMillis", "measureTimeMicros", "measureNanoTime"] {
            #expect(callees.contains(callee), "Expected a call to the bundled \(callee)")
        }
        for bridge in [
            runtimeCallee(.systemCurrentTimeMillis), runtimeCallee(.systemGetTimeMicros), runtimeCallee(.systemGetTimeNanos),
        ] {
            #expect(!callees.contains(bridge), "\(bridge) must not be inlined into user KIR")
        }
    }

    @Test func testMeasureTimeMillisAcceptsCallableReferenceBlock() throws {
        let source = """
        import kotlin.system.measureTimeMillis

        fun work() {}

        fun main(): Long {
            return measureTimeMillis(::work)
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "measureTimeMillis(::work) must type-check")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("measureTimeMillis"))
        #expect(
            callees.contains(runtimeCallee(.callableRefTagKfunction)),
            "The callable reference must be materialised before the call"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test
    func testBase64RangeAndDestinationAPIsAreSourceBacked() throws {
        let source = """
        import kotlin.io.encoding.Base64
        import kotlin.io.encoding.ExperimentalEncodingApi
        import kotlin.text.Appendable

        @OptIn(ExperimentalEncodingApi::class)
        fun encodeRange(source: ByteArray): String = Base64.Default.encode(source, 1, 4)

        @OptIn(ExperimentalEncodingApi::class)
        fun encodeToByteArrayRange(source: ByteArray): ByteArray =
            Base64.Default.encodeToByteArray(source, 1, 4)

        @OptIn(ExperimentalEncodingApi::class)
        fun encodeIntoByteArrayRange(source: ByteArray, destination: ByteArray): Int =
            Base64.Default.encodeIntoByteArray(source, destination, 2, 1, 4)

        @OptIn(ExperimentalEncodingApi::class)
        fun encodeToAppendableRange(source: ByteArray, destination: Appendable): Appendable =
            Base64.Default.encodeToAppendable(source, destination, 1, 4)

        @OptIn(ExperimentalEncodingApi::class)
        fun decodeByteArrayRange(source: ByteArray): ByteArray = Base64.Default.decode(source, 1, 5)

        @OptIn(ExperimentalEncodingApi::class)
        fun decodeIntoByteArrayRange(source: ByteArray, destination: ByteArray): Int =
            Base64.Default.decodeIntoByteArray(source, destination, 2, 1, 5)

        @OptIn(ExperimentalEncodingApi::class)
        fun decodeCharSequenceRange(source: CharSequence): ByteArray = Base64.Default.decode(source, 1, 5)

        @OptIn(ExperimentalEncodingApi::class)
        fun decodeIntoCharSequenceRange(source: CharSequence, destination: ByteArray): Int =
            Base64.Default.decodeIntoByteArray(source, destination, 2, 1, 5)
        """
        let expectedNames: Set<String> = [
            "encode",
            "encodeToByteArray",
            "encodeIntoByteArray",
            "encodeToAppendable",
            "decode",
            "decodeIntoByteArray",
        ]

        let ctx = try loweringContext(from: source, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Base64 range APIs should lower without diagnostics: \(ctx.diagnostics.diagnostics.map(\.message))"
        )
        let module = try #require(ctx.kir)
        let calls: [(String, SymbolID)] = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> (String, SymbolID)? in
                switch instruction {
                case let .call(symbol, callee, _, _, _, _, _, _),
                     let .virtualCall(symbol, callee, _, _, _, _, _, _):
                    guard let symbol, expectedNames.contains(ctx.interner.resolve(callee)) else {
                        return nil
                    }
                    return (ctx.interner.resolve(callee), symbol)
                default:
                    return nil
                }
            }
        }
        let names = Set(calls.map(\.0))
        #expect(
            calls.count == 8,
            "Expected one KIR call for each Base64 overload, got: \(calls)"
        )
        #expect(
            names == expectedNames,
            "Expected all Base64 API names in consumer KIR, got: \(names.sorted())"
        )

        let sema = try #require(ctx.sema)
        for (name, symbol) in calls {
            #expect(
                sema.symbols.isSourceBackedSymbol(symbol),
                "Base64.\(name) must resolve to a bundled Kotlin source declaration"
            )
            #expect(
                sema.symbols.externalLinkName(for: symbol) == nil,
                "Base64.\(name) must not carry a runtime bridge link"
            )
        }

        let functions = findAllKIRFunctions(in: module)
        try expectResolvedKIRCallTargets(in: functions.flatMap(\.body), context: ctx)
        let calleeNames = functions.flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(
            Set(calleeNames).isDisjoint(with: runtimeCallees(in: .base64)),
            "Base64 consumer KIR must not reference legacy runtime bridges: \(calleeNames)"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test func testTimeSourceMeasureCallsLowerToBundledKotlinCallees() throws {
        let source = """
        import kotlin.time.ExperimentalTime
        import kotlin.time.TimeSource
        import kotlin.time.measureTime
        import kotlin.time.measureTimedValue

        @OptIn(ExperimentalTime::class)
        fun main() {
            val source: TimeSource = TimeSource.Monotonic
            source.measureTime { }
            source.measureTimedValue { "value" }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("measureTime"), "Expected a call to bundled TimeSource.measureTime")
        #expect(
            callees.contains("measureTimedValue"),
            "Expected a call to bundled TimeSource.measureTimedValue"
        )
        #expect(!callees.contains(runtimeCallee(.timeSourceMarkNow, tier: .privateBridge)))
    }

    @Test func testCompilerOnlyContractLambdaIsNotLowered() throws {
        let source = """
        import kotlin.contracts.ExperimentalContracts
        import kotlin.contracts.InvocationKind
        import kotlin.contracts.contract

        @OptIn(ExperimentalContracts::class)
        inline fun <T> contractProbe(block: () -> T): T {
            contract {
                callsInPlace(block, InvocationKind.EXACTLY_ONCE)
            }
            return block()
        }

        fun main() {
            println(contractProbe { "ok" })
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let allCallees = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.flatMap { function in
            extractCallees(from: function.body, interner: ctx.interner)
        }
        #expect(
            !allCallees.contains("contract"),
            "Compiler-only contract call must not be emitted into KIR: \(allCallees)"
        )
        #expect(
            !allCallees.contains(where: { $0.hasPrefix(EnumPropertyHelperNames.getterPrefix) }),
            "Contract effect enum access must not emit constructor-property helpers: \(allCallees)"
        )
    }
}

extension BuildKIRRegressionTests {
    @Test func testUuidClassApisLowerThroughKotlinSource() throws {
        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)

        import kotlin.uuid.Uuid

        fun main() {
            val nil = Uuid.NIL
            val random = Uuid.random()
            val uuid = Uuid.parse("550e8400-e29b-41d4-a716-446655440000")
            val maybeUuid = Uuid.parseOrNull("550e8400-e29b-41d4-a716-446655440000")
            val hexUuid = Uuid.parseHex("550e8400e29b41d4a716446655440000")
            val maybeHexUuid = Uuid.parseHexOrNull("550e8400e29b41d4a716446655440000")
            val dashUuid = Uuid.parseHexDash("550e8400-e29b-41d4-a716-446655440000")
            val maybeDashUuid = Uuid.parseHexDashOrNull("550e8400-e29b-41d4-a716-446655440000")
            val longsSum = uuid.toLongs { msb, lsb -> msb + lsb }
            val fromLongs = Uuid.fromLongs(0x550e8400e29b41d4L, 0xa716446655440000uL.toLong())
            val fromBytes = Uuid.fromByteArray(uuid.toByteArray())
            val uBytes = uuid.toUByteArray()
            val fromUBytes = Uuid.fromUByteArray(uBytes)
            val fromULongs = Uuid.fromULongs(0x550e8400e29b41d4uL, 0xa716446655440000uL)
            val v4 = Uuid.generateV4()
            val uLongsSum = uuid.toULongs { msb, lsb -> msb + lsb }
            nil.toString()
            random.toString()
            uuid.toString()
            maybeUuid?.toString()
            hexUuid.toString()
            maybeHexUuid?.toString()
            dashUuid.toString()
            maybeDashUuid?.toString()
            longsSum.toString()
            fromLongs.toString()
            fromBytes.toByteArray()
            uBytes.size
            fromUBytes.toString()
            fromULongs.toString()
            v4.toString()
            uLongsSum.toString()
            uuid.toHexDashString()
            uuid.compareTo(nil)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = Set(extractCallees(from: body, interner: ctx.interner))

        for callee in [
            "random",
            "fromLongs",
            "fromULongs",
            "fromByteArray",
            "fromUByteArray",
            "toByteArray",
            "toUByteArray",
            "toLongs",
            "toULongs",
            "toHexDashString",
            "generateV4",
            "compareTo",
        ] {
            #expect(callees.contains(callee), "Uuid.\(callee) should remain Kotlin source-backed")
            try expectSourceBackedCalls(named: ctx.interner.intern(callee), in: body, context: ctx)
        }

        #expect(callees.isDisjoint(with: runtimeCallees(in: .uuid)))
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }

    @Test func testUuidByteBufferExtensionsAndJavaInteropLowerThroughKotlinSource() throws {
        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)

        import kotlin.uuid.Uuid
        import kotlin.uuid.getUuid
        import kotlin.uuid.putUuid
        import kotlin.uuid.toKotlinUuid
        import java.nio.ByteBuffer

        fun main(buf: ByteBuffer, javaUuid: java.util.UUID) {
            val fromJava = javaUuid.toKotlinUuid()
            val viaGetUuid = buf.getUuid(0)
            val viaPut = buf.putUuid(0, fromJava)
            fromJava.toString()
            viaGetUuid.toString()
            viaPut.toString()
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = Set(extractCallees(from: body, interner: ctx.interner))

        for callee in ["toKotlinUuid", "getUuid", "putUuid"] {
            #expect(callees.contains(callee), "kotlin.uuid.\(callee) should remain Kotlin source-backed")
            try expectSourceBackedCalls(named: ctx.interner.intern(callee), in: body, context: ctx)
        }

        #expect(callees.isDisjoint(with: runtimeCallees(in: .uuid)))
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }

    @Test func testUuidSizeConstantsLowerToImmediateConstants() throws {
        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)

        import kotlin.uuid.Uuid

        fun main(): Int {
            val bits = Uuid.SIZE_BITS
            val bytes = Uuid.SIZE_BYTES
            return bits + bytes
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let intConstants = body.compactMap { instruction -> Int64? in
            guard case let .constValue(_, value) = instruction,
                  case let .intLiteral(intValue) = value
            else {
                return nil
            }
            return intValue
        }

        #expect(intConstants.contains(128), "Expected Uuid.SIZE_BITS to lower as int literal 128")
        #expect(intConstants.contains(16), "Expected Uuid.SIZE_BYTES to lower as int literal 16")
    }

    @Test func testABILoweringMarksResidualUuidBridgesAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        let residualCallees: Set<String> = [
            runtimeCallee(.uuidRandom),
            runtimeCallee(.uuidLexicalOrder),
            runtimeCallee(.uuidFromLongs),
            runtimeCallee(.uuidToKotlinUuid),
        ]
        for callee in residualCallees {
            #expect(
                callees.contains(interner.intern(callee)),
                "\(callee) should not receive an outThrown slot during ABI lowering"
            )
        }

        #expect(Set(callees.map(interner.resolve)).isSubset(of: registeredRuntimeCallees()))
        #expect(Set(callees.map(interner.resolve)).intersection(runtimeCallees(in: .uuid)) == residualCallees)
    }
}

extension BuildKIRRegressionTests {
    @Test func testToKotlinUuidLowersToRuntimeCallee() throws {
        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class)

        import java.util.UUID
        import kotlin.uuid.Uuid
        import kotlin.uuid.toKotlinUuid

        fun convert(javaUuid: UUID): Uuid = javaUuid.toKotlinUuid()
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "convert", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(
            callees.contains("toKotlinUuid"),
            "Expected toKotlinUuid call; found: \(callees)"
        )
    }

    @Test func testABILoweringMarksToKotlinUuidAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(
            callees.contains(interner.intern(runtimeCallee(.uuidToKotlinUuid))),
            "The UUID interop bridge must not receive an outThrown slot during ABI lowering"
        )
    }
}
#endif
