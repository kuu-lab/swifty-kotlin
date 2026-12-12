extension BuildASTPhase {
    enum ModifierSite: UInt64 {
        case localVal = 0
        case localVar = 1
        case function = 2
        case inlineFunction = 3
        case primaryParameter = 4
        case primaryProperty = 5
        case secondaryConstructor = 6
        case setter = 7
        case localInterface = 8

        init(parameterSite: ValueParameterSite, isProperty: Bool) {
            switch parameterSite {
            case let .function(inline):
                self = inline ? .inlineFunction : .function
            case .primaryConstructor:
                self = isProperty ? .primaryProperty : .primaryParameter
            case .secondaryConstructor:
                self = .secondaryConstructor
            case .setter:
                self = .setter
            }
        }
    }

    struct ModifierOccurrence {
        let keyword: Keyword
        let modifier: Modifiers?
        let range: SourceRange
        let followingRange: SourceRange?
        let code: UInt64

        init?(_ token: Token, followingRange: SourceRange? = nil) {
            guard case let .keyword(keyword) = token.kind else { return nil }
            let modifier = BuildASTPhase.modifier(for: keyword)
            switch (keyword, modifier) {
            case (.val, _): code = 29
            case (.var, _): code = 30
            case (_, let modifier?): code = UInt64(modifier.rawValue.trailingZeroBitCount)
            default: return nil
            }
            self.keyword = keyword
            self.modifier = modifier
            self.range = token.range
            self.followingRange = followingRange
        }
    }

    private enum ModifierDiagnosticKind: UInt64 {
        case repeated = 0
        case localInapplicable = 1
        case immutableLateinit = 2
        case valVar = 3
        case setterVararg = 4
        case inlineOnly = 5
        case abstractProperty = 6
        case parameterInapplicable = 7
        case conflict = 8
        case localInterfaceFunctionInapplicable = 9
        case localInterfaceClassInapplicable = 10
        case localInterfaceInapplicable = 11
    }

    static func diagnoseModifiers(
        _ entries: [ModifierOccurrence],
        at site: ModifierSite,
        diagnostics: DiagnosticEngine?
    ) {
        guard let diagnostics, let first = entries.first else { return }
        guard let plan = LeanParser.astModifierPlan([site.rawValue] + entries.map(\.code)) else {
            LeanParser.reportUnavailable(diagnostics, at: first.range)
            return
        }
        for offset in stride(from: 0, to: plan.count, by: 3) {
            guard plan[offset] < UInt64(entries.count),
                  let kind = ModifierDiagnosticKind(rawValue: plan[offset + 1]),
                  kind != .conflict || plan[offset + 2] < UInt64(entries.count)
            else {
                LeanParser.reportUnavailable(diagnostics, at: first.range)
                return
            }
            let entry = entries[Int(plan[offset])]
            let name = entry.keyword.rawValue
            let code: String
            let message: String
            switch kind {
            case .repeated:
                code = "KSWIFTK-SEMA-0448"
                message = "repeated '\(name)'."
            case .localInapplicable:
                code = "KSWIFTK-SEMA-0400"
                message = "modifier '\(name)' is not applicable to 'local variable'."
            case .immutableLateinit:
                code = "KSWIFTK-SEMA-0418"
                message = "'lateinit' modifier is allowed only on mutable properties."
            case .valVar:
                if site == .setter {
                    diagnostics.error("KSWIFTK-PARSE-0002", "Expected parameter name.", range: entry.range)
                    if let followingRange = entry.followingRange {
                        diagnostics.error("KSWIFTK-PARSE-0002", "Expected ')'.", range: followingRange)
                    }
                    continue
                }
                let target = site == .secondaryConstructor ? "secondary constructor parameter" : "function parameter"
                code = "KSWIFTK-SEMA-0444"
                message = "'\(name)' on \(target) is prohibited."
            case .setterVararg:
                code = "KSWIFTK-SEMA-0401"
                message = "modifier 'vararg' is not applicable inside 'setter'."
            case .inlineOnly:
                code = "KSWIFTK-SEMA-0449"
                message = "modifier is only allowed for function parameters of an inline function."
            case .abstractProperty:
                code = "KSWIFTK-SEMA-0450"
                message = "property in primary constructor cannot be declared as abstract."
            case .parameterInapplicable:
                code = "KSWIFTK-SEMA-0400"
                message = "modifier '\(name)' is not applicable to 'value parameter'."
            case .localInterfaceFunctionInapplicable:
                code = "KSWIFTK-SEMA-0401"
                message = "modifier '\(name)' is not applicable inside 'function'."
            case .localInterfaceClassInapplicable:
                code = "KSWIFTK-SEMA-0400"
                message = "modifier '\(name)' is not applicable to 'class'."
            case .localInterfaceInapplicable:
                code = "KSWIFTK-SEMA-0400"
                message = "modifier '\(name)' is not applicable to 'interface'."
            case .conflict:
                let partner = entries[Int(plan[offset + 2])].keyword.rawValue
                code = "KSWIFTK-SEMA-0402"
                message = "modifier '\(name)' is incompatible with '\(partner)'."
            }
            diagnostics.error(code, message, range: entry.range)
        }
    }
}
