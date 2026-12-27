import Foundation

struct RuntimeBigDecimalParts {
    var digits: String
    var negative: Bool
    var scale: Int
}

private enum RuntimeBigDecimalError: Error {
    case arithmetic(String)
    case nonTerminating
}

func runtimeBigDecimalParts(_ source: String) throws -> RuntimeBigDecimalParts {
    var index = source.startIndex
    var negative = false
    if index < source.endIndex, source[index] == "+" || source[index] == "-" {
        negative = source[index] == "-"
        index = source.index(after: index)
    }

    var digits = ""
    var fractionDigits = 0
    while index < source.endIndex, source[index] >= "0", source[index] <= "9" {
        digits.append(source[index])
        index = source.index(after: index)
    }
    if index < source.endIndex, source[index] == "." {
        index = source.index(after: index)
        while index < source.endIndex, source[index] >= "0", source[index] <= "9" {
            digits.append(source[index])
            fractionDigits += 1
            index = source.index(after: index)
        }
    }

    var exponent = 0
    if index < source.endIndex, source[index] == "e" || source[index] == "E" {
        index = source.index(after: index)
        let exponentStart = index
        if index < source.endIndex, source[index] == "+" || source[index] == "-" {
            index = source.index(after: index)
        }
        guard let parsedExponent = Int(source[exponentStart...]) else {
            throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
        }
        exponent = parsedExponent
    }

    let (scale, overflow) = fractionDigits.subtractingReportingOverflow(exponent)
    guard !overflow, (Int(Int32.min) ... Int(Int32.max)).contains(scale) else {
        throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
    }
    digits = runtimeNormalizeMagnitude(digits)
    if digits == "0" {
        negative = false
    }
    return RuntimeBigDecimalParts(digits: digits, negative: negative, scale: scale)
}

private func runtimeNormalizeMagnitude(_ digits: String) -> String {
    let bytes = digits.utf8
    let firstNonzero = bytes.firstIndex(where: { $0 != 48 }) ?? bytes.endIndex
    if firstNonzero == bytes.endIndex { return "0" }
    if let index = firstNonzero.samePosition(in: digits) {
        return index == digits.startIndex ? digits : String(digits[index...])
    }
    // The legacy parser can accept a grapheme beginning with a zero byte.
    // Preserve Character-based normalization when that byte isn't a boundary.
    let trimmed = digits.drop(while: { $0 == "0" })
    return trimmed.isEmpty ? "0" : String(trimmed)
}

private func runtimeCompareMagnitudes(_ lhs: String, _ rhs: String) -> Int {
    let left = runtimeNormalizeMagnitude(lhs)
    let right = runtimeNormalizeMagnitude(rhs)
    let leftCount = left.count
    let rightCount = right.count
    if leftCount != rightCount {
        return leftCount < rightCount ? -1 : 1
    }
    if left == right { return 0 }
    return left < right ? -1 : 1
}

private func runtimeAddMagnitudes(_ lhs: String, _ rhs: String) -> String {
    var left = lhs.utf8.reversed().makeIterator()
    var right = rhs.utf8.reversed().makeIterator()
    var result: [UInt8] = []
    var carry = 0
    while true {
        let leftByte = left.next()
        let rightByte = right.next()
        guard leftByte != nil || rightByte != nil else { break }
        let a = leftByte.map { Int($0 - 48) } ?? 0
        let b = rightByte.map { Int($0 - 48) } ?? 0
        let sum = a + b + carry
        result.append(UInt8(sum % 10) + 48)
        carry = sum / 10
    }
    if carry > 0 { result.append(UInt8(carry) + 48) }
    return String(decoding: result.reversed(), as: UTF8.self)
}

/// Subtract rhs from lhs. The caller must ensure lhs >= rhs.
private func runtimeSubtractMagnitudes(_ lhs: String, _ rhs: String) -> String {
    var left = lhs.utf8.reversed().makeIterator()
    var right = rhs.utf8.reversed().makeIterator()
    var result: [UInt8] = []
    var borrow = 0
    while let leftByte = left.next() {
        var digit = Int(leftByte - 48) - borrow
        let subtrahend = right.next().map { Int($0 - 48) } ?? 0
        if digit < subtrahend {
            digit += 10
            borrow = 1
        } else {
            borrow = 0
        }
        result.append(UInt8(digit - subtrahend) + 48)
    }
    return runtimeNormalizeMagnitude(String(decoding: result.reversed(), as: UTF8.self))
}

private func runtimeMultiplyMagnitudes(_ lhs: String, _ rhs: String) -> String {
    if lhs == "0" || rhs == "0" { return "0" }
    let left = Array(lhs.utf8.reversed()).map { Int($0 - 48) }
    let right = Array(rhs.utf8.reversed()).map { Int($0 - 48) }
    var result = Array(repeating: 0, count: left.count + right.count)
    for leftIndex in left.indices {
        var carry = 0
        for rightIndex in right.indices {
            let position = leftIndex + rightIndex
            let product = result[position] + left[leftIndex] * right[rightIndex] + carry
            result[position] = product % 10
            carry = product / 10
        }
        var position = leftIndex + right.count
        while carry > 0 {
            let sum = result[position] + carry
            result[position] = sum % 10
            carry = sum / 10
            position += 1
            if position == result.count, carry > 0 { result.append(0) }
        }
    }
    while result.count > 1, result.last == 0 { result.removeLast() }
    return String(decoding: result.reversed().map { UInt8($0) + 48 }, as: UTF8.self)
}

private func runtimeDivideMagnitudes(_ dividend: String, _ divisor: String) -> (String, String) {
    precondition(divisor != "0")
    var quotient = ""
    var remainder = "0"
    for digit in dividend {
        remainder = runtimeNormalizeMagnitude(remainder == "0" ? String(digit) : remainder + String(digit))
        var quotientDigit: UInt8 = 0
        while runtimeCompareMagnitudes(remainder, divisor) >= 0 {
            remainder = runtimeSubtractMagnitudes(remainder, divisor)
            quotientDigit += 1
        }
        quotient.append(Character(String(quotientDigit)))
    }
    return (runtimeNormalizeMagnitude(quotient), runtimeNormalizeMagnitude(remainder))
}

private func runtimeMultiplyMagnitudeBySmall(_ value: String, _ multiplier: Int) -> String {
    if value == "0" || multiplier == 0 { return "0" }
    var result: [UInt8] = []
    var carry = 0
    for byte in value.utf8.reversed() {
        let product = Int(byte - 48) * multiplier + carry
        result.append(UInt8(product % 10) + 48)
        carry = product / 10
    }
    while carry > 0 {
        result.append(UInt8(carry % 10) + 48)
        carry /= 10
    }
    return String(decoding: result.reversed(), as: UTF8.self)
}

private func runtimeGCD(_ lhs: String, _ rhs: String) -> String {
    var left = lhs
    var right = rhs
    while right != "0" {
        let remainder = runtimeDivideMagnitudes(left, right).1
        left = right
        right = remainder
    }
    return left
}

private func runtimeFormatBigDecimal(_ parts: RuntimeBigDecimalParts) throws -> String {
    let digits = runtimeNormalizeMagnitude(parts.digits)
    let precision = digits.count
    let (adjustedExponent, exponentOverflow) = precision.subtractingReportingOverflow(parts.scale + 1)
    guard !exponentOverflow else {
        throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
    }
    let sign = parts.negative && digits != "0" ? "-" : ""

    if parts.scale >= 0, adjustedExponent >= -6 {
        if parts.scale == 0 { return sign + digits }
        if precision > parts.scale {
            let split = digits.index(digits.endIndex, offsetBy: -parts.scale)
            return sign + String(digits[..<split]) + "." + String(digits[split...])
        }
        return sign + "0." + String(repeating: "0", count: parts.scale - precision) + digits
    }

    let mantissa = precision == 1 ? digits : String(digits.first!) + "." + digits.dropFirst()
    let exponentText = adjustedExponent >= 0 ? "+\(adjustedExponent)" : "\(adjustedExponent)"
    return sign + mantissa + "E" + exponentText
}

private func runtimeMakeBigDecimal(_ parts: RuntimeBigDecimalParts) throws -> Int {
    guard (Int(Int32.min) ... Int(Int32.max)).contains(parts.scale) else {
        throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
    }
    let value = try runtimeFormatBigDecimal(parts)
    return registerRuntimeObject(RuntimeBigNumberBox(value: value, kind: .decimal))
}

/// Canonicalize a validated BigDecimal literal the way the JDK string
/// constructor does: `new BigDecimal("123E-2").toString()` is "1.23", not the
/// raw input. Arithmetic results already store this form via
/// `runtimeMakeBigDecimal`; string-constructed values must match it so
/// `toString()`/`scale()` behave identically regardless of origin.
func runtimeCanonicalDecimalString(_ source: String) throws -> String {
    try runtimeFormatBigDecimal(runtimeBigDecimalParts(source))
}

/// `BigDecimal.equals` semantics on canonical decimal texts: identical scale
/// and the same signed value. Structural equality (`==`/`!=` on nullable
/// `BigDecimal` operands) bypasses the Kotlin `equals` override, so it applies
/// this check directly to the stored canonical strings.
func runtimeBigDecimalCanonicalEquals(_ lhs: String, _ rhs: String) -> Bool {
    guard let lhsParts = try? runtimeBigDecimalParts(lhs),
          let rhsParts = try? runtimeBigDecimalParts(rhs),
          lhsParts.scale == rhsParts.scale,
          lhsParts.negative == rhsParts.negative
    else {
        return false
    }
    return lhsParts.digits == rhsParts.digits
}

private func runtimeBigDecimalFromIntegerText(_ value: Int64, outThrown: UnsafeMutablePointer<Int>?) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do {
            let canonical = try runtimeCanonicalDecimalString(String(value))
            return registerRuntimeObject(RuntimeBigNumberBox(value: canonical, kind: .decimal))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

@_cdecl("__kk_int_toBigDecimal")
public func __kk_int_toBigDecimal(
    _ valueRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        runtimeBigDecimalFromIntegerText(Int64(Int32(truncatingIfNeeded: valueRaw)), outThrown: outThrown)
    }
}

@_cdecl("__kk_long_toBigDecimal")
public func __kk_long_toBigDecimal(
    _ valueRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        runtimeBigDecimalFromIntegerText(Int64(valueRaw), outThrown: outThrown)
    }
}

@_cdecl("__kk_double_toBigDecimal")
public func __kk_double_toBigDecimal(
    _ valueRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        let bits = UInt64(bitPattern: Int64(valueRaw))
        let value = Double(bitPattern: bits)
        guard value.isFinite else {
            outThrown?.pointee = runtimeAllocateNumberFormatException(message: "Infinite or NaN")
            return 0
        }

        let exponentBits = Int((bits >> 52) & 0x7FF)
        let fractionBits = bits & 0x000F_FFFF_FFFF_FFFF
        let significand = exponentBits == 0 ? fractionBits : fractionBits | (1 << 52)
        let negative = bits & (1 << 63) != 0
        var digits = String(significand)
        var scale = 0

        if significand != 0 {
            let binaryExponent = exponentBits == 0 ? -1074 : exponentBits - 1023 - 52
            if binaryExponent >= 0 {
                for _ in 0 ..< binaryExponent {
                    digits = runtimeMultiplyMagnitudeBySmall(digits, 2)
                }
            } else {
                scale = -binaryExponent
                for _ in 0 ..< scale {
                    digits = runtimeMultiplyMagnitudeBySmall(digits, 5)
                }
                while scale > 0, digits.last == "0" {
                    digits.removeLast()
                    scale -= 1
                }
            }
        }

        let parts = RuntimeBigDecimalParts(
            digits: digits,
            negative: negative,
            scale: scale
        )
        do {
            return try runtimeMakeBigDecimal(parts)
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

private func runtimeArithmeticException(_ error: Error, outThrown: UnsafeMutablePointer<Int>?) -> Int {
    let message: String
    if case let RuntimeBigDecimalError.arithmetic(reason) = error {
        message = reason
    } else if case RuntimeBigDecimalError.nonTerminating = error {
        message = "Non-terminating decimal expansion; no exact representable decimal result"
    } else {
        message = "BigDecimal arithmetic error"
    }
    outThrown?.pointee = runtimeAllocateArithmeticException(message: message)
    return 0
}

private func runtimeAddBigDecimals(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    subtract: Bool = false
) throws -> Int {
    var lhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(lhsRaw, caller: #function))
    var rhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(rhsRaw, caller: #function))
    if subtract, rhs.digits != "0" { rhs.negative.toggle() }
    let resultScale = max(lhs.scale, rhs.scale)
    // A zero magnitude is unchanged by decimal scale alignment; do not
    // materialize padding that the arithmetic and formatter would discard.
    if lhs.digits != "0" {
        lhs.digits += String(repeating: "0", count: resultScale - lhs.scale)
    }
    if rhs.digits != "0" {
        rhs.digits += String(repeating: "0", count: resultScale - rhs.scale)
    }

    let resultDigits: String
    let resultNegative: Bool
    if lhs.negative == rhs.negative {
        resultDigits = runtimeAddMagnitudes(lhs.digits, rhs.digits)
        resultNegative = lhs.negative
    } else {
        let order = runtimeCompareMagnitudes(lhs.digits, rhs.digits)
        if order == 0 {
            resultDigits = "0"
            resultNegative = false
        } else if order > 0 {
            resultDigits = runtimeSubtractMagnitudes(lhs.digits, rhs.digits)
            resultNegative = lhs.negative
        } else {
            resultDigits = runtimeSubtractMagnitudes(rhs.digits, lhs.digits)
            resultNegative = rhs.negative
        }
    }
    return try runtimeMakeBigDecimal(
        RuntimeBigDecimalParts(digits: resultDigits, negative: resultNegative, scale: resultScale)
    )
}

@_cdecl("__kk_bignum_add")
public func __kk_bignum_add(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do { return try runtimeAddBigDecimals(lhsRaw, rhsRaw) }
        catch { return runtimeArithmeticException(error, outThrown: outThrown) }
    }
}

@_cdecl("__kk_bignum_subtract")
public func __kk_bignum_subtract(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do { return try runtimeAddBigDecimals(lhsRaw, rhsRaw, subtract: true) }
        catch { return runtimeArithmeticException(error, outThrown: outThrown) }
    }
}

@_cdecl("__kk_bignum_multiply")
public func __kk_bignum_multiply(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do {
            let lhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(lhsRaw, caller: #function))
            let rhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(rhsRaw, caller: #function))
            let (combinedScale, overflow) = lhs.scale.addingReportingOverflow(rhs.scale)
            guard !overflow else { throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range") }
            // JDK BigDecimal.multiply clamps an out-of-range preferred scale
            // only when the receiver is zero; a nonzero receiver still throws,
            // including when the other operand is zero.
            let scale = lhs.digits == "0"
                ? min(max(combinedScale, Int(Int32.min)), Int(Int32.max))
                : combinedScale
            return try runtimeMakeBigDecimal(RuntimeBigDecimalParts(
                digits: runtimeMultiplyMagnitudes(lhs.digits, rhs.digits),
                negative: lhs.negative != rhs.negative,
                scale: scale
            ))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

/// Exact and MathContext division saturate the preferred scale for a zero
/// dividend (after the zero-divisor check), as JDK BigDecimal does.
private func runtimeZeroBigDecimalQuotient(preferredScale: Int) -> RuntimeBigDecimalParts {
    RuntimeBigDecimalParts(
        digits: "0",
        negative: false,
        scale: min(max(preferredScale, Int(Int32.min)), Int(Int32.max))
    )
}

private func runtimeExactDivide(
    _ lhs: RuntimeBigDecimalParts,
    _ rhs: RuntimeBigDecimalParts
) throws -> RuntimeBigDecimalParts {
    guard rhs.digits != "0" else {
        throw RuntimeBigDecimalError.arithmetic("Division by zero")
    }
    let (preferredScale, scaleOverflow) = lhs.scale.subtractingReportingOverflow(rhs.scale)
    guard !scaleOverflow else { throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range") }
    if lhs.digits == "0" {
        return runtimeZeroBigDecimalQuotient(preferredScale: preferredScale)
    }

    var numerator = lhs.digits
    var denominator = rhs.digits
    let scaleDelta = rhs.scale - lhs.scale
    if scaleDelta >= 0 {
        numerator += String(repeating: "0", count: scaleDelta)
    } else {
        denominator += String(repeating: "0", count: -scaleDelta)
    }

    let gcd = runtimeGCD(numerator, denominator)
    numerator = runtimeDivideMagnitudes(numerator, gcd).0
    denominator = runtimeDivideMagnitudes(denominator, gcd).0

    var twos = 0
    var fives = 0
    while denominator != "1" {
        let byTwo = runtimeDivideMagnitudes(denominator, "2")
        if byTwo.1 == "0" {
            denominator = byTwo.0
            twos += 1
            continue
        }
        let byFive = runtimeDivideMagnitudes(denominator, "5")
        if byFive.1 == "0" {
            denominator = byFive.0
            fives += 1
            continue
        }
        throw RuntimeBigDecimalError.nonTerminating
    }

    var scale = max(twos, fives)
    for _ in twos ..< scale { numerator = runtimeMultiplyMagnitudeBySmall(numerator, 2) }
    for _ in fives ..< scale { numerator = runtimeMultiplyMagnitudeBySmall(numerator, 5) }
    while numerator.count > 1, numerator.last == "0" {
        numerator.removeLast()
        scale -= 1
    }
    let resultScale = max(preferredScale, scale)
    if resultScale > scale {
        numerator += String(repeating: "0", count: resultScale - scale)
    }
    return RuntimeBigDecimalParts(
        digits: numerator,
        negative: lhs.negative != rhs.negative && numerator != "0",
        scale: resultScale
    )
}

private func runtimeRoundBigDecimalToPrecision(
    _ parts: RuntimeBigDecimalParts,
    precision: Int,
    roundingMode: Int
) throws -> RuntimeBigDecimalParts {
    var result = parts
    guard result.digits.count > precision else { return result }

    let excessDigits = result.digits.count - precision
    let targetScale = result.scale - excessDigits
    guard (Int(Int32.min) ... Int(Int32.max)).contains(targetScale) else {
        throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
    }
    result = try runtimeSetBigDecimalScale(result, scale: targetScale, roundingMode: roundingMode)

    while result.digits.count > precision {
        let reducedScale = result.scale - 1
        guard (Int(Int32.min) ... Int(Int32.max)).contains(reducedScale) else {
            throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range")
        }
        result = try runtimeSetBigDecimalScale(result, scale: reducedScale, roundingMode: 7)
    }
    return result
}

private func runtimeFloorLog10Ratio(_ lhs: String, _ rhs: String) -> Int {
    let leftBytes = lhs.utf8
    let rightBytes = rhs.utf8
    // Canonical positive decimal magnitudes can compare virtual trailing zeros.
    // Retain the original algorithm for zero and legacy malformed inputs.
    if leftBytes.count != rightBytes.count,
       let firstLeft = leftBytes.first, (49 ... 57).contains(firstLeft),
       let firstRight = rightBytes.first, (49 ... 57).contains(firstRight),
       leftBytes.allSatisfy({ (48 ... 57).contains($0) }),
       rightBytes.allSatisfy({ (48 ... 57).contains($0) })
    {
        let delta = leftBytes.count - rightBytes.count
        for (left, right) in zip(leftBytes, rightBytes) where left != right {
            return left < right ? delta - 1 : delta
        }
        // The shared prefix is equal. If lhs is shorter, a nonzero rhs
        // suffix makes its virtually zero-padded lhs strictly smaller.
        if delta < 0, rightBytes.dropFirst(leftBytes.count).contains(where: { $0 != 48 }) {
            return delta - 1
        }
        return delta
    }
    let lengthDelta = lhs.count - rhs.count
    let scaledLeft: String
    let scaledRight: String
    if lengthDelta >= 0 {
        scaledLeft = lhs
        scaledRight = rhs + String(repeating: "0", count: lengthDelta)
    } else {
        scaledLeft = lhs + String(repeating: "0", count: -lengthDelta)
        scaledRight = rhs
    }
    return runtimeCompareMagnitudes(scaledLeft, scaledRight) >= 0 ? lengthDelta : lengthDelta - 1
}

private func runtimeRoundedMathContextDivide(
    _ lhs: RuntimeBigDecimalParts,
    _ rhs: RuntimeBigDecimalParts,
    precision: Int,
    roundingMode: Int
) throws -> RuntimeBigDecimalParts {
    let left = runtimeNormalizeMagnitude(lhs.digits)
    let right = runtimeNormalizeMagnitude(rhs.digits)
    let logRatio = runtimeFloorLog10Ratio(left, right)
    let exponent = logRatio + (rhs.scale - lhs.scale)
    let resultScale = precision - 1 - exponent
    let shift = precision - 1 - logRatio

    var numerator = left
    var denominator = right
    if shift >= 0 {
        numerator += String(repeating: "0", count: shift)
    } else {
        denominator += String(repeating: "0", count: -shift)
    }

    var digits = try runtimeRoundedQuotient(
        numerator,
        denominator,
        negative: lhs.negative != rhs.negative,
        roundingMode: roundingMode
    )
    var scale = resultScale
    if digits.count > precision {
        digits.removeLast()
        scale -= 1
    }
    return RuntimeBigDecimalParts(
        digits: digits,
        negative: lhs.negative != rhs.negative && digits != "0",
        scale: scale
    )
}

private func runtimeIsNonTerminatingDecimal(_ lhsDigits: String, _ rhsDigits: String) -> Bool {
    let gcd = runtimeGCD(lhsDigits, rhsDigits)
    var denominator = runtimeDivideMagnitudes(rhsDigits, gcd).0
    while true {
        if denominator == "1" { return false }
        let byTwo = runtimeDivideMagnitudes(denominator, "2")
        if byTwo.1 == "0" {
            denominator = byTwo.0
            continue
        }
        let byFive = runtimeDivideMagnitudes(denominator, "5")
        if byFive.1 == "0" {
            denominator = byFive.0
            continue
        }
        return true
    }
}

private func runtimeMathContextDivide(
    _ lhs: RuntimeBigDecimalParts,
    _ rhs: RuntimeBigDecimalParts,
    precision: Int,
    roundingMode: Int
) throws -> RuntimeBigDecimalParts {
    guard rhs.digits != "0" else {
        throw RuntimeBigDecimalError.arithmetic("Division by zero")
    }
    let preferredScale = lhs.scale - rhs.scale
    if lhs.digits == "0" {
        return runtimeZeroBigDecimalQuotient(preferredScale: preferredScale)
    }
    if precision == 0 {
        return try runtimeExactDivide(lhs, rhs)
    }
    if runtimeIsNonTerminatingDecimal(lhs.digits, rhs.digits) {
        return try runtimeRoundedMathContextDivide(lhs, rhs, precision: precision, roundingMode: roundingMode)
    }

    do {
        let exact = try runtimeExactDivide(lhs, rhs)
        return try runtimeRoundBigDecimalToPrecision(exact, precision: precision, roundingMode: roundingMode)
    } catch let error as RuntimeBigDecimalError {
        switch error {
        case .nonTerminating:
            return try runtimeRoundedMathContextDivide(lhs, rhs, precision: precision, roundingMode: roundingMode)
        case .arithmetic:
            throw error
        }
    }
}

@_cdecl("__kk_bignum_divideMathContext")
public func __kk_bignum_divideMathContext(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ precision: Int,
    _ roundingMode: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do {
            let lhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(lhsRaw, caller: #function))
            let rhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(rhsRaw, caller: #function))
            return try runtimeMakeBigDecimal(runtimeMathContextDivide(lhs, rhs, precision: precision, roundingMode: roundingMode))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

@_cdecl("__kk_bignum_divide")
public func __kk_bignum_divide(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        do {
            let lhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(lhsRaw, caller: #function))
            let rhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(rhsRaw, caller: #function))
            return try runtimeMakeBigDecimal(runtimeExactDivide(lhs, rhs))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

private func runtimeRoundedQuotient(
    _ numerator: String,
    _ denominator: String,
    negative: Bool,
    roundingMode: Int
) throws -> String {
    let (quotient, remainder) = runtimeDivideMagnitudes(numerator, denominator)
    guard remainder != "0" else { return quotient }
    let shouldIncrement: Bool
    switch roundingMode {
    case 0: shouldIncrement = true
    case 1: shouldIncrement = false
    case 2: shouldIncrement = !negative
    case 3: shouldIncrement = negative
    case 4, 5, 6:
        let halfComparison = runtimeCompareMagnitudes(
            runtimeAddMagnitudes(remainder, remainder),
            denominator
        )
        if halfComparison > 0 {
            shouldIncrement = true
        } else if halfComparison < 0 {
            shouldIncrement = false
        } else if roundingMode == 4 {
            shouldIncrement = true
        } else if roundingMode == 5 {
            shouldIncrement = false
        } else {
            let lastDigit = quotient.utf8.last! - 48
            shouldIncrement = lastDigit % 2 != 0
        }
    case 7:
        throw RuntimeBigDecimalError.arithmetic("Rounding necessary")
    default:
        throw RuntimeBigDecimalError.arithmetic("Invalid rounding mode")
    }
    return shouldIncrement ? runtimeAddMagnitudes(quotient, "1") : quotient
}

private func runtimeScaledDivision(
    _ lhs: RuntimeBigDecimalParts,
    _ rhs: RuntimeBigDecimalParts,
    scale: Int,
    roundingMode: Int
) throws -> RuntimeBigDecimalParts {
    guard rhs.digits != "0" else {
        throw RuntimeBigDecimalError.arithmetic("Division by zero")
    }
    let (power, overflow) = scale.addingReportingOverflow(rhs.scale - lhs.scale)
    guard !overflow else { throw RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range") }
    var numerator = lhs.digits
    var denominator = rhs.digits
    if power >= 0 {
        numerator += String(repeating: "0", count: power)
    } else {
        denominator += String(repeating: "0", count: -power)
    }
    return RuntimeBigDecimalParts(
        digits: try runtimeRoundedQuotient(
            numerator,
            denominator,
            negative: lhs.negative != rhs.negative,
            roundingMode: roundingMode
        ),
        negative: lhs.negative != rhs.negative,
        scale: scale
    )
}

@_cdecl("__kk_bignum_divideAtScale")
public func __kk_bignum_divideAtScale(
    _ lhsRaw: Int,
    _ rhsRaw: Int,
    _ scale: Int,
    _ roundingMode: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard (Int(Int32.min) ... Int(Int32.max)).contains(scale) else {
            return runtimeArithmeticException(
                RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range"),
                outThrown: outThrown
            )
        }
        do {
            let lhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(lhsRaw, caller: #function))
            let rhs = try runtimeBigDecimalParts(runtimeBigDecimalValue(rhsRaw, caller: #function))
            return try runtimeMakeBigDecimal(runtimeScaledDivision(lhs, rhs, scale: scale, roundingMode: roundingMode))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

private func runtimeSetBigDecimalScale(
    _ value: RuntimeBigDecimalParts,
    scale: Int,
    roundingMode: Int
) throws -> RuntimeBigDecimalParts {
    // Zero has no significant digits to extend or discard, regardless of
    // scale. Preserve its requested scale without allocating padding.
    if value.digits == "0" {
        return RuntimeBigDecimalParts(digits: "0", negative: false, scale: scale)
    }
    if scale >= value.scale {
        return RuntimeBigDecimalParts(
            digits: value.digits + String(repeating: "0", count: scale - value.scale),
            negative: value.negative,
            scale: scale
        )
    }

    let removedDigits = value.scale - scale
    let split = max(0, value.digits.count - removedDigits)
    let kept = split == 0 ? "0" : String(value.digits.prefix(split))
    let firstDiscarded: UInt8 = removedDigits > value.digits.count
        ? 48
        : value.digits.utf8[value.digits.utf8.index(value.digits.utf8.startIndex, offsetBy: split)]
    let dropped = String(value.digits.dropFirst(split))
    let hasDiscardedNonzero = dropped.contains(where: { $0 != "0" })
    guard hasDiscardedNonzero else {
        return RuntimeBigDecimalParts(digits: kept, negative: value.negative, scale: scale)
    }

    let discardedIsHalfOrMore = firstDiscarded >= 53
    let exactlyHalf = firstDiscarded == 53 && !value.digits.utf8.suffix(from: value.digits.utf8.index(
        value.digits.utf8.startIndex,
        offsetBy: min(split + 1, value.digits.utf8.count)
    )).contains(where: { $0 != 48 })

    let shouldIncrement: Bool
    switch roundingMode {
    case 0: shouldIncrement = true
    case 1: shouldIncrement = false
    case 2: shouldIncrement = !value.negative
    case 3: shouldIncrement = value.negative
    case 4: shouldIncrement = discardedIsHalfOrMore
    case 5: shouldIncrement = discardedIsHalfOrMore && !exactlyHalf
    case 6: shouldIncrement = discardedIsHalfOrMore && (!exactlyHalf || (kept.utf8.last! - 48) % 2 != 0)
    case 7: throw RuntimeBigDecimalError.arithmetic("Rounding necessary")
    default: throw RuntimeBigDecimalError.arithmetic("Invalid rounding mode")
    }
    return RuntimeBigDecimalParts(
        digits: shouldIncrement ? runtimeAddMagnitudes(kept, "1") : kept,
        negative: value.negative,
        scale: scale
    )
}

@_cdecl("__kk_bignum_setScale")
public func __kk_bignum_setScale(
    _ valueRaw: Int,
    _ scale: Int,
    _ roundingMode: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard (Int(Int32.min) ... Int(Int32.max)).contains(scale) else {
            return runtimeArithmeticException(
                RuntimeBigDecimalError.arithmetic("BigDecimal scale out of range"),
                outThrown: outThrown
            )
        }
        do {
            let value = try runtimeBigDecimalParts(runtimeBigDecimalValue(valueRaw, caller: #function))
            return try runtimeMakeBigDecimal(runtimeSetBigDecimalScale(value, scale: scale, roundingMode: roundingMode))
        } catch {
            return runtimeArithmeticException(error, outThrown: outThrown)
        }
    }
}

@_cdecl("__kk_bignum_scale")
public func __kk_bignum_scale(_ valueRaw: Int) -> Int {
    do { return try runtimeBigDecimalParts(runtimeBigDecimalValue(valueRaw, caller: #function)).scale }
    catch { fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(error)") }
}
