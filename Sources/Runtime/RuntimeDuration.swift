/// Mirrors the Kotlin value-class payload: signed count plus a low-bit ms tag.
final class RuntimeDurationBox {
    let rawValue: Int64
    init(rawValue: Int64) { self.rawValue = rawValue }
    convenience init(nanoseconds: Int64) {
        self.init(rawValue: runtimeDurationOfNanos(nanoseconds))
    }
}

private func runtimeDurationBox(from raw: Int) -> RuntimeDurationBox? {
    resolveRuntimeHandle(raw, as: RuntimeDurationBox.self)
}

private let durationRuntimeTypeID: Int64 = runtimeStableNominalTypeID(fqName: "kotlin.time.Duration")

func runtimeDurationNanosecondsValue(from raw: Int) -> Int64? {
    runtimeDurationWholeValue(runtimeDurationRawValue(from: raw), unitScale: 1)
}

private func runtimeDurationRawValue(from raw: Int) -> Int64 {
    if let box = runtimeDurationBox(from: raw) {
        return box.rawValue
    }
    // KUU-1093: Duration implements Comparable<Duration>, so it is a real
    // boxed object — its single Long field (the tagged rawValue) sits at
    // slot 2 after the two-slot object header. Tagged nullable-Duration
    // boxes (RuntimeLongBox + nominal tag) carry the same type ID but are
    // not RuntimeArrayBox, so they fall through to the unbox path below.
    if runtimeObjectTypeID(rawValue: raw) == durationRuntimeTypeID,
       let objectBox = runtimeArrayBox(from: raw), objectBox.count == 3
    {
        return Int64(objectBox[2])
    }
    return Int64(kk_unbox_long_static(raw))
}

private let runtimeDurationMaxNanos: Int64 = 4_611_686_018_426_999_999
private let runtimeDurationMaxMillis: Int64 = Int64.max / 2
private let runtimeDurationMaxNanosInMillis = runtimeDurationMaxNanos / 1_000_000
private let runtimeDurationNegativeInfinity = -Int64.max + 2

private func runtimeDurationIsInfinite(_ rawValue: Int64) -> Bool {
    rawValue == Int64.max || rawValue == runtimeDurationNegativeInfinity
}

private func runtimeDurationStorageScale(_ rawValue: Int64) -> Int64 {
    rawValue & 1 == 0 ? 1 : 1_000_000
}

private func runtimeDurationOfNanos(_ nanoseconds: Int64) -> Int64 {
    if (-runtimeDurationMaxNanos ... runtimeDurationMaxNanos).contains(nanoseconds) {
        return nanoseconds << 1
    }
    return ((nanoseconds / 1_000_000) << 1) + 1
}

private func runtimeDurationOfMillis(_ milliseconds: Int64) -> Int64 {
    if (-runtimeDurationMaxNanosInMillis ... runtimeDurationMaxNanosInMillis).contains(milliseconds) {
        return runtimeDurationOfNanos(milliseconds * 1_000_000)
    }
    let clamped = max(-runtimeDurationMaxMillis, min(runtimeDurationMaxMillis, milliseconds))
    return (clamped << 1) + 1
}

func runtimeDurationWholeValue(from raw: Int, unitScale: Int64) -> Int64 {
    runtimeDurationWholeValue(runtimeDurationRawValue(from: raw), unitScale: unitScale)
}

func runtimeDurationNanosecondsComponent(from raw: Int) -> Int64 {
    let value = runtimeDurationRawValue(from: raw)
    if runtimeDurationIsInfinite(value) { return 0 }
    let scale = runtimeDurationStorageScale(value)
    return ((value >> 1) % (1_000_000_000 / scale)) * scale
}

private func runtimeDurationWholeValue(_ rawValue: Int64, unitScale: Int64) -> Int64 {
    if runtimeDurationIsInfinite(rawValue) {
        return rawValue < 0 ? Int64.min : Int64.max
    }
    let scale = runtimeDurationStorageScale(rawValue)
    let value = rawValue >> 1
    return scale <= unitScale ? value / (unitScale / scale) : saturatingMultiply(value, scale / unitScale)
}

private func runtimeDurationFromLong(_ value: Int64, scale: Int64) -> Int64 {
    let maxNanosInUnit = runtimeDurationMaxNanos / scale
    if (-maxNanosInUnit ... maxNanosInUnit).contains(value) {
        return runtimeDurationOfNanos(value * scale)
    }
    let millis = scale < 1_000_000 ? value / (1_000_000 / scale) : saturatingMultiply(value, scale / 1_000_000)
    return runtimeDurationOfMillis(millis)
}

private func runtimeDurationNanoseconds(
    fromDoubleBits valueBits: Int,
    scale: Double
) -> Int64 {
    runtimeDurationFromDouble(kk_bits_to_double(valueBits), scale: scale)
}

private func runtimeDurationFromDouble(_ value: Double, scale: Double) -> Int64 {
    if value.isNaN { return 0 }
    let nanos = (value * scale).rounded(.toNearestOrAwayFromZero)
    if nanos >= -Double(runtimeDurationMaxNanos), nanos < Double(runtimeDurationMaxNanos) {
        return runtimeDurationOfNanos(Int64(nanos))
    }
    let millis = (value * (scale / 1_000_000)).rounded(.toNearestOrAwayFromZero)
    if millis >= Double(runtimeDurationMaxMillis) { return Int64.max }
    if millis <= -Double(runtimeDurationMaxMillis) { return runtimeDurationNegativeInfinity }
    return runtimeDurationOfMillis(Int64(millis))
}

private func runtimeDurationFormatFractional(
    whole: Int64,
    fractionalRemainder: Int64,
    fractionalWidth: Int,
    suffix: String
) -> String {
    guard fractionalRemainder != 0 else {
        return "\(whole)\(suffix)"
    }

    var fraction = String(fractionalRemainder)
    if fraction.count < fractionalWidth {
        fraction = String(repeating: "0", count: fractionalWidth - fraction.count) + fraction
    }
    let digits = Array(fraction)
    var significantDigits = digits.count
    while significantDigits > 0, digits[significantDigits - 1] == "0" {
        significantDigits -= 1
    }
    let keepDigits = significantDigits < 3 ? significantDigits : ((significantDigits + 2) / 3) * 3
    let trimmed = String(digits.prefix(keepDigits))
    return "\(whole).\(trimmed)\(suffix)"
}

private func runtimeDurationComponents(
    _ nanoseconds: Int64,
    topUnit: Int64,
    lowerUnits: [Int64]
) -> (top: Int64, lower: [Int]) {
    var remaining = nanoseconds
    let top = remaining / topUnit
    remaining %= topUnit
    let lower = lowerUnits.map { unit -> Int in
        let component = remaining / unit
        remaining %= unit
        return Int(component)
    }
    return (top, lower)
}

private let runtimeDurationNanosPerMicrosecond: Int64 = 1_000
private let runtimeDurationNanosPerMillisecond: Int64 = 1_000_000
private let runtimeDurationNanosPerSecond: Int64 = 1_000_000_000
private let runtimeDurationNanosPerMinute: Int64 = 60 * runtimeDurationNanosPerSecond
private let runtimeDurationNanosPerHour: Int64 = 60 * runtimeDurationNanosPerMinute
private let runtimeDurationNanosPerDay: Int64 = 24 * runtimeDurationNanosPerHour

/// DurationUnit ordinals mirror Kotlin's enum entry order:
/// 0=NANOSECONDS, 1=MICROSECONDS, 2=MILLISECONDS, 3=SECONDS,
/// 4=MINUTES, 5=HOURS, 6=DAYS.
private func runtimeDurationUnitScale(fromOrdinal ordinal: Int) -> Int64 {
    switch ordinal {
    case 0: return 1
    case 1: return runtimeDurationNanosPerMicrosecond
    case 2: return runtimeDurationNanosPerMillisecond
    case 3: return runtimeDurationNanosPerSecond
    case 4: return runtimeDurationNanosPerMinute
    case 5: return runtimeDurationNanosPerHour
    case 6: return runtimeDurationNanosPerDay
    default:
        assertionFailure("KSwiftK: unknown DurationUnit ordinal \(ordinal) – compiler/runtime enum mismatch?")
        return 1
    }
}

private func runtimeDurationSaturatingAdd(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let (result, overflow) = lhs.addingReportingOverflow(rhs)
    if overflow {
        return lhs >= 0 && rhs >= 0 ? Int64.max : Int64.min
    }
    return result
}

private func runtimeDurationApplySign(_ value: Int64, sign: Int) -> Int64 {
    sign >= 0 ? value : (-(value >> 1) << 1) + (value & 1)
}

// Runtime Instant difference only adds a finite sub-second offset to
// its seconds-derived Duration. General Duration arithmetic, including
// opposite-infinity exceptions, belongs to Kotlin's addDurationRaw.
private func runtimeDurationAddFiniteRawOffset(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    precondition(!runtimeDurationIsInfinite(rhs), "Duration offset must be finite")
    if runtimeDurationIsInfinite(lhs) { return lhs }
    let left = lhs >> 1
    let right = rhs >> 1
    if lhs & 1 == rhs & 1 {
        return lhs & 1 == 0 ? runtimeDurationOfNanos(left + right) : runtimeDurationOfMillis(left + right)
    }
    let millis = lhs & 1 == 1 ? left : right
    let nanos = lhs & 1 == 0 ? left : right
    let sumMillis = millis + nanos / 1_000_000
    if (-runtimeDurationMaxNanosInMillis ... runtimeDurationMaxNanosInMillis).contains(sumMillis) {
        return runtimeDurationOfNanos(sumMillis * 1_000_000 + nanos % 1_000_000)
    }
    return runtimeDurationOfMillis(sumMillis)
}

private func runtimeDurationMultiply(_ rawValue: Int64, _ scale: Int64) -> Int64 {
    if runtimeDurationIsInfinite(rawValue) {
        return scale == 0 ? 0 : runtimeDurationApplySign(rawValue, sign: scale < 0 ? -1 : 1)
    }
    let value = rawValue >> 1
    let result = saturatingMultiply(value, scale)
    if rawValue & 1 == 1 { return runtimeDurationOfMillis(result) }
    if result != Int64.max, result != Int64.min { return runtimeDurationOfNanos(result) }
    let millis = saturatingMultiply(value / 1_000_000, scale)
    let remainder = saturatingMultiply(value % 1_000_000, scale) / 1_000_000
    return runtimeDurationOfMillis(runtimeDurationSaturatingAdd(millis, remainder))
}

private func runtimeDurationDivide(_ rawValue: Int64, _ scale: Int64) -> Int64 {
    if scale == 0 { return rawValue < 0 ? runtimeDurationNegativeInfinity : Int64.max }
    if runtimeDurationIsInfinite(rawValue) {
        return runtimeDurationApplySign(rawValue, sign: scale < 0 ? -1 : 1)
    }
    let value = rawValue >> 1
    let result = value / scale
    if rawValue & 1 == 0 { return runtimeDurationOfNanos(result) }
    if (-runtimeDurationMaxNanosInMillis ... runtimeDurationMaxNanosInMillis).contains(result) {
        return runtimeDurationOfNanos(result * 1_000_000 + (value % scale) * 1_000_000 / scale)
    }
    return runtimeDurationOfMillis(result)
}

func saturatingMultiply(_ a: Int64, _ b: Int64) -> Int64 {
    let (result, overflow) = a.multipliedReportingOverflow(by: b)
    if overflow {
        return (a ^ b) < 0 ? Int64.min : Int64.max
    }
    return result
}

public func kk_duration_infinite() -> Int {
    Int(Int64.max)
}

public func kk_duration_toDuration_int(_ value: Int, _ unitOrdinal: Int) -> Int {
    Int(runtimeDurationFromLong(Int64(value), scale: runtimeDurationUnitScale(fromOrdinal: unitOrdinal)))
}

@_cdecl("kk_duration_toDuration_long")
public func kk_duration_toDuration_long(_ value: Int, _ unitOrdinal: Int) -> Int {
    kk_duration_toDuration_int(value, unitOrdinal)
}

public func kk_duration_toDuration_double(_ valueBits: Int, _ unitOrdinal: Int) -> Int {
    Int(runtimeDurationNanoseconds(
            fromDoubleBits: valueBits,
            scale: Double(runtimeDurationUnitScale(fromOrdinal: unitOrdinal))
        ))
}

@_cdecl("kk_duration_inWholeMilliseconds")
public func kk_duration_inWholeMilliseconds(_ durationRaw: Int) -> Int {
    Int(runtimeDurationWholeValue(from: durationRaw, unitScale: 1_000_000))
}

@_cdecl("kk_duration_inWholeNanoseconds")
public func kk_duration_inWholeNanoseconds(_ durationRaw: Int) -> Int {
    guard let nanoseconds = runtimeDurationNanosecondsValue(from: durationRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_duration_inWholeNanoseconds received invalid Duration handle")
    }
    return Int(truncatingIfNeeded: nanoseconds)
}

public func kk_duration_toString(_ durationRaw: Int) -> Int {
    let rawValue = runtimeDurationRawValue(from: durationRaw)
    let ns = rawValue >> 1

    if ns == 0 {
        return runtimeMakeUTF8StringRaw("0s")
    }
    if rawValue == Int64.max {
        return runtimeMakeUTF8StringRaw("Infinity")
    }
    if rawValue == runtimeDurationNegativeInfinity {
        return runtimeMakeUTF8StringRaw("-Infinity")
    }

    let isNegative = ns < 0
    let absNs = isNegative ? -ns : ns
    let scale = runtimeDurationStorageScale(rawValue)

    let components = runtimeDurationComponents(
        absNs,
        topUnit: runtimeDurationNanosPerDay / scale,
        lowerUnits: [runtimeDurationNanosPerHour / scale, runtimeDurationNanosPerMinute / scale, runtimeDurationNanosPerSecond / scale, 1]
    )
    let days = components.top
    let hours = components.lower[0]
    let minutes = components.lower[1]
    let seconds = components.lower[2]
    let subsecondNanos = components.lower[3] * Int(scale)

    let hasDays = days != 0
    let hasHours = hours != 0
    let hasMinutes = minutes != 0
    let hasSeconds = seconds != 0 || subsecondNanos != 0

    var out = ""
    var componentCount = 0

    if hasDays {
        out += "\(days)d"
        componentCount += 1
    }
    if hasHours || (hasDays && (hasMinutes || hasSeconds)) {
        if componentCount > 0 { out += " " }
        out += "\(hours)h"
        componentCount += 1
    }
    if hasMinutes || (hasSeconds && (hasHours || hasDays)) {
        if componentCount > 0 { out += " " }
        out += "\(minutes)m"
        componentCount += 1
    }
    if hasSeconds {
        if componentCount > 0 { out += " " }
        if seconds != 0 || hasDays || hasHours || hasMinutes {
            out += runtimeDurationFormatFractional(
                whole: Int64(seconds), fractionalRemainder: Int64(subsecondNanos), fractionalWidth: 9, suffix: "s"
            )
        } else if subsecondNanos >= 1_000_000 {
            out += runtimeDurationFormatFractional(
                whole: Int64(subsecondNanos / 1_000_000), fractionalRemainder: Int64(subsecondNanos % 1_000_000),
                fractionalWidth: 6, suffix: "ms"
            )
        } else if subsecondNanos >= 1_000 {
            out += runtimeDurationFormatFractional(
                whole: Int64(subsecondNanos / 1_000), fractionalRemainder: Int64(subsecondNanos % 1_000),
                fractionalWidth: 3, suffix: "us"
            )
        } else {
            out += "\(subsecondNanos)ns"
        }
        componentCount += 1
    }

    let str: String
    if isNegative && componentCount > 1 {
        str = "-(\(out))"
    } else if isNegative {
        str = "-\(out)"
    } else {
        str = out
    }
    return runtimeMakeUTF8StringRaw(str)
}

public func kk_duration_absoluteValue(_ durationRaw: Int) -> Int {
    let raw = runtimeDurationRawValue(from: durationRaw)
    return Int(runtimeDurationApplySign(raw, sign: raw < 0 ? -1 : 1))
}

public func kk_duration_isNegative(_ durationRaw: Int) -> Int {
    guard let nanoseconds = runtimeDurationNanosecondsValue(from: durationRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: kk_duration_isNegative received invalid Duration handle")
    }
    return nanoseconds < 0 ? 1 : 0
}

public func kk_duration_isInfinite(_ durationRaw: Int) -> Int {
    runtimeDurationIsInfinite(runtimeDurationRawValue(from: durationRaw)) ? 1 : 0
}

func runtimeDurationAddingFiniteOffset(_ lhsRaw: Int, _ offsetRaw: Int) -> Int {
    Int(runtimeDurationAddFiniteRawOffset(runtimeDurationRawValue(from: lhsRaw), runtimeDurationRawValue(from: offsetRaw)))
}

public func kk_duration_times_int(_ durationRaw: Int, _ scale: Int) -> Int {
    Int(runtimeDurationMultiply(runtimeDurationRawValue(from: durationRaw), Int64(scale)))
}

public func kk_duration_div_int(_ durationRaw: Int, _ scale: Int) -> Int {
    Int(runtimeDurationDivide(runtimeDurationRawValue(from: durationRaw), Int64(scale)))
}

public func kk_duration_div_duration(_ lhsRaw: Int, _ rhsRaw: Int) -> Int {
    let lhs = runtimeDurationRawValue(from: lhsRaw)
    let rhs = runtimeDurationRawValue(from: rhsRaw)
    let coarserScale = max(runtimeDurationStorageScale(lhs), runtimeDurationStorageScale(rhs))
    let lhsValue = runtimeDurationIsInfinite(lhs)
        ? (lhs > 0 ? Double.infinity : -Double.infinity)
        : Double(lhs >> 1) * Double(runtimeDurationStorageScale(lhs)) / Double(coarserScale)
    let rhsValue = runtimeDurationIsInfinite(rhs)
        ? (rhs > 0 ? Double.infinity : -Double.infinity)
        : Double(rhs >> 1) * Double(runtimeDurationStorageScale(rhs)) / Double(coarserScale)
    return kk_double_to_bits(lhsValue / rhsValue)
}

public func kk_duration_unary_minus(_ durationRaw: Int) -> Int {
    Int(runtimeDurationApplySign(runtimeDurationRawValue(from: durationRaw), sign: -1))
}

public func kk_duration_compareTo(_ lhsRaw: Int, _ rhsRaw: Int) -> Int {
    let lhs = runtimeDurationRawValue(from: lhsRaw)
    let rhs = runtimeDurationRawValue(from: rhsRaw)
    if (lhs < 0) == (rhs < 0), lhs & 1 != rhs & 1 {
        let result = lhs & 1 == 1 ? 1 : -1
        return lhs < 0 ? -result : result
    }
    if lhs < rhs { return -1 }
    if lhs > rhs { return 1 }
    return 0
}
