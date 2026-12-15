extension LeanParser {
    enum CompoundScopeRole: UInt8 {
        case excluded = 0
        case shadows = 1
        case property = 2
        case singleton = 3
    }

    enum CompoundScopeReceiverAction: UInt8 {
        case skip = 0
        case blocked = 1
        case rememberNullable = 2
        case select = 3
    }

    enum CompoundScopeTargetKind: UInt8 {
        case none = 0
        case implicitProperty = 1
        case lexicalProperty = 2
        case singleton = 3
    }

    enum CompoundScopeDiagnostic: UInt8 {
        case unresolved = 0
        case dslMarker = 1
        case backingField = 2
    }

    static func compoundScopeCandidate(
        kind: SymbolKind, owner: SymbolKind?, hasReceiver: Bool, explicitlyImported: Bool
    ) -> (role: CompoundScopeRole, isObjectProperty: Bool) {
        let kindCode: UInt8 = switch kind {
        case .property: 1
        case .object: 2
        default: 0
        }
        let ownerCode: UInt8 = switch owner {
        case nil: 0
        case .package: 1
        case .object: 2
        case .class, .interface: 3
        default: 4
        }
        guard let result = bindings?.scalars.compoundScopeCandidate.call(.init(
            kind: kindCode,
            ownerKind: ownerCode,
            hasReceiver: hasReceiver ? 1 : 0,
            explicitlyImported: explicitlyImported ? 1 : 0
        )), let role = CompoundScopeRole(rawValue: result.role), result.objectProperty <= 1 else {
            preconditionFailure("Lean compound assignment scope candidate classification is unavailable")
        }
        return (role, result.objectProperty == 1)
    }

    static func compoundScopeMatchesExplicitImport(_ declaration: ImportDecl, name: InternedString) -> Bool {
        guard let result = bindings?.scalars.compoundScopeImport.call(.init(
            wildcard: declaration.isWildcard ? 1 : 0,
            hasAlias: declaration.alias != nil ? 1 : 0,
            aliasMatches: declaration.alias == name ? 1 : 0,
            pathNameMatches: declaration.path.last == name ? 1 : 0
        )), result.eligible <= 1 else {
            preconditionFailure("Lean compound assignment import matching is unavailable")
        }
        return result.eligible == 1
    }

    static func compoundScopeReceiverAction(
        blocked: Bool, nullable: Bool, alreadyRemembered: Bool
    ) -> CompoundScopeReceiverAction {
        guard let result = bindings?.scalars.compoundScopeReceiver.call(.init(
            blocked: blocked ? 1 : 0,
            nullable: nullable ? 1 : 0,
            alreadyRemembered: alreadyRemembered ? 1 : 0
        )), let action = CompoundScopeReceiverAction(rawValue: result.action) else {
            preconditionFailure("Lean compound assignment receiver selection is unavailable")
        }
        return action
    }

    static func compoundScopeTarget(
        hasImplicit: Bool, hasProperty: Bool, hasSingleton: Bool, dslBlocked: Bool, backingField: Bool
    ) -> (kind: CompoundScopeTargetKind, diagnostic: CompoundScopeDiagnostic) {
        guard let result = bindings?.scalars.compoundScopeTarget.call(.init(
            hasImplicit: hasImplicit ? 1 : 0,
            hasProperty: hasProperty ? 1 : 0,
            hasSingleton: hasSingleton ? 1 : 0,
            dslBlocked: dslBlocked ? 1 : 0,
            backingField: backingField ? 1 : 0
        )), let target = CompoundScopeTargetKind(rawValue: result.chosenTarget),
              let diagnostic = CompoundScopeDiagnostic(rawValue: result.diagnostic)
        else {
            preconditionFailure("Lean compound assignment target selection is unavailable")
        }
        return (target, diagnostic)
    }
}
