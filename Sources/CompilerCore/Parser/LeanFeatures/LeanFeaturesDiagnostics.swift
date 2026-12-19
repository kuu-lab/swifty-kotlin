import Foundation

// MARK: - AnnotationFactoryStages

enum LeanAnnotationFactoryPhase: UInt8 {
    case record
    case typeCheck
    case runtimeFactory
}

enum LeanAnnotationFactoryDecision: UInt64 {
    case skip
    case metadata
    case dedicatedJSValidation
    case resolveConstruction
    case continueTypeChecking
    case createRuntimeFactory
}

extension LeanParser {
    static func annotationFactoryStageDecision(
        phase: LeanAnnotationFactoryPhase,
        recordFQName: String,
        resolvedFQName: String = "",
        argumentCount: Int = 0,
        useSiteTarget: String? = nil,
        factoryAlreadyExists: Bool = false,
        annotationClassExists: Bool = false,
        constructionTokensExist: Bool = false,
        availableConstructorExists: Bool = false,
        typeCheckSucceeded: Bool = false,
        runtimeRetention: Bool = false
    ) -> LeanAnnotationFactoryDecision? {
        guard let count = UInt64(exactly: argumentCount),
              let result = runScan(AnnotationFactoryStagesInput(
                names: Array(recordFQName.utf8) + [0] + Array(resolvedFQName.utf8) + [0] + Array((useSiteTarget ?? "").utf8),
                argumentCount: count,
                phase: phase.rawValue,
                factoryAlreadyExists: factoryAlreadyExists ? 1 : 0,
                annotationClassExists: annotationClassExists ? 1 : 0,
                constructionTokensExist: constructionTokensExist ? 1 : 0,
                availableConstructorExists: availableConstructorExists ? 1 : 0,
                typeCheckSucceeded: typeCheckSucceeded ? 1 : 0,
                runtimeRetention: runtimeRetention ? 1 : 0
              ), capacityBoost: 1),
              result.words.count == 1,
              let code = result.words.first,
              let decision = LeanAnnotationFactoryDecision(rawValue: code)
        else { return nil }
        return decision
    }
}

// MARK: - AnnotationOptInDiagnosticMarkers

extension LeanParser {
    static func annotationOptInDiagnosticMarkers(
        markerKeys: [UInt64],
        requiredMarkerCount: Int
    ) -> [UInt64]? {
        guard requiredMarkerCount >= 0,
              requiredMarkerCount <= markerKeys.count,
              requiredMarkerCount < 4096,
              markerKeys.count <= requiredMarkerCount * 2
        else {
            return nil
        }
        guard let result = runScan(AnnotationOptInDiagnosticMarkersInput(
            markerKeys: markerKeys,
            requiredMarkerCount: UInt64(requiredMarkerCount)
        ), capacityBoost: requiredMarkerCount) else {
            return nil
        }
        return result.markers
    }
}

// MARK: - AnnotationRepeatability

extension LeanParser {
    private static let annotationRepeatability = AnnotationRepeatabilityScalar(resolve: resolveFeatureSymbol)

    static func rejectDuplicateAnnotation(hasRepeatable: Bool, hasJvmRepeatable: Bool) -> Bool {
        let result = requireLeanResult(annotationRepeatability?.call(AnnotationRepeatabilityInput(
            hasRepeatable: hasRepeatable,
            hasJvmRepeatable: hasJvmRepeatable
        )))
        return result.reject
    }
}

// MARK: - DiagnosticOrder

extension LeanParser {
    static func orderDiagnostics(_ diagnostics: [Diagnostic]) -> [Diagnostic]? {
        guard diagnostics.count > 1 else { return diagnostics }

        // Swift's String ordering and canonical equality define the ranks sent to Lean.
        var strings: Set<String> = []
        for diagnostic in diagnostics {
            strings.insert(diagnostic.code)
            strings.insert(diagnostic.message)
        }
        let ranks = Dictionary(uniqueKeysWithValues: strings.sorted().enumerated().map { (stringRank, string) in
            (string, UInt64(stringRank))
        })

        let signBit = UInt64(1) << 63
        var words: [UInt64] = []
        words.reserveCapacity(diagnostics.count * 6)
        for diagnostic in diagnostics {
            let location = diagnostic.primaryRange?.start
            words.append(location == nil ? 1 : 0)
            words.append(UInt64(bitPattern: Int64(location?.file.rawValue ?? 0)) ^ signBit)
            words.append(UInt64(bitPattern: Int64(location?.offset ?? 0)) ^ signBit)
            words.append(diagnostic.severity.sortRank)
            words.append(ranks[diagnostic.code]!)
            words.append(ranks[diagnostic.message]!)
        }

        guard let result = runScan(DiagnosticOrderInput(words: words)),
              result.indices.count == diagnostics.count
        else {
            return nil
        }
        var seen = [Bool](repeating: false, count: diagnostics.count)
        var ordered: [Diagnostic] = []
        ordered.reserveCapacity(diagnostics.count)
        for index in result.indices {
            guard index < UInt64(diagnostics.count), !seen[Int(index)] else { return nil }
            seen[Int(index)] = true
            ordered.append(diagnostics[Int(index)])
        }
        return ordered
    }
}

// MARK: - MetadataDiagnosticsSupport

extension LeanParser {
    struct CompactMetadataIndexScan: Equatable {
        let recordCount: Int
        let stringCount: Int
        let tableStart: Int
        let bodyStart: Int
        let stringRanges: [Range<Int>]
    }

    /// Scans the compact v3 metadata header and length-prefixed string table
    /// with the bundled Lean implementation.
    static func scanCompactMetadataIndex(_ bytes: UnsafeBufferPointer<UInt8>) -> CompactMetadataIndexScan? {
        let input = bytes.map(UInt64.init)
        let maximumStringCount = max(1, bytes.count / 4)
        guard let result = runScan(
            CompactMetadataIndexInput(words: input),
            capacityBoost: maximumStringCount * 2 + 8
        ), result.valid != 0 else { return nil }

        func integer(_ word: UInt64) -> Int? {
            word <= UInt64(Int.max) ? Int(word) : nil
        }
        guard let recordCount = integer(result.recordCount),
              let stringCount = integer(result.stringCount),
              let tableStart = integer(result.tableStart),
              let bodyStart = integer(result.bodyStart),
              tableStart <= bodyStart, bodyStart <= bytes.count,
              result.stringRanges.count == stringCount * 2
        else { return nil }

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(stringCount)
        for index in 0 ..< stringCount {
            let offset = index * 2
            guard let start = integer(result.stringRanges[offset]),
                  let finish = integer(result.stringRanges[offset + 1]),
                  start <= finish, finish <= tableStart
            else { return nil }
            ranges.append(start ..< finish)
        }
        return CompactMetadataIndexScan(
            recordCount: recordCount,
            stringCount: stringCount,
            tableStart: tableStart,
            bodyStart: bodyStart,
            stringRanges: ranges
        )
    }
}

extension LeanParser {
    struct ConstructorParameterFacts {
        let selfSubstitution: Bool
        let capturedEnclosing: Bool
        let activeBuilderInference: Bool
        let lexical: Bool

        fileprivate var mask: UInt8 {
            (selfSubstitution ? 1 : 0) | (capturedEnclosing ? 2 : 0)
                | (activeBuilderInference ? 4 : 0) | (lexical ? 8 : 0)
        }
    }

    struct ConstructorInferenceEvidence {
        let expectedType: Bool
        let explicitType: Bool
        let argument: Bool

        fileprivate var mask: UInt8 {
            (expectedType ? 1 : 0) | (explicitType ? 2 : 0) | (argument ? 4 : 0)
        }
    }

    enum ConstructorInferenceDiagnostic {
        case none
        case parameter(Int)
        case unavailable
    }

    private struct ConstructorInferenceCallbacks {
        let facts: (Int) -> ConstructorParameterFacts
        let evidence: (Int) -> ConstructorInferenceEvidence
    }

    private typealias ReadConstructorInference = @convention(c) (UnsafeRawPointer, Int, UInt8) -> UInt8
    private typealias FirstConstructorInferenceDiagnostic = @convention(c) (
        Int, UnsafeRawPointer, ReadConstructorInference
    ) -> UInt64

    private static let constructorInferenceEntry = featureSymbol(
        "kswiftk_lean_parser_constructor_inference_first_diagnostic", as: FirstConstructorInferenceDiagnostic.self
    )

    private static let readConstructorInference: ReadConstructorInference = { context, index, readEvidence in
        let callbacks = context.assumingMemoryBound(to: ConstructorInferenceCallbacks.self).pointee
        return readEvidence == 0 ? callbacks.facts(index).mask : callbacks.evidence(index).mask
    }

    static func firstConstructorInferenceDiagnostic(
        count: Int,
        facts: (Int) -> ConstructorParameterFacts,
        evidence: (Int) -> ConstructorInferenceEvidence
    ) -> ConstructorInferenceDiagnostic {
        guard count > 0 else { return .none }
        guard let select = constructorInferenceEntry else { return .unavailable }
        let result = withoutActuallyEscaping(facts) { facts in
            withoutActuallyEscaping(evidence) { evidence in
                let callbacks = ConstructorInferenceCallbacks(facts: facts, evidence: evidence)
                return withUnsafePointer(to: callbacks) { context in
                    select(count, context, readConstructorInference)
                }
            }
        }
        if result == 0 { return .none }
        guard result <= UInt64(count) else { return .unavailable }
        return .parameter(Int(result - 1))
    }
}

extension LeanParser {
    static func dependencyRecompilation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            DependencyRecompilationInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.positions.count <= outputCapacity else { return nil }
        return result.positions.map { Int($0) }
    }
}

extension LeanParser {
    static func deprecationSeverity(
        apiVersion: UInt64,
        explicitLevel: UInt64,
        thresholdsPresent: UInt64,
        warningSince: UInt64,
        errorSince: UInt64,
        hiddenSince: UInt64
    ) -> UInt64? {
        guard let result = runScan(DeprecationSeverityInput(
            apiVersion: apiVersion,
            explicitLevel: explicitLevel,
            thresholdsPresent: thresholdsPresent,
            warningSince: warningSince,
            errorSince: errorSince,
            hiddenSince: hiddenSince
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 3 else { return nil }
        return result.words[0]
    }
}

extension LeanParser {
    enum DiagnosticOverflowAction: UInt8 {
        case create = 0
        case discard = 1
        case promote = 2
    }

    private static let diagnosticOverflowBinding = DiagnosticOverflowScalar(resolve: resolveFeatureSymbol)

    static func diagnosticOverflowAction(
        existing: DiagnosticSeverity?,
        dropped: DiagnosticSeverity
    ) -> DiagnosticOverflowAction {
        let input = DiagnosticOverflowInput(
            hasNotice: existing == nil ? 0 : 1,
            noticeIsError: existing == .error ? 1 : 0,
            droppedIsError: dropped == .error ? 1 : 0
        )
        guard let result = diagnosticOverflowBinding?.call(input),
              let action = DiagnosticOverflowAction(rawValue: result.action)
        else {
            preconditionFailure("Lean diagnostic overflow policy did not return a valid action")
        }
        return action
    }
}

extension LeanParser {
    static func interpreterGraphAnalysis(
        bytes: [UInt8],
        functionCount: Int,
        entryIndex: Int
    ) -> (succeeded: Bool, functionIndex: Int, instructionIndex: Int, reasonCode: Int, aux: Int)? {
        guard let result = runScan(InterpreterGraphInput(
            bytes: bytes,
            functionCount: UInt64(functionCount),
            entryIndex: UInt64(entryIndex)
        )), result.words.count == 5 else { return nil }
        let words = result.words
        guard words.allSatisfy({ $0 <= UInt64(Int.max) }) else { return nil }
        return (
            succeeded: words[0] == 1,
            functionIndex: Int(words[1]),
            instructionIndex: Int(words[2]),
            reasonCode: Int(words[3]),
            aux: Int(words[4])
        )
    }
}

extension LeanParser {
    enum MetadataConstTag: UInt8 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case float = 4
        case double = 5
        case char = 6
        case bool = 7
        case string = 8
    }

    private typealias EncodeMetadataConst = @convention(c) (
        UInt8, UInt64, UnsafePointer<UInt8>?, Int,
        UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, UnsafeMutablePointer<Int>
    ) -> Int32

    private typealias DecodeMetadataConst = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>, UnsafeMutablePointer<UInt64>,
        UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, UnsafeMutablePointer<Int>
    ) -> Int32

    private static let encodeMetadataConstEntry = featureSymbol(
        "kswiftk_lean_parser_encode_metadata_const", as: EncodeMetadataConst.self
    )
    private static let decodeMetadataConstEntry = featureSymbol(
        "kswiftk_lean_parser_decode_metadata_const", as: DecodeMetadataConst.self
    )

    static func encodeMetadataConst(_ tag: MetadataConstTag, word: UInt64, text: String = "") -> String {
        guard let encode = encodeMetadataConstEntry else {
            preconditionFailure("Lean metadata constant encoder is unavailable")
        }
        var output: UnsafeMutablePointer<UInt8>?
        var count = 0
        var text = text
        let status = text.withUTF8 { input in
            encode(tag.rawValue, word, input.baseAddress, input.count, &output, &count)
        }
        precondition(status == 1, "Lean metadata constant encoding failed")
        defer { free(output) }
        return String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
    }

    static func decodeMetadataConst(_ encoded: String) -> (tag: MetadataConstTag, word: UInt64, text: String)? {
        guard let decode = decodeMetadataConstEntry else {
            preconditionFailure("Lean metadata constant decoder is unavailable")
        }
        var rawTag: UInt8 = 0
        var word: UInt64 = 0
        var output: UnsafeMutablePointer<UInt8>?
        var count = 0
        var encoded = encoded
        let status = encoded.withUTF8 { input in
            decode(input.baseAddress, input.count, &rawTag, &word, &output, &count)
        }
        guard status != 0 else { return nil }
        precondition(status == 1, "Lean metadata constant decoding failed")
        defer { free(output) }
        guard let tag = MetadataConstTag(rawValue: rawTag) else {
            preconditionFailure("Lean returned an invalid metadata constant tag")
        }
        let text = String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
        return (tag, word, text)
    }
}

extension LeanParser {
    /// Decodes `[selectedCount, requirementIndex, level, ...]` from Lean.
    static func optInFirstDiagnostics(
        bytes: [UInt8],
        requirementCount: Int
    ) -> [(index: Int, level: Int)]? {
        guard let result = runScan(OptInFirstDiagnosticsInput(
            bytes: bytes,
            requirementCount: UInt64(requirementCount)
        ), capacityBoost: requirementCount * 2 + 2), let countWord = result.words.first,
              countWord <= UInt64(Int.max)
        else { return nil }
        let count = Int(countWord)
        guard result.words.count == count * 2 + 1 else { return nil }
        var plan: [(index: Int, level: Int)] = []
        plan.reserveCapacity(count)
        for offset in 0 ..< count {
            let indexWord = result.words[offset * 2 + 1]
            let levelWord = result.words[offset * 2 + 2]
            guard indexWord <= UInt64(Int.max), levelWord <= 1 else { return nil }
            plan.append((index: Int(indexWord), level: Int(levelWord)))
        }
        return plan
    }
}

extension LeanParser {
    private typealias ScanOptInMarkerNames = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?
    ) -> Int

    private static let scanOptInMarkerNamesEntry = featureSymbol(
        "kswiftk_lean_parser_scan_opt_in_marker_names", as: ScanOptInMarkerNames.self
    )

    static func optInMarkerNames(in values: [String]) -> [String] {
        var input = values.joined(separator: ";")
        guard !input.isEmpty else { return [] }
        guard let scan = scanOptInMarkerNamesEntry else {
            preconditionFailure("Lean OptIn marker name scanning is unavailable")
        }
        return input.withUTF8 { bytes in
            var output = [UInt8](repeating: 0, count: bytes.count)
            let count = output.withUnsafeMutableBufferPointer {
                scan(bytes.baseAddress, bytes.count, $0.baseAddress)
            }
            precondition(count >= 0 && count <= output.count, "Lean OptIn marker name scanning failed")
            return output.prefix(count).split(separator: UInt8(ascii: "\n")).map {
                String(decoding: $0, as: UTF8.self)
            }
        }
    }
}

extension LeanParser {
    struct OrphanActualFacts: OptionSet {
        let rawValue: UInt8

        static let hasDeclarationSite = Self(rawValue: 1 << 0)
        static let bundledStdlib = Self(rawValue: 1 << 1)
        static let actualParent = Self(rawValue: 1 << 2)
        static let sameNameExpect = Self(rawValue: 1 << 3)
    }

    static func orphanActualDiagnosticIndices(_ facts: [OrphanActualFacts]) -> [Int] {
        guard let result = runScan(
            OrphanActualDiagnosticsInput(bytes: facts.map(\.rawValue)),
            capacityBoost: facts.count
        ), result.words.allSatisfy({ $0 < UInt64(facts.count) })
        else {
            preconditionFailure("Lean orphan actual diagnostic planning failed.")
        }
        return result.words.map(Int.init)
    }
}

extension LeanParser {
    static func serializerMask(count: Int, flags: [Bool]) -> (all: UInt64, optional: UInt64, required: UInt64)? {
        guard flags.count >= count else { return nil }
        guard let result = runScan(SerializerMaskInput(flags: flags.prefix(count).map { $0 ? 1 : 0 })) else { return nil }
        return (result.allMask, result.optionalMask, result.requiredMask)
    }
}

extension LeanParser {
    static func serializerProperties(_ input: [UInt64]) -> [(nameId: UInt64, shaped: [UInt8]?)]? {
        guard let result = runScan(
            SerializerPropertiesInput(words: input),
            capacityBoost: input.count + 4096
        ) else { return nil }
        let output = result.words
        guard output.count >= 1 else { return nil }
        let count = Int(output[0])
        var result2: [(nameId: UInt64, shaped: [UInt8]?)] = []
        var pos = 1
        for _ in 0 ..< count {
            guard pos + 3 <= output.count else { return nil }
            let nameId = output[pos]
            let shapedFlag = output[pos + 1]
            let byteCount = Int(output[pos + 2])
            pos += 3
            if shapedFlag == 1 {
                guard pos + byteCount <= output.count else { return nil }
                result2.append((nameId, (0 ..< byteCount).map { UInt8(output[pos + $0]) }))
                pos += byteCount
            } else {
                result2.append((nameId, nil))
            }
        }
        return result2
    }
}

struct TestInheritanceOutcome {
    let kept: Bool
    let removeIDs: [Int]
    let annotations: UInt64
}

extension LeanParser {
    static func testInheritance(_ input: [UInt64]) -> TestInheritanceOutcome?? {
        guard input.count >= 10 else { return nil }
        let n = Int(input[0])
        guard input.count >= 10 + 4 * n else { return nil }
        let tail = 1 + 4 * n
        guard let result = runScan(TestInheritanceInput(
            methods: Array(input[1 ..< tail]),
            declNameId: input[tail],
            declOverride: input[tail + 1],
            declParamsEmpty: input[tail + 2],
            declReceiverNil: input[tail + 3],
            declContextEmpty: input[tail + 4],
            declTags: input[tail + 5],
            testBit: input[tail + 6],
            ignoreBit: input[tail + 7],
            lifecycleMask: input[tail + 8]
        )) else { return nil }
        guard result.kept <= 1 else { return nil }
        var removeIDs: [Int] = []
        removeIDs.reserveCapacity(result.removeIds.count)
        for id in result.removeIds {
            guard id <= UInt64(Int.max) else { return nil }
            removeIDs.append(Int(id))
        }
        return .some(TestInheritanceOutcome(kept: result.kept == 1, removeIDs: removeIDs, annotations: result.annotations))
    }
}

struct TestSuiteHook {
    let name: String
    let isDeclaredInSuite: Bool
    let isPrivate: Bool
    let beforeClass: Bool
    let afterClass: Bool
}

extension LeanParser {
    private typealias CompareHookNames = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt8
    private typealias TestSuiteHookPlan = @convention(c) (
        UnsafePointer<UInt8>, Int, UInt8, UnsafeRawPointer, CompareHookNames,
        UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let testSuiteHookEntry = featureSymbol(
        "kswiftk_lean_parser_test_suite_hooks", as: TestSuiteHookPlan.self
    )

    static func testSuiteHooks(_ hooks: [TestSuiteHook], hasSuite: Bool) -> (before: [Int], after: [Int])? {
        guard !hooks.isEmpty else { return ([], []) }
        guard let entry = testSuiteHookEntry else { return nil }
        let flags: [UInt8] = hooks.map { hook in
            (hook.isDeclaredInSuite ? 1 : 0) | (hook.isPrivate ? 2 : 0)
                | (hook.beforeClass ? 4 : 0) | (hook.afterClass ? 8 : 0)
        }
        let count = hooks.count
        var output = Array(repeating: UInt64.max, count: 1 + 2 * count)
        let nameLT: CompareHookNames = { context, lhs, rhs in
            let hooks = context.assumingMemoryBound(to: TestSuiteHook.self)
            return hooks[lhs].name < hooks[rhs].name ? 1 : 0
        }
        let written = hooks.withUnsafeBufferPointer { candidates in
            flags.withUnsafeBufferPointer { input in
                output.withUnsafeMutableBufferPointer { result in
                    entry(input.baseAddress!, count, hasSuite ? 1 : 0, candidates.baseAddress!, nameLT,
                          result.baseAddress!, result.count)
                }
            }
        }
        guard written >= 1, written <= UInt64(output.count),
              output[0] <= UInt64(count), output[0] < written,
              written - 1 - output[0] <= UInt64(count) else { return nil }
        let beforeEnd = 1 + Int(output[0])
        let indices = output[1..<Int(written)]
        guard indices.allSatisfy({ $0 < UInt64(count) }) else { return nil }
        return (indices[..<beforeEnd].map(Int.init), indices[beforeEnd...].map(Int.init))
    }
}

// MARK: - ContractImplicationPlan

extension LeanParser {
    enum ContractNarrowing {
        case nonNull
        case booleanTrue
        case booleanFalse
        case isType(TypeID)
    }

    private enum ContractNarrowingOpcode: UInt64 {
        case nonNull = 0
        case booleanTrue = 1
        case booleanFalse = 2
        case isType = 3

        init(_ condition: ContractArgumentCondition) {
            switch condition {
            case .nonNull: self = .nonNull
            case .booleanTrue: self = .booleanTrue
            case .booleanFalse: self = .booleanFalse
            case .isType: self = .isType
            }
        }
    }

    private static func contractReturnTag(_ condition: ContractReturnCondition) -> UInt64 {
        switch condition {
        case .normally: 0
        case .returnsTrue: 1
        case .returnsFalse: 2
        case .returnsNull: 3
        case .returnsNotNull: 4
        }
    }

    static func contractImplicationPlan(
        effects: [ContractImplicationEffect],
        result: ContractReturnCondition,
        arguments: [CallArgument],
        parameterMapping: [Int: Int],
        receiver: ExprID?,
        hasReceiverType: Bool
    ) -> [(argument: ExprID, narrowing: ContractNarrowing)]? {
        var words: [UInt64] = []
        words.reserveCapacity(5 * effects.count + 2 * parameterMapping.count)
        for effect in effects {
            words.append(contractReturnTag(effect.returnCondition))
            switch effect.target {
            case let .valueParameter(index):
                words.append(0)
                words.append(UInt64(truncatingIfNeeded: index))
            case .extensionReceiver:
                words.append(1)
                words.append(0)
            }
            words.append(ContractNarrowingOpcode(effect.argumentCondition).rawValue)
            words.append(effect.targetType == nil ? 0 : 1)
        }
        for (argument, parameter) in parameterMapping {
            words.append(UInt64(truncatingIfNeeded: argument))
            words.append(UInt64(truncatingIfNeeded: parameter))
        }
        guard let plan = runScan(ContractImplicationPlanInput(
            words: words,
            effectCount: UInt64(effects.count),
            argumentCount: UInt64(arguments.count),
            hasReceiverType: hasReceiverType,
            hasMemberReceiver: receiver != nil,
            result: contractReturnTag(result)
        )), plan.valid, plan.words.count.isMultiple(of: 3) else { return nil }

        var operations: [(argument: ExprID, narrowing: ContractNarrowing)] = []
        operations.reserveCapacity(plan.words.count / 3)
        for offset in stride(from: 0, to: plan.words.count, by: 3) {
            let slot = plan.words[offset + 1]
            let effectIndex = plan.words[offset + 2]
            guard let opcode = ContractNarrowingOpcode(rawValue: plan.words[offset]),
                  slot <= UInt64(arguments.count), effectIndex < UInt64(effects.count)
            else { return nil }
            guard let argument = slot == UInt64(arguments.count) ? receiver : arguments[Int(slot)].expr
            else { return nil }
            let narrowing: ContractNarrowing
            switch opcode {
            case .nonNull: narrowing = .nonNull
            case .booleanTrue: narrowing = .booleanTrue
            case .booleanFalse: narrowing = .booleanFalse
            case .isType:
                guard let targetType = effects[Int(effectIndex)].targetType else { return nil }
                narrowing = .isType(targetType)
            }
            operations.append((argument, narrowing))
        }
        return operations
    }
}
