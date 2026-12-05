struct ObjectDeclarationOwner: Sendable {
    enum Kind: UInt8, Sendable {
        case file = 0
        case function = 1
        case `class` = 2
        case `enum` = 3
        case `interface` = 4
        case object = 5
        case companionObject = 6
        case enumEntry = 7
        case annotationClass = 8
    }

    let kind: Kind
    var isLocal: Bool = false

    @discardableResult
    func diagnoseNamedObject(
        _ name: @autoclosure () -> String, range: SourceRange, diagnostics: DiagnosticEngine?
    ) -> Bool {
        guard rejectsObject(isCompanion: false) else { return false }
        diagnostics?.error(
            "KSWIFTK-SEMA-0429",
            "named object '\(name())' cannot be local. Try to use an anonymous object instead.",
            range: range
        )
        return true
    }

    @discardableResult
    func diagnoseCompanion(
        inside ownerName: @autoclosure () -> String, range: SourceRange, diagnostics: DiagnosticEngine?
    ) -> Bool {
        guard rejectsObject(isCompanion: true) else { return false }
        diagnostics?.error(
            "KSWIFTK-SEMA-0401",
            "modifier 'companion' is not applicable inside '\(ownerName())'.",
            range: range
        )
        return true
    }

    private func rejectsObject(isCompanion: Bool) -> Bool {
        LeanParser.rejectsObjectPosition(ownerKind: kind.rawValue, isLocalOwner: isLocal, isCompanion: isCompanion)
    }
}
