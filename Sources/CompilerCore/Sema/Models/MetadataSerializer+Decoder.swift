import Foundation

final class MetadataDecoder {
    enum UnsupportedBodyFormat {
        case schema
        case annotationLiterals
    }

    init() {}

    func decode(_ data: Data) -> [MetadataRecord] {
        if data.starts(with: CompactMetadataIndex.magic) {
            guard let indexed = IndexedMetadataFile(data: data) else { return [] }
            return indexed.entries.compactMap { indexed.record(for: $0) }
        }
        guard let content = String(data: data, encoding: .utf8) else { return [] }
        return decode(content)
    }

    func decode(_ content: String, onUnsupportedBodyFormat: ((UnsupportedBodyFormat) -> Void)? = nil) -> [MetadataRecord] {
        let firstLine = content.split(
            maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: \.isNewline
        ).first?.trimmingCharacters(in: .whitespacesAndNewlines)
        if firstLine == "kklib-metadata-v2" {
            // The retired outer v2 container is not a raw record body.
            return []
        }
        var records: [MetadataRecord] = []
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("symbols=") {
                continue
            }
            let parts = line.split(separator: " ").map(String.init)
            guard let kindToken = parts.first,
                  let kind = symbolKindFromMetadata(kindToken)
            else {
                continue
            }
            let mangledName = parts.count > 1 ? parts[1] : ""

            var rec = MutableMetadataRecord()

            for part in parts.dropFirst() {
                guard let separatorIndex = part.firstIndex(of: "=") else {
                    continue
                }
                let key = String(part[..<separatorIndex])
                let value = String(part[part.index(after: separatorIndex)...])
                applyKeyValuePart(key: key, value: value, into: &rec)
            }

            guard !rec.fqName.isEmpty else {
                continue
            }
            // Every supported compact writer emits this explicit inner schema.
            guard rec.schemaVersion == "v1" else {
                onUnsupportedBodyFormat?(.schema)
                continue
            }
            guard !rec.hasUnsupportedAnnotationLiterals else {
                onUnsupportedBodyFormat?(.annotationLiterals)
                continue
            }
            records.append(makeRecord(kind: kind, mangledName: mangledName, rec: rec))
        }
        return records
    }

    func decodeIndexRecordLine(
        _ bytes: UnsafeBufferPointer<UInt8>, validateBody: ((String) -> Bool)? = nil,
        onUnsupportedBodyFormat: ((UnsupportedBodyFormat) -> Void)? = nil
    ) -> MetadataRecord? {
        guard let validated = String(bytes: bytes, encoding: .utf8),
              validateBody?(validated) != false else { return nil }
        var cursor = 0
        var end = bytes.count
        func isWhitespace(_ byte: UInt8) -> Bool {
            byte == 0x20 || (0x09 ... 0x0D).contains(byte)
        }
        while cursor < end, isWhitespace(bytes[cursor]) { cursor += 1 }
        while end > cursor, isWhitespace(bytes[end - 1]) { end -= 1 }
        if cursor < end, bytes[cursor] >= 0x80 || bytes[end - 1] >= 0x80 {
            var unsupportedFormat: UnsupportedBodyFormat?
            let record = decode(
                String(decoding: UnsafeBufferPointer(rebasing: bytes[cursor ..< end]), as: UTF8.self),
                onUnsupportedBodyFormat: { if unsupportedFormat == nil { unsupportedFormat = $0 } }
            ).first
            if let unsupportedFormat {
                onUnsupportedBodyFormat?(unsupportedFormat)
                return nil
            }
            return record
        }
        var mayContainNewline = false
        func nextToken() -> Range<Int>? {
            while cursor < end, bytes[cursor] == 0x20 { cursor += 1 }
            guard cursor < end else { return nil }
            let start = cursor
            while cursor < end, bytes[cursor] != 0x20 {
                let byte = bytes[cursor]
                // ASCII line separators, or terminal UTF-8 bytes of NEL/LS/PS.
                // The validated String decides actual Character boundaries.
                if (0x0A ... 0x0D).contains(byte) || byte == 0x85 || byte == 0xA8 || byte == 0xA9 {
                    mayContainNewline = true
                }
                cursor += 1
            }
            return start ..< cursor
        }
        func string(_ range: Range<Int>) -> String {
            String(decoding: UnsafeBufferPointer(rebasing: bytes[range]), as: UTF8.self)
        }
        guard let kindRange = nextToken(), let kind = symbolKindFromMetadata(string(kindRange)) else {
            return nil
        }
        var mangledName = ""
        var isFirstPart = true
        var rec = MutableMetadataRecord()
        while let range = nextToken() {
            if isFirstPart {
                mangledName = string(range)
                isFirstPart = false
            }
            var separator = range.lowerBound
            while separator < range.upperBound, bytes[separator] != 0x3D { separator += 1 }
            guard separator < range.upperBound else { continue }
            applyKeyValuePart(
                key: string(range.lowerBound ..< separator),
                value: string(separator + 1 ..< range.upperBound),
                into: &rec
            )
        }
        guard !rec.fqName.isEmpty else { return nil }
        guard rec.schemaVersion == "v1" else {
            onUnsupportedBodyFormat?(.schema)
            return nil
        }
        if mayContainNewline {
            let lines = validated.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            if lines.count == 2,
               !lines[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let first = lines[0].trimmingCharacters(in: .whitespacesAndNewlines)
                // Only an ordinary, already valid first record can replace
                // a successful byte parse. Never interpret nested v2 headers.
                if let token = first.split(separator: " ", maxSplits: 1).first,
                   symbolKindFromMetadata(String(token)) != nil {
                    var unsupportedFormat: UnsupportedBodyFormat?
                    let firstRecord = decode(first, onUnsupportedBodyFormat: { unsupportedFormat = $0 }).first
                    if let unsupportedFormat {
                        onUnsupportedBodyFormat?(unsupportedFormat)
                        return nil
                    }
                    if let firstRecord { return firstRecord }
                }
            }
        }
        guard !rec.hasUnsupportedAnnotationLiterals else {
            onUnsupportedBodyFormat?(.annotationLiterals)
            return nil
        }
        return makeRecord(kind: kind, mangledName: mangledName, rec: rec)
    }

    private func makeRecord(kind: SymbolKind, mangledName: String, rec: MutableMetadataRecord) -> MetadataRecord {
        return MetadataRecord(
            kind: kind,
            visibility: rec.visibility,
            constructorVisibilityInherited: rec.constructorVisibilityInherited,
            callableBodyOrigin: kind == .function ? rec.callableBodyOrigin : .unknown,
            mangledName: mangledName,
            fqName: rec.fqName,
            arity: rec.arity,
            isSuspend: rec.isSuspend,
            isInline: rec.isInline,
            isOperator: rec.isOperator,
            isInfix: rec.isInfix,
            isOverride: rec.isOverride,
            isMemberExtension: rec.isMemberExtension,
            receiverOwnerFQName: rec.receiverOwnerFQName,
            typeSignature: rec.typeSignature,
            typeParameterUpperBoundsSignatures: rec.typeParameterUpperBoundsSignatures,
            callableTypeParameterSignatures: rec.callableTypeParameterSignatures,
            inputOnlyTypeParameterIndices: rec.inputOnlyTypeParameterIndices,
            valueParameterIsVararg: rec.valueParameterIsVararg,
            valueParameterUnsafeVarianceTypeParameterIndices: rec.valueParameterUnsafeVarianceTypeParameterIndices,
            valueParameterAllowsNonLocalReturn: rec.valueParameterAllowsNonLocalReturn,
            valueParameterHasDefaultValues: rec.valueParameterHasDefaultValues,
            valueParameterCallsInPlaceKinds: rec.valueParameterCallsInPlaceKinds,
            contractImplicationEffects: rec.contractImplicationEffects,
            canThrow: rec.canThrow,
            valueParameterNames: rec.valueParameterNames,
            parameterReceiverDslMarkers: rec.parameterReceiverDslMarkers,
            hasStableParameterNames: rec.hasStableParameterNames,
            reifiedTypeParameterIndices: rec.reifiedTypeParameterIndices,
            defaultStubExternalLinkName: rec.defaultStubExternalLinkName,
            externalLinkName: rec.externalLinkName,
            declaredFieldCount: rec.declaredFieldCount,
            declaredInstanceSizeWords: rec.declaredInstanceSizeWords,
            declaredVtableSize: rec.declaredVtableSize,
            declaredItableSize: rec.declaredItableSize,
            superFQName: rec.superFQName,
            companionObjectFQName: rec.companionObjectFQName,
            fieldOffsets: rec.fieldOffsets,
            vtableSlots: rec.vtableSlots,
            itableSlots: rec.itableSlots,
            objectInitializerLinkName: rec.objectInitializerLinkName,
            companionInitializerLinkName: rec.companionInitializerLinkName,
            objectLazyInitializerLinkName: rec.objectLazyInitializerLinkName,
            enumStaticInitLinkName: rec.enumStaticInitLinkName,
            isDataClass: rec.isDataClass,
            isOpenClass: rec.isOpenClass,
            isInnerClass: rec.isInnerClass,
            modality: rec.modality,
            isSealedClass: rec.isSealedClass,
            isFunInterface: rec.isFunInterface,
            annotations: rec.annotations,
            isValueClass: rec.isValueClass,
            valueClassUnderlyingTypeSig: rec.valueClassUnderlyingTypeSig,
            sealedSubclassFQNames: rec.sealedSubclassFQNames,
            isExpect: rec.isExpect,
            isActual: rec.isActual,
            propertyReceiverTypeSignature: rec.propertyReceiverTypeSignature,
            propertyGetterExternalLinkName: rec.propertyGetterExternalLinkName,
            propertySetterExternalLinkName: rec.propertySetterExternalLinkName,
            propertySetterVisibility: rec.propertySetterVisibility,
            abiReturnTypeSignature: rec.abiReturnTypeSignature,
            propertyGetterAbiReturnTypeSignature: rec.propertyGetterAbiReturnTypeSignature,
            isMutable: rec.isMutable,
            nominalTypeParametersSignature: rec.nominalTypeParametersSignature,
            nominalSupertypeSignatures: rec.nominalSupertypeSignatures,
            constValueLiteral: rec.constValueLiteral,
            nominalTypeParameters: rec.nominalTypeParameters
        )
    }

    private struct MutableMetadataRecord {
        var fqName: String = ""
        var visibility: Visibility = .public
        var constructorVisibilityInherited: Bool = false
        var callableBodyOrigin: KotlinCallableBodyOrigin = .unknown
        var arity: Int = 0
        var isSuspend: Bool = false
        var isInline: Bool = false
        var isOperator: Bool = false
        var isInfix: Bool = false
        var isOverride: Bool = false
        var isMemberExtension: Bool = false
        var receiverOwnerFQName: String?
        var typeSignature: String?
        var callableTypeParameterSignatures: [String] = []
        var inputOnlyTypeParameterIndices: Set<Int> = []
        var valueParameterIsVararg: [Bool] = []
        var valueParameterUnsafeVarianceTypeParameterIndices: [[Int]] = []
        var valueParameterAllowsNonLocalReturn: [Bool] = []
        var valueParameterHasDefaultValues: [Bool] = []
        var valueParameterCallsInPlaceKinds: [InvocationKind?] = []
        var contractImplicationEffects: [ContractImplicationEffect] = []
        var canThrow: Bool = false
        var valueParameterNames: [String] = []
        var parameterReceiverDslMarkers: [[String]] = []
        var hasStableParameterNames: Bool = true
        var reifiedTypeParameterIndices: Set<Int> = []
        var defaultStubExternalLinkName: String?
        var externalLinkName: String?
        var declaredFieldCount: Int?
        var declaredInstanceSizeWords: Int?
        var declaredVtableSize: Int?
        var declaredItableSize: Int?
        var superFQName: String?
        var companionObjectFQName: String?
        var fieldOffsets: String?
        var vtableSlots: String?
        var itableSlots: String?
        var objectInitializerLinkName: String?
        var companionInitializerLinkName: String?
        var objectLazyInitializerLinkName: String?
        var enumStaticInitLinkName: String?
        var isDataClass: Bool = false
        var isOpenClass: Bool = false
        var isInnerClass: Bool = false
        var modality: MetadataModality = .final
        var isSealedClass: Bool = false
        var isFunInterface: Bool = false
        var isValueClass: Bool = false
        var valueClassUnderlyingTypeSig: String?
        var annotations: [MetadataAnnotationRecord] = []
        var hasUnsupportedAnnotationLiterals = false
        var sealedSubclassFQNames: [String] = []
        var isExpect: Bool = false
        var isActual: Bool = false
        var propertyReceiverTypeSignature: String?
        var propertyGetterExternalLinkName: String?
        var propertySetterExternalLinkName: String?
        var propertySetterVisibility: Visibility?
        var abiReturnTypeSignature: String?
        var propertyGetterAbiReturnTypeSignature: String?
        var isMutable: Bool = false
        var nominalTypeParametersSignature: String?
        var nominalSupertypeSignatures: [String] = []
        var constValueLiteral: String?
        var nominalTypeParameters: String?
        var typeParameterUpperBoundsSignatures: [[String]] = []
        var schemaVersion: String?
    }

    private static let booleanFlagKeys: [String: WritableKeyPath<MutableMetadataRecord, Bool> & Sendable] = [
        "constructorVisibilityInherited": \.constructorVisibilityInherited,
        "suspend": \.isSuspend,
        "inline": \.isInline,
        "infix": \.isInfix,
        "operator": \.isOperator,
        "override": \.isOverride,
        "memberExtension": \.isMemberExtension,
        "canThrow": \.canThrow,
        "dataClass": \.isDataClass,
        "openClass": \.isOpenClass,
        "innerClass": \.isInnerClass,
        "sealedClass": \.isSealedClass,
        "funInterface": \.isFunInterface,
        "valueClass": \.isValueClass,
        "expect": \.isExpect,
        "actual": \.isActual,
        "mutable": \.isMutable,
    ]

    private static let optionalStringKeys: [String: WritableKeyPath<MutableMetadataRecord, String?> & Sendable] = [
        "receiverFq": \.receiverOwnerFQName,
        "defaultLink": \.defaultStubExternalLinkName,
        "sig": \.typeSignature,
        "link": \.externalLinkName,
        "superFq": \.superFQName,
        "typeParamsSig": \.nominalTypeParametersSignature,
        "companionFq": \.companionObjectFQName,
        "fieldOffsets": \.fieldOffsets,
        "vtableSlots": \.vtableSlots,
        "itableSlots": \.itableSlots,
        "typeParams": \.nominalTypeParameters,
        "objectInitLink": \.objectInitializerLinkName,
        "companionInitLink": \.companionInitializerLinkName,
        "objectLazyInitLink": \.objectLazyInitializerLinkName,
        "enumStaticInitLink": \.enumStaticInitLinkName,
        "valueUnderlying": \.valueClassUnderlyingTypeSig,
        "recv": \.propertyReceiverTypeSignature,
        "getterLink": \.propertyGetterExternalLinkName,
        "setterLink": \.propertySetterExternalLinkName,
        "getterAbiSig": \.propertyGetterAbiReturnTypeSignature,
        "const": \.constValueLiteral,
        "abiSig": \.abiReturnTypeSignature,
    ]

    private func applyKeyValuePart(key: String, value: String, into record: inout MutableMetadataRecord) {
        if let flag = Self.booleanFlagKeys[key] {
            record[keyPath: flag] = value == "1" || value == "true"
            return
        }
        if let field = Self.optionalStringKeys[key] {
            record[keyPath: field] = value.isEmpty ? nil : value
            return
        }
        switch key {
        case "callableBodyOrigin":
            record.callableBodyOrigin = KotlinCallableBodyOrigin(rawValue: value) ?? .unknown
        case "fq":
            record.fqName = value
        case "visibility":
            record.visibility = switch value {
            case "public": .public
            case "private": .private
            case "internal": .internal
            case "protected": .protected
            default: .private
            }
        case "arity":
            record.arity = Int(value) ?? Int.max
        case "vararg":
            record.valueParameterIsVararg = value.map { $0 == "1" }
        case "unsafeVarianceParams":
            for entry in value.split(separator: ";") {
                let parts = entry.split(separator: ":", maxSplits: 1)
                guard parts.count == 2,
                      let parameterIndex = Int(parts[0]), parameterIndex >= 0, parameterIndex < Int.max
                else { continue }
                let typeParameterIndices = parts[1].split(separator: ",").compactMap { Int($0) }
                guard !typeParameterIndices.isEmpty else { continue }
                if record.valueParameterUnsafeVarianceTypeParameterIndices.count <= parameterIndex {
                    record.valueParameterUnsafeVarianceTypeParameterIndices += Array(
                        repeating: [],
                        count: parameterIndex + 1 - record.valueParameterUnsafeVarianceTypeParameterIndices.count
                    )
                }
                record.valueParameterUnsafeVarianceTypeParameterIndices[parameterIndex] = typeParameterIndices
            }
        case "nonLocal":
            record.valueParameterAllowsNonLocalReturn = value.map { $0 == "1" }
        case "default":
            record.valueParameterHasDefaultValues = value.map { $0 == "1" }
        case "callsInPlace":
            record.valueParameterCallsInPlaceKinds = value.map { char -> InvocationKind? in
                switch char {
                case "M": .atMostOnce
                case "A": .atLeastOnce
                case "E": .exactlyOnce
                case "U": .unknown
                default: nil
                }
            }
        case "contractImplies":
            record.contractImplicationEffects = value.split(separator: ",").compactMap { item in
                let parts = item.split(separator: ":")
                guard parts.count == 3 || parts.count == 4,
                      let result = ContractReturnCondition(rawValue: String(parts[1])),
                      let condition = ContractArgumentCondition(rawValue: String(parts[2])) else { return nil }
                let target: ContractImplicationTarget
                if parts[0] == "receiver" {
                    target = .extensionReceiver
                } else if let index = Int(parts[0]), index >= 0 {
                    target = .valueParameter(index)
                } else {
                    return nil
                }
                let signature = parts.count == 4 ? Data(base64Encoded: String(parts[3])).flatMap { String(data: $0, encoding: .utf8) } : nil
                guard condition != .isType || signature != nil else { return nil }
                return ContractImplicationEffect(target: target, returnCondition: result,
                    argumentCondition: condition, targetTypeSignature: signature)
            }
        case "paramNames":
            record.valueParameterNames = value.split(separator: ",").map(String.init)
        case "receiverDslMarkers":
            record.parameterReceiverDslMarkers = decodeMetadataStringGroups(value)
        case "unstableParams":
            record.hasStableParameterNames = !(value == "1" || value == "true")
        case "reified":
            record.reifiedTypeParameterIndices = Set(
                value.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            )
        case "typeBounds":
            record.typeParameterUpperBoundsSignatures = decodeMetadataStringGroups(value)
        case "callTParams":
            record.callableTypeParameterSignatures = value.split(separator: ",").map(String.init)
        case "inputOnlyTParams":
            record.inputOnlyTypeParameterIndices = Set(value.split(separator: ",").compactMap { Int($0) })
        case "fields":
            record.declaredFieldCount = Int(value)
        case "layoutWords":
            record.declaredInstanceSizeWords = Int(value)
        case "vtable":
            record.declaredVtableSize = Int(value)
        case "itable":
            record.declaredItableSize = Int(value)
        case "superSigs":
            record.nominalSupertypeSignatures = value.split(separator: "|").map(String.init)
        case "modality":
            record.modality = MetadataModality(rawValue: value) ?? .final
        case "sealedSubs":
            record.sealedSubclassFQNames = value.split(separator: ",").map(String.init).filter { !$0.isEmpty }
        case "annotations":
            var unsupportedLiterals = false
            record.annotations = decodeAnnotations(value, unsupportedLiterals: &unsupportedLiterals)
            record.hasUnsupportedAnnotationLiterals = record.hasUnsupportedAnnotationLiterals || unsupportedLiterals
        case "setterVisibility":
            record.propertySetterVisibility = switch value {
            case "public": .public
            case "internal": .internal
            case "protected": .protected
            default: .private
            }
        case "schema":
            record.schemaVersion = value
        default:
            break
        }
    }

    private func decodeAnnotations(_ value: String, unsupportedLiterals: inout Bool) -> [MetadataAnnotationRecord] {
        guard !value.isEmpty else {
            return []
        }
        return value.split(separator: ";", omittingEmptySubsequences: true).compactMap { entry in
            decodeAnnotation(String(entry), unsupportedLiterals: &unsupportedLiterals)
        }
    }

    private func decodeAnnotation(_ entry: String, unsupportedLiterals: inout Bool) -> MetadataAnnotationRecord? {
        let parts = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard let annotationFQName = parts.first, !annotationFQName.isEmpty else {
            return nil
        }
        var useSiteTarget: String?
        var retention: AnnotationRetentionKind?
        var factoryLinkName: String?
        var arguments: [String] = []
        var hasCanonicalLiterals = false
        var hasArgumentsField = false
        for part in parts.dropFirst() {
            if part.hasPrefix("target:") {
                useSiteTarget = String(part.dropFirst("target:".count))
            } else if part.hasPrefix("retention:") {
                retention = AnnotationRetentionKind(rawValue: String(part.dropFirst("retention:".count)))
            } else if part.hasPrefix("factory:"),
                      let data = Data(base64Encoded: String(part.dropFirst("factory:".count))) {
                factoryLinkName = String(data: data, encoding: .utf8)
            } else if part == "literalFormat:canonical" {
                hasCanonicalLiterals = true
            } else if part.hasPrefix("args:") {
                hasArgumentsField = true
                let argsStr = String(part.dropFirst("args:".count))
                arguments = argsStr.split(separator: ",", omittingEmptySubsequences: false).compactMap { b64 in
                    guard let data = Data(base64Encoded: String(b64)) else {
                        return nil
                    }
                    return String(data: data, encoding: .utf8)
                }
            }
        }
        // Every compact project writer marks annotation arguments. Markerless
        // no-argument annotations are still valid; never guess a legacy
        // representation for a body that actually encodes arguments.
        guard !hasArgumentsField || hasCanonicalLiterals else {
            unsupportedLiterals = true
            return nil
        }
        return MetadataAnnotationRecord(
            annotationFQName: annotationFQName,
            arguments: arguments,
            useSiteTarget: useSiteTarget,
            retention: retention,
            factoryLinkName: factoryLinkName
        )
    }

    func symbolKindFromMetadata(_ token: String) -> SymbolKind? {
        symbolKindFromMetadataToken(token)
    }
}

private func decodeMetadataStringGroups(_ value: String) -> [[String]] {
    value.split(separator: "|", omittingEmptySubsequences: false).map { group in
        guard !group.isEmpty else { return [] }
        return group.split(separator: ",", omittingEmptySubsequences: false).compactMap { encoded in
            guard let data = Data(base64Encoded: String(encoded)),
                  let decoded = String(data: data, encoding: .utf8)
            else {
                return nil
            }
            return decoded
        }
    }
}
