import Foundation

package enum MetadataModality: String, Codable {
    case final
    case open
    case abstract
}

/// Producer evidence, not an inference from a linkage name or import flag.
package enum KotlinCallableBodyOrigin: String, Sendable {
    case unknown
    case compiledSource
    /// The symbol does not own an emitted Kotlin source body (e.g. a native stub).
    case noSourceBody
}

package struct MetadataRecord {
    package let kind: SymbolKind
    package let visibility: Visibility
    package let constructorVisibilityInherited: Bool
    package let callableBodyOrigin: KotlinCallableBodyOrigin
    let mangledName: String
    package let fqName: String
    package let arity: Int
    package let isSuspend: Bool
    package let isInline: Bool
    package let isOperator: Bool
    package let isInfix: Bool
    package let isOverride: Bool
    package let isMemberExtension: Bool
    let receiverOwnerFQName: String?
    let typeSignature: String?
    /// Upper-bound type signatures for callable type parameters, in declaration order.
    /// Empty entries preserve alignment when only a later type parameter is bounded.
    package let typeParameterUpperBoundsSignatures: [[String]]
    /// Type parameter references of a callable in declaration order, encoded as
    /// `T<rawID>` tokens (e.g. `T5023`) matching the encoding used inside type
    /// signatures. For member callables this is the full list, including the
    /// leading owner (class) type parameters. It preserves the declared order
    /// for parameters that never appear in the decoded signature ("phantom"
    /// parameters referenced only inside the body via explicit type arguments
    /// to other generic calls) and disambiguates parameters across overloads
    /// that share one FQ name.
    package let callableTypeParameterSignatures: [String]
    package let inputOnlyTypeParameterIndices: Set<Int>
    package let valueParameterIsVararg: [Bool]
    package let valueParameterUnsafeVarianceTypeParameterIndices: [[Int]]
    package let valueParameterAllowsNonLocalReturn: [Bool]
    package let valueParameterCallsInPlaceKinds: [InvocationKind?]
    package let contractImplicationEffects: [ContractImplicationEffect]
    package let valueParameterHasDefaultValues: [Bool]
    package let canThrow: Bool
    package let valueParameterNames: [String]
    package let parameterReceiverDslMarkers: [[String]]
    package let hasStableParameterNames: Bool
    package let reifiedTypeParameterIndices: Set<Int>
    let defaultStubExternalLinkName: String?
    let externalLinkName: String?
    package let declaredFieldCount: Int?
    package let declaredInstanceSizeWords: Int?
    let declaredVtableSize: Int?
    let declaredItableSize: Int?
    package let superFQName: String?
    package let companionObjectFQName: String?
    let fieldOffsets: String?
    let vtableSlots: String?
    let itableSlots: String?
    let objectInitializerLinkName: String?
    let companionInitializerLinkName: String?
    let objectLazyInitializerLinkName: String?
    package let enumStaticInitLinkName: String?

    package let isDataClass: Bool

    package let isOpenClass: Bool
    package let isInnerClass: Bool
    /// Declaration modality for classes and members. Final is omitted from the
    /// wire format so older artifacts remain compact and decode as final.
    package let modality: MetadataModality

    package let isSealedClass: Bool

    package let isFunInterface: Bool

    let annotations: [MetadataAnnotationRecord]

    package let isValueClass: Bool

    let valueClassUnderlyingTypeSig: String?

    let sealedSubclassFQNames: [String]

    let isExpect: Bool
    let isActual: Bool

    let propertyReceiverTypeSignature: String?
    let propertyGetterExternalLinkName: String?
    let propertySetterExternalLinkName: String?
    let propertySetterVisibility: Visibility?
    let abiReturnTypeSignature: String?
    let propertyGetterAbiReturnTypeSignature: String?
    package let isMutable: Bool
    let nominalTypeParametersSignature: String?
    let nominalSupertypeSignatures: [String]
    let constValueLiteral: String?
    let nominalTypeParameters: String?

    init(
        kind: SymbolKind,
        visibility: Visibility = .public,
        constructorVisibilityInherited: Bool = false,
        callableBodyOrigin: KotlinCallableBodyOrigin = .unknown,
        mangledName: String = "",
        fqName: String = "",
        arity: Int = 0,
        isSuspend: Bool = false,
        isInline: Bool = false,
        isOperator: Bool = false,
        isInfix: Bool = false,
        isOverride: Bool = false,
        isMemberExtension: Bool = false,
        receiverOwnerFQName: String? = nil,
        typeSignature: String? = nil,
        typeParameterUpperBoundsSignatures: [[String]] = [],
        callableTypeParameterSignatures: [String] = [],
        inputOnlyTypeParameterIndices: Set<Int> = [],
        valueParameterIsVararg: [Bool] = [],
        valueParameterUnsafeVarianceTypeParameterIndices: [[Int]] = [],
        valueParameterAllowsNonLocalReturn: [Bool] = [],
        valueParameterHasDefaultValues: [Bool] = [],
        valueParameterCallsInPlaceKinds: [InvocationKind?] = [],
        contractImplicationEffects: [ContractImplicationEffect] = [],
        canThrow: Bool = false,
        valueParameterNames: [String] = [],
        parameterReceiverDslMarkers: [[String]] = [],
        hasStableParameterNames: Bool = true,
        reifiedTypeParameterIndices: Set<Int> = [],
        defaultStubExternalLinkName: String? = nil,
        externalLinkName: String? = nil,
        declaredFieldCount: Int? = nil,
        declaredInstanceSizeWords: Int? = nil,
        declaredVtableSize: Int? = nil,
        declaredItableSize: Int? = nil,
        superFQName: String? = nil,
        companionObjectFQName: String? = nil,
        fieldOffsets: String? = nil,
        vtableSlots: String? = nil,
        itableSlots: String? = nil,
        objectInitializerLinkName: String? = nil,
        companionInitializerLinkName: String? = nil,
        objectLazyInitializerLinkName: String? = nil,
        enumStaticInitLinkName: String? = nil,
        isDataClass: Bool = false,
        isOpenClass: Bool = false,
        isInnerClass: Bool = false,
        modality: MetadataModality = .final,
        isSealedClass: Bool = false,
        isFunInterface: Bool = false,
        annotations: [MetadataAnnotationRecord] = [],
        isValueClass: Bool = false,
        valueClassUnderlyingTypeSig: String? = nil,
        sealedSubclassFQNames: [String] = [],
        isExpect: Bool = false,
        isActual: Bool = false,
        propertyReceiverTypeSignature: String? = nil,
        propertyGetterExternalLinkName: String? = nil,
        propertySetterExternalLinkName: String? = nil,
        propertySetterVisibility: Visibility? = nil,
        abiReturnTypeSignature: String? = nil,
        propertyGetterAbiReturnTypeSignature: String? = nil,
        isMutable: Bool = false,
        nominalTypeParametersSignature: String? = nil,
        nominalSupertypeSignatures: [String] = [],
        constValueLiteral: String? = nil,
        nominalTypeParameters: String? = nil
    ) {
        self.kind = kind
        self.visibility = visibility
        self.constructorVisibilityInherited = constructorVisibilityInherited
        self.callableBodyOrigin = callableBodyOrigin
        self.mangledName = mangledName
        self.fqName = fqName
        self.arity = arity
        self.isSuspend = isSuspend
        self.isInline = isInline
        self.isOperator = isOperator
        self.isInfix = isInfix
        self.isOverride = isOverride
        self.isMemberExtension = isMemberExtension
        self.receiverOwnerFQName = receiverOwnerFQName
        self.typeSignature = typeSignature
        self.typeParameterUpperBoundsSignatures = typeParameterUpperBoundsSignatures
        self.callableTypeParameterSignatures = callableTypeParameterSignatures
        self.inputOnlyTypeParameterIndices = inputOnlyTypeParameterIndices
        self.valueParameterIsVararg = valueParameterIsVararg
        self.valueParameterUnsafeVarianceTypeParameterIndices = valueParameterUnsafeVarianceTypeParameterIndices
        self.valueParameterAllowsNonLocalReturn = valueParameterAllowsNonLocalReturn
        self.valueParameterHasDefaultValues = valueParameterHasDefaultValues
        self.valueParameterCallsInPlaceKinds = valueParameterCallsInPlaceKinds
        self.contractImplicationEffects = contractImplicationEffects
        self.canThrow = canThrow
        self.valueParameterNames = valueParameterNames
        self.parameterReceiverDslMarkers = parameterReceiverDslMarkers
        self.hasStableParameterNames = hasStableParameterNames
        self.reifiedTypeParameterIndices = reifiedTypeParameterIndices
        self.defaultStubExternalLinkName = defaultStubExternalLinkName
        self.externalLinkName = externalLinkName
        self.declaredFieldCount = declaredFieldCount
        self.declaredInstanceSizeWords = declaredInstanceSizeWords
        self.declaredVtableSize = declaredVtableSize
        self.declaredItableSize = declaredItableSize
        self.superFQName = superFQName
        self.companionObjectFQName = companionObjectFQName
        self.fieldOffsets = fieldOffsets
        self.vtableSlots = vtableSlots
        self.itableSlots = itableSlots
        self.objectInitializerLinkName = objectInitializerLinkName
        self.companionInitializerLinkName = companionInitializerLinkName
        self.objectLazyInitializerLinkName = objectLazyInitializerLinkName
        self.enumStaticInitLinkName = enumStaticInitLinkName
        self.isDataClass = isDataClass
        self.isOpenClass = isOpenClass
        self.isInnerClass = isInnerClass
        self.modality = modality
        self.isSealedClass = isSealedClass
        self.isFunInterface = isFunInterface
        self.annotations = annotations
        self.isValueClass = isValueClass
        self.valueClassUnderlyingTypeSig = valueClassUnderlyingTypeSig
        self.sealedSubclassFQNames = sealedSubclassFQNames
        self.isExpect = isExpect
        self.isActual = isActual
        self.propertyReceiverTypeSignature = propertyReceiverTypeSignature
        self.propertyGetterExternalLinkName = propertyGetterExternalLinkName
        self.propertySetterExternalLinkName = propertySetterExternalLinkName
        self.propertySetterVisibility = propertySetterVisibility
        self.abiReturnTypeSignature = abiReturnTypeSignature
        self.propertyGetterAbiReturnTypeSignature = propertyGetterAbiReturnTypeSignature
        self.isMutable = isMutable
        self.nominalTypeParametersSignature = nominalTypeParametersSignature
        self.nominalSupertypeSignatures = nominalSupertypeSignatures
        self.constValueLiteral = constValueLiteral
        self.nominalTypeParameters = nominalTypeParameters
    }
}

public struct MetadataAnnotationRecord: Equatable, Codable {
    public let annotationFQName: String
    public let arguments: [String]
    public let useSiteTarget: String?
    public let retention: AnnotationRetentionKind?
    public let usageID: String?
    public let factorySymbol: SymbolID?
    public let factoryLinkName: String?

    public init(
        annotationFQName: String,
        arguments: [String] = [],
        useSiteTarget: String? = nil,
        retention: AnnotationRetentionKind? = nil,
        usageID: String? = nil,
        factorySymbol: SymbolID? = nil,
        factoryLinkName: String? = nil
    ) {
        self.annotationFQName = annotationFQName
        self.arguments = arguments
        self.useSiteTarget = useSiteTarget
        self.retention = retention
        self.usageID = usageID
        self.factorySymbol = factorySymbol
        self.factoryLinkName = factoryLinkName
    }
}

/// Offsets and lengths are UTF-8 bytes relative to the body section.
struct MetadataIndexEntry {
    let offset: Int
    let length: Int
    let compactRecord: CompactMetadataIndexRecord
    var record: MetadataRecord { compactRecord.record }
    var fqName: String { compactRecord.fqName }
    var nominalTypeParametersSignature: String? { compactRecord.nominalTypeParametersSignature }
    var hasCompleteInitializerInfo: Bool { compactRecord.hasCompleteInitializerInfo }
}

final class IndexedMetadataFile {
    let entries: [MetadataIndexEntry]

    private let data: Data
    private let bodyStart: Int
    private var decodedRecords: [Range<Int>: MetadataRecord] = [:]
    private lazy var entriesSortedByFQName = entries.indices.sorted {
        let left = entries[$0].fqName
        let right = entries[$1].fqName
        return left == right ? $0 < $1 : left < right
    }
    private lazy var entriesSortedByShortName: [Int] = {
        // Extract each suffix once, rather than traversing the qualified name
        // for both operands of every sort comparison.
        let names = entries.map { Self.shortName($0.fqName) }
        return names.indices.sorted {
            let left = names[$0]
            let right = names[$1]
            return left == right ? $0 < $1 : left < right
        }
    }()
    private lazy var entriesSortedByReceiverOwner = entries.indices.filter {
        entries[$0].compactRecord.receiverOwnerFQName?.isEmpty == false
    }.sorted {
        let left = entries[$0].compactRecord.receiverOwnerFQName!
        let right = entries[$1].compactRecord.receiverOwnerFQName!
        return left == right ? $0 < $1 : left < right
    }

    init?(data: Data) {
        guard data.starts(with: CompactMetadataIndex.magic),
              let parsed = CompactMetadataIndex.decode(data) else { return nil }
        self.data = data
        bodyStart = parsed.bodyStart
        entries = parsed.entries
    }

    private static func shortName(_ fqName: String) -> Substring {
        fqName.lastIndex(of: ".").map { fqName[fqName.index(after: $0)...] } ?? Substring(fqName)
    }

    private func lowerBound<Key: Comparable>(
        in sortedIndices: [Int],
        key: Key,
        value: (Int) -> Key
    ) -> Int {
        var lower = 0
        var upper = sortedIndices.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if value(sortedIndices[middle]) < key {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }

    private func equalRange<Key: Comparable>(
        in sorted: [Int], key: Key, value: (Int) -> Key
    ) -> Range<Int> {
        let lower = lowerBound(in: sorted, key: key, value: value)
        guard lower < sorted.count, value(sorted[lower]) == key else { return lower ..< lower }

        // Exact equal keys are contiguous in these sorted indexes. Probe near
        // the first match before widening the search for large overload sets.
        var last = lower
        var step = 1
        while step < sorted.count - last, value(sorted[last + step]) == key {
            last += step
            let remaining = sorted.count - last
            step = step > remaining / 2 ? remaining : step * 2
        }
        var left = last + 1
        var right = last + min(step, sorted.count - last)
        while left < right {
            let middle = left + (right - left) / 2
            if value(sorted[middle]) == key {
                left = middle + 1
            } else {
                right = middle
            }
        }
        return lower ..< left
    }

    func fQNameRange(matching fqName: String) -> Range<Int> {
        equalRange(in: entriesSortedByFQName, key: fqName) { entries[$0].fqName }
    }

    func fQNamePrefixRange(_ prefix: String) -> Range<Int> {
        let sorted = entriesSortedByFQName
        let lower = lowerBound(in: sorted, key: prefix) { entries[$0].fqName }
        var upper = lower
        while upper < sorted.count, entries[sorted[upper]].fqName.hasPrefix(prefix) {
            upper += 1
        }
        return lower ..< upper
    }

    func entryIndex(sortedByFQNameAt position: Int) -> Int {
        entriesSortedByFQName[position]
    }

    func entryIndex(sortedByShortNameAt position: Int) -> Int {
        entriesSortedByShortName[position]
    }

    func shortNameRange(matching name: String) -> Range<Int> {
        equalRange(in: entriesSortedByShortName, key: Substring(name)) { Self.shortName(entries[$0].fqName) }
    }

    func receiverOwnerRange(matching ownerFQName: String) -> Range<Int> {
        equalRange(in: entriesSortedByReceiverOwner, key: ownerFQName) {
            entries[$0].compactRecord.receiverOwnerFQName!
        }
    }

    func entryIndex(sortedByReceiverOwnerAt position: Int) -> Int {
        entriesSortedByReceiverOwner[position]
    }

    func nominalTypeParametersSignature(forFQName fqName: String) -> String? {
        for position in fQNameRange(matching: fqName) {
            let entry = entries[entryIndex(sortedByFQNameAt: position)]
            if let signature = entry.nominalTypeParametersSignature { return signature }
        }
        return nil
    }

    /// A validator receives the exact body text even when an earlier, unvalidated
    /// reader has populated the decoded record cache.
    func record(
        for entry: MetadataIndexEntry, validateBody: ((String) -> Bool)? = nil,
        onUnsupportedBodyFormat: ((MetadataDecoder.UnsupportedBodyFormat) -> Void)? = nil
    ) -> MetadataRecord? {
        guard entry.offset >= 0, entry.offset <= data.count - bodyStart,
              entry.length > 0, entry.length <= data.count - bodyStart - entry.offset
        else { return nil }
        let start = bodyStart + entry.offset
        let end = start + entry.length
        let extent = start ..< end
        if let cached = decodedRecords[extent] {
            if let validateBody {
                let valid = data.withUnsafeBytes { rawBytes -> Bool in
                    let bytes = rawBytes.bindMemory(to: UInt8.self)
                    let line = UnsafeBufferPointer(rebasing: bytes[start ..< end])
                    guard let text = String(bytes: line, encoding: .utf8) else { return false }
                    return validateBody(text)
                }
                guard valid else { return nil }
            }
            return cached
        }
        let record = data.withUnsafeBytes { rawBytes -> MetadataRecord? in
            let bytes = rawBytes.bindMemory(to: UInt8.self)
            let line = UnsafeBufferPointer(rebasing: bytes[start ..< end])
            return MetadataDecoder().decodeIndexRecordLine(
                line, validateBody: validateBody, onUnsupportedBodyFormat: onUnsupportedBodyFormat
            )
        }
        if let record {
            decodedRecords[extent] = record
        }
        return record
    }
}
