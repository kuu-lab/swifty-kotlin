extension LeanParser {
    enum JsStaticOrigin: UInt8 {
        case function = 1, property = 2, getter = 3, setter = 4
    }

    struct JsStaticPlan {
        enum Site: UInt8 {
            case ignored = 0, declaration = 1, getter = 2, setter = 3
        }

        let site: Site
        let outsideCompanion: Bool
        let nonPublic: Bool
        let constProperty: Bool
    }

    private static let jsStaticBinding = JsStaticValidationScalar(resolve: resolveFeatureSymbol)

    static func jsStaticPlan(
        origin: JsStaticOrigin,
        useSiteTarget: String? = nil,
        isMember: Bool,
        inCompanion: Bool,
        visibility: Visibility,
        getter: Visibility? = nil,
        setter: Visibility? = nil,
        isConst: Bool = false,
        diagnostics: DiagnosticEngine,
        at range: SourceRange
    ) -> JsStaticPlan? {
        let input = JsStaticValidationInput(
            origin: origin.rawValue,
            target: useSiteTarget.map(annotationUseSiteTargetCode) ?? .max,
            isMember: isMember ? 1 : 0,
            inCompanion: inCompanion ? 1 : 0,
            declarationPublic: visibility == .public ? 1 : 0,
            getterVisibility: getter.map { $0 == .public ? 1 : 2 } ?? 0,
            setterVisibility: setter.map { $0 == .public ? 1 : 2 } ?? 0,
            isConst: isConst ? 1 : 0
        )
        guard let result = jsStaticBinding?.call(input),
              let site = JsStaticPlan.Site(rawValue: result.site),
              result.diagnostics <= 7
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return JsStaticPlan(
            site: site,
            outsideCompanion: result.diagnostics & 1 != 0,
            nonPublic: result.diagnostics & 2 != 0,
            constProperty: result.diagnostics & 4 != 0
        )
    }
}
