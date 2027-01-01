#if canImport(Testing)
import Foundation
import Testing
@testable import Runtime

@Suite(.serialized)
struct RuntimeSecureRandomTests {
    private func runtimeArrayInts(_ raw: Int) -> [Int] {
        runtimeArrayBox(from: raw)?.elements ?? []
    }

    @Test
    func testSecureRandomGenerateSeedProducesRequestedLength() {
        let secure = __kk_secure_random_get_instance()
        let bytes = runtimeArrayInts(__kk_secure_random_generate_seed(secure, 8))

        #expect(bytes.count == 8)
    }

    @Test
    func testSecureRandomSetSeedKeepsOutputNonDeterministic() {
        // setSeed must only supplement entropy (java.security semantics): two
        // instances seeded identically still draw from the CSPRNG, so equal
        // output would mean a deterministic stream replaced it (KUU-790).
        let a = __kk_secure_random_get_instance()
        let b = __kk_secure_random_get_instance()
        _ = __kk_secure_random_set_seed(a, 12345)
        _ = __kk_secure_random_set_seed(b, 12345)

        let first = runtimeArrayInts(__kk_secure_random_generate_seed(a, 32))
        let second = runtimeArrayInts(__kk_secure_random_generate_seed(b, 32))

        #expect(first != second)
    }

    @Test
    func testSecureRandomBoxDoesNotWireUpDeterministicPRNG() throws {
        // Structural lint: the SecureRandomBox class body in
        // Sources/Runtime/RuntimeRandom.swift must not store or invoke the
        // deterministic xorshift64* SeededRandomBox. Reintroducing it would
        // let setSeed swap the CSPRNG for a reproducible stream (KUU-790).
        let thisFile = URL(fileURLWithPath: #filePath)
        let runtimeRandomURL = thisFile
            .deletingLastPathComponent()  // RuntimeTests/
            .deletingLastPathComponent()  // Tests/
            .deletingLastPathComponent()  // package root
            .appendingPathComponent("Sources/Runtime/RuntimeRandom.swift")
        let source = try String(contentsOf: runtimeRandomURL, encoding: .utf8)

        let classDecl = try #require(
            source.range(of: "final class SecureRandomBox"),
            "SecureRandomBox declaration not found — the runtime layout changed and this lint needs updating"
        )
        let rest = source[classDecl.lowerBound...]
        // The class is declared at top level, so its body ends at the first
        // closing brace at the start of a line.
        let bodyEnd = rest.range(of: "\n}")?.lowerBound ?? rest.endIndex
        let classBody = rest[..<bodyEnd]

        #expect(
            !classBody.contains("Seeded" + "RandomBox"),
            "SecureRandomBox must not reference the deterministic SeededRandomBox"
        )
    }

    @Test
    func testSecureRandomNextBytesUsesInputLength() {
        let secure = __kk_secure_random_get_instance()
        let input = registerRuntimeObject(RuntimeArrayBox(length: 5))
        let output = runtimeArrayInts(__kk_secure_random_next_bytes(secure, input))

        #expect(output.count == 5)
    }
}

@Suite(.serialized)
struct RuntimeUuidBridgeTests {
    private func uuidBits(_ raw: Int) -> (msb: Int64, lsb: Int64)? {
        guard let box = runtimeArrayBox(from: raw), box.elements.count >= 4 else {
            return nil
        }
        return (Int64(box.elements[2]), Int64(box.elements[3]))
    }

    private func uuidVersion(_ bits: (msb: Int64, lsb: Int64)) -> Int {
        Int((UInt64(bitPattern: bits.msb) >> 12) & 0x0f)
    }

    private func uuidVariant(_ bits: (msb: Int64, lsb: Int64)) -> Int {
        let topThreeBits = (UInt64(bitPattern: bits.lsb) >> 61) & 0x07
        switch topThreeBits {
        case 0...3: return 0
        case 4...5: return 2
        case 6: return 6
        default: return 7
        }
    }

    @Test
    func testRandomBridgeReturnsVersion4UuidObject() throws {
        let raw = __kk_uuid_random()
        let bits = try #require(uuidBits(raw))

        #expect(uuidVersion(bits) == 4)
        #expect(uuidVariant(bits) == 2)
    }

    /// fromLongs must round-trip (UInt64.max, UInt64.max) without truncation.
    @Test
    func testFromLongsBridgeRoundTripsMaxBits() throws {
        let allOnes = Int(bitPattern: UInt.max)
        let bits = try #require(uuidBits(__kk_uuid_fromLongs(allOnes, allOnes)))
        #expect(UInt64(bitPattern: bits.msb) == UInt64.max)
        #expect(UInt64(bitPattern: bits.lsb) == UInt64.max)
    }

    @Test
    func testRuntimeCreatedUuidUsesNominalComparableDispatch() {
        func uuid(_ msb: UInt64, _ lsb: UInt64) -> Int {
            __kk_uuid_fromLongs(
                kk_box_long(Int(bitPattern: UInt(msb))),
                kk_box_long(Int(bitPattern: UInt(lsb)))
            )
        }
        let ordered = [
            uuid(0, 0), uuid(0, 1), uuid(0, UInt64.max),
            uuid(1, 0), uuid(UInt64(1) << 63, 0), uuid(UInt64.max, UInt64.max),
        ]
        for (i, lhs) in ordered.enumerated() {
            for (j, rhs) in ordered.enumerated() {
                let expected = i == j ? 0 : (i < j ? -1 : 1)
                var thrown = 0
                #expect(runtimeCompareComparableValues(lhs: lhs, rhs: rhs, outThrown: &thrown) == expected)
                #expect(thrown == 0)
                #expect(__kk_comparable_compareTo(lhs, rhs, &thrown) == expected)
                #expect(thrown == 0)
                #expect(kk_compare_any(lhs, rhs) == expected)
            }
        }
        let original = __kk_uuid_random()
        let converted = kk_uuid_toKotlinUuid(original)
        #expect(original != converted)
        var thrown = 0
        #expect(runtimeCompareComparableValues(lhs: original, rhs: converted, outThrown: &thrown) == 0)
        #expect(runtimeCompareComparableValues(lhs: converted, rhs: original, outThrown: &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func testToKotlinUuidCopiesTwoLongObjectShape() throws {
        let source = __kk_uuid_random()
        let converted = kk_uuid_toKotlinUuid(source)

        let sourceBits = try #require(uuidBits(source))
        let convertedBits = try #require(uuidBits(converted))
        #expect(sourceBits.msb == convertedBits.msb)
        #expect(sourceBits.lsb == convertedBits.lsb)
    }

    @Test
    func testToKotlinUuidReturnsDistinctObjectHandle() {
        let source = __kk_uuid_random()
        let converted = kk_uuid_toKotlinUuid(source)

        #expect(converted != source, "toKotlinUuid must return a distinct object handle")
    }

    @Test
    func testToKotlinUuidNullReceiverReturnsAllZeroUuid() throws {
        let converted = kk_uuid_toKotlinUuid(0)

        #expect(converted != 0, "null receiver must not produce a zero handle")
        let bits = try #require(uuidBits(converted))
        #expect(bits.msb == 0)
        #expect(bits.lsb == 0)
    }
}

private final class ProgressionRandomProbe {
    var intBounds: [Int] = []
    var longCalls = 0
}

private let progressionRandomLastIndex: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, until, outThrown in
    outThrown?.pointee = 0
    guard let probe = resolveRuntimeHandle(raw, as: ProgressionRandomProbe.self) else { return 0 }
    probe.intBounds.append(until)
    return until - 1
}

private let progressionRandomLongBits: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    raw, outThrown in
    outThrown?.pointee = 0
    guard let probe = resolveRuntimeHandle(raw, as: ProgressionRandomProbe.self) else { return kk_box_long(0) }
    probe.longCalls += 1
    return kk_box_long(1)
}

private final class RandomDispatchProbe {
    var calls: [String] = []
}

private let randomDispatchInt: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, until, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomDispatchProbe.self) else { return 0 }
    probe.calls.append("int:\(until):\(thrown == nil)")
    return until - 1
}

private let randomDispatchIntBits: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomDispatchProbe.self) else { return 0 }
    probe.calls.append("intBits:\(thrown == nil)")
    return Int(Int32.min)
}

private let randomDispatchLongBits: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomDispatchProbe.self) else { return 0 }
    probe.calls.append("longBits:\(thrown == nil)")
    return kk_box_long(Int.min + 1)
}

private let randomDispatchIntRange: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, from, until, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomDispatchProbe.self) else { return 0 }
    probe.calls.append("intRange:\(from):\(until):\(thrown == nil)")
    if until <= from {
        thrown?.pointee = runtimeAllocateIllegalArgumentException(message: "custom range rejected")
        return 0
    }
    return until - 1
}

private let randomDispatchLongRange: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, from, until, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomDispatchProbe.self) else { return 0 }
    probe.calls.append("longRange:\(from):\(until):\(thrown == nil)")
    return kk_box_long(until - 1)
}

private final class RandomRejectionProbe {
    let scripted: [UInt64]
    var observed: [UInt64] = []
    var nilThrownSlots: [Bool] = []

    init(_ scripted: [UInt64]) {
        self.scripted = scripted
    }
}

private let randomRejectionLongBits: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { raw, thrown in
    guard let probe = resolveRuntimeHandle(raw, as: RandomRejectionProbe.self) else { return kk_box_long(0) }
    let index = probe.observed.count
    // Return a valid accepted draw if an unexpected extra callback occurs;
    // the observed sequence assertion catches it without a hanging test.
    let bits = index < probe.scripted.count ? probe.scripted[index] : 0
    probe.observed.append(bits)
    probe.nilThrownSlots.append(thrown == nil)
    return kk_box_long(Int(truncatingIfNeeded: bits))
}

@Suite
struct RuntimeRangeRandomTests {
    @Test(arguments: [UInt64(Int32.max) + 1, UInt64.max / 2 + 2, UInt64.max])
    func randomIndexRejectsExactThresholdAndPreservesDrawOrder(upperBound: UInt64) {
        guard Int.bitWidth == 64 else { return }
        let limit = UInt64.max - (UInt64.max % upperBound)
        let script = [UInt64.max, limit, limit - 1, 7]
        let probe = RandomRejectionProbe(script)
        let raw = registerRuntimeObject(probe)
        defer { _ = runtimeReleaseObject(raw) }
        _ = kk_object_register_itable_iface(raw,
            Int(runtimeStableNominalTypeID(fqName: "kotlin.random.RandomLongSource")), 0)
        _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(randomRejectionLongBits, to: Int.self))

        #expect(runtimeRandomIndex(upperBound: 1, randomRaw: raw) == 0)
        #expect(probe.observed.isEmpty)
        #expect(runtimeRandomIndex(upperBound: upperBound, randomRaw: raw) == (limit - 1) % upperBound)
        #expect(probe.observed == Array(script.prefix(3)))
        #expect(runtimeRandomIndex(upperBound: upperBound, randomRaw: raw) == 7)
        #expect(probe.observed == script)
        #expect(probe.nilThrownSlots == [true, true, true, true])
    }

    @Test
    func testProgressionRandomPreservesNormalizedBoundsAndRandomSource() {
        let probe = ProgressionRandomProbe()
        let raw = registerRuntimeObject(probe)
        defer { _ = runtimeReleaseObject(raw) }
        _ = kk_object_register_itable_iface(raw, Int(runtimeStableNominalTypeID(fqName: "kotlin.random.RandomSource")), 0)
        _ = kk_object_register_itable_method(raw, 0, 0, unsafeBitCast(progressionRandomLastIndex, to: Int.self))
        _ = kk_object_register_itable_iface(raw, Int(runtimeStableNominalTypeID(fqName: "kotlin.random.RandomLongSource")), 1)
        _ = kk_object_register_itable_method(raw, 1, 0, unsafeBitCast(progressionRandomLongBits, to: Int.self))

        let signedUp = RuntimeRangeBox(first: -5, last: 7, step: 3, kind: .longProgression)
        let signedDown = RuntimeRangeBox(first: 7, last: -5, step: -3, kind: .longProgression)
        let highStart = Int(bitPattern: UInt.max - 8)
        let highEnd = Int(bitPattern: UInt.max - 2)
        let unsignedUp = RuntimeRangeBox(first: highStart, last: highEnd, step: 2, kind: .ulongProgression)
        let unsignedDown = RuntimeRangeBox(first: highEnd, last: highStart, step: -2, kind: .ulongProgression)
        var thrown = 0
        #expect(runtimeRangeRandom(signedUp, randomRaw: raw, outThrown: &thrown) == 7)
        #expect(thrown == 0)
        #expect(runtimeRangeRandom(signedDown, randomRaw: raw, outThrown: &thrown) == -5)
        #expect(thrown == 0)
        #expect(runtimeRangeRandom(unsignedUp, randomRaw: raw, outThrown: &thrown) == highEnd)
        #expect(thrown == 0)
        #expect(runtimeRangeRandom(unsignedDown, randomRaw: raw, outThrown: &thrown) == highStart)
        #expect(thrown == 0)
        #expect(probe.intBounds == [5, 5, 4, 4])
        #expect(probe.longCalls == 0)

        let singleton = RuntimeRangeBox(first: -3, last: -3, step: 2, kind: .longProgression)
        #expect(runtimeRangeRandom(singleton, randomRaw: raw, outThrown: &thrown) == -3)
        #expect(thrown == 0)
        #expect(probe.intBounds == [5, 5, 4, 4])

        if Int.bitWidth == 64 {
            let large = RuntimeRangeBox(
                first: 0, last: Int(truncatingIfNeeded: Int64(4_294_967_296)),
                step: 2, kind: .longProgression
            )
            #expect(runtimeRangeRandom(large, randomRaw: raw, outThrown: &thrown) == 2)
            #expect(thrown == 0)
            #expect(probe.longCalls == 1)
            #expect(probe.intBounds == [5, 5, 4, 4])
        }
    }

    @Test
    func testIntRangeRandomReturnsValueInsideBounds() {
        let range = kk_op_rangeTo(1, 5)
        var thrown = 0
        let value = __kk_range_random(range, &thrown)
        #expect(thrown == 0)
        #expect(value >= 1)
        #expect(value <= 5)
    }

    @Test
    func testAllRangeRandomTypesUseJvmEmptyRangeMessage() {
        let intRange = kk_op_rangeTo(1, 0)
        let longRange = kk_long_rangeTo(1, 0)
        let charRange = kk_char_rangeTo(kk_box_char(98), kk_box_char(97))
        let uintRange = __kk_uint_rangeTo(Int(UInt32.max), 0)
        let ulongRange = __kk_ulong_rangeTo(Int(bitPattern: UInt.max), 0)
        let cases: [(String, (UnsafeMutablePointer<Int>?) -> Int)] = [
            ("Cannot get random in empty range: 1..0", { __kk_range_random(intRange, $0) }),
            ("Cannot get random in empty range: 1..0", { __kk_long_range_random(longRange, $0) }),
            ("bound must be greater than origin", { __kk_char_range_random(charRange, $0) }),
            ("Cannot get random in empty range: 4294967295..0", { __kk_uint_range_random(uintRange, $0) }),
            ("Cannot get random in empty range: 18446744073709551615..0", { __kk_ulong_range_random(ulongRange, $0) }),
        ]

        for (expectedMessage, random) in cases {
            var thrown = 0
            _ = random(&thrown)

            let exception = UnsafeMutableRawPointer(bitPattern: thrown).flatMap {
                tryCast($0, to: RuntimeNoSuchElementExceptionBox.self)
            }
            #expect(exception?.message == expectedMessage)
        }
    }

    @Test
    func testIntRangeRandomHandlesFullSpan() {
        let range = kk_op_rangeTo(Int.min, Int.max)
        var thrown = 0
        let value = __kk_range_random(range, &thrown)
        #expect(thrown == 0)
        #expect(value >= Int.min)
        #expect(value <= Int.max)
    }

    @Test
    func testIntRangeRandomRespectsStep() {
        let range = __kk_op_step(kk_op_rangeTo(1, 10), 2, nil)
        for _ in 0..<20 {
            var thrown = 0
            let value = __kk_range_random(range, &thrown)
            #expect(thrown == 0)
            #expect(value >= 1)
            #expect(value <= 10)
            #expect(value % 2 == 1)
        }
    }

    @Test
    func testRandomNextIntRangeObjectThrowsForEmptyRange() {
        let random = 0
        let range = kk_op_rangeTo(15, 10)
        var thrown = 0
        let value = __kk_random_nextInt_rangeObject(random, range, &thrown)
        #expect(value == 0)
        #expect(thrown != 0, "nextInt(range) must throw for an empty range")
    }

    @Test
    func testLongRangeRandomReturnsValueInsideBounds() {
        let lower = Int(Int32.max) + 1
        let upper = Int(Int32.max) + 100
        let range = kk_long_rangeTo(lower, upper)
        var thrown = 0
        let value = __kk_long_range_random(range, &thrown)
        #expect(thrown == 0)
        #expect(value >= lower)
        #expect(value <= upper)
    }

    @Test
    func testCharRangeRandomReturnsValueInsideBounds() {
        let lower = kk_box_char(Int(Unicode.Scalar("a").value))
        let upper = kk_box_char(Int(Unicode.Scalar("f").value))
        let range = kk_char_rangeTo(lower, upper)
        var thrown = 0
        let value = __kk_char_range_random(range, &thrown)
        #expect(thrown == 0)
        let charValue = kk_unbox_char(value)
        #expect(charValue >= Int(Unicode.Scalar("a").value))
        #expect(charValue <= Int(Unicode.Scalar("f").value))
    }

    @Test
    func testCharRangeRandomHandlesEmptyRange() {
        let range = kk_char_rangeTo(
            kk_box_char(Int(Unicode.Scalar("f").value)),
            kk_box_char(Int(Unicode.Scalar("a").value))
        )
        var thrown = 0
        _ = __kk_char_range_random(range, &thrown)
        #expect(thrown != 0)
        #expect(__kk_char_range_randomOrNull(range) == runtimeNullSentinelInt)
    }

    @Test
    func testSignedAndUnsignedFullRangeRandomOrNullAreNonNull() {
        let longRange = kk_long_rangeTo(Int.min, Int.max)
        #expect(__kk_long_range_randomOrNull(longRange) != runtimeNullSentinelInt)

        let uintRange = __kk_uint_rangeTo(0, Int(bitPattern: UInt(UInt32.max)))
        #expect(__kk_uint_range_randomOrNull(uintRange) != runtimeNullSentinelInt)

        let ulongRange = __kk_ulong_rangeTo(0, Int(bitPattern: UInt.max))
        #expect(__kk_ulong_range_randomOrNull(ulongRange) != runtimeNullSentinelInt)
    }

    @Test
    func testUIntRangeRandomReturnsValueInsideBounds() {
        let lower = Int(bitPattern: UInt(4_294_967_292))
        let upper = Int(bitPattern: UInt(4_294_967_295))
        let range = __kk_uint_rangeTo(lower, upper)
        var thrown = 0
        let value = __kk_uint_range_random(range, &thrown)
        #expect(thrown == 0)
        let unsignedValue = UInt(bitPattern: value)
        #expect(unsignedValue >= UInt(4_294_967_292))
        #expect(unsignedValue <= UInt(4_294_967_295))
    }

    @Test
    func testULongRangeRandomHandlesFullSpan() {
        let range = __kk_ulong_rangeTo(0, Int(bitPattern: UInt.max))
        var thrown = 0
        _ = __kk_ulong_range_random(range, &thrown)
        #expect(thrown == 0)
    }


    @Test
    func testRandomDispatchPreservesFallbackAndActualInterfaceMethods() throws {
        let probe = RandomDispatchProbe()
        let raw = registerRuntimeObject(probe)
        defer { _ = runtimeReleaseObject(raw) }
        let entries: [(String, Int)] = [
            ("RandomSource", unsafeBitCast(randomDispatchInt, to: Int.self)),
            ("RandomIntBitsSource", unsafeBitCast(randomDispatchIntBits, to: Int.self)),
            ("RandomLongSource", unsafeBitCast(randomDispatchLongBits, to: Int.self)),
            ("RandomIntRangeSource", unsafeBitCast(randomDispatchIntRange, to: Int.self)),
            ("RandomLongRangeSource", unsafeBitCast(randomDispatchLongRange, to: Int.self)),
        ]

        // Receiver zero and a real receiver without methods both retain
        // system fallback. Singleton ranges make the value deterministic.
        for receiver in [0, raw] {
            var thrown = 999
            #expect(runtimeRandomNextIntBelow(receiver, 1) == 0)
            #expect(Int(Int32.min)...Int(Int32.max) ~= runtimeRandomNextIntBits(receiver))
            _ = runtimeRandomNextBits64(receiver)
            #expect(runtimeRandomNextIntRange(receiver, from: 4, until: 5, outThrown: &thrown) == 4)
            #expect(thrown == 0)
            #expect(runtimeRandomNextLongRange(receiver, from: 9, until: 10) == 9)
            #expect(runtimeRandomNextLongRange(receiver, from: 9, until: 9) == 9)
            #expect(runtimeRandomNextIntRange(receiver, from: 9, until: 9, outThrown: &thrown) == 0)
            let exception = try #require(runtimeThrowableBox(from: thrown))
            #expect(exception.message == (receiver == 0 ? "bound must be greater than origin" : "Random range is empty: [9, 9)."))
        }
        #expect(probe.calls.isEmpty)

        for (slot, entry) in entries.enumerated() {
            _ = kk_object_register_itable_iface(raw, Int(runtimeStableNominalTypeID(fqName: "kotlin.random." + entry.0)), slot)
            _ = kk_object_register_itable_method(raw, slot, 0, entry.1)
        }

        var thrown = 999
        #expect(runtimeRandomNextIntBelow(raw, 7) == 6)
        #expect(runtimeRandomNextIntBits(raw) == Int(Int32.min))
        #expect(runtimeRandomNextBits64(raw) == UInt64(bitPattern: Int64.min + 1))
        #expect(runtimeRandomNextIntRange(raw, from: 10, until: 15, outThrown: &thrown) == 14)
        #expect(thrown == 0)
        #expect(runtimeRandomNextIntRange(raw, from: 10, until: 9, outThrown: &thrown) == 0)
        #expect(runtimeThrowableBox(from: thrown)?.message == "custom range rejected")
        #expect(runtimeRandomNextLongRange(raw, from: -15, until: -10) == -11)
        #expect(runtimeRandomNextLongRange(raw, from: -15, until: -15) == -15)
        #expect(probe.calls == [
            "int:7:true", "intBits:true", "longBits:true", "intRange:10:15:false",
            "intRange:10:9:false", "longRange:-15:-10:true",
        ])
    }
}
#endif
