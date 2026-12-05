enum JsExportDeclarationKind: UInt8 {
    case other = 0
    case function = 1
    case property = 2
    case classLike = 3
    case constructor = 4
}

enum JsExportDeclarationSite {
    case declaration(isTopLevel: Bool, fileExported: Bool, explicitlyExported: Bool)
    case member(visibility: Visibility)
}

enum JsExportDeclarationCheck: UInt8 {
    case none = 0
    case function = 1
    case property = 2
    case members = 3
    case constructorParameters = 4
}

enum JsExportFunctionCheck: UInt8 {
    case suspendDiagnostic = 1
    case parameters = 2
    case returnType = 3
}

extension LeanParser {
    static func jsExportDeclarationCheck(
        kind: JsExportDeclarationKind,
        site: JsExportDeclarationSite
    ) -> JsExportDeclarationCheck? {
        let input: JsExportDeclarationPlanInput
        switch site {
        case let .declaration(isTopLevel, fileExported, explicitlyExported):
            input = JsExportDeclarationPlanInput(
                kind: kind.rawValue,
                isMember: 0,
                visibility: 0,
                isTopLevel: isTopLevel ? 1 : 0,
                fileExported: fileExported ? 1 : 0,
                explicitlyExported: explicitlyExported ? 1 : 0
            )
        case let .member(visibility):
            let visibilityCode: UInt8 = switch visibility {
            case .private: 0
            case .internal: 1
            case .protected: 2
            case .public: 3
            }
            input = JsExportDeclarationPlanInput(
                kind: kind.rawValue, isMember: 1, visibility: visibilityCode,
                isTopLevel: 0, fileExported: 0, explicitlyExported: 0
            )
        }
        guard let result = bindings?.scalars.jsExportDeclarationPlan.call(input) else { return nil }
        return JsExportDeclarationCheck(rawValue: result.check)
    }

    static func jsExportFunctionChecks(isSuspend: Bool) -> [JsExportFunctionCheck]? {
        guard let result = bindings?.scalars.jsExportFunctionChecks.call(
            JsExportFunctionChecksInput(isSuspend: isSuspend ? 1 : 0)
        ) else { return nil }
        var checks: [JsExportFunctionCheck] = []
        for code in [result.first, result.second, result.third] where code != 0 {
            guard let check = JsExportFunctionCheck(rawValue: code) else { return nil }
            checks.append(check)
        }
        return checks
    }
}
