import Foundation

public enum LeanCaptureVariancePlanner {
    public enum Variance: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
    }

    public static func compose(_ outer: Variance, with inner: Variance) -> Variance {
        if let tag = LeanParser.captureVarianceComposition(outer: UInt8(outer.rawValue), inner: UInt8(inner.rawValue)),
           let variance = Variance(rawValue: UInt64(tag)) {
            return variance
        }
        return fallback(outer, with: inner)
    }

    private static func fallback(_ outer: Variance, with inner: Variance) -> Variance {
        if outer == .invariant || inner == .invariant { return .invariant }
        return outer == inner ? .out : .in
    }
}
