extension LeanParser {
    typealias JsStaticOrigin = LeanBindings.JsStaticValidation.Origin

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
            origin: origin,
            target: useSiteTarget.map(annotationUseSiteTargetCode),
            isMember: isMember,
            inCompanion: inCompanion,
            declarationPublic: visibility == .public,
            getterVisibility: getter.map { $0 == .public },
            setterVisibility: setter.map { $0 == .public },
            isConst: isConst
        )
        guard let result = jsStaticBinding?.call(input) else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let site: JsStaticPlan.Site = switch result.site {
        case nil: .ignored
        case .function, .property: .declaration
        case .getter: .getter
        case .setter: .setter
        }
        return JsStaticPlan(
            site: site,
            outsideCompanion: result.outsideCompanion,
            nonPublic: result.nonPublic,
            constProperty: result.constProperty
        )
    }
}
