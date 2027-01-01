extension DataFlowSemaPhase {
    struct ImportedFieldOffsetEntry {
        let fqName: [InternedString]
        let offset: Int
    }

    struct ImportedVTableSlotEntry {
        let fqName: [InternedString]
        let arity: Int
        let isSuspend: Bool
        let slot: Int
        let typeSignature: String?
        let propertyAccessorKind: PropertyAccessorKind?
        let runtimeProviderLink: String?

        init(fqName: [InternedString], arity: Int, isSuspend: Bool, slot: Int,
             typeSignature: String?, propertyAccessorKind: PropertyAccessorKind?,
             runtimeProviderLink: String? = nil) {
            self.fqName = fqName
            self.arity = arity
            self.isSuspend = isSuspend
            self.slot = slot
            self.typeSignature = typeSignature
            self.propertyAccessorKind = propertyAccessorKind
            self.runtimeProviderLink = runtimeProviderLink
        }
    }

    struct ImportedITableSlotEntry {
        let fqName: [InternedString]
        let slot: Int
    }

    struct ImportedLibrarySymbolRecord {
        let kind: SymbolKind
        private(set) var visibility: Visibility = .public
        private(set) var constructorVisibilityInherited: Bool = false
        private(set) var callableBodyOrigin: KotlinCallableBodyOrigin = .unknown
        private(set) var mangledName: String = ""
        private(set) var fqName: [InternedString] = []
        private(set) var arity: Int = 0
        private(set) var isSuspend: Bool = false
        private(set) var isInline: Bool = false
        private(set) var isOperator: Bool = false
        private(set) var isInfix: Bool = false
        private(set) var isOverride: Bool = false
        private(set) var isMemberExtension: Bool = false
        private(set) var hasStableParameterNames: Bool = true
        private(set) var receiverOwnerFQName: [InternedString]? = nil
        private(set) var valueParameterIsVararg: [Bool] = []
        private(set) var valueParameterUnsafeVarianceTypeParameterIndices: [[Int]] = []
        private(set) var valueParameterAllowsNonLocalReturn: [Bool] = []
        private(set) var valueParameterHasDefaultValues: [Bool] = []
        private(set) var valueParameterCallsInPlaceKinds: [InvocationKind?] = []
        private(set) var contractImplicationEffects: [ContractImplicationEffect] = []
        private(set) var canThrow: Bool = false
        private(set) var valueParameterNames: [String] = []
        private(set) var parameterReceiverDslMarkers: [[String]] = []
        private(set) var reifiedTypeParameterIndices: Set<Int> = []
        private(set) var typeSignature: String? = nil
        private(set) var typeParameterUpperBoundsSignatures: [[String]] = []
        private(set) var callableTypeParameterSignatures: [String] = []
        private(set) var inputOnlyTypeParameterIndices: Set<Int> = []
        private(set) var defaultStubExternalLinkName: String? = nil
        private(set) var externalLinkName: String? = nil
        private(set) var declaredFieldCount: Int? = nil
        private(set) var declaredInstanceSizeWords: Int? = nil
        private(set) var declaredVtableSize: Int? = nil
        private(set) var declaredItableSize: Int? = nil
        private(set) var superFQName: [InternedString]? = nil
        private(set) var superFQNames: [[InternedString]]? = nil
        private(set) var companionObjectFQName: [InternedString]? = nil
        private(set) var fieldOffsets: [ImportedFieldOffsetEntry] = []
        private(set) var vtableSlots: [ImportedVTableSlotEntry] = []
        private(set) var itableSlots: [ImportedITableSlotEntry] = []
        private(set) var objectInitializerLinkName: String? = nil
        private(set) var companionInitializerLinkName: String? = nil
        private(set) var objectLazyInitializerLinkName: String? = nil
        private(set) var enumStaticInitLinkName: String? = nil
        private(set) var isDataClass: Bool = false
        private(set) var isOpenClass: Bool = false
        private(set) var isInnerClass: Bool = false
        private(set) var modality: MetadataModality = .final
        private(set) var isSealedClass: Bool = false
        private(set) var isFunInterface: Bool = false
        private(set) var isValueClass: Bool = false
        private(set) var isExpect: Bool = false
        private(set) var isActual: Bool = false
        private(set) var valueClassUnderlyingTypeSig: String? = nil
        private(set) var annotations: [MetadataAnnotationRecord] = []
        private(set) var sealedSubclassFQNames: [[InternedString]] = []
        private(set) var propertyReceiverTypeSignature: String? = nil
        private(set) var propertyGetterExternalLinkName: String? = nil
        private(set) var propertySetterExternalLinkName: String? = nil
        private(set) var propertySetterVisibility: Visibility? = nil
        private(set) var abiReturnTypeSignature: String? = nil
        private(set) var propertyGetterAbiReturnTypeSignature: String? = nil
        private(set) var isMutable: Bool = false
        private(set) var nominalTypeParametersSignature: String? = nil
        private(set) var ownerNominalTypeParametersSignature: String? = nil
        private(set) var nominalSupertypeSignatures: [String] = []
        private(set) var constValueLiteral: String? = nil
        private(set) var nominalTypeParameters: String? = nil
    }

    final class ImportedLibraryBinding {
        private(set) var record: ImportedLibrarySymbolRecord
        let symbol: SymbolID
        let metadataPath: String
        let inlineKIRDir: String?
        let isStdlibArtifact: Bool
        let isKlib: Bool
        private let materializeBody: (() -> ImportedLibrarySymbolRecord?)?
        private(set) var isMaterialized: Bool
        // One reference per binding; allocate the body box only for a demanded
        // compatibility read (or a failed decode, whose failure must remain known).
        private final class InspectedBody {
            let record: ImportedLibrarySymbolRecord?
            init(_ record: ImportedLibrarySymbolRecord?) { self.record = record }
        }
        private var inspectedBody: InspectedBody?

        init(
            record: ImportedLibrarySymbolRecord,
            symbol: SymbolID,
            metadataPath: String,
            inlineKIRDir: String?,
            isStdlibArtifact: Bool,
            isKlib: Bool = false,
            materializeBody: (() -> ImportedLibrarySymbolRecord?)? = nil
        ) {
            self.record = record
            self.symbol = symbol
            self.metadataPath = metadataPath
            self.inlineKIRDir = inlineKIRDir
            self.isStdlibArtifact = isStdlibArtifact
            self.isKlib = isKlib
            self.materializeBody = materializeBody
            self.isMaterialized = materializeBody == nil
        }

        var defersInlineBodyImport: Bool {
            materializeBody != nil
        }

        /// Layout compatibility can inspect a directly referenced producer's
        /// record before its lazy semantic binding has been applied. Do not
        /// move it into the materialized-signature normalization worklist.
        func recordForLayoutCompatibility() -> ImportedLibrarySymbolRecord? {
            if let inspectedBody { return inspectedBody.record }
            if isMaterialized { return record }
            let decoded = materializeBody?()
            inspectedBody = InspectedBody(decoded)
            return decoded
        }

        @discardableResult
        func materialize() -> ImportedLibrarySymbolRecord {
            guard !isMaterialized else { return record }
            let decoded: ImportedLibrarySymbolRecord?
            if let inspectedBody {
                decoded = inspectedBody.record
            } else {
                decoded = materializeBody?()
            }
            if let decoded {
                record = decoded
                inspectedBody = nil
            } else if inspectedBody == nil {
                inspectedBody = InspectedBody(nil)
            }
            isMaterialized = true
            return record
        }
    }
}
