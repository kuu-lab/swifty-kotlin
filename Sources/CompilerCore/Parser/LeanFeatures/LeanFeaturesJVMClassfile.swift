import Foundation

// MARK: - JVMArrayAccess

package enum LeanJVMArrayAccess {
    package enum ElementResult: Equatable {
        case element(JVMValueType)
        case notArray
        case unsupported
    }

    package static func element(of type: JVMValueType) -> ElementResult {
        if case let .unsignedArray(primitive, _) = type { return .element(.primitive(primitive)) }
        guard let descriptor = type.referenceName, descriptor.hasPrefix("[") else { return .notArray }
        let result = requireLeanResult(LeanParser.runScan(JVMArrayElementInput(descriptor: Array(descriptor.utf8))))
        return switch result.kind {
        case .notArray: .notArray
        case .unsupported: .unsupported
        case .byte: .element(.byte)
        case .short: .element(.short)
        case .char: .element(.char)
        case .int: .element(.int)
        case .long: .element(.long)
        case .float: .element(.float)
        case .double: .element(.double)
        case .boolean: .element(.boolean)
        case .nested:
            descriptor.dropFirst().hasPrefix("[")
                ? .element(.reference(String(descriptor.dropFirst()), nullable: true)) : .unsupported
        case .object:
            descriptor.dropFirst().hasPrefix("L") && descriptor.hasSuffix(";")
                ? .element(.reference(String(descriptor.dropFirst(2).dropLast()), nullable: true)) : .unsupported
        }
    }

    package static func opcode(for type: JVMValueType, store: Bool) -> UInt8 {
        let carrier: LeanBindings.Runtime.JVMArrayOpcode.ArrayOpcodeCarrier = switch type {
        case .int, .uint: .int
        case .long, .ulong: .long
        case .float: .float
        case .double: .double
        case .byte, .ubyte, .boolean: .byteOrBoolean
        case .char: .char
        case .short, .ushort: .short
        default: .reference
        }
        return requireLeanResult(LeanParser.bindings?.scalars.jVMArrayOpcode.call(
            JVMArrayOpcodeInput(carrier: carrier, store: store)
        )).opcode
    }
}

// MARK: - JVMBinaryEmission

package enum LeanJVMBinaryEmission {
    package enum Plan: Equatable {
        case opcode(UInt8)
        case unsignedDivision(remainder: Bool)
        case referenceEquality(negated: Bool)
        case numericComparison(branch: UInt8, prelude: UInt8?, unsigned: Bool)
        case unsupported
    }

    private typealias Operation = LeanBindings.Runtime.JVMBinaryEmission.BinaryOperation
    private typealias Carrier = LeanBindings.Runtime.JVMBinaryEmission.StackCarrier

    private static let plans: [JVMBinaryEmissionResult] = Operation.allCases.flatMap { operation in
        Carrier.allCases.flatMap { carrier in
            (0..<8).map { flags in
                requireLeanResult(LeanParser.bindings?.scalars.jVMBinaryEmission.call(JVMBinaryEmissionInput(
                    operation: operation, carrier: carrier,
                    unsignedWord: flags & 1 != 0,
                    unsignedShift: flags & 2 != 0,
                    referenceLike: flags & 4 != 0
                )))
            }
        }
    }

    package static func plan(_ op: BinaryOp, left: JVMValueType) -> Plan {
        let operation: Operation = switch op {
        case .add: .add
        case .subtract: .subtract
        case .multiply: .multiply
        case .divide: .divide
        case .modulo: .modulo
        case .equal: .equal
        case .notEqual: .notEqual
        case .lessThan: .lessThan
        case .lessOrEqual: .lessOrEqual
        case .greaterThan: .greaterThan
        case .greaterOrEqual: .greaterOrEqual
        case .bitwiseAnd: .bitwiseAnd
        case .bitwiseOr: .bitwiseOr
        case .bitwiseXor: .bitwiseXor
        case .shl: .shl
        case .shr: .shr
        case .ushr: .ushr
        default: .other
        }
        let carrier: Carrier = switch left.stackType {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .boolean: .boolean
        default: .other
        }
        let flags = (left == .uint || left == .ulong ? 1 : 0)
            | (left.unsignedName == nil ? 0 : 2) | (left.referenceName == nil ? 0 : 4)
        let result = plans[(Int(operation.rawValue) * Carrier.allCases.count + Int(carrier.rawValue)) * 8 + flags]
        return switch result.emission {
        case .opcode: .opcode(result.opcode)
        case .divideUnsigned: .unsignedDivision(remainder: false)
        case .remainderUnsigned: .unsignedDivision(remainder: true)
        case .referenceEquality: .referenceEquality(negated: result.negateEquality)
        case .numericComparison:
            .numericComparison(branch: result.opcode, prelude: result.comparisonPrelude, unsigned: result.compareUnsigned)
        case .unsupported: .unsupported
        }
    }
}

// MARK: - JVMClassfileAccess

package enum LeanJVMClassfileAccess {
    package struct Decision {
        private let bits: Int

        fileprivate init(bits: Int) {
            self.bits = bits
        }

        private func bit(_ position: Int) -> Bool {
            bits & (1 << position) != 0
        }

        package var isDefaultArgumentMethod: Bool { bit(0) }
        package var isSyntheticConstructor: Bool { bit(1) }
        package var isKotlinMetadataSynthetic: Bool { bit(8) }
        package var isPackagePrivate: Bool { bit(12) }

        package func isMetroAccessor(hasProvidesAnnotation: Bool) -> Bool {
            bit(hasProvidesAnnotation ? 10 : 9)
        }

        package func includes(hasProvidesAnnotation: Bool) -> Bool {
            bit(hasProvidesAnnotation ? 14 : 13)
        }
    }

    package static func plan(
        access: UInt16,
        hasKotlinMetadata: Bool,
        hasMetroAnnotation: Bool,
        owner: String,
        name: String,
        descriptor: String
    ) -> Decision? {
        var payload: [UInt8] = []
        func appendUInt64LE(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                payload.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        func appendString(_ value: String) {
            appendUInt64LE(UInt64(value.utf8.count))
            payload.append(contentsOf: value.utf8)
        }
        appendString(owner)
        appendString(name)
        appendString(descriptor)
        let flags = (hasKotlinMetadata ? 1 : 0) | (hasMetroAnnotation ? 2 : 0)
        guard let result = LeanParser.runScan(
            JVMClassfileAccessInput(bytes: payload, access: UInt64(access), flags: UInt64(flags)),
            capacityBoost: 8
        ), result.words.count == 2, result.words[0] == 1, result.words[1] <= UInt64(Int.max) else { return nil }
        return Decision(bits: Int(result.words[1]))
    }
}

// MARK: - JVMJarRecords

package enum LeanJVMJarRecords {
    package static let localHeaderSize = 30
    package static let centralHeaderSize = 46
    package static let endRecordSize = 22
    // The word transport pads each pair of headers to a whole word.
    package static let entryStride = (localHeaderSize + centralHeaderSize + 7) / 8 * 8

    package struct Entry {
        let crc: UInt32
        let size: UInt32
        let nameLength: UInt16

        package init(crc: UInt32, size: UInt32, nameLength: UInt16) {
            self.crc = crc
            self.size = size
            self.nameLength = nameLength
        }
    }

    package static func encode(_ entries: [Entry]) -> Data? {
        var words: [UInt64] = []
        words.reserveCapacity(entries.count * 3)
        for entry in entries {
            words.append(UInt64(entry.crc))
            words.append(UInt64(entry.size))
            words.append(UInt64(entry.nameLength))
        }
        let entryWords = entryStride / MemoryLayout<UInt64>.size
        let endWords = (endRecordSize + 7) / 8
        let count = entries.count * entryWords + endWords
        let result = requireLeanResult(LeanParser.runScan(
            JVMJarRecordsInput(entries: words), capacityBoost: count - words.count
        ))
        guard result.fits else { return nil }
        precondition(result.packedRecords.count == count)
        return result.packedRecords.map(\.littleEndian).withUnsafeBytes { Data($0) }
    }
}

// MARK: - JVMMetadataAnnotationClassID

package enum JVMMetadataAnnotationClassIDUse: UInt8 {
    case annotation
    case enumEntry
    case classLiteral
}

package enum LeanJVMMetadataAnnotationClassID {
    case resolved(name: String, dimensions: Int)
    case unsupportedDescriptor
    case invalidAnnotationDescriptor
    case invalidEnumDescriptor

    package static func resolve(
        _ descriptor: String, use: JVMMetadataAnnotationClassIDUse
    ) -> Self {
        requireLeanResult(LeanParser.jvmMetadataAnnotationClassID(descriptor, use: use))
    }
}

extension LeanParser {
    fileprivate static func jvmMetadataAnnotationClassID(
        _ descriptor: String, use: JVMMetadataAnnotationClassIDUse
    ) -> LeanJVMMetadataAnnotationClassID? {
        var bytes = Array(descriptor.utf8)
        let descriptorSize = bytes.count
        // Descriptor delimiters use Swift Character boundaries. Foundation's
        // canonical search can match a dollar sign inside a multi-scalar Character.
        if bytes.contains(where: { $0 >= 0x80 }) {
            for character in descriptor {
                let utf8 = character.utf8
                if utf8.count == 1, utf8.first != 0x24 {
                    bytes.append(contentsOf: utf8)
                } else {
                    bytes.append(contentsOf: repeatElement(0, count: utf8.count))
                }
            }
            let foundationString = descriptor as NSString
            let utf16 = descriptor.utf16
            var index = utf16.startIndex
            var searchStart = 0
            let length = foundationString.length
            while searchStart < length {
                let range = NSRange(location: searchStart, length: length - searchStart)
                let match = foundationString.range(of: "$", range: range)
                guard match.location != NSNotFound else { break }
                index = utf16.index(index, offsetBy: match.location - searchStart)
                let offset = descriptor.utf8.distance(from: descriptor.utf8.startIndex, to: index)
                bytes[descriptorSize + offset] = 0x24
                searchStart = NSMaxRange(match)
                index = utf16.index(index, offsetBy: match.length)
            }
        }

        guard let result = runScan(
            JVMMetadataAnnotationClassIDInput(bytes: bytes, descriptorSize: UInt64(descriptorSize), use: use.rawValue),
            capacityBoost: max(descriptorSize, "kotlin/Boolean".utf8.count) + 2
        ) else { return nil }

        switch result.status {
        case 0:
            let nameBytes = result.name.compactMap { UInt8(exactly: $0) }
            guard nameBytes.count == result.name.count,
                  let name = String(bytes: nameBytes, encoding: .utf8),
                  let dimensions = Int(exactly: result.dimensions)
            else { return nil }
            return .resolved(name: name, dimensions: dimensions)
        case 1: return .unsupportedDescriptor
        case 2: return .invalidAnnotationDescriptor
        case 3: return .invalidEnumDescriptor
        default: return nil
        }
    }
}

// MARK: - JVMMetadataContract

package enum JVMMetadataContractEffect: Equatable {
    case normalReturn(parameterReference: Int)
    case callsInPlace(parameterReference: Int, invocation: Int)
}

package enum JVMMetadataContractInvocation: UInt64 {
    case unknown = 0
    case atMostOnce = 1
    case exactlyOnce = 2
    case atLeastOnce = 3
}

package func jvmMetadataContractEffects<Kind>(
    callsInPlaceEffects: [Int: Kind],
    parameterCount: @autoclosure () -> Int,
    normalReturnConditionParameter: @autoclosure () -> Int?,
    invocation: (Kind) -> JVMMetadataContractInvocation
) -> [JVMMetadataContractEffect] {
    let calls = callsInPlaceEffects.flatMap { parameter, kind -> [UInt64] in
        let tag = invocation(kind).rawValue
        return [UInt64(parameter), tag]
    }
    let input = JVMMetadataContractInput(
        calls: calls,
        parameterCount: UInt64(parameterCount()),
        condition: normalReturnConditionParameter().flatMap(UInt64.init(exactly:)) ?? .max
    )
    // Each pair is a one-based parameter reference and an invocation ordinal.
    // Tag 3 marks the parameter in a normal-return implication.
    let words = requireLeanResult(LeanParser.runScan(input)).effects
    precondition(words.count.isMultiple(of: 2))
    return stride(from: 0, to: words.count, by: 2).map { index in
        let parameter = Int(words[index])
        switch words[index + 1] {
        case 3:
            return .normalReturn(parameterReference: parameter)
        case let invocation:
            precondition(invocation <= 2)
            return .callsInPlace(parameterReference: parameter, invocation: Int(invocation))
        }
    }
}

// MARK: - LeanJVMMetadataFlags

package enum LeanJVMMetadataFlags {
    package enum MemberSignatureEligibility: Equatable {
        case hidden
        case explicitOnly
        case explicitOrInferred
    }

    private static let memberSignatureBinding = JVMMetadataMemberSignatureScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func memberSignatureEligibility(
        flags: UInt32, hasReceiver: Bool
    ) -> MemberSignatureEligibility? {
        guard let result = memberSignatureBinding?.call(JVMMetadataMemberSignatureInput(
            flags: flags, hasReceiver: hasReceiver
        )) else { return nil }
        return switch result.eligibility {
        case .hidden: .hidden
        case .explicitOnly: .explicitOnly
        case .explicitOrInferred: .explicitOrInferred
        }
    }

    private static let methodBinding = JVMMetadataMethodFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let propertyBinding = JVMMetadataPropertyFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let classBinding = JVMMetadataClassFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let typeAliasBinding = JVMMetadataTypeAliasFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let parameterBinding = JVMMetadataParameterFlagsScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func method(
        access: @autoclosure () -> UInt16?,
        isPrivate: @autoclosure () -> Bool,
        isInternal: @autoclosure () -> Bool,
        isAbstract: @autoclosure () -> Bool,
        hasAnnotations: @autoclosure () -> Bool,
        isOperator: @autoclosure () -> Bool,
        isInfix: @autoclosure () -> Bool,
        isInline: @autoclosure () -> Bool,
        isSuspend: @autoclosure () -> Bool,
        isConstructor: @autoclosure () -> Bool,
        isSecondary: @autoclosure () -> Bool,
        isCustomAccessor: @autoclosure () -> Bool,
        isInlineAccessor: @autoclosure () -> Bool
    ) -> Int? {
        methodBinding?.call(JVMMetadataMethodFlagsInput(
            access: access(),
            isPrivate: isPrivate(),
            isInternal: isInternal(),
            isAbstract: isAbstract(),
            hasAnnotations: hasAnnotations(),
            isOperator: isOperator(),
            isInfix: isInfix(),
            isInline: isInline(),
            isSuspend: isSuspend(),
            isConstructor: isConstructor(),
            isSecondary: isSecondary(),
            isCustomAccessor: isCustomAccessor(),
            isInlineAccessor: isInlineAccessor()
        )).map { Int($0.flags) }
    }

    package static func property(
        getterAccess: @autoclosure () -> UInt16,
        isPrivate: @autoclosure () -> Bool,
        isProtected: @autoclosure () -> Bool,
        isInternal: @autoclosure () -> Bool,
        isGetterAbstract: @autoclosure () -> Bool,
        isConst: @autoclosure () -> Bool,
        hasAnnotationsMethod: @autoclosure () -> Bool,
        hasSetter: @autoclosure () -> Bool,
        isLateinit: @autoclosure () -> Bool,
        hasDelegate: @autoclosure () -> Bool,
        isMovedFromInterfaceCompanion: @autoclosure () -> Bool
    ) -> (flags: Int, jvmFlags: Int)? {
        propertyBinding?.call(JVMMetadataPropertyFlagsInput(
            getterAccess: getterAccess(),
            isPrivate: isPrivate(),
            isProtected: isProtected(),
            isInternal: isInternal(),
            isGetterAbstract: isGetterAbstract(),
            isConst: isConst(),
            hasAnnotationsMethod: hasAnnotationsMethod(),
            hasSetter: hasSetter(),
            isLateinit: isLateinit(),
            hasDelegate: hasDelegate(),
            isMovedFromInterfaceCompanion: isMovedFromInterfaceCompanion()
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func classDeclaration(
        access: @autoclosure () -> UInt16,
        isPrivate: @autoclosure () -> Bool,
        isProtected: @autoclosure () -> Bool,
        isInternal: @autoclosure () -> Bool,
        isSealed: @autoclosure () -> Bool,
        isInterface: @autoclosure () -> Bool,
        hasAnnotations: @autoclosure () -> Bool,
        isValue: @autoclosure () -> Bool,
        isFunInterface: @autoclosure () -> Bool,
        isData: @autoclosure () -> Bool,
        isInner: @autoclosure () -> Bool,
        isCompanion: @autoclosure () -> Bool,
        isObject: @autoclosure () -> Bool,
        isEnum: @autoclosure () -> Bool,
        isAnnotation: @autoclosure () -> Bool
    ) -> (flags: Int, jvmFlags: Int)? {
        classBinding?.call(JVMMetadataClassFlagsInput(
            access: access(),
            isPrivate: isPrivate(),
            isProtected: isProtected(),
            isInternal: isInternal(),
            isSealed: isSealed(),
            isInterface: isInterface(),
            hasAnnotations: hasAnnotations(),
            isValue: isValue(),
            isFunInterface: isFunInterface(),
            isData: isData(),
            isInner: isInner(),
            isCompanion: isCompanion(),
            isObject: isObject(),
            isEnum: isEnum(),
            isAnnotation: isAnnotation()
        )).map { (Int($0.flags), Int($0.jvmFlags)) }
    }

    package static func typeAlias(
        isPrivate: @autoclosure () -> Bool,
        isProtected: @autoclosure () -> Bool,
        isInternal: @autoclosure () -> Bool,
        hasAnnotations: @autoclosure () -> Bool
    ) -> Int? {
        typeAliasBinding?.call(JVMMetadataTypeAliasFlagsInput(
            isPrivate: isPrivate(),
            isProtected: isProtected(),
            isInternal: isInternal(),
            hasAnnotations: hasAnnotations()
        )).map { Int($0.flags) }
    }

    package static func parameter(
        requiresNoinline: Bool, hasDefaultValue: Bool, hasAnnotations: Bool
    ) -> Int? {
        parameterBinding?.call(JVMMetadataParameterFlagsInput(
            usesInlineModifier: requiresNoinline,
            hasDefaultValue: hasDefaultValue,
            hasAnnotations: hasAnnotations
        )).map { Int($0.flags) }
    }
}

// MARK: - LeanJVMMetadataFunctionLayout

package struct JVMMetadataFunctionLayout {
    package enum ArgumentGroup: UInt64 {
        case context = 0
        case receiver = 1
        case values = 2
        case result = 3
        case continuation = 4
        case nullableAny = 5
    }

    package let arity: UInt64
    package let flags: Int
    package let extensionAnnotation: Bool
    package let contextAnnotation: Bool
    package let argumentGroups: [ArgumentGroup]

    package static func plan(
        contextCount: Int, valueCount: Int, hasReceiver: Bool, isSuspend: Bool
    ) -> Self {
        guard let result = LeanParser.runScan(JVMMetadataFunctionLayoutInput(
            contextCount: UInt64(contextCount), valueCount: UInt64(valueCount),
            hasReceiver: hasReceiver, isSuspend: isSuspend
        )) else {
            preconditionFailure("Lean JVM metadata function layout unavailable")
        }
        return Self(
            arity: result.arity,
            flags: Int(result.flags),
            extensionAnnotation: result.extensionAnnotation,
            contextAnnotation: result.contextAnnotation,
            argumentGroups: result.argumentGroups.map { raw in
                guard let group = ArgumentGroup(rawValue: raw) else {
                    preconditionFailure("Invalid Lean JVM metadata function argument group")
                }
                return group
            }
        )
    }
}

// MARK: - JvmRecordValidation

extension LeanParser {
    /// Decodes `[diagnosticCount, kind, target, ...]` from the generated Lean
    /// @JvmRecord validation planner.
    static func jvmRecordValidationDiagnostics(
        bytes: [UInt8],
        paramCount: Int,
        superCount: Int,
        propertyCount: Int
    ) -> [(kind: Int, target: Int)]? {
        let maximumDiagnostics = 1 + paramCount * 2 + superCount + propertyCount
        guard let result = runScan(JvmRecordValidationInput(
            bytes: bytes,
            paramCount: UInt64(paramCount),
            superCount: UInt64(superCount),
            propertyCount: UInt64(propertyCount)
        ), capacityBoost: maximumDiagnostics * 2 + 2), let countWord = result.words.first,
              countWord <= UInt64(Int.max)
        else { return nil }
        let count = Int(countWord)
        guard result.words.count == count * 2 + 1 else { return nil }
        var diagnostics: [(kind: Int, target: Int)] = []
        diagnostics.reserveCapacity(count)
        for index in 0 ..< count {
            let kindWord = result.words[index * 2 + 1]
            let targetWord = result.words[index * 2 + 2]
            guard kindWord <= UInt64(Int.max), targetWord <= UInt64(Int.max) else { return nil }
            diagnostics.append((kind: Int(kindWord), target: Int(targetWord)))
        }
        return diagnostics
    }
}
