import Foundation

// Ports of the fdlibm (e_exp.c / e_asin.c / e_acos.c) kernels that back
// java.lang.StrictMath. The host libm differs from fdlibm by 1-3 ULP for these
// functions, so kotlin.math output would not match the JVM bit-for-bit.

private let fdlibmPio2Hi = 1.57079632679489655800e+00
private let fdlibmPio2Lo = 6.12323399573676603587e-17
private let fdlibmPio4Hi = 7.85398163397448278999e-01

private let fdlibmPS0 = 1.66666666666666657415e-01
private let fdlibmPS1 = -3.25565818622400915405e-01
private let fdlibmPS2 = 2.01212532134862925881e-01
private let fdlibmPS3 = -4.00555345006794114027e-02
private let fdlibmPS4 = 7.91534994289814532176e-04
private let fdlibmPS5 = 3.47933107596021167570e-05
private let fdlibmQS1 = -2.40339491173441421878e+00
private let fdlibmQS2 = 2.02094576023350569471e+00
private let fdlibmQS3 = -6.88283971605453293030e-01
private let fdlibmQS4 = 7.70381505559019352791e-02

private func fdlibmHighWord(_ x: Double) -> Int32 {
    Int32(truncatingIfNeeded: x.bitPattern >> 32)
}

private func fdlibmLowWord(_ x: Double) -> UInt32 {
    UInt32(truncatingIfNeeded: x.bitPattern)
}

private func fdlibmClearLowWord(_ x: Double) -> Double {
    Double(bitPattern: x.bitPattern & 0xFFFF_FFFF_0000_0000)
}

private func fdlibmAsinRational(_ t: Double) -> (p: Double, q: Double) {
    let p = t * (fdlibmPS0 + t * (fdlibmPS1 + t * (fdlibmPS2 + t * (fdlibmPS3 + t * (fdlibmPS4 + t * fdlibmPS5)))))
    let q = 1.0 + t * (fdlibmQS1 + t * (fdlibmQS2 + t * (fdlibmQS3 + t * fdlibmQS4)))
    return (p, q)
}

func fdlibmAsin(_ x: Double) -> Double {
    let hx = fdlibmHighWord(x)
    let ix = hx & 0x7FFF_FFFF
    if ix >= 0x3FF0_0000 {
        if (ix - 0x3FF0_0000) | Int32(bitPattern: fdlibmLowWord(x)) == 0 {
            return x * fdlibmPio2Hi + x * fdlibmPio2Lo
        }
        return Double.nan
    } else if ix < 0x3FE0_0000 {
        if ix < 0x3E40_0000 {
            if 1.0e300 + x > 1.0 { return x }
        }
        let t = x * x
        let (p, q) = fdlibmAsinRational(t)
        return x + x * (p / q)
    }
    let w0 = 1.0 - abs(x)
    let t0 = w0 * 0.5
    let (p, q) = fdlibmAsinRational(t0)
    let s = t0.squareRoot()
    let result: Double
    if ix >= 0x3FEF_3333 {
        let w = p / q
        result = fdlibmPio2Hi - (2.0 * (s + s * w) - fdlibmPio2Lo)
    } else {
        let w = fdlibmClearLowWord(s)
        let c = (t0 - w * w) / (s + w)
        let r = p / q
        let pp = 2.0 * s * r - (fdlibmPio2Lo - 2.0 * c)
        let qq = fdlibmPio4Hi - 2.0 * w
        result = fdlibmPio4Hi - (pp - qq)
    }
    return hx > 0 ? result : -result
}

func fdlibmAcos(_ x: Double) -> Double {
    let pi = 3.14159265358979311600e+00
    let hx = fdlibmHighWord(x)
    let ix = hx & 0x7FFF_FFFF
    if ix >= 0x3FF0_0000 {
        if (ix - 0x3FF0_0000) | Int32(bitPattern: fdlibmLowWord(x)) == 0 {
            return hx > 0 ? 0.0 : pi + 2.0 * fdlibmPio2Lo
        }
        return Double.nan
    }
    if ix < 0x3FE0_0000 {
        if ix <= 0x3C60_0000 { return fdlibmPio2Hi + fdlibmPio2Lo }
        let z = x * x
        let (p, q) = fdlibmAsinRational(z)
        let r = p / q
        return fdlibmPio2Hi - (x - (fdlibmPio2Lo - x * r))
    }
    if hx < 0 {
        let z = (1.0 + x) * 0.5
        let (p, q) = fdlibmAsinRational(z)
        let s = z.squareRoot()
        let r = p / q
        let w = r * s - fdlibmPio2Lo
        return pi - 2.0 * (s + w)
    }
    let z = (1.0 - x) * 0.5
    let s = z.squareRoot()
    let df = fdlibmClearLowWord(s)
    let c = (z - df * df) / (s + df)
    let (p, q) = fdlibmAsinRational(z)
    let r = p / q
    let w = r * s + c
    return 2.0 * (df + w)
}

private let fdlibmLn2Hi = Double(bitPattern: 0x3FE6_2E42_FEE0_0000)
private let fdlibmLn2Lo = Double(bitPattern: 0x3DEA_39EF_3579_3C76)
private let fdlibmInvLn2 = Double(bitPattern: 0x3FF7_1547_652B_82FE)
private let fdlibmExpP1 = Double(bitPattern: 0x3FC5_5555_5555_553E)
private let fdlibmExpP2 = Double(bitPattern: 0xBF66_C16C_16BE_BD93)
private let fdlibmExpP3 = Double(bitPattern: 0x3F11_566A_AF25_DE2C)
private let fdlibmExpP4 = Double(bitPattern: 0xBEBB_BD41_C5D2_6BF1)
private let fdlibmExpP5 = Double(bitPattern: 0x3E66_3769_72BE_A4D0)
private let fdlibmExpOverflow = Double(bitPattern: 0x4086_2E42_FEFA_39EF)
private let fdlibmExpUnderflow = Double(bitPattern: 0xC087_4910_D52D_3051)
private let fdlibmExpTwoPowMinus1000 = Double(bitPattern: 0x0170_0000_0000_0000)
private let fdlibmExpHuge = 1.0e300

private func fdlibmScaleExponent(_ y: Double, _ k: Int32) -> Double {
    let bits = y.bitPattern
    let hi = Int32(truncatingIfNeeded: bits >> 32) &+ (k << 20)
    let scaled = (UInt64(UInt32(bitPattern: hi)) << 32) | (bits & 0xFFFF_FFFF)
    return Double(bitPattern: scaled)
}

func fdlibmExp(_ x: Double) -> Double {
    let bits = x.bitPattern
    var hx = Int32(truncatingIfNeeded: bits >> 32)
    let xsb = (hx >> 31) & 1
    hx &= 0x7FFF_FFFF

    if hx >= 0x4086_2E42 {
        if hx >= 0x7FF0_0000 {
            if (hx & 0xF_FFFF) | Int32(bitPattern: UInt32(truncatingIfNeeded: bits)) != 0 {
                return x + x
            }
            return xsb == 0 ? x : 0.0
        }
        if x > fdlibmExpOverflow { return fdlibmExpHuge * fdlibmExpHuge }
        if x < fdlibmExpUnderflow { return fdlibmExpTwoPowMinus1000 * fdlibmExpTwoPowMinus1000 }
    }

    let k: Int32
    let reduced: Double
    let hi: Double
    let lo: Double
    if hx > 0x3FD6_2E42 {
        if hx < 0x3FF0_A2B2 {
            let sign = xsb == 0 ? 1.0 : -1.0
            hi = x - sign * fdlibmLn2Hi
            lo = sign * fdlibmLn2Lo
            k = 1 - xsb - xsb
        } else {
            let half: Double = xsb == 0 ? 0.5 : -0.5
            k = Int32(fdlibmInvLn2 * x + half)
            let t = Double(k)
            hi = x - t * fdlibmLn2Hi
            lo = t * fdlibmLn2Lo
        }
        reduced = hi - lo
    } else if hx < 0x3E30_0000 {
        if fdlibmExpHuge + x > 1.0 { return 1.0 + x }
        k = 0
        reduced = x
        hi = 0
        lo = 0
    } else {
        k = 0
        reduced = x
        hi = 0
        lo = 0
    }

    let t = reduced * reduced
    let c = reduced - t * (fdlibmExpP1 + t * (fdlibmExpP2 + t * (fdlibmExpP3 + t * (fdlibmExpP4 + t * fdlibmExpP5))))
    if k == 0 {
        return 1.0 - ((reduced * c) / (c - 2.0) - reduced)
    }
    var y = 1.0 - ((lo - (reduced * c) / (2.0 - c)) - hi)
    if k >= -1021 {
        return fdlibmScaleExponent(y, k)
    }
    y = fdlibmScaleExponent(y, k + 1000)
    return y * fdlibmExpTwoPowMinus1000
}
