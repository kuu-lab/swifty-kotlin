import Foundation

extension LeanParser {
    private static let multiDollarInterpolationEntry = featureSymbol("kswiftk_lean_parser_multi_dollar_interpolation", as: MultiDollarInterpolation.self)

    private typealias MultiDollarInterpolation = @convention(c) (UInt, UInt, UInt8) -> UInt64

    enum MultiDollarInterpolationKind {
        case literal
        case expression
        case simpleName
    }

    struct MultiDollarInterpolationDecision {
        let kind: MultiDollarInterpolationKind
        let literalDollars: Int
        let consumedLength: Int
    }

    static func multiDollarInterpolation(
        requiredWidth: Int, consecutiveDollars: Int, followingByteKind: UInt8
    ) -> MultiDollarInterpolationDecision? {
        guard let multiDollarInterpolationCall = multiDollarInterpolationEntry,
              let required = UInt(exactly: requiredWidth),
              let runLength = UInt(exactly: consecutiveDollars)
        else {
            return nil
        }

        let packed = multiDollarInterpolationCall(required, runLength, followingByteKind)
        guard let literalDollars = Int(exactly: packed >> 2) else {
            return nil
        }
        let kind: MultiDollarInterpolationKind
        switch packed & 3 {
        case 0: kind = .literal
        case 1: kind = .expression
        case 2: kind = .simpleName
        default: return nil
        }
        let consumedLength: Int
        switch kind {
        case .expression: consumedLength = consecutiveDollars + 1
        case .literal, .simpleName: consumedLength = consecutiveDollars
        }
        return MultiDollarInterpolationDecision(
            kind: kind,
            literalDollars: literalDollars,
            consumedLength: consumedLength
        )
    }
}
