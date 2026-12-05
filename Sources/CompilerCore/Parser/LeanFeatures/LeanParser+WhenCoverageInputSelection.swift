import Foundation

enum WhenCoverageInputKind: UInt8, CaseIterable {
    case other = 0
    case booleanLiteral = 1
    case nullLiteral = 2
    case nameReference = 3
    case zeroArgumentMemberCall = 4
    case isCheck = 5
}

struct WhenCoverageInputActions: OptionSet {
    let rawValue: UInt8

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    static let trueCase = Self(rawValue: 1)
    static let falseCase = Self(rawValue: 2)
    static let nullCase = Self(rawValue: 4)
    static let symbolName = Self(rawValue: 8)
    static let positiveTypeCheck = Self(rawValue: 16)
    static let negatedTypeCheck = Self(rawValue: 32)
}

extension LeanParser {
    private static let whenCoverageInputSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_when_coverage_input_selection",
        as: WhenCoverageInputSelection.self
    )

    private typealias WhenCoverageInputSelection = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> Int32

    static func whenCoverageInputActions(
        kind: WhenCoverageInputKind,
        valueIsTrue: Bool = false,
        conditionTypeIsBoolean: Bool = false,
        checksSubject: Bool = false,
        hasTargetType: Bool = false,
        isNegated: Bool = false,
        isGuarded: Bool = false
    ) -> WhenCoverageInputActions? {
        guard let selection = whenCoverageInputSelectionEntry else { return nil }
        let result = selection(
            kind.rawValue,
            valueIsTrue ? 1 : 0,
            conditionTypeIsBoolean ? 1 : 0,
            checksSubject ? 1 : 0,
            hasTargetType ? 1 : 0,
            isNegated ? 1 : 0,
            isGuarded ? 1 : 0
        )
        guard (0 ... Int32(UInt8.max)).contains(result) else { return nil }
        return WhenCoverageInputActions(rawValue: UInt8(result))
    }
}
