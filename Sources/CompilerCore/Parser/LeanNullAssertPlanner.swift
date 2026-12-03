import Foundation

public enum LeanNullAssertPlanner {
    public struct Input: Equatable, Sendable {
        public var probeCannotBeNull: Bool
        public var hasMessage: Bool
        public var hasPrimitiveUnbox: Bool
        public var hasValueClassUnbox: Bool

        public init(probeCannotBeNull: Bool, hasMessage: Bool, hasPrimitiveUnbox: Bool, hasValueClassUnbox: Bool) {
            self.probeCannotBeNull = probeCannotBeNull
            self.hasMessage = hasMessage
            self.hasPrimitiveUnbox = hasPrimitiveUnbox
            self.hasValueClassUnbox = hasValueClassUnbox
        }

        var flags: UInt64 {
            (probeCannotBeNull ? 1 : 0)
                | (hasMessage ? 2 : 0)
                | (hasPrimitiveUnbox ? 4 : 0)
                | (hasValueClassUnbox ? 8 : 0)
        }
    }

    public enum ProbeRoute: UInt64, Equatable, Sendable {
        case skipProbe = 0
        case notnull = 1
        case notnullMsg = 2
    }

    public enum ResultRoute: UInt64, Equatable, Sendable {
        case copyOperand = 0
        case primitiveUnbox = 1
        case valueClassUnbox = 2
    }

    public struct Decision: Equatable, Sendable {
        public let probeRoute: ProbeRoute
        public let resultRoute: ResultRoute
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let encoded = LeanParser.nullAssertDecision(
            probeCannotBeNull: input.probeCannotBeNull ? 1 : 0, hasMessage: input.hasMessage ? 1 : 0,
            hasPrimitiveUnbox: input.hasPrimitiveUnbox ? 1 : 0, hasValueClassUnbox: input.hasValueClassUnbox ? 1 : 0
        ),
              let probe = ProbeRoute(rawValue: UInt64(encoded.probeRoute)),
              let result = ResultRoute(rawValue: UInt64(encoded.resultRoute))
        else { return nil }
        return Decision(probeRoute: probe, resultRoute: result)
    }

    public static func fallbackDecision(_ input: Input) -> Decision {
        let probe: ProbeRoute = input.probeCannotBeNull
            ? .skipProbe
            : (input.hasMessage ? .notnullMsg : .notnull)
        let result: ResultRoute = input.hasPrimitiveUnbox
            ? .primitiveUnbox
            : (input.hasValueClassUnbox ? .valueClassUnbox : .copyOperand)
        return Decision(probeRoute: probe, resultRoute: result)
    }

    public static func authoritativeDecision(_ input: Input) -> Decision {
        decision(input) ?? fallbackDecision(input)
    }
}
