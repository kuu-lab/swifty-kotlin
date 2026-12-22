enum KClassMemberCallPolicy {
    enum Receiver: UInt8 {
        case classLiteral = 0
        case value = 1
    }

    enum Member: UInt8 {
        case other = 0
        case java = 1
        case js = 2 // Retained for Lean wire compatibility.
        case javaClass = 3 // Retained for Lean wire compatibility.
        case properties = 4
        case objectInstance = 5
        case sealedSubclasses = 6
        case constructors = 7
        case isInstance = 8

        static func resolve(_ name: InternedString, knownNames: KnownCompilerNames) -> Self? {
            switch name {
            case knownNames.java: .java
            case knownNames.propertiesName: .properties
            case knownNames.objectInstance: .objectInstance
            case knownNames.sealedSubclasses: .sealedSubclasses
            case knownNames.constructors: .constructors
            case knownNames.isInstance: .isInstance
            default: nil
            }
        }
    }

    enum Projection: UInt8 {
        case invariant = 0
        case covariant = 1
        case contravariant = 2
        case star = 3
        case unknown = 4
    }

    enum Action: UInt8 {
        case ordinary = 0
        case java = 1
        case js = 2 // Retained for Lean wire compatibility.
        case javaClass = 3 // Retained for Lean wire compatibility.
        case properties = 4
        case objectInstance = 5
        case sealedSubclasses = 6
        case constructors = 7
        case isInstance = 8
    }

    enum ArgumentType: UInt8 {
        case receiverArgument = 0
        case any = 1
    }

    struct Plan: Equatable {
        let action: Action
        let argumentType: ArgumentType
    }

    static func plan(
        receiver: Receiver,
        member: Member,
        argumentCount: Int,
        projection: Projection,
        receiverNonNull: Bool
    ) -> Plan? {
        guard let result = LeanParser.kClassMemberCall(KClassMemberCallInput(
            receiver: receiver.rawValue,
            member: member.rawValue,
            argumentCount: UInt8(clamping: argumentCount),
            projection: projection.rawValue,
            receiverNonNull: receiverNonNull ? 1 : 0
        )), let action = Action(rawValue: result.action),
              let argumentType = ArgumentType(rawValue: result.argumentType)
        else {
            return nil
        }
        return Plan(action: action, argumentType: argumentType)
    }

    static func plan(
        receiver: Receiver,
        member: Member,
        argumentCount: Int,
        projection: Projection,
        receiverNonNull: Bool,
        diagnostics: DiagnosticEngine,
        range: SourceRange
    ) -> Plan? {
        guard let plan = plan(
            receiver: receiver,
            member: member,
            argumentCount: argumentCount,
            projection: projection,
            receiverNonNull: receiverNonNull
        ) else {
            LeanParser.reportUnavailable(diagnostics, at: range)
            return nil
        }
        return plan
    }
}
