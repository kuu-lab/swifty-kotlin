import Dispatch
import Foundation

final class RuntimeJSDateBox {
    let epochMilliseconds: Double

    init(epochMilliseconds: Double) {
        self.epochMilliseconds = epochMilliseconds
    }
}

final class RuntimeTimeMarkBox {
    let uptimeNanoseconds: Int64

    init(uptimeNanoseconds: Int64) {
        self.uptimeNanoseconds = uptimeNanoseconds
    }
}

private func runtimeKotlinInstantBox(from raw: Int) -> RuntimeInstantBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeInstantBox.self)
}

private func runtimeJSDateBox(from raw: Int) -> RuntimeJSDateBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeJSDateBox.self)
}

private func runtimeTimeMarkBox(from raw: Int) -> RuntimeTimeMarkBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeTimeMarkBox.self)
}


private func runtimeEpochMilliseconds(
    epochSeconds: Int64,
    nanoOfSecond: Int32
) -> Double {
    Double(epochSeconds) * 1_000 + Double(nanoOfSecond) / 1_000_000
}

private func runtimeInstantFromEpochMilliseconds(_ epochMilliseconds: Double) -> RuntimeInstantBox {
    if !epochMilliseconds.isFinite {
        let sentinelSeconds: Int64 = epochMilliseconds.sign == .minus ? Int64.min : Int64.max
        return RuntimeInstantBox(epochSeconds: sentinelSeconds, nanoOfSecond: 0)
    }

    let totalSeconds = floor(epochMilliseconds / 1_000)
    let remainingMilliseconds = epochMilliseconds - (totalSeconds * 1_000)
    let nanos = Int32(remainingMilliseconds * 1_000_000)
    let clampedSeconds = totalSeconds < Double(Int64.min)
        ? Int64.min
        : (totalSeconds > Double(Int64.max) ? Int64.max : Int64(totalSeconds))
    return RuntimeInstantBox(epochSeconds: clampedSeconds, nanoOfSecond: nanos)
}

private func runtimeSaturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let (result, overflow) = lhs.addingReportingOverflow(rhs)
    if overflow {
        return rhs < 0 ? Int64.min : Int64.max
    }
    return result
}

private func runtimeMonotonicNowNanoseconds() -> Int64 {
    let now = DispatchTime.now().uptimeNanoseconds
    return now <= UInt64(Int64.max) ? Int64(now) : Int64.max
}

// The `_boxed` suffix marks the synthetic-stub (`--no-stdlib`) contract:
// these return boxed `RuntimeTimeMarkBox` object handles, unlike the raw
// nanosecond `__kk_time_source_*_mark_now` bridges bundled Kotlin uses.
@_cdecl("__kk_time_source_mark_now_boxed")
public func kk_time_source_mark_now(_ receiver: Int) -> Int {
    let mark = RuntimeTimeMarkBox(uptimeNanoseconds: runtimeMonotonicNowNanoseconds())
    return registerRuntimeObject(mark)
}

@_cdecl("__kk_time_source_monotonic_mark_now_boxed")
public func kk_time_source_monotonic_mark_now(_ receiver: Int) -> Int {
    kk_time_source_mark_now(receiver)
}

private let runtimeClockInterfaceTypeID = runtimeStableNominalTypeID(
    fqName: "kotlin.time.Clock"
)

private let runtimeClockNowItableThunk: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = {
    receiver, outThrown in
    return runtimeThrowingBridge(outThrown) {
        kk_clock_now(receiver)
    }
}

private func runtimeRegisterTimeSourceClockItable(_ raw: Int) {
    _ = kk_object_register_itable_iface(raw, Int(runtimeClockInterfaceTypeID), 0)
    _ = kk_object_register_itable_method(
        raw,
        0,
        0,
        unsafeBitCast(runtimeClockNowItableThunk, to: Int.self)
    )
}

@_cdecl("__kk_time_source_as_clock")
public func kk_time_source_as_clock(_ sourceRaw: Int, _ originRaw: Int) -> Int {
    guard let origin = runtimeKotlinInstantBox(from: originRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_time_source_as_clock received invalid Instant handle")
    }
    let raw = registerRuntimeObject(RuntimeTimeSourceClockBox(
        origin: origin,
        baseUptimeNanoseconds: runtimeMonotonicNowNanoseconds()
    ))
    runtimeRegisterTimeSourceClockItable(raw)
    return raw
}

@_cdecl("__kk_time_source_mark_now")
public func __kk_time_source_mark_now(_ receiver: Int) -> Int {
    Int(runtimeMonotonicNowNanoseconds())
}

@_cdecl("__kk_time_source_monotonic_mark_now")
public func __kk_time_source_monotonic_mark_now(_ receiver: Int) -> Int {
    __kk_time_source_mark_now(receiver)
}

private let valueTimeMarkRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.time.TimeSource.Monotonic.ValueTimeMark")
private let abstractLongTimeMarkRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.time.AbstractLongTimeMark")
private let abstractDoubleTimeMarkRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.time.AbstractDoubleTimeMark")

private func runtimeTimeSourceUnitScale(_ ordinal: Int) -> Int64 {
    switch ordinal {
    case 0: return 1
    case 1: return 1_000
    case 2: return 1_000_000
    case 3: return 1_000_000_000
    case 4: return 60_000_000_000
    case 5: return 3_600_000_000_000
    case 6: return 86_400_000_000_000
    default: return 1
    }
}

private func runtimeTimeSaturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let (result, overflow) = lhs.addingReportingOverflow(rhs)
    if overflow {
        return lhs >= 0 ? Int64.max : Int64.min
    }
    return result
}

private func runtimeTimeSaturatingMultiply(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let (result, overflow) = lhs.multipliedReportingOverflow(by: rhs)
    if overflow {
        return (lhs < 0) == (rhs < 0) ? Int64.max : Int64.min
    }
    return result
}

private func runtimeAbstractLongTimeMarkReadingNanos(_ markRaw: Int) -> Int? {
    guard let mark = runtimeArrayBox(from: markRaw), mark.count >= 5,
          let source = runtimeArrayBox(from: mark[3]) else {
        return nil
    }
    let unit = kk_unbox_int(source[2])
    let scale = runtimeTimeSourceUnitScale(unit)
    let startedAt = Int64(mark[2])
    let offset = Int64(kk_duration_inWholeNanoseconds(mark[4]))
    return Int(runtimeTimeSaturatingAdd(runtimeTimeSaturatingMultiply(startedAt, scale), offset))
}

private func runtimeAbstractDoubleTimeMarkReadingNanos(_ markRaw: Int) -> Int? {
    guard let mark = runtimeArrayBox(from: markRaw), mark.count >= 5,
          let source = runtimeArrayBox(from: mark[3]) else {
        return nil
    }
    let unit = kk_unbox_int(source[2])
    let scale = Double(runtimeTimeSourceUnitScale(unit))
    let value = Double(bitPattern: UInt64(bitPattern: Int64(mark[2])))
    let scaled = value * scale
    let startedAtNanos: Int64
    if value.isNaN {
        startedAtNanos = 0
    } else if !scaled.isFinite || scaled >= Double(Int64.max) {
        startedAtNanos = scaled.sign == .minus ? Int64.min : Int64.max
    } else if scaled <= Double(Int64.min) {
        startedAtNanos = Int64.min
    } else {
        startedAtNanos = Int64(scaled.rounded())
    }
    let offset = Int64(kk_duration_inWholeNanoseconds(mark[4]))
    return Int(runtimeTimeSaturatingAdd(startedAtNanos, offset))
}

public func __kk_time_mark_reading_nanos(_ markRaw: Int) -> Int {
    if let mark = runtimeTimeMarkBox(from: markRaw) {
        return Int(mark.uptimeNanoseconds)
    }
    guard let box = runtimeArrayBox(from: markRaw),
          box.count > 0
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_time_mark_reading_nanos received invalid TimeMark handle")
    }
    // ValueTimeMark is a boxed value class (RuntimeObjectBox) whose single
    // property 'reading' is stored at field offset 2 after the header words.
    if box.count == 3,
       runtimeObjectTypeID(rawValue: markRaw) == valueTimeMarkRuntimeTypeID {
        return box[2]
    }
    if runtimeObjectTypeID(rawValue: markRaw) == abstractLongTimeMarkRuntimeTypeID,
       let reading = runtimeAbstractLongTimeMarkReadingNanos(markRaw) {
        return reading
    }
    if runtimeObjectTypeID(rawValue: markRaw) == abstractDoubleTimeMarkRuntimeTypeID,
       let reading = runtimeAbstractDoubleTimeMarkReadingNanos(markRaw) {
        return reading
    }
    return box[box.count - 1]
}

@_cdecl("__kk_time_mark_now_reading_nanos")
public func __kk_time_mark_now_reading_nanos() -> Int {
    Int(runtimeMonotonicNowNanoseconds())
}

public func __kk_time_mark_from_reading_nanos(_ readingNanos: Int) -> Int {
    registerRuntimeObject(RuntimeTimeMarkBox(uptimeNanoseconds: Int64(readingNanos)))
}

public func kk_instant_to_foundation_date(_ instantRaw: Int) -> Int {
    guard let instant = runtimeKotlinInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_to_foundation_date received invalid Instant handle")
    }
    let timeInterval = Double(instant.epochSeconds) + Double(instant.nanoOfSecond) / 1_000_000_000
    return registerRuntimeObject(RuntimeJSDateBox(epochMilliseconds: timeInterval * 1_000))
}

public func kk_foundation_date_to_kotlin_instant(_ dateRaw: Int) -> Int {
    guard let jsDate = runtimeJSDateBox(from: dateRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_foundation_date_to_kotlin_instant received invalid NSDate handle")
    }
    return registerRuntimeInstantBox(runtimeInstantFromEpochMilliseconds(jsDate.epochMilliseconds))
}

public func kk_clock_gettime_monotonic_ns() -> Int {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    let ns = runtimeSaturatingAdd(
        saturatingMultiply(Int64(ts.tv_sec), 1_000_000_000),
        Int64(ts.tv_nsec)
    )
    if ns > Int64(Int.max) { return Int.max }
    if ns < Int64(Int.min) { return Int.min }
    return Int(ns)
}

public func kk_clock_monotonic_mark_now() -> Int {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    let ns = runtimeSaturatingAdd(
        saturatingMultiply(Int64(ts.tv_sec), 1_000_000_000),
        Int64(ts.tv_nsec)
    )
    return registerRuntimeObject(RuntimeTimeMarkBox(uptimeNanoseconds: ns))
}

public func kk_instant_to_epoch_millis(_ instantRaw: Int) -> Int {
    guard let instant = runtimeKotlinInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_to_epoch_millis received invalid Instant handle")
    }
    let millis = runtimeEpochMilliseconds(epochSeconds: instant.epochSeconds, nanoOfSecond: instant.nanoOfSecond)
    return Int(millis)
}

// Kotlin Instant bounds, shared by construction and duration arithmetic.
let runtimeInstantMinimumEpochSeconds: Int64 = -31_557_014_167_219_200
let runtimeInstantMaximumEpochSeconds: Int64 = 31_556_889_864_403_199

// Keep the private ABI robust for direct runtime callers as well as the
// bundled Kotlin companion, which normally supplies already-normalized nanos.
// Bounds mirror kotlin/time/InstantParsing.kt.
private func runtimeNormalizeInstantEpochSeconds(
    _ epochSeconds: Int64, _ nanosecondAdjustment: Int64
) -> (seconds: Int64, nanos: Int32) {
    let nanosPerSecond: Int64 = 1_000_000_000
    let minSecond = runtimeInstantMinimumEpochSeconds
    let maxSecond = runtimeInstantMaximumEpochSeconds
    var secondsAdjustment = nanosecondAdjustment / nanosPerSecond
    var nanos = nanosecondAdjustment % nanosPerSecond
    if nanos < 0 {
        secondsAdjustment -= 1
        nanos += nanosPerSecond
    }
    let (seconds, overflow) = epochSeconds.addingReportingOverflow(secondsAdjustment)
    if overflow {
        return secondsAdjustment < 0 ? (minSecond, 0) : (maxSecond, 999_999_999)
    }
    if seconds < minSecond { return (minSecond, 0) }
    if seconds > maxSecond { return (maxSecond, 999_999_999) }
    return (seconds, Int32(nanos))
}

@_cdecl("kk_instant_from_epoch_seconds")
public func kk_instant_from_epoch_seconds(_ epochSeconds: Int, _ nanoOfSecond: Int) -> Int {
    let normalized = runtimeNormalizeInstantEpochSeconds(Int64(epochSeconds), Int64(nanoOfSecond))
    return registerRuntimeInstantBox(
        RuntimeInstantBox(epochSeconds: normalized.seconds, nanoOfSecond: normalized.nanos)
    )
}
