#if canImport(Testing)
import Testing
@testable import Runtime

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

@Suite
struct RuntimeRangeRandomTests {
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
        #expect(runtimeSignedRangeRandom(signedUp, randomRaw: raw, outThrown: &thrown) == 7)
        #expect(thrown == 0)
        #expect(runtimeSignedRangeRandom(signedDown, randomRaw: raw, outThrown: &thrown) == -5)
        #expect(thrown == 0)
        #expect(runtimeUnsignedRangeRandom(unsignedUp, randomRaw: raw, outThrown: &thrown) == highEnd)
        #expect(thrown == 0)
        #expect(runtimeUnsignedRangeRandom(unsignedDown, randomRaw: raw, outThrown: &thrown) == highStart)
        #expect(thrown == 0)
        #expect(probe.intBounds == [5, 5, 4, 4])
        #expect(probe.longCalls == 0)

        let singleton = RuntimeRangeBox(first: -3, last: -3, step: 2, kind: .longProgression)
        #expect(runtimeSignedRangeRandom(singleton, randomRaw: raw, outThrown: &thrown) == -3)
        #expect(thrown == 0)
        #expect(probe.intBounds == [5, 5, 4, 4])

        if Int.bitWidth == 64 {
            let large = RuntimeRangeBox(
                first: 0, last: Int(truncatingIfNeeded: Int64(4_294_967_296)),
                step: 2, kind: .longProgression
            )
            #expect(runtimeSignedRangeRandom(large, randomRaw: raw, outThrown: &thrown) == 2)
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

}
#endif
