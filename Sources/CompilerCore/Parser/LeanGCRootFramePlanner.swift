public enum LeanGCRootFramePlanner {
    private enum Source: UInt8 {
        case type
        case declaredGlobal
        case undeclaredGlobal
    }

    public static func isReferenceType(_ type: TypeKind?) -> Bool {
        classify(typeInput(type, source: .type, isThreadLocal: false))
    }

    public static func isGlobalRoot(
        declaredGlobal: KIRGlobal?,
        typeSystem: TypeSystem?,
        importedThreadLocal: () -> Bool,
        importedKind: () -> SymbolKind?
    ) -> Bool {
        if let declaredGlobal {
            let type = declaredGlobal.isThreadLocal ? nil : typeSystem?.kind(of: declaredGlobal.type)
            return classify(typeInput(type, source: .declaredGlobal, isThreadLocal: declaredGlobal.isThreadLocal))
        }
        let isThreadLocal = importedThreadLocal()
        let kind: UInt8 = switch isThreadLocal ? nil : importedKind() {
        case nil: 0
        case .object: 1
        case .property: 2
        case .field: 3
        case .backingField: 4
        case .package, .class, .interface, .enumClass, .annotationClass, .typeAlias, .function,
             .constructor, .typeParameter, .valueParameter, .local, .label: 5
        }
        return classify(GCRootClassificationInput(
            source: Source.undeclaredGlobal.rawValue, kind: kind, nullability: 0, isThreadLocal: isThreadLocal ? 1 : 0
        ))
    }

    private static func classify(_ input: GCRootClassificationInput) -> Bool {
        requireLeanResult(LeanParser.classifyGCRoot(input))
    }

    private static func typeInput(_ type: TypeKind?, source: Source, isThreadLocal: Bool) -> GCRootClassificationInput {
        let (kind, nullability): (UInt8, UInt8) = switch type {
        case nil: (0, 0)
        case .error: (1, 0)
        case .unit: (2, 0)
        case .nullableUnit: (3, 0)
        case .platformUnit: (4, 0)
        case .nothing: (5, 0)
        case .any: (6, 0)
        case .stringStruct: (7, 0)
        case .primitive(_, .nonNull): (8, 0)
        case .primitive(_, .nullable): (8, 1)
        case .primitive(_, .platformType): (8, 2)
        case .classType: (9, 0)
        case .typeParam: (10, 0)
        case .functionType: (11, 0)
        case .intersection: (12, 0)
        case .kClassType: (13, 0)
        }
        return GCRootClassificationInput(
            source: source.rawValue, kind: kind, nullability: nullability, isThreadLocal: isThreadLocal ? 1 : 0
        )
    }

    public static func slots(
        parameterIndices: [Int],
        expressionIDs: [Int32]
    ) -> (parameterSlots: [Int], expressionSlots: [Int])? {
        LeanParser.gcRootFrameSlots(parameterIndices: parameterIndices, expressionIDs: expressionIDs)
    }
}
