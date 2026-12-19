import Foundation

// MARK: - NativeBackendSupport

extension LeanParser {
    private static let nativeAssignmentTargetsEntry = featureSymbol(
        "kswiftk_lean_parser_native_assignment_targets", as: WordPlan.self
    )

    static func nativeAssignmentTargets(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let entry = nativeAssignmentTargetsEntry,
              !input.isEmpty,
              outputCapacity >= 0
        else { return nil }

        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return Array(output[..<Int(count)])
    }
}

extension LeanParser {
    private static let nativeJvmNameEntry = featureSymbol(
        "kswiftk_lean_parser_native_jvm_name", as: WordPlan.self
    )
    private static let nativeCFunctionSymbolEntry = featureSymbol(
        "kswiftk_lean_parser_native_c_function_symbol", as: WordPlan.self
    )

    static func nativeJvmName(arguments: [String]) -> String? {
        let input = arguments.flatMap(utf8Segment)
        return runNativeSymbolEntry(nativeJvmNameEntry, input: input, capacity: input.count)
    }

    static func nativeCFunctionSymbol(
        id: Int32,
        declaredName: String,
        jvmName: String,
        facade: String,
        namespace: [String]
    ) -> String? {
        let input = [UInt64(UInt32(bitPattern: id))]
            + scalarSegment(declaredName) + scalarSegment(jvmName) + scalarSegment(facade)
            + namespace.flatMap(utf8Segment)
        // Allow two hex digits and at most one length digit per namespace byte,
        // plus the separator and length marker. The remaining overhead includes
        // the symbol ID and a possible leading underscore on each sanitized name.
        let namespaceCapacity = namespace.reduce(0) { $0 + 3 * ($1.utf8.count + 1) }
        let capacity = 24 + max(declaredName.utf8.count, jvmName.utf8.count)
            + facade.utf8.count + namespaceCapacity
        return runNativeSymbolEntry(nativeCFunctionSymbolEntry, input: input, capacity: capacity)
    }

    private static func utf8Segment(_ text: String) -> [UInt64] {
        [UInt64(text.utf8.count)] + text.utf8.map(UInt64.init)
    }

    private static func scalarSegment(_ text: String) -> [UInt64] {
        // The host Foundation CharacterSets define the existing Unicode ABI,
        // including the membership of combining marks.
        let scalars = text.unicodeScalars
        return [UInt64(scalars.count)] + scalars.map { scalar in
            let letter = CharacterSet.letters.contains(scalar) ? UInt64(1) << 32 : 0
            let alphanumeric = CharacterSet.alphanumerics.contains(scalar) ? UInt64(1) << 33 : 0
            return UInt64(scalar.value) | letter | alphanumeric
        }
    }

    private static func runNativeSymbolEntry(_ entry: WordPlan?, input: [UInt64], capacity: Int) -> String? {
        guard let entry else { return nil }
        var output = [UInt64](repeating: 0, count: capacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return String(bytes: output.prefix(Int(count)).map(UInt8.init), encoding: .utf8)
    }
}

package func selectNativeJvmNameWithLean(arguments: [String]) -> String? {
    guard !arguments.isEmpty else { return nil }
    let name = requireLeanResult(LeanParser.nativeJvmName(arguments: arguments))
    return name.isEmpty ? nil : name
}

package func renderNativeCFunctionSymbolWithLean(
    id: Int32,
    declaredName: String,
    jvmName: String?,
    facade: String?,
    namespace: [String]
) -> String {
    requireLeanResult(LeanParser.nativeCFunctionSymbol(
        id: id,
        declaredName: declaredName,
        jvmName: jvmName ?? "",
        facade: facade ?? "",
        namespace: namespace
    ))
}

extension LeanParser {
    static func nativeNameMangling(
        moduleName: String,
        fqComponents: [String],
        symbolKind: SymbolKind,
        declKind: MangledDeclKind,
        signature: String
    ) -> String? {
        func appendString(_ string: String, to input: inout [UInt64]) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var input: [UInt64] = []
        appendString(moduleName, to: &input)
        input.append(UInt64(fqComponents.count))
        var encodedComponentByteCount = 0
        for component in fqComponents {
            let bytes = Array(component.utf8)
            let characterCount = component.count
            encodedComponentByteCount += String(characterCount).utf8.count + bytes.count
            input.append(UInt64(characterCount))
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }
        input.append(UInt64(symbolKind.transportOrdinal))
        input.append(UInt64(declKind.transportOrdinal))
        appendString(signature, to: &input)

        let componentSeparators = max(0, fqComponents.count - 1)
        let outputByteCount = 4 + moduleName.utf8.count + 2
            + encodedComponentByteCount + componentSeparators
            + 2 + symbolKind.nativeNameManglingCodeByteCount + 2 + signature.utf8.count
            + 2 + 8
        let outputCapacity = outputByteCount + 1
        guard let result = runScan(
            NativeNameManglingInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0 else { return nil }
        guard result.bytes.count == outputByteCount else { return nil }
        let bytes = result.bytes.map { UInt8($0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

package func mangleNativeNameWithLean(
    moduleName: String,
    fqComponents: [String],
    symbolKind: SymbolKind,
    declKind: MangledDeclKind,
    signature: String
) -> String? {
    LeanParser.nativeNameMangling(
        moduleName: moduleName,
        fqComponents: fqComponents,
        symbolKind: symbolKind,
        declKind: declKind,
        signature: signature
    )
}

extension LeanParser {
    private static let nativeSymbolRefResolutionScalarBinding: NativeSymbolRefResolutionScalar? = {
        NativeSymbolRefResolutionScalar(resolve: resolveFeatureSymbol)
    }()

    static func nativeSymbolRefResolution(
        hasParameter: UInt8,
        hasInternalFunction: UInt8,
        hasGlobal: UInt8,
        hasExternalFunction: UInt8
    ) -> (candidateCode: UInt8, failureActionCode: UInt8)? {
        guard let result = nativeSymbolRefResolutionScalarBinding?.call(NativeSymbolRefResolutionInput(
            hasParameter: hasParameter,
            hasInternalFunction: hasInternalFunction,
            hasGlobal: hasGlobal,
            hasExternalFunction: hasExternalFunction
        )) else {
            return nil
        }
        return (result.candidateCode, result.failureActionCode)
    }
}

package struct NativeVTableRootABICandidate: Sendable {
    package let slot: Int
    package let nominalDistance: Int?
    package let symbol: SymbolID
    package let hasRecoverableABI: Bool

    package init(slot: Int, nominalDistance: Int?, symbol: SymbolID, hasRecoverableABI: Bool) {
        self.slot = slot
        self.nominalDistance = nominalDistance
        self.symbol = symbol
        self.hasRecoverableABI = hasRecoverableABI
    }
}

package enum NativeVTableRootABIPlanner {
    package static func selectionIndex(slot: Int, candidates: [NativeVTableRootABICandidate]) -> Int? {
        guard let result = LeanParser.nativeVTableRootABISelection(slot: slot, candidates: candidates) else {
            return nil
        }
        return result
    }
}

extension LeanParser {
    private static let nativeVTableRootABIEntry = featureSymbol(
        "kswiftk_lean_parser_native_vtable_root_abi", as: WordPlan.self
    )

    static func nativeVTableRootABISelection(
        slot: Int,
        candidates: [NativeVTableRootABICandidate]
    ) -> Int? {
        guard let entry = nativeVTableRootABIEntry,
              let encodedSlot = UInt64(exactly: slot),
              let encodedCandidateCount = UInt64(exactly: candidates.count)
        else { return nil }

        let (recordCount, recordCountOverflow) = candidates.count.multipliedReportingOverflow(by: 4)
        let (inputCount, inputCountOverflow) = recordCount.addingReportingOverflow(2)
        guard !recordCountOverflow, !inputCountOverflow else { return nil }

        var input = [encodedSlot, encodedCandidateCount]
        input.reserveCapacity(inputCount)
        for candidate in candidates {
            guard let candidateSlot = UInt64(exactly: candidate.slot),
                  let symbolID = UInt64(exactly: candidate.symbol.rawValue)
            else { return nil }
            let encodedDistance: UInt64
            if let distance = candidate.nominalDistance {
                guard let distance = UInt64(exactly: distance) else { return nil }
                let (distanceCode, overflow) = distance.addingReportingOverflow(1)
                guard !overflow else { return nil }
                encodedDistance = distanceCode
            } else {
                encodedDistance = 0
            }
            input.append(candidateSlot)
            input.append(encodedDistance)
            input.append(symbolID)
            input.append(candidate.hasRecoverableABI ? 1 : 0)
        }

        var output: [UInt64] = [UInt64.max]
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount == 1, output[0] <= encodedCandidateCount else { return nil }
        guard output[0] > 0 else { return nil }
        return Int(exactly: output[0] - 1)
    }
}

package enum LeanLinkPhaseObjectPathSource: Equatable {
    case none
    case prelinkedRuntime
    case manifestObjects
    case directoryObjects

    package var includesRuntime: Bool {
        self == .prelinkedRuntime
    }
}

package enum LeanLinkPhaseObjectPathPlanner {
    private static let entry = LeanParser.featureSymbol(
        "kswiftk_lean_parser_link_phase_object_selection", as: LeanParser.WordPlan.self
    )

    package static func select(
        manifestObjectsPresent: Bool,
        manifestFormatVersion: Int?,
        libraryKind: String?,
        stdlibManifestHash: String?,
        expectedStdlibManifestHash: String,
        compilerVersion: String?,
        expectedCompilerVersion: String,
        prelinkedCompilerVersion: String?,
        prelinkedFormatVersion: Int?,
        prelinkedObjectIncludesRuntime: Bool,
        prelinkedObjectIsUsable: Bool,
        prelinkedRuntimeFingerprint: String?,
        expectedRuntimeFingerprint: String?,
        prelinkedLinkPlanKey: String?,
        expectedLinkPlanKey: String?,
        manifestTarget: String?,
        expectedTarget: String?,
        manifestObjectCount: Int,
        directoryObjectCount: Int
    ) -> LeanLinkPhaseObjectPathSource {
        guard let entry else {
            preconditionFailure("Lean link-phase object selection is unavailable")
        }
        var input: [UInt64] = []
        input.append(manifestObjectsPresent ? 1 : 0)
        input.append(prelinkedObjectIncludesRuntime ? 1 : 0)
        input.append(prelinkedObjectIsUsable ? 1 : 0)
        appendManifestInteger(manifestFormatVersion, to: &input)
        appendManifestInteger(prelinkedFormatVersion, to: &input)
        appendManifestString(libraryKind, to: &input)
        appendManifestString(stdlibManifestHash, to: &input)
        appendManifestString(expectedStdlibManifestHash, to: &input)
        appendManifestString(compilerVersion, to: &input)
        appendManifestString(expectedCompilerVersion, to: &input)
        appendManifestString(prelinkedCompilerVersion, to: &input)
        appendManifestString(prelinkedRuntimeFingerprint, to: &input)
        appendManifestString(expectedRuntimeFingerprint, to: &input)
        appendManifestString(prelinkedLinkPlanKey, to: &input)
        appendManifestString(expectedLinkPlanKey, to: &input)
        appendManifestString(manifestTarget, to: &input)
        appendManifestString(expectedTarget, to: &input)
        input.append(UInt64(manifestObjectCount))
        input.append(UInt64(directoryObjectCount))

        var output: [UInt64] = [UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 1 else {
            preconditionFailure("Lean link-phase object selection returned no decision")
        }
        switch output[0] {
        case 0: return .none
        case 1: return .prelinkedRuntime
        case 2: return .manifestObjects
        case 3: return .directoryObjects
        default:
            preconditionFailure("Lean link-phase object selection returned an invalid decision")
        }
    }

    private static func appendManifestInteger(_ value: Int?, to input: inout [UInt64]) {
        guard let value else {
            input.append(0)
            input.append(0)
            return
        }
        input.append(1)
        input.append(value >= 0 ? UInt64(value) : UInt64.max)
    }

    private static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }
}

package enum LeanLinkerArgumentTokenizeResult {
    case success([String])
    case failure
}

package func tokenizeMacOSLinkerArgumentsWithLean(_ line: String) -> LeanLinkerArgumentTokenizeResult? {
    LeanParser.linkerArgumentTokenize(line)
}

extension LeanParser {
    /// Decodes the status byte and length-prefixed token blob returned by the
    /// generated Lean word binding. Tokenization state transitions are in Lean;
    /// this adapter only performs word/byte transport.
    static func linkerArgumentTokenize(_ line: String) -> LeanLinkerArgumentTokenizeResult? {
        let inputBytes = Array(line.utf8)
        let byteUpperBound = 8 + inputBytes.count * 3
        guard let result = runScan(
            LinkerArgumentTokenizeInput(bytes: inputBytes),
            capacityBoost: byteUpperBound / 8 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }

        let byteCount = Int(byteCountWord)
        let packed = Array(result.words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var blob: [UInt8] = []
        blob.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            blob.append(UInt8((word >> shift) & 0xff))
        }
        guard blob.first == 1 else { return .failure }

        func u32(at offset: Int) -> Int? {
            guard offset + 4 <= blob.count else { return nil }
            return Int(blob[offset]) + Int(blob[offset + 1]) * 256
                + Int(blob[offset + 2]) * 65536 + Int(blob[offset + 3]) * 16777216
        }

        guard let tokenCount = u32(at: 1) else { return nil }
        var offset = 5
        var tokens: [String] = []
        tokens.reserveCapacity(tokenCount)
        for _ in 0 ..< tokenCount {
            guard let length = u32(at: offset), offset + 4 + length <= blob.count else { return nil }
            offset += 4
            tokens.append(String(decoding: blob[offset ..< offset + length], as: UTF8.self))
            offset += length
        }
        guard offset == blob.count else { return nil }
        return .success(tokens)
    }
}

package struct LeanLinkerForceLoadPlan: Equatable {
    package let valid: Bool
    package let forceLoadedPaths: [String]
    package let keptArguments: [String]
}

package func planMacOSLinkerForceLoadsWithLean(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
    LeanParser.linkerForceLoadPlan(arguments)
}

package func acceptsMacOSLinkerArgumentsWithLean(
    executable: String, arguments: [String], outputMarker: String, fromDriver: Bool
) -> Bool? {
    LeanParser.linkerArgumentShape(
        executable: executable, arguments: arguments, outputMarker: outputMarker, fromDriver: fromDriver
    )
}

extension LeanParser {
    private static func linkerArgumentWords(_ arguments: [String]) -> [UInt64] {
        var words: [UInt64] = [UInt64(arguments.count)]
        for argument in arguments {
            let bytes = argument.utf8
            words.append(UInt64(bytes.count))
            words.append(contentsOf: bytes.lazy.map(UInt64.init))
        }
        return words
    }

    static func linkerArgumentShape(
        executable: String, arguments: [String], outputMarker: String, fromDriver: Bool
    ) -> Bool? {
        let pathComponent = URL(fileURLWithPath: executable).lastPathComponent
        let argumentInitials = String(decoding: arguments.map { $0.first?.asciiValue ?? 0 }, as: UTF8.self)
        var input: [UInt64] = [fromDriver ? 1 : 0, UInt64(executable.first?.asciiValue ?? 0)]
        input.append(contentsOf: linkerArgumentWords([pathComponent, outputMarker, argumentInitials] + arguments))
        guard let result = runScan(
            LinkerArgumentShapeInput(words: input),
            capacityBoost: 4
        ), result.valid != 0, result.accepted <= 1 else { return nil }
        return result.accepted == 1
    }

    static func linkerForceLoadPlan(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
        let input = linkerArgumentWords(arguments)

        // No argument appears in both output arrays: a valid extracted path is
        // removed from the kept arguments, so the serialized output is bounded
        // by the input stream plus the three output header words.
        guard let result = runScan(
            LinkerForceLoadPlanInput(words: input),
            capacityBoost: 16
        ), result.valid != 0, result.output.count >= 3 else { return nil }
        let output = result.output
        let count = output.count
        guard output[0] <= 1, output[1] <= UInt64(Int.max), output[2] <= UInt64(Int.max) else { return nil }

        func decodeString(at offset: inout Int) -> String? {
            guard offset < count else { return nil }
            let byteCountWord = output[offset]
            guard byteCountWord <= UInt64(Int.max) else { return nil }
            let byteCount = Int(byteCountWord)
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            offset += byteCount
            return String(decoding: bytes, as: UTF8.self)
        }
        func decodeStrings(_ expectedCount: Int, at offset: inout Int) -> [String]? {
            var strings: [String] = []
            strings.reserveCapacity(expectedCount)
            for _ in 0 ..< expectedCount {
                guard let string = decodeString(at: &offset) else { return nil }
                strings.append(string)
            }
            return strings
        }

        var offset = 3
        guard let paths = decodeStrings(Int(output[1]), at: &offset),
              let kept = decodeStrings(Int(output[2]), at: &offset),
              offset == count
        else { return nil }
        return LeanLinkerForceLoadPlan(valid: output[0] == 1, forceLoadedPaths: paths, keptArguments: kept)
    }
}

// MARK: - NativeDirectCallSymbolSelection

extension LeanParser {
    private static let nativeDirectCallSymbolSelectionScalarBinding: NativeDirectCallSymbolSelectionScalar? = {
        NativeDirectCallSymbolSelectionScalar(resolve: resolveFeatureSymbol)
    }()

    static func nativeDirectCallSymbolSelection(
        _ input: NativeDirectCallSymbolSelectionInput
    ) -> NativeDirectCallSymbolSelectionResult? {
        nativeDirectCallSymbolSelectionScalarBinding?.call(input)
    }
}

// MARK: - NativeElvis

package struct NativeElvisPlan {
    package enum Conversion: UInt8 {
        case identity = 0
        case rawToAggregate = 1
        case aggregateToRaw = 2
    }

    package let lhsConversion: Conversion
    package let rhsConversion: Conversion
    package let selectAggregate: Bool

    private static let binding = NativeElvisScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func authoritative(
        lhsAggregate: Bool,
        rhsAggregate: Bool,
        resultAggregate: Bool
    ) -> NativeElvisPlan {
        let result = requireLeanResult(binding?.call(NativeElvisInput(
            lhsAggregate: lhsAggregate ? 1 : 0,
            rhsAggregate: rhsAggregate ? 1 : 0,
            resultAggregate: resultAggregate ? 1 : 0
        )))
        return NativeElvisPlan(
            lhsConversion: requireLeanResult(Conversion(rawValue: result.lhsConversion)),
            rhsConversion: requireLeanResult(Conversion(rawValue: result.rhsConversion)),
            selectAggregate: result.selectAggregate == 1
        )
    }
}

// MARK: - NativeNullableZero

package enum LeanNativeNullableZero {
    private static let binding = NativeNullableZeroScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func preservesZero(
        _ kind: TypeKind?, isEnum: Bool, isCharset: Bool
    ) -> Bool {
        let shape: LeanBindings.Runtime.NativeNullableZero.Shape = switch kind {
        case .primitive(_, .nonNull): .primitive
        case .primitive(_, .nullable): .nullablePrimitive
        case .primitive(_, .platformType): .platformPrimitive
        case .classType: .nominal
        case .unit: .unit
        case .nullableUnit: .nullableUnit
        case .platformUnit: .platformUnit
        default: .other
        }
        let input = NativeNullableZeroInput(shape: shape, isEnum: isEnum, isCharset: isCharset)
        return requireLeanResult(binding?.call(input)).preservesZero
    }
}
