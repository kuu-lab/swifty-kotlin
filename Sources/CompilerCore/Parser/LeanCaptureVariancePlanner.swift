import Foundation

public enum LeanCaptureVariancePlanner {
    public enum Variance: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
    }

    public static func compose(_ outer: Variance, with inner: Variance) -> Variance {
        let flags = outer.rawValue + (inner.rawValue << 2)
        if let raw = LeanParser.captureVarianceComposition(flags: flags),
           let variance = Variance(rawValue: raw) {
            return variance
        }
        return fallback(outer, with: inner)
    }

    private static func fallback(_ outer: Variance, with inner: Variance) -> Variance {
        if outer == .invariant || inner == .invariant { return .invariant }
        return outer == inner ? .out : .in
    }
}
