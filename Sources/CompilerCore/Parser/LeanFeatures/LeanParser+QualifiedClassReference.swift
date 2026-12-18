enum QualifiedClassReferenceLookup: UInt64 {
    case scope = 0
    case packagePath = 1
    case classifierPath = 2
}

enum QualifiedClassReferenceCandidate: UInt8 {
    case ignored = 0
    case package = 1
    case classifier = 2
    case value = 3
    case blocker = 4

    init(_ kind: SymbolKind) {
        switch kind {
        case .function, .constructor: self = .ignored
        case .package: self = .package
        case .class, .interface, .object, .enumClass, .annotationClass: self = .classifier
        case .property, .field, .backingField, .local, .valueParameter: self = .value
        case .typeAlias, .typeParameter, .label: self = .blocker
        }
    }
}

enum QualifiedClassReferenceDecision: Equatable {
    case lookupPackagePath
    case appendPackage
    case bindClassifier(Int)
    case useValue
    case reject
}

extension LeanParser {
    static func qualifiedClassReference(
        _ lookup: QualifiedClassReferenceLookup,
        candidates: [QualifiedClassReferenceCandidate],
        shadowed: Bool = false
    ) -> QualifiedClassReferenceDecision? {
        guard let result = runScan(QualifiedClassReferenceInput(
            bytes: candidates.map(\.rawValue),
            lookup: lookup.rawValue,
            shadowed: shadowed ? 1 : 0
        )), result.words.count == 2 else { return nil }

        switch (result.words[0], result.words[1]) {
        case (0, 0): return .lookupPackagePath
        case (1, 0): return .appendPackage
        case let (2, index) where index < candidates.count: return .bindClassifier(Int(index))
        case (3, 0): return .useValue
        case (4, 0): return .reject
        default: return nil
        }
    }
}
