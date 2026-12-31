#if canImport(Testing)
import Foundation
@testable import Runtime
import Testing

@Suite
struct RuntimeSystemTests {
    @Test
    func implicitExecutableLookupSkipsEmptyAndRelativePATHEntries() throws {
        let fileManager = FileManager.default
        let name = "kswiftk-path-" + UUID().uuidString
        let current = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent(name)
        try Data("#!/bin/sh\n".utf8).write(to: current, options: .withoutOverwriting)
        defer { try? fileManager.removeItem(at: current) }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: current.path)
        #expect(fileManager.isExecutableFile(atPath: current.path))

        // Supply PATH directly to avoid mutating the process-wide environment.
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ":/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "/usr/bin:") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "::") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ".:/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: "./:/usr/bin") == nil)
        #expect(runtimeProcessExecutablePath("./\(name)", pathEnvironment: "") == "./\(name)")

        let absoluteDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: absoluteDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: absoluteDirectory) }
        let absolute = absoluteDirectory.appendingPathComponent(name)
        try fileManager.copyItem(at: current, to: absolute)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: ":.:\(absoluteDirectory.path):") == absolute.path)
        #expect(runtimeProcessExecutablePath(name, pathEnvironment: absoluteDirectory.path) == absolute.path)
    }

    @Test
    func testProcessStartNanosIsNotInFutureAndStableAcrossCalls() {
        let first = __kk_system_process_start_nanos()
        let now = __kk_system_nanoTime()
        let second = __kk_system_process_start_nanos()

        #expect(first > 0)
        #expect(first <= now, "processStartNanos should not be later than nanoTime.")
        #expect(first == second, "processStartNanos should remain stable across repeated calls.")
    }
}

@Suite(.serialized, .runtimeIsolation(.all))
struct RuntimeSystemPropertyLookupTests {
    @Test func propertyLookupPreservesPreviousValueAndMissingState() {
        let name = runtimeMakeUTF8StringRaw("kswiftk.test.property.lookup." + UUID().uuidString)
        let empty = runtimeMakeUTF8StringRaw("")
        let value = runtimeMakeUTF8StringRaw("replacement")
        defer { _ = __kk_system_clearProperty(name) }

        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, empty) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "")
        #expect(runtimeStringFromRaw(__kk_system_setProperty(name, value)) == "")
        #expect(runtimeStringFromRaw(__kk_system_clearProperty(name)) == "replacement")
        #expect(__kk_system_getProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_clearProperty(name) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(name, value) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(name)) == "replacement")
    }

    @Test func builtInAndEnvironmentFallbacksRemainAvailable() {
        let vmName = runtimeMakeUTF8StringRaw("java.vm.name")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(vmName)) == "KSwiftK Native Runtime")
        let path = runtimeMakeUTF8StringRaw("PATH")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(path)) == ProcessInfo.processInfo.environment["PATH"])
    }
}
@Suite
struct RuntimeSystemPropertyStateTests {
    @Test func independentOwnersPreserveFallbackAndTombstones() {
        let first = RuntimeSystemPropertyState()
        let second = RuntimeSystemPropertyState()
        let name = "java.vm.name"
        let key = Array(name.utf16)
        let builtIn = "KSwiftK Native Runtime"

        #expect(first.value(key, propertyName: name) == builtIn)
        #expect(second.value(key, propertyName: name) == builtIn)
        #expect(first.set(key, propertyName: name, value: "") == builtIn)
        #expect(second.value(key, propertyName: name) == builtIn)
        #expect(first.clear(key, propertyName: name) == "")
        #expect(first.value(key, propertyName: name) == nil)
        #expect(first.clear(key, propertyName: name) == nil)
        #expect(first.set(key, propertyName: name, value: "local") == nil)
        #expect(first.value(key, propertyName: name) == "local")
        #expect(second.value(key, propertyName: name) == builtIn)

        let path = "PATH"
        let pathKey = Array(path.utf16)
        let host = ProcessInfo.processInfo.environment[path]
        #expect(first.value(pathKey, propertyName: path) == host)
        #expect(first.clear(pathKey, propertyName: path) == host)
        #expect(first.value(pathKey, propertyName: path) == nil)
        #expect(second.value(pathKey, propertyName: path) == host)
    }

    @Test func independentOwnersPreserveExactUTF16Keys() {
        let first = RuntimeSystemPropertyState()
        let second = RuntimeSystemPropertyState()
        let prefix = "kswiftk.test.state." + UUID().uuidString
        let composed = prefix + "\u{00e9}"
        let decomposed = prefix + "e\u{0301}"
        let composedKey = Array(composed.utf16)
        let decomposedKey = Array(decomposed.utf16)
        #expect(composed == decomposed)
        #expect(composedKey != decomposedKey)
        #expect(first.set(composedKey, propertyName: composed, value: "first") == nil)
        #expect(first.set(decomposedKey, propertyName: decomposed, value: "second") == nil)
        #expect(second.value(composedKey, propertyName: composed) == nil)
        #expect(first.clear(composedKey, propertyName: composed) == "first")
        #expect(first.value(composedKey, propertyName: composed) == nil)
        #expect(first.value(decomposedKey, propertyName: decomposed) == "second")
        #expect(second.set(composedKey, propertyName: composed, value: "other") == nil)
        #expect(second.value(composedKey, propertyName: composed) == "other")
        #expect(first.value(composedKey, propertyName: composed) == nil)
    }
}
#endif

#if canImport(Testing)
import Foundation
import RuntimeABI
import Testing
@testable import Runtime

/// The backend declares every runtime extern as returning `i64`, so
/// `System.arraycopy` (a `Unit` external) must return a word on every path.
/// The success and throwing paths all return 0; only `outThrown` differs.
@Suite(.serialized)
struct RuntimeSystemArrayCopyTests {
    /// Tagged as `IntArray` so the copy needs no reference-array component
    /// descriptor; an untagged `kk_array_new` array rejects non-null stores.
    private func makeArray(_ elements: [Int]) -> Int {
        let arrayRaw = kk_array_new(elements.count)
        _ = kk_array_tag_type(arrayRaw, Int(runtimeStableNominalTypeID(fqName: "kotlin.IntArray")))
        var thrown = 0
        for (index, element) in elements.enumerated() {
            _ = kk_array_set(arrayRaw, index, element, &thrown)
            #expect(thrown == 0)
        }
        return arrayRaw
    }

    private func element(_ arrayRaw: Int, _ index: Int) -> Int {
        var thrown = 0
        let value = kk_array_get(arrayRaw, index, &thrown)
        #expect(thrown == 0)
        return value
    }

    @Test
    func arraycopyExportIsRegisteredAsWordReturningUnitExternal() throws {
        let spec = try #require(RuntimeABISpec.allFunctions.first { $0.name == "__kk_system_arraycopy" })
        #expect(spec.returnType == .intptr)
        #expect(spec.isThrowing)
    }

    @Test
    func successfulCopyReturnsZeroAndLeavesThrownChannelClear() {
        let source = makeArray([10, 20, 30])
        let destination = makeArray([1, 2, 3, 4])
        var thrown = -1

        let result = kk_system_arraycopy(source, 1, destination, 2, 2, &thrown)

        #expect(result == 0)
        #expect(thrown == 0)
        #expect((0 ..< 4).map { element(destination, $0) } == [1, 2, 20, 30])
    }

    @Test
    func referenceCopyStopsAtFirstIncompatibleElementAndPreservesOverlap() throws {
        func referenceArray(_ values: [Int], component: Int) -> Int {
            let array = kk_array_new(values.count)
            _ = __kk_array_tag_component(array, __kk_array_component_type(component, 0))
            for (index, value) in values.enumerated() {
                var thrown = -1
                _ = kk_array_set(array, index, value, &thrown)
                #expect(thrown == 0)
            }
            return array
        }
        let null = runtimeNullSentinelInt
        let text = runtimeMakeStringRaw("new")
        let marker = runtimeMakeStringRaw("old")
        let source = referenceArray([null, text, kk_box_int(7), text], component: Int(RuntimeTypeTokenEncoding.anyBase))
        let destination = referenceArray(Array(repeating: marker, count: 4), component: Int(RuntimeTypeTokenEncoding.stringBase))
        var thrown = -1
        #expect(kk_system_arraycopy(source, 0, destination, 0, 4, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "java.lang.ArrayStoreException")
        #expect((0..<4).map { element(destination, $0) } == [null, text, marker, marker])
        #expect(kk_system_arraycopy(destination, 0, destination, 1, 3, &thrown) == 0)
        #expect(thrown == 0)
        #expect((0..<4).map { element(destination, $0) } == [null, null, text, marker])
        #expect(kk_system_arraycopy(destination, 1, destination, 0, 3, &thrown) == 0)
        #expect(thrown == 0)
        #expect((0..<4).map { element(destination, $0) } == [null, text, marker, marker])
    }

    @Test
    func primitiveCopyOverlapAndZeroLengthKindMismatch() throws {
        let array = makeArray([1, 2, 3, 4])
        var thrown = -1
        #expect(kk_system_arraycopy(array, 0, array, 1, 3, &thrown) == 0)
        #expect(thrown == 0)
        #expect((0..<4).map { element(array, $0) } == [1, 1, 2, 3])
        #expect(kk_system_arraycopy(array, 1, array, 0, 3, nil) == 0)
        #expect((0..<4).map { element(array, $0) } == [1, 2, 3, 3])
        let other = kk_array_new(1)
        _ = kk_array_tag_type(other, Int(runtimeStableNominalTypeID(fqName: "kotlin.LongArray")))
        #expect(kk_system_arraycopy(array, 0, other, 0, 0, &thrown) == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "java.lang.ArrayStoreException")
        #expect(kk_system_arraycopy(array, 4, array, 4, 0, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func nullSourceReturnsZeroAndSetsNullPointerException() throws {
        let destination = makeArray([1])
        var thrown = 0

        let result = kk_system_arraycopy(runtimeNullSentinelInt, 0, destination, 0, 1, &thrown)

        #expect(result == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.NullPointerException")
    }

    @Test
    func outOfRangeCopyReturnsZeroAndSetsIndexException() throws {
        let source = makeArray([1, 2])
        let destination = makeArray([0, 0])
        var thrown = 0

        let result = kk_system_arraycopy(source, 1, destination, 0, 2, &thrown)

        #expect(result == 0)
        let box = try requireThrownBox(thrown)
        #expect(box.exceptionFQName == "kotlin.ArrayIndexOutOfBoundsException")
    }
}

// MARK: - kotlin.system edge case coverage (STDLIB-SYSTEM-003)
//
// Covers the __kk_system_* OS bridges (KSP-617): getTimeMicros/getTimeMillis/
// getTimeNanos, currentTimeMillis/nanoTime, processStartNanos, and the
// exitProcess signature check. measureTime* live in bundled Kotlin source and
// no longer have a runtime entry point.
//
// NOTE: exitProcess is not invoked in tests because it calls exit() which is
// process-terminating (Nothing semantics). Compile-time visibility is verified
// by referencing the function pointer type without calling it.

// MARK: - RuntimeSystemEdgeCaseTests

@Suite(.serialized)
struct RuntimeSystemEdgeCaseTests {

    @Test
    func testSystemMeasurementRuntimeSignaturesAreFixed() {
        let _: () -> Int = __kk_system_currentTimeMillis
        let _: () -> Int = __kk_system_nanoTime
        let _: () -> Int = __kk_system_getTimeMicros
        let _: () -> Int = __kk_system_getTimeMillis
        let _: () -> Int = __kk_system_getTimeNanos
        let _: () -> Int = __kk_system_process_start_nanos
    }

    @Test
    func systemPropertyKeysUseExactUTF16Equality() {
        let prefix = "kswiftk.test.property." + UUID().uuidString
        let composed = runtimeMakeUTF8StringRaw(prefix + "\u{00E9}")
        let decomposed = runtimeMakeUTF8StringRaw(prefix + "e\u{0301}")
        let first = runtimeMakeUTF8StringRaw("first")
        let second = runtimeMakeUTF8StringRaw("second")
        defer {
            _ = __kk_system_clearProperty(composed)
            _ = __kk_system_clearProperty(decomposed)
        }
        #expect(__kk_system_setProperty(composed, first) == runtimeNullSentinelInt)
        #expect(__kk_system_getProperty(decomposed) == runtimeNullSentinelInt)
        #expect(__kk_system_setProperty(decomposed, second) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(composed)) == "first")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(decomposed)) == "second")
        #expect(runtimeStringFromRaw(__kk_system_clearProperty(composed)) == "first")
        #expect(__kk_system_getProperty(composed) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_getProperty(decomposed)) == "second")
        #expect(__kk_system_setProperty(composed, first) == runtimeNullSentinelInt)
        #expect(runtimeStringFromRaw(__kk_system_clearProperty(decomposed)) == "second")
        #expect(runtimeStringFromRaw(__kk_system_getProperty(composed)) == "first")
    }

    // MARK: - __kk_system_currentTimeMillis

    @Test
    func testCurrentTimeMillisIsReasonableEpoch() {
        // 2020-01-01 00:00:00 UTC in ms = 1_577_836_800_000
        let ms = __kk_system_currentTimeMillis()
        #expect(ms > 1_577_836_800_000, "currentTimeMillis should be after 2020-01-01")
    }

    @Test
    func testCurrentTimeMillisNonDecreasingAcrossConsecutiveCalls() {
        // Wall clock may not be strictly monotonic (NTP), but should be
        // non-decreasing at millisecond granularity across two rapid calls.
        let t1 = __kk_system_currentTimeMillis()
        let t2 = __kk_system_currentTimeMillis()
        // Allow equal (same millisecond tick) but not backwards.
        #expect(t2 >= t1, "Consecutive currentTimeMillis calls must not decrease")
    }

    @Test
    func testCurrentTimeMillisReturnsDifferentValuesAfterSleep() {
        let before = __kk_system_currentTimeMillis()
        Thread.sleep(forTimeInterval: 0.020) // 20ms — well above 1ms resolution
        let after = __kk_system_currentTimeMillis()
        #expect(after > before, "currentTimeMillis should advance after a 20ms sleep")
    }

    @Test(RuntimeIsolationTrait(.noReset))
    func systemEnvironmentBridgesPreserveLogicalUTF16() {
        // A unique, process-local synthetic variable avoids collisions with
        // application environment names. Clean up even on assertion failure.
        let prefix = "KSWIFTK_CODEC_" + UUID().uuidString
        let samples = [
            (prefix, "a\u{E800}\u{E000}😀"),
            (prefix + "\u{E800}\u{E000}", "b\u{E800}\u{E7FF}"),
            (prefix + "\u{E800}", "c\u{E800}\u{E800}"),
        ]
        for (name, value) in samples {
            #expect(setenv(name, value, 1) == 0)
        }
        defer { for (name, _) in samples { _ = unsetenv(name) } }
        for (name, value) in samples {
            let raw = __kk_system_getenv(runtimeMakeUTF8StringRaw(name))
            #expect(raw != runtimeNullSentinelInt)
            if raw != runtimeNullSentinelInt {
                #expect(runtimeStringUTF16CodeUnits(raw) == Array(value.utf16))
            }
        }
        #expect(__kk_system_getenv(runtimeMakeUTF8StringRaw(prefix + "_missing")) == runtimeNullSentinelInt)

        // The enumeration API uses an existing process snapshot. A fresh
        // process fixture can seed known values before that snapshot forms.
        // Inspect only the explicitly seeded synthetic entry, never other values.
        let seedKey = "KSWIFTK_TEST_ENV_CODEC_\u{E800}\u{E000}"
        let seedValue = "fixture\u{E800}\u{E7FF}😀"
        if ProcessInfo.processInfo.environment["KSWIFTK_TEST_ENV_CODEC_VERIFY"] == "1" {
            #expect(ProcessInfo.processInfo.environment[seedKey] == seedValue)
            let expectedKey = Array(seedKey.utf16)
            var found = false
            for index in 0 ..< __kk_system_envCount() {
                let key = __kk_system_envKeyAt(index)
                if runtimeStringUTF16CodeUnits(key) == expectedKey {
                    found = true
                    #expect(runtimeStringUTF16CodeUnits(__kk_system_envValueAt(index)) == Array(seedValue.utf16))
                    break
                }
            }
            #expect(found)
        }
    }

    // MARK: - __kk_system_nanoTime (monotonic)

    @Test
    func testNanoTimeIsPositive() {
        let t = __kk_system_nanoTime()
        #expect(t > 0, "nanoTime must be positive")
    }

    @Test
    func testNanoTimeAdvancesMeasurably() {
        let t1 = __kk_system_nanoTime()
        Thread.sleep(forTimeInterval: 0.010) // 10ms
        let t2 = __kk_system_nanoTime()
        let delta = t2 - t1
        // Expect at least 5ms worth of nanoseconds to account for scheduling jitter.
        #expect(delta > 5_000_000, "nanoTime should advance by > 5ms after a 10ms sleep")
    }

    @Test
    func testNanoTimeIsConsistentWithMonotonicClock() {
        // Verify nanoTime is backed by monotonic clock by checking many successive readings.
        var previous = __kk_system_nanoTime()
        for _ in 0..<100 {
            let current = __kk_system_nanoTime()
            #expect(current >= previous, "nanoTime went backwards — not monotonic")
            previous = current
        }
    }

    // MARK: - __kk_system_getTimeMicros

    @Test
    func testGetTimeMicrosIsPositive() {
        #expect(__kk_system_getTimeMicros() > 0, "getTimeMicros must be positive")
    }

    @Test
    func testGetTimeMicrosIsNonDecreasingAcrossConsecutiveCalls() {
        let first = __kk_system_getTimeMicros()
        let second = __kk_system_getTimeMicros()
        #expect(second >= first, "getTimeMicros must be monotonic at microsecond granularity")
    }

    @Test
    func testGetTimeMicrosAdvancesAfterSleep() {
        let before = __kk_system_getTimeMicros()
        Thread.sleep(forTimeInterval: 0.010)
        let after = __kk_system_getTimeMicros()
        #expect(after - before > 5_000, "getTimeMicros should advance by > 5ms after a 10ms sleep")
    }

    // MARK: - __kk_system_getTimeMillis

    @Test
    func testGetTimeMillisIsReasonableEpoch() {
        let millis = __kk_system_getTimeMillis()
        #expect(millis > 1_500_000_000_000, "getTimeMillis should be after 2017")
        #expect(millis < 2_500_000_000_000, "getTimeMillis should be before 2049")
    }

    @Test
    func testGetTimeMillisNonDecreasingAcrossConsecutiveCalls() {
        let first = __kk_system_getTimeMillis()
        let second = __kk_system_getTimeMillis()
        #expect(second >= first, "getTimeMillis should not go backwards across adjacent calls")
    }

    @Test
    func testGetTimeMillisReturnsDifferentValuesAfterSleep() {
        let before = __kk_system_getTimeMillis()
        Thread.sleep(forTimeInterval: 0.030)
        let after = __kk_system_getTimeMillis()
        #expect(after > before, "getTimeMillis should advance after a short sleep")
    }

    // MARK: - __kk_system_getTimeNanos

    @Test
    func testGetTimeNanosIsPositive() {
        #expect(__kk_system_getTimeNanos() > 0, "getTimeNanos must be positive")
    }

    @Test
    func testGetTimeNanosIsConsistentWithMonotonicClock() {
        let before = __kk_system_nanoTime()
        let value = __kk_system_getTimeNanos()
        let after = __kk_system_nanoTime()
        #expect(value >= before, "getTimeNanos should use the monotonic nanoTime clock")
        #expect(value <= after, "getTimeNanos should not exceed a later nanoTime read")
    }

    @Test
    func testGetTimeNanosIsStrictlyMonotonicAcrossConsecutiveCalls() {
        let first = __kk_system_getTimeNanos()
        let second = __kk_system_getTimeNanos()
        #expect(second > first, "getTimeNanos should normally advance between consecutive calls")
    }

    @Test
    func testGetTimeNanosAdvancesMeasurably() {
        let before = __kk_system_getTimeNanos()
        Thread.sleep(forTimeInterval: 0.010)
        let after = __kk_system_getTimeNanos()
        #expect(after - before > 5_000_000, "getTimeNanos should advance by > 5ms after a 10ms sleep")
    }

    // MARK: - __kk_system_process_start_nanos (stability)

    @Test
    func testProcessStartNanosIsStableAcrossManyCalls() {
        let baseline = __kk_system_process_start_nanos()
        for _ in 0..<20 {
            #expect(__kk_system_process_start_nanos() == baseline, "processStartNanos must be immutable after initialisation")
        }
    }

    // MARK: - exitProcess compile-time visibility

    @Test
    func testExitProcessSymbolIsVisible() {
        // We cannot call exit() in a test (it terminates the process).
        // Verify the symbol is accessible at compile time by referencing its type.
        // The type `(Int) -> Never` matches Kotlin's Nothing semantics.
        let _: (Int) -> Never = __kk_system_exitProcess
        // If this line compiles, the symbol is correctly exported.
    }
}
#endif
