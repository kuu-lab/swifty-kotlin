import Dispatch
import Foundation

final class RuntimeInstantBox {
    let epochSeconds: Int64
    let nanoOfSecond: Int32

    init(epochSeconds: Int64, nanoOfSecond rawNano: Int32) {
        let nano64 = Int64(rawNano)
        let carry: Int64
        if nano64 >= 0 {
            carry = nano64 / 1_000_000_000
        } else {
            carry = (nano64 - 999_999_999) / 1_000_000_000
        }
        self.epochSeconds = saturatingAdd(epochSeconds, carry)
        self.nanoOfSecond = Int32(nano64 - carry * 1_000_000_000)
    }
}

private let runtimeInstantNominalTypeID = runtimeStableNominalTypeID(fqName: "kotlin.time.Instant")

/// Instant uses an opaque Swift box, but erased calls and Kotlin type checks
/// still need its nominal identity. Keep the box layout and handle ABI intact.
func registerRuntimeInstantBox(_ instant: RuntimeInstantBox) -> Int {
    registerRuntimeObject(instant, typeID: runtimeInstantNominalTypeID)
}

final class RuntimeTimeSourceClockBox {
    let originEpochSeconds: Int64
    let originNanoOfSecond: Int32
    let baseUptimeNanoseconds: Int64

    init(origin: RuntimeInstantBox, baseUptimeNanoseconds: Int64) {
        self.originEpochSeconds = origin.epochSeconds
        self.originNanoOfSecond = origin.nanoOfSecond
        self.baseUptimeNanoseconds = baseUptimeNanoseconds
    }
}


private func runtimeInstantBox(from raw: Int) -> RuntimeInstantBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeInstantBox.self)
}

private func runtimeInstantFloorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
    let quotient = value / divisor
    let remainder = value % divisor
    return remainder < 0 ? quotient - 1 : quotient
}

private func runtimeInstantTwoDigits(_ number: Int64) -> String {
    number < 10 ? "0\(number)" : "\(number)"
}

private func runtimeInstantYearString(_ year: Int64) -> String {
    if year >= 0 && year < 1_000 {
        return String(year + 10_000).dropFirst().description
    }
    if year < 0 && year > -1_000 {
        return "-\(String(-year + 10_000).dropFirst())"
    }
    return year >= 10_000 ? "+\(year)" : "\(year)"
}

func runtimeInstantToString(_ instant: RuntimeInstantBox) -> String {
    let secondsPerDay: Int64 = 86_400
    let epochDays = runtimeInstantFloorDiv(instant.epochSeconds, secondsPerDay)
    let secondsOfDay = instant.epochSeconds - epochDays * secondsPerDay

    var zeroDay = epochDays + 719_528
    zeroDay -= 60
    var adjust: Int64 = 0
    if zeroDay < 0 {
        let adjustCycles = (zeroDay + 1) / 146_097 - 1
        adjust = adjustCycles * 400
        zeroDay += -adjustCycles * 146_097
    }
    var yearEstimate = (400 * zeroDay + 591) / 146_097
    var dayOfYearEstimate = zeroDay -
        (365 * yearEstimate + yearEstimate / 4 - yearEstimate / 100 + yearEstimate / 400)
    if dayOfYearEstimate < 0 {
        yearEstimate -= 1
        dayOfYearEstimate = zeroDay -
            (365 * yearEstimate + yearEstimate / 4 - yearEstimate / 100 + yearEstimate / 400)
    }
    yearEstimate += adjust
    let marchDayOfYear = Int(dayOfYearEstimate)
    let marchMonth = (marchDayOfYear * 5 + 2) / 153
    let month = (marchMonth + 2) % 12 + 1
    let day = marchDayOfYear - (marchMonth * 306 + 5) / 10 + 1
    let year = yearEstimate + Int64(marchMonth / 10)

    let hour = secondsOfDay / 3_600
    let secondWithoutHours = secondsOfDay - hour * 3_600
    let minute = secondWithoutHours / 60
    let second = secondWithoutHours - minute * 60

    var rendered = runtimeInstantYearString(year)
    rendered += "-\(runtimeInstantTwoDigits(Int64(month)))"
    rendered += "-\(runtimeInstantTwoDigits(Int64(day)))"
    rendered += "T\(runtimeInstantTwoDigits(hour))"
    rendered += ":\(runtimeInstantTwoDigits(minute))"
    rendered += ":\(runtimeInstantTwoDigits(second))"
    if instant.nanoOfSecond != 0 {
        let nano = Int64(instant.nanoOfSecond)
        let fraction: Int64
        let digits: Int64
        if nano % 1_000_000 == 0 {
            fraction = nano / 1_000_000
            digits = 3
        } else if nano % 1_000 == 0 {
            fraction = nano / 1_000
            digits = 6
        } else {
            fraction = nano
            digits = 9
        }
        let padded = "\(fraction + Int64(pow10: digits))"
        rendered += ".\(padded.dropFirst())"
    }
    return rendered + "Z"
}

private extension Int64 {
    init(pow10 exponent: Int64) {
        switch exponent {
        case 3: self = 1_000
        case 6: self = 1_000_000
        default: self = 1_000_000_000
        }
    }
}

private func runtimeTimeSourceClockBox(from raw: Int) -> RuntimeTimeSourceClockBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeTimeSourceClockBox.self)
}

private func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
    let (result, overflow) = a.addingReportingOverflow(b)
    if overflow {
        return b < 0 ? Int64.min : Int64.max
    }
    return result
}

private func runtimeClockMonotonicNowNanoseconds() -> Int64 {
    let now = DispatchTime.now().uptimeNanoseconds
    return now <= UInt64(Int64.max) ? Int64(now) : Int64.max
}

private func runtimeInstantFromTimeSourceClock(_ clock: RuntimeTimeSourceClockBox) -> Int {
    let elapsedNanoseconds = saturatingAdd(
        runtimeClockMonotonicNowNanoseconds(),
        clock.baseUptimeNanoseconds == Int64.min ? Int64.max : -clock.baseUptimeNanoseconds
    )
    let elapsedSeconds = elapsedNanoseconds / 1_000_000_000
    let elapsedNanoAdjustment = Int32(elapsedNanoseconds % 1_000_000_000)
    return registerRuntimeInstantBox(RuntimeInstantBox(
        epochSeconds: saturatingAdd(clock.originEpochSeconds, elapsedSeconds),
        nanoOfSecond: clock.originNanoOfSecond + elapsedNanoAdjustment
    ))
}

private let runtimeDistantPastExclusiveEpochSeconds: Int64 = -3_217_862_419_200
private let runtimeDistantFutureEpochSeconds: Int64 = 3_093_527_980_800


@_cdecl("kk_instant_now")
public func kk_instant_now() -> Int {
    let now = Date()
    let interval = now.timeIntervalSince1970
    let epochSec = Int64(interval)
    let fracSec = interval - Double(epochSec)
    let nano = Int32(fracSec * 1_000_000_000)
    let box = RuntimeInstantBox(epochSeconds: epochSec, nanoOfSecond: nano)
    return registerRuntimeInstantBox(box)
}

@_cdecl("kk_clock_system_now")
public func kk_clock_system_now() -> Int {
    kk_instant_now()
}

@_cdecl("kk_clock_now")
public func kk_clock_now(_ receiver: Int) -> Int {
    if let clock = runtimeTimeSourceClockBox(from: receiver) {
        return runtimeInstantFromTimeSourceClock(clock)
    }
    return kk_instant_now()
}

@_cdecl("kk_instant_from_epoch_millis")
public func kk_instant_from_epoch_millis(_ millis: Int) -> Int {
    let epochSec = Int64(millis) / 1_000
    let nanoRem = Int32(Int64(millis) % 1_000) * 1_000_000
    let box = RuntimeInstantBox(epochSeconds: epochSec, nanoOfSecond: nanoRem)
    return registerRuntimeInstantBox(box)
}


@_cdecl("kk_instant_epoch_seconds")
public func kk_instant_epoch_seconds(_ instantRaw: Int) -> Int {
    guard let box = runtimeInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_epoch_seconds received invalid Instant handle")
    }
    return Int(box.epochSeconds)
}

@_cdecl("kk_instant_nano_of_second")
public func kk_instant_nano_of_second(_ instantRaw: Int) -> Int {
    guard let box = runtimeInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_nano_of_second received invalid Instant handle")
    }
    return Int(box.nanoOfSecond)
}

@_cdecl("kk_instant_is_distant_past")
public func kk_instant_is_distant_past(_ instantRaw: Int) -> Int {
    guard let box = runtimeInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_is_distant_past received invalid Instant handle")
    }
    return box.epochSeconds < runtimeDistantPastExclusiveEpochSeconds ? 1 : 0
}

@_cdecl("kk_instant_is_distant_future")
public func kk_instant_is_distant_future(_ instantRaw: Int) -> Int {
    guard let box = runtimeInstantBox(from: instantRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_is_distant_future received invalid Instant handle")
    }
    return box.epochSeconds >= runtimeDistantFutureEpochSeconds ? 1 : 0
}


private func registerRuntimeInstantArithmeticResult(_ instant: RuntimeInstantBox) -> Int {
    guard (runtimeInstantMinimumEpochSeconds ... runtimeInstantMaximumEpochSeconds).contains(instant.epochSeconds) else {
        return kk_instant_from_epoch_seconds(Int(instant.epochSeconds), Int(instant.nanoOfSecond))
    }
    return registerRuntimeInstantBox(instant)
}

@_cdecl("kk_instant_plus_duration")
public func kk_instant_plus_duration(_ instantRaw: Int, _ durationRaw: Int) -> Int {
    guard let ibox = runtimeInstantBox(from: instantRaw)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_plus_duration received invalid handle")
    }
    let addedSec = runtimeDurationWholeValue(from: durationRaw, unitScale: 1_000_000_000)
    let addedNano = Int32(runtimeDurationNanosecondsComponent(from: durationRaw))
    let result = RuntimeInstantBox(
        epochSeconds: saturatingAdd(ibox.epochSeconds, addedSec),
        nanoOfSecond: ibox.nanoOfSecond + addedNano
    )
    return registerRuntimeInstantArithmeticResult(result)
}

@_cdecl("kk_instant_minus_duration")
public func kk_instant_minus_duration(_ instantRaw: Int, _ durationRaw: Int) -> Int {
    guard let ibox = runtimeInstantBox(from: instantRaw)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_minus_duration received invalid handle")
    }
    let subSec = runtimeDurationWholeValue(from: durationRaw, unitScale: 1_000_000_000)
    let subNano = Int32(runtimeDurationNanosecondsComponent(from: durationRaw))
    let result = RuntimeInstantBox(
        epochSeconds: saturatingAdd(ibox.epochSeconds, subSec == Int64.min ? Int64.max : -subSec),
        nanoOfSecond: ibox.nanoOfSecond - subNano
    )
    return registerRuntimeInstantArithmeticResult(result)
}

@_cdecl("kk_instant_compare")
public func kk_instant_compare(_ aRaw: Int, _ bRaw: Int) -> Int {
    guard let a = runtimeInstantBox(from: aRaw),
          let b = runtimeInstantBox(from: bRaw)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_compare received invalid Instant handle")
    }
    if a.epochSeconds != b.epochSeconds {
        return a.epochSeconds < b.epochSeconds ? -1 : 1
    }
    if a.nanoOfSecond != b.nanoOfSecond {
        return a.nanoOfSecond < b.nanoOfSecond ? -1 : 1
    }
    return 0
}


/// Bridges Kotlin's `operator fun Instant.minus(other: Instant): Duration`
/// (called as `other.__kk_instant_until(this)`, since this bridge computes
/// `to - from`) and `Instant.elapsed()` (called as
/// `this.__kk_instant_until(Instant.now())`).
@_cdecl("kk_instant_until")
public func kk_instant_until(_ fromRaw: Int, _ toRaw: Int) -> Int {
    guard let fromBox = runtimeInstantBox(from: fromRaw),
          let toBox = runtimeInstantBox(from: toRaw)
    else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_instant_until received invalid Instant handle")
    }
    let secDiff = saturatingAdd(toBox.epochSeconds, -fromBox.epochSeconds)
    let nanoDiff = Int64(toBox.nanoOfSecond) - Int64(fromBox.nanoOfSecond)
    return runtimeDurationAddingFiniteOffset(kk_duration_toDuration_long(Int(secDiff), 3), kk_duration_toDuration_long(Int(nanoDiff), 0))
}
