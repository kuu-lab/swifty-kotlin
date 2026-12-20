import Foundation

// MARK: - PlatformInteropSupport

extension LeanParser {
    private static func appendAllOpenU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendAllOpenString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendAllOpenU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Selects class/member entity indexes that all-open must mark open.
    static func allOpenSelection(
        triggers: [String],
        entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])]
    ) -> [Int]? {
        var input: [UInt8] = []
        appendAllOpenU64(&input, UInt64(triggers.count))
        for trigger in triggers { appendAllOpenString(&input, trigger) }
        appendAllOpenU64(&input, UInt64(entities.count))
        for entity in entities {
            appendAllOpenU64(&input, entity.kind)
            appendAllOpenU64(&input, entity.parentPlusOne)
            appendAllOpenU64(&input, entity.isPrivate ? 1 : 0)
            appendAllOpenU64(&input, entity.flags)
            appendAllOpenU64(&input, UInt64(entity.annotations.count))
            for annotation in entity.annotations { appendAllOpenString(&input, annotation) }
        }
        guard let result = runScan(AllOpenSelectionInput(bytes: input), capacityBoost: entities.count + 2),
              let count = result.words.first,
              count <= UInt64(entities.count),
              result.words.count == Int(count) + 1
        else { return nil }
        return result.words.dropFirst().map(Int.init)
    }
}

extension LeanParser {
    private typealias SAMQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt64, UInt64) -> UInt64
    private typealias SelectSAM = @convention(c) (
        UnsafePointer<UInt64>?, Int, Int, UnsafeMutableRawPointer, SAMQuery
    ) -> UInt64

    private static let selectSAM = featureSymbol("kswiftk_lean_parser_effective_sam", as: SelectSAM.self)

    private struct SAMQueries {
        let candidates: [SymbolID]
        let requirement: (SymbolID) -> (key: UInt64, isProperty: Bool)
        let owner: (SymbolID) -> SymbolID?
        let isSubtype: (SymbolID, SymbolID) -> Bool

        func query(_ kind: UInt8, _ first: UInt64, _ second: UInt64) -> UInt64 {
            switch kind {
            case 0:
                let member = requirement(candidates[Int(first)])
                return (member.key << 1) | (member.isProperty ? 1 : 0)
            case 1:
                guard let symbol = owner(candidates[Int(first)]) else { return 0 }
                return UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
            case 2:
                let candidate = SymbolID(rawValue: Int32(bitPattern: UInt32(first)))
                let existing = SymbolID(rawValue: Int32(bitPattern: UInt32(second)))
                return isSubtype(candidate, existing) ? 1 : 0
            default:
                preconditionFailure("Unknown SAM requirement query")
            }
        }
    }

    static func effectiveSAMMethod(
        concreteKeys: [UInt64],
        candidates: [SymbolID],
        requirement: @escaping (SymbolID) -> (key: UInt64, isProperty: Bool),
        owner: @escaping (SymbolID) -> SymbolID?,
        isSubtype: @escaping (SymbolID, SymbolID) -> Bool
    ) -> SymbolID? {
        let selectSAM = requireLeanResult(selectSAM)
        var queries = SAMQueries(candidates: candidates, requirement: requirement, owner: owner, isSubtype: isSubtype)
        let selected = concreteKeys.withUnsafeBufferPointer { keys in
            withUnsafeMutablePointer(to: &queries) { context in
                selectSAM(keys.baseAddress, keys.count, candidates.count, context) { context, kind, first, second in
                    context.assumingMemoryBound(to: SAMQueries.self).pointee.query(kind, first, second)
                }
            }
        }
        precondition(selected <= UInt64(candidates.count), "Invalid result from the Lean SAM selector")
        return selected == 0 ? nil : candidates[Int(selected) - 1]
    }
}

extension LeanParser {
    static func erasedBridgeCheck(
        bytes: [UInt8],
        nodeCount: Int,
        startRaw: UInt32,
        acceptsNullMode: Bool
    ) -> (acceptsNull: Bool, checkTypeRaw: UInt32?)? {
        guard let result = runScan(ErasedBridgeChecksInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount),
            startRaw: UInt64(startRaw),
            mode: acceptsNullMode ? 0 : 1
        )), result.words.count == 3 else { return nil }
        let accepts = result.words[0]
        let hasType = result.words[1]
        let raw = result.words[2]
        guard accepts <= 1, hasType <= 1, raw <= UInt64(UInt32.max) else { return nil }
        return (accepts == 1, hasType == 1 ? UInt32(raw) : nil)
    }

    static func erasedBridgeCastPlan(
        _ input: ErasedBridgeCastPlanInput
    ) -> (target: TypeID, dispatchBound: TypeID, targetNullable: Bool)? {
        let words = requireLeanResult(runScan(input)).words
        if words.isEmpty { return nil }
        guard words.count == 3,
              let target = UInt32(exactly: words[0]),
              let dispatchBound = UInt32(exactly: words[1]),
              words[2] <= 1
        else {
            preconditionFailure("Lean returned an invalid erased bridge cast plan")
        }
        return (
            TypeID(rawValue: Int32(bitPattern: target)),
            TypeID(rawValue: Int32(bitPattern: dispatchBound)),
            words[2] == 1
        )
    }

    static func erasedBridgeNeedsCast(dispatchIsSubtype: Bool) -> Bool {
        requireLeanResult(bindings?.scalars.erasedBridgeCastDecision.call(
            ErasedBridgeCastDecisionInput(dispatchIsSubtype: dispatchIsSubtype)
        )).needsCast
    }
}

extension LeanParser {
    static func jvmCoroutineMemberPlanDecision(
        memberName: String,
        argumentCount: UInt64,
        hasSuspendFunctionType: Bool,
        suspendFunctionHasReceiver: Bool,
        createCoroutineCalleeValid: Bool,
        isContinuationReceiver: Bool,
        isResultReceiver: Bool
    ) -> JVMCoroutineMemberPlanResult? {
        runScan(JVMCoroutineMemberPlanInput(
            memberName: Array(memberName.utf8),
            argumentCount: argumentCount,
            hasSuspendFunctionType: hasSuspendFunctionType,
            suspendFunctionHasReceiver: suspendFunctionHasReceiver,
            createCoroutineCalleeValid: createCoroutineCalleeValid,
            isContinuationReceiver: isContinuationReceiver,
            isResultReceiver: isResultReceiver
        ))
    }
}

extension LeanParser {
    typealias JVMMutableCollectionSelection = LeanBindings.JVMTypeCheckSelection.MutableCollectionKind
    typealias JVMCastSelectionRoute = LeanBindings.JVMTypeCheckSelection.CastRoute
    typealias JVMInstanceCheckSelectionRoute = LeanBindings.JVMTypeCheckSelection.InstanceCheckRoute

    static func jvmMutableCollectionSelection(kind: String) -> JVMMutableCollectionSelection? {
        switch kind {
        case "MutableIterable": .mutableIterable
        case "MutableIterator": .mutableIterator
        case "MutableCollection": .mutableCollection
        case "MutableList": .mutableList
        case "MutableSet": .mutableSet
        case "MutableMap": .mutableMap
        default: nil
        }
    }

    private static let jvmCastSelectionBinding = JVMCastSelectionScalar(resolve: resolveFeatureSymbol)
    private static let jvmInstanceCheckSelectionBinding = JVMInstanceCheckSelectionScalar(resolve: resolveFeatureSymbol)

    static func jvmCastSelection(_ input: JVMCastSelectionInput) -> (route: JVMCastSelectionRoute, inlineOperation: UInt8) {
        let output = requireLeanResult(jvmCastSelectionBinding?.call(input))
        return (output.route, output.inlineOperation)
    }

    static func jvmInstanceCheckSelection(_ input: JVMInstanceCheckSelectionInput) -> (route: JVMInstanceCheckSelectionRoute, nullIsInstance: Bool) {
        let output = requireLeanResult(jvmInstanceCheckSelectionBinding?.call(input))
        return (output.route, output.nullIsInstance)
    }
}

typealias JVMVarargElementAction = LeanBindings.JVMVarargElement.ElementAction

extension LeanParser {
    private static let jvmVarargElementSelectionScalarBinding: JVMVarargElementSelectionScalar? = {
        JVMVarargElementSelectionScalar(resolve: resolveFeatureSymbol)
    }()
    private static let jvmVarargSpreadPlanScalarBinding: JVMVarargSpreadPlanScalar? = {
        JVMVarargSpreadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmVarargElementAction(_ input: JVMVarargElementSelectionInput) -> JVMVarargElementAction? {
        jvmVarargElementSelectionScalarBinding?.call(input)?.action
    }

    static func jvmVarargCopiesSpreadArray(spread: Bool, componentIsReference: Bool) -> Bool? {
        let input = JVMVarargSpreadPlanInput(spread: spread, componentIsReference: componentIsReference)
        return jvmVarargSpreadPlanScalarBinding?.call(input)?.copyArray
    }
}

extension LeanParser {
    typealias JavaPlatformNullReturnAdjustment = LeanBindings.JavaPlatformNullReturningSignatures.ReturnAdjustment

    private static func javaPlatformNullTypeKind(_ kind: TypeKind) -> LeanBindings.JavaPlatformNullReturningSignatures.TypeKind {
        switch kind {
        case .typeParam: .typeParameter
        case .classType: .classType
        case .stringStruct, .any: .stringOrAny
        default: .other
        }
    }

    private static let javaPlatformNullReturnBinding = JavaPlatformNullReturnScalar(resolve: resolveFeatureSymbol)
    private static let javaPlatformNullArgumentBinding = JavaPlatformNullArgumentScalar(resolve: resolveFeatureSymbol)

    static func javaPlatformNullReturnAdjustment(
        kind: TypeKind,
        nullable: Bool,
        isClassParameter: Bool
    ) -> JavaPlatformNullReturnAdjustment {
        let input = JavaPlatformNullReturnInput(
            kind: javaPlatformNullTypeKind(kind),
            nullable: nullable,
            isClassParameter: isClassParameter
        )
        guard let result = javaPlatformNullReturnBinding?.call(input) else {
            preconditionFailure("Lean did not return a valid Java platform return adjustment")
        }
        return result.adjustment
    }

    static func javaPlatformNullArgumentAdjustment(kind: TypeKind) -> Bool {
        let input = JavaPlatformNullArgumentInput(kind: javaPlatformNullTypeKind(kind))
        guard let result = javaPlatformNullArgumentBinding?.call(input) else {
            preconditionFailure("Lean did not return a valid Java platform argument adjustment")
        }
        return result.makePlatform
    }
}

extension LeanParser {
    static func javaProperties(_ text: String) throws -> [(key: String, value: String)] {
        let input = text.utf16.map(UInt64.init)
        guard input.count <= (Int.max - 4) / 3 else { throw javaPropertiesUnavailable }
        guard let result = runScan(
            JavaPropertiesInput(units: input),
            capacityBoost: input.count * 3 + 4
        ) else { throw javaPropertiesUnavailable }
        let words = result.words
        guard let status = words.first else { throw javaPropertiesUnavailable }
        if status == 1 {
            throw KlibFormatError.invalidManifest("malformed Unicode escape")
        }
        guard status == 0, words.count >= 2 else { throw javaPropertiesUnavailable }
        let pairCount = Int(words[1])
        var pairs: [(key: String, value: String)] = []
        pairs.reserveCapacity(pairCount)
        var position = 2

        func readUnits() throws -> [UInt16] {
            guard position < words.count else { throw javaPropertiesUnavailable }
            let count = Int(words[position])
            position += 1
            guard count <= words.count - position else { throw javaPropertiesUnavailable }
            let slice = words[position ..< position + count]
            position += count
            return try slice.map { word in
                guard let unit = UInt16(exactly: word) else { throw javaPropertiesUnavailable }
                return unit
            }
        }

        for _ in 0 ..< pairCount {
            let keyUnits = try readUnits()
            let valueUnits = try readUnits()
            pairs.append((
                key: String(decoding: keyUnits, as: UTF16.self),
                value: String(decoding: valueUnits, as: UTF16.self)
            ))
        }
        guard position == words.count else { throw javaPropertiesUnavailable }
        return pairs
    }

    private static var javaPropertiesUnavailable: KlibFormatError {
        .unreadableContainer("Unable to run the bundled Lean Java Properties parser. Build it with Scripts/build_lean.sh.")
    }
}

extension LeanParser {
    /// Decodes the generated Lean `@JvmOverloads` plan. The word stream is
    /// `[planCount]`, followed by `[keptCount, omittedCount] + kept + omitted`
    /// for each wrapper in production order.
    static func jvmOverloadsPlans(defaults: [Bool]) -> [(kept: [Int], omitted: [Int])]? {
        var bytes = defaults.map { $0 ? UInt8(1) : UInt8(0) }
        let parameterCount = bytes.count
        // Quadratic wrapper streams are deliberately larger than the logical
        // boolean input. The input format carries ignored zero padding after
        // `parameterCount` bytes so the generated scan transport allocates
        // enough output words while Lean still reads only the logical prefix.
        let paddedCount = max(parameterCount, 8 * parameterCount * (parameterCount + 2))
        if paddedCount > bytes.count {
            bytes.append(contentsOf: repeatElement(0, count: paddedCount - bytes.count))
        }
        guard let result = runScan(JvmOverloadsPlanInput(bytes: bytes, parameterCount: UInt64(parameterCount))),
              let planCountWord = result.words.first,
              planCountWord <= UInt64(Int.max)
        else { return nil }
        let planCount = Int(planCountWord)
        var offset = 1
        var plans: [(kept: [Int], omitted: [Int])] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 2 <= result.words.count else { return nil }
            guard result.words[offset] <= UInt64(Int.max),
                  result.words[offset + 1] <= UInt64(Int.max)
            else { return nil }
            let keptCount = Int(result.words[offset])
            let omittedCount = Int(result.words[offset + 1])
            offset += 2
            guard offset + keptCount + omittedCount <= result.words.count else { return nil }
            func indices(_ count: Int) -> [Int]? {
                var values: [Int] = []
                values.reserveCapacity(count)
                for _ in 0 ..< count {
                    let word = result.words[offset]
                    guard word <= UInt64(Int.max) else { return nil }
                    values.append(Int(word))
                    offset += 1
                }
                return values
            }
            guard let kept = indices(keptCount), let omitted = indices(omittedCount) else { return nil }
            let validPosition = { (index: Int) in index >= 0 && index < parameterCount }
            guard kept.allSatisfy(validPosition), omitted.allSatisfy(validPosition),
                  kept.count == Set(kept).count, omitted.count == Set(omitted).count,
                  Set(kept).isDisjoint(with: Set(omitted)),
                  (kept + omitted).sorted() == Array(0 ..< parameterCount),
                  kept == kept.sorted(), omitted == omitted.sorted()
            else { return nil }
            plans.append((kept: kept, omitted: omitted))
        }
        guard offset == result.words.count else { return nil }
        return plans
    }
}

extension LeanParser {
    /// Runs the generated typed word bridge. The flat input is a partial Sema
    /// graph; Lean decides whether it is sufficient or names the next symbol
    /// that must be materialized.
    static func kclassAncestorRegistrationPlan(
        values: [UInt64],
        capacityBoost: Int
    ) -> KClassAncestorRegistrationResult? {
        runScan(
            KClassAncestorRegistrationInput(values: values),
            capacityBoost: capacityBoost
        )
    }
}

extension LeanParser {
    private typealias KClassSupertypes = @convention(c) (
        UInt8, UnsafePointer<UInt8>, UnsafePointer<Int>, UnsafePointer<UInt8>?, Int,
        UnsafeMutablePointer<UInt8>, Int
    ) -> Int

    private static let kclassSupertypesEntry = featureSymbol(
        "kswiftk_lean_parser_kclass_supertypes", as: KClassSupertypes.self
    )

    static func kclassSupertypesJoined(
        kind: SymbolKind,
        qualifiedName: String,
        simpleName: String,
        entries: [(display: String, isClass: Bool)]
    ) -> String? {
        let entry = requireLeanResult(kclassSupertypesEntry)
        let kindTag = kind.transportOrdinal
        var bytes: [UInt8] = []
        var lengths: [Int] = []
        func append(_ string: String) {
            lengths.append(string.utf8.count)
            bytes.append(contentsOf: string.utf8)
        }

        append(qualifiedName)
        append(simpleName)
        let enumPrefixLength = "kotlin.Enum".count
        for (display, _) in entries {
            append(display)
            // Lean strings compare code points. Supply Swift's canonical equality
            // key and a prefix ending at a Swift grapheme boundary.
            append(display.precomposedStringWithCanonicalMapping)
            append(kind == .enumClass ? String(display.prefix(enumPrefixLength)) : "")
        }
        bytes.append(0)

        let classFlags: [UInt8] = entries.map { $0.isClass ? 1 : 0 }
        let implicitCapacity = max(
            "kotlin.Annotation|kotlin.Any".utf8.count,
            "kotlin.Enum<>|".utf8.count + max(qualifiedName.utf8.count, simpleName.utf8.count)
        )
        let outputCapacity = implicitCapacity + entries.reduce(0) { $0 + $1.display.utf8.count + 1 }
        var output = [UInt8](repeating: 0, count: outputCapacity)
        let written = entry(kindTag, bytes, lengths, classFlags, classFlags.count, &output, outputCapacity)
        precondition(written >= 0 && written <= outputCapacity, "Invalid Lean KClass supertype output length")
        return written == 0 ? nil : String(decoding: output.prefix(written), as: UTF8.self)
    }
}

extension LeanParser {
    enum MetroEntrySelectionOutcome {
        case success([Int])
        case invalid(Int)
    }

    private static func appendMetroEntryU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendMetroEntryString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendMetroEntryU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Plans Metro graph entry selection from an interface graph whose root is owner 0.
    static func metroEntrySelection(
        owners: [(interfaces: [UInt64], methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)])]
    ) -> MetroEntrySelectionOutcome? {
        var input: [UInt8] = []
        appendMetroEntryU64(&input, UInt64(owners.count))
        var methodTotal = 0
        for owner in owners {
            appendMetroEntryU64(&input, UInt64(owner.interfaces.count))
            for interface in owner.interfaces { appendMetroEntryU64(&input, interface) }
            appendMetroEntryU64(&input, UInt64(owner.methods.count))
            methodTotal += owner.methods.count
            for method in owner.methods {
                appendMetroEntryU64(&input, method.id)
                appendMetroEntryString(&input, method.key)
                var flags: UInt64 = 0
                if method.isAbstract { flags |= 1 }
                if method.isSuspend { flags |= 2 }
                if method.isUnit { flags |= 4 }
                appendMetroEntryU64(&input, flags)
                appendMetroEntryU64(&input, method.parameterCount)
            }
        }
        guard let result = runScan(MetroEntrySelectionInput(bytes: input), capacityBoost: methodTotal + 4),
              let status = result.words.first
        else { return nil }
        if status == 0, result.words.count == 2 {
            return .invalid(Int(result.words[1]))
        }
        if status == 1, result.words.count >= 2 {
            let count = Int(result.words[1])
            guard result.words.count == count + 2 else { return nil }
            return .success(result.words.dropFirst(2).map(Int.init))
        }
        return nil
    }
}

extension LeanParser {
    /// Canonicalizes one serialized Metro qualifier annotation through the
    /// generated Lean scan binding. The packed result is
    /// `[byteCount] + little-endian byte words`; an empty result means the
    /// serialized input was rejected and the caller uses its fallback.
    static func metroQualifierKey(_ bytes: [UInt8]) -> [UInt8]? {
        guard let result = runScan(MetroQualifierKeyInput(bytes: bytes)),
              let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard byteCount > 0, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}

extension LeanParser {
    private static func appendParcelSelectionU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// Selects a Parcel read/write method. Input and output use the numeric
    /// type/method tags proved in `ParserProofs.ParcelMethodSelection`.
    static func parcelMethodSelection(typeTag: UInt64, isRead: Bool, availabilityBits: UInt64) -> UInt64? {
        var input: [UInt8] = []
        appendParcelSelectionU64(&input, typeTag)
        appendParcelSelectionU64(&input, isRead ? 1 : 0)
        appendParcelSelectionU64(&input, availabilityBits)
        guard let result = runScan(ParcelMethodSelectionInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        return result.words[0]
    }
}

extension LeanParser {
    private static func appendParcelizeEligibilityU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendParcelizeEligibilityString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendParcelizeEligibilityU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Evaluates Parcelize eligibility from a direct-supertype graph.
    /// Nodes contain dot-separated fully qualified names, simple names, and edge target indices.
    static func parcelizeEligibility(
        isClass: Bool,
        isInner: Bool,
        originBits: UInt64,
        nodes: [(fqName: String, simpleName: String, edges: [UInt64])]
    ) -> UInt64? {
        var input: [UInt8] = []
        appendParcelizeEligibilityU64(&input, isClass ? 1 : 0)
        appendParcelizeEligibilityU64(&input, isInner ? 1 : 0)
        appendParcelizeEligibilityU64(&input, originBits)
        appendParcelizeEligibilityU64(&input, UInt64(nodes.count))
        for node in nodes {
            appendParcelizeEligibilityString(&input, node.fqName)
            appendParcelizeEligibilityString(&input, node.simpleName)
            appendParcelizeEligibilityU64(&input, UInt64(node.edges.count))
            for edge in node.edges {
                appendParcelizeEligibilityU64(&input, edge)
            }
        }
        guard let result = runScan(ParcelizeEligibilityInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        return result.words[0]
    }
}

extension LeanParser {
    /// Parses length-prefixed frontend flags through the generated Lean scan
    /// binding. The packed result is `[byteCount] + little-endian byte words`.
    static func pluginOptionsPlan(_ bytes: [UInt8]) -> [UInt8]? {
        guard let result = runScan(
            PluginOptionsInput(bytes: bytes),
            capacityBoost: bytes.count / 4 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return output
    }
}

// MARK: - MavenResolution

extension LeanParser {
    static func splitMavenCoordinate(_ text: String) -> (group: Substring, artifact: Substring, version: Substring)? {
        // A colon joined to a combining mark is a different Swift Character.
        let characters: [UInt8] = text.map { $0 == ":" ? 0x3A : 0 }
        guard let result = runScan(MavenCoordinateInput(characters: characters)) else {
            preconditionFailure("Lean Maven coordinate parser is unavailable")
        }
        guard result.valid else { return nil }

        let firstColon = text.index(text.startIndex, offsetBy: Int(result.firstColon))
        let secondColon = text.index(firstColon, offsetBy: Int(result.secondColon - result.firstColon))
        return (
            text[..<firstColon],
            text[text.index(after: firstColon)..<secondColon],
            text[text.index(after: secondColon)...]
        )
    }
}

extension LeanParser {
    private typealias MavenTraversalReadEdge = @convention(c) (
        UnsafeMutableRawPointer, Int, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt8
    private typealias MavenTraversalLoadDescriptor = @convention(c) (
        UnsafeMutableRawPointer, UInt64, UnsafeMutablePointer<UInt>
    ) -> UInt
    private typealias MavenTraversalEmitRequest = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt8) -> Void
    private typealias MavenTraversalFinishModule = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Void
    private typealias MavenTraversalEntry = @convention(c) (
        UnsafeMutableRawPointer, Int, UnsafePointer<UInt64>?, Int,
        MavenTraversalReadEdge, MavenTraversalLoadDescriptor, MavenTraversalEmitRequest, MavenTraversalFinishModule
    ) -> Int32

    private static let mavenTraversalEntry = featureSymbol(
        "kswiftk_lean_parser_maven_dependency_traversal", as: MavenTraversalEntry.self
    )

    typealias MavenTraversalDescriptor = (
        constraints: [MavenDependencyResolver.Dependency], dependencies: [MavenDependencyResolver.Dependency]
    )

    private final class MavenTraversalIO {
        struct EncodedEdge {
            let module: UInt64
            let version: UInt64
            let strict: Bool
        }

        let load: (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?
        private var moduleIDs: [MavenModuleID: UInt64] = [:]
        var modules: [MavenModuleID] = []
        var versions: [String] = []
        var edges: [EncodedEdge] = []
        var entries: [MavenDependencyResolver.VersionRequest] = []
        var order: [MavenModuleID] = []
        var requests: [MavenModuleID: MavenDependencyResolver.Requests] = [:]

        init(load: @escaping (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?) {
            self.load = load
        }

        func moduleID(_ module: MavenModuleID) -> UInt64 {
            if let id = moduleIDs[module] { return id }
            let id = UInt64(modules.count)
            modules.append(module)
            moduleIDs[module] = id
            return id
        }

        func encode(_ edges: [MavenDependencyResolver.Dependency]) -> [EncodedEdge] {
            edges.map { edge in
                let version = UInt64(versions.count)
                versions.append(edge.version)
                return EncodedEdge(module: moduleID(edge.module), version: version, strict: edge.strict)
            }
        }

        func takeRequests() -> MavenDependencyResolver.Requests {
            defer { entries = [] }
            return MavenDependencyResolver.Requests(entries: entries)
        }

        static func from(_ pointer: UnsafeMutableRawPointer) -> MavenTraversalIO {
            Unmanaged<MavenTraversalIO>.fromOpaque(pointer).takeUnretainedValue()
        }
    }

    static func mavenDependencyTraversal(
        roots: [MavenCoordinate], excluded: Set<MavenModuleID>,
        load: (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?
    ) -> (order: [MavenModuleID], requests: [MavenModuleID: MavenDependencyResolver.Requests])? {
        guard let entry = mavenTraversalEntry else { return nil }
        return withoutActuallyEscaping(load) { load in
            let state = MavenTraversalIO(load: load)
            let excludedIDs = excluded.map(state.moduleID)
            state.edges = state.encode(roots.map { .init(module: $0.module, version: $0.version, strict: false) })
            let status = excludedIDs.withUnsafeBufferPointer { buffer in
                entry(
                    Unmanaged.passUnretained(state).toOpaque(), roots.count, buffer.baseAddress, buffer.count,
                    { context, index, module, version in
                        let edge = MavenTraversalIO.from(context).edges[index]
                        module.pointee = edge.module
                        version.pointee = edge.version
                        return edge.strict ? 1 : 0
                    },
                    { context, moduleID, constraintCount in
                        let state = MavenTraversalIO.from(context)
                        let module = state.modules[Int(moduleID)]
                        guard let descriptor = state.load(module, state.takeRequests()) else { return UInt.max }
                        constraintCount.pointee = UInt(descriptor.constraints.count)
                        state.edges = state.encode(descriptor.constraints) + state.encode(descriptor.dependencies)
                        return UInt(state.edges.count)
                    },
                    { context, version, strict in
                        let state = MavenTraversalIO.from(context)
                        let entry = MavenDependencyResolver.VersionRequest(
                            version: state.versions[Int(version)], strict: strict != 0
                        )
                        state.entries.append(entry)
                    },
                    { context, moduleID in
                        let state = MavenTraversalIO.from(context)
                        let module = state.modules[Int(moduleID)]
                        state.order.append(module)
                        state.requests[module] = state.takeRequests()
                    }
                )
            }
            guard status == 1 else { return nil }
            return (state.order, state.requests)
        }
    }
}

package struct LeanMavenManagedVersionEntry: Equatable {
    package let group: String
    package let artifact: String
    package let version: String

    package init(group: String, artifact: String, version: String) {
        self.group = group
        self.artifact = artifact
        self.version = version
    }
}

package func mergeMavenManagedVersionsWithLean(
    inherited: [LeanMavenManagedVersionEntry],
    explicit: [LeanMavenManagedVersionEntry],
    boms: [[LeanMavenManagedVersionEntry]]
) -> [LeanMavenManagedVersionEntry]? {
    LeanParser.mavenManagedVersions(inherited: inherited, explicit: explicit, boms: boms)
}

extension LeanParser {
    static func mavenManagedVersions(
        inherited: [LeanMavenManagedVersionEntry],
        explicit: [LeanMavenManagedVersionEntry],
        boms: [[LeanMavenManagedVersionEntry]]
    ) -> [LeanMavenManagedVersionEntry]? {
        var input: [UInt64] = []
        func appendString(_ string: String) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }
        func appendEntry(_ entry: LeanMavenManagedVersionEntry) {
            appendString(entry.group)
            appendString(entry.artifact)
            appendString(entry.version)
        }
        func appendEntries(_ entries: [LeanMavenManagedVersionEntry]) {
            input.append(UInt64(entries.count))
            for entry in entries { appendEntry(entry) }
        }

        appendEntries(inherited)
        appendEntries(explicit)
        input.append(UInt64(boms.count))
        for bom in boms { appendEntries(bom) }

        guard let scanResult = runScan(
            MavenManagedVersionsInput(words: input),
            capacityBoost: input.count + 4
        ), scanResult.valid != 0, scanResult.output.count >= 1 else { return nil }
        let outputWords = scanResult.output
        let writtenCount = outputWords.count
        var offset = 0

        func readCount() -> Int? {
            guard offset < writtenCount, outputWords[offset] <= UInt64(Int.max) else { return nil }
            let count = Int(outputWords[offset])
            offset += 1
            return count
        }
        func readString() -> String? {
            guard let length = readCount(), length <= writtenCount - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(length)
            for word in outputWords[offset ..< offset + length] {
                guard word <= 255 else { return nil }
                bytes.append(UInt8(word))
            }
            offset += length
            return String(decoding: bytes, as: UTF8.self)
        }
        func readEntry() -> LeanMavenManagedVersionEntry? {
            guard let group = readString(), let artifact = readString(), let version = readString() else { return nil }
            return LeanMavenManagedVersionEntry(group: group, artifact: artifact, version: version)
        }

        guard let count = readCount(), count <= writtenCount - offset else { return nil }
        var entries: [LeanMavenManagedVersionEntry] = []
        entries.reserveCapacity(count)
        for _ in 0 ..< count {
            guard let entry = readEntry() else { return nil }
            entries.append(entry)
        }
        guard offset == writtenCount else { return nil }
        return entries
    }
}

extension LeanParser {
    static func mavenPOMExpansion(_ text: String, properties: [String: String]) -> String? {
        let textBytes = Array(text.utf8)
        var input: [UInt64] = [UInt64(textBytes.count), UInt64(properties.count)]
        input.append(contentsOf: textBytes.map(UInt64.init))
        for (key, value) in properties {
            let keyBytes = Array(key.utf8)
            let valueBytes = Array(value.utf8)
            input.append(UInt64(keyBytes.count))
            input.append(UInt64(valueBytes.count))
            input.append(contentsOf: keyBytes.map(UInt64.init))
            input.append(contentsOf: valueBytes.map(UInt64.init))
        }

        // At most eight replacements are performed and every replacement value is
        // present in the input stream, so this generous input-proportional buffer
        // is sufficient; the C word-plan layer rejects undersized writes.
        guard let scanResult = runScan(
            MavenPOMExpansionInput(words: input),
            capacityBoost: input.count * 10 + 16
        ), scanResult.valid != 0, scanResult.output.count >= 1,
           scanResult.output[0] <= UInt64(Int.max),
           scanResult.output.count == Int(scanResult.output[0]) + 1
        else { return nil }
        let output = scanResult.output
        let byteCount = Int(output[0])
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        if byteCount > 0 {
            for index in 1 ... byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

extension LeanParser {
    enum MavenRepositoryCacheDecision: UInt64 {
        case returnCached = 0
        case returnMissing = 1
        case rejectOffline = 2
        case searchRepositories = 3
    }

    enum MavenRepositorySearchDecision: UInt64 {
        case tryRepository = 0
        case storeArtifact = 1
        case markMissing = 2
        case returnMissing = 3
    }

    private typealias MavenRepositoryCache = @convention(c) (UInt8, UInt8, UInt8) -> UInt64
    private typealias MavenRepositorySearch = @convention(c) (UInt8, UInt8, UnsafePointer<UInt8>?, Int) -> UInt64

    private static let mavenRepositoryCacheEntry = featureSymbol(
        "kswiftk_lean_maven_repository_cache", as: MavenRepositoryCache.self
    )
    private static let mavenRepositorySearchEntry = featureSymbol(
        "kswiftk_lean_maven_repository_search", as: MavenRepositorySearch.self
    )

    static func mavenRepositoryCache(
        hasArtifact: Bool, hasMarker: Bool, offline: Bool
    ) -> MavenRepositoryCacheDecision? {
        guard let decide = mavenRepositoryCacheEntry else { return nil }
        return MavenRepositoryCacheDecision(rawValue: decide(hasArtifact ? 1 : 0, hasMarker ? 1 : 0, offline ? 1 : 0))
    }

    static func mavenRepositorySearch(
        found: Bool, hasNext: Bool, suffix: [UInt8]
    ) -> MavenRepositorySearchDecision? {
        guard let decide = mavenRepositorySearchEntry else { return nil }
        return suffix.withUnsafeBufferPointer { bytes in
            MavenRepositorySearchDecision(rawValue: decide(
                found ? 1 : 0, hasNext ? 1 : 0, bytes.baseAddress, bytes.count
            ))
        }
    }
}

extension LeanParser {
    static func mavenRequestSelection(_ input: [UInt64]) -> Int? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(
            MavenRequestsInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.position <= UInt64(Int.max) else { return nil }
        return Int(result.position)
    }
}

extension LeanParser {
    static func encodeMavenVersion(_ version: String) -> [UInt64] {
        let bytes = [UInt8](version.utf8)
        guard let result = runScan(
            MavenVersionScanInput(bytes: bytes),
            capacityBoost: bytes.count * 2 + 64
        ) else {
            preconditionFailure("Lean Maven version encoding is unavailable")
        }
        return result.words
    }

    static func compareMavenVersions(_ left: [UInt64], _ right: [UInt64]) -> ComparisonResult {
        var input: [UInt64] = [UInt64(left.count)]
        input.append(contentsOf: left)
        input.append(UInt64(right.count))
        input.append(contentsOf: right)
        guard let scanResult = runScan(
            MavenVersionInput(words: input),
            capacityBoost: 8
        ), scanResult.valid != 0 else {
            preconditionFailure("Lean Maven version comparison is unavailable")
        }
        let result = scanResult.comparison
        switch result {
        case 0: return .orderedAscending
        case 1: return .orderedSame
        case 2: return .orderedDescending
        default: preconditionFailure("Lean returned an invalid Maven version comparison")
        }
    }
}

// MARK: - LombokSignatureSelection

extension LeanParser {
    static func lombokMatchingCallable(
        in candidates: [SymbolID],
        kind: SymbolKind,
        owner: SymbolID,
        arity: Int,
        symbols: SymbolTable
    ) -> SymbolID? {
        var words: [UInt64] = []
        words.reserveCapacity(candidates.count * 3)
        for candidate in candidates {
            words.append(lombokKindCode(symbols.symbol(candidate)?.kind))
            words.append(symbols.parentSymbol(for: candidate).map(lombokOwnerCode) ?? UInt64.max)
            words.append(symbols.functionSignature(for: candidate).map { UInt64($0.parameterTypes.count) } ?? UInt64.max)
        }
        let result = requireLeanResult(runScan(LombokMatchingCallableInput(
            candidates: words,
            kind: lombokKindCode(kind),
            owner: lombokOwnerCode(owner),
            arity: UInt64(arity)
        )))
        return lombokSelectedSymbol(result.indexPlusOne, in: candidates)
    }

    static func lombokSuperclass(in supertypes: [SymbolID], symbols: SymbolTable) -> SymbolID? {
        let kinds = supertypes.map { lombokKindCode(symbols.symbol($0)?.kind) }
        let result = requireLeanResult(runScan(LombokSuperclassInput(kinds: kinds)))
        return lombokSelectedSymbol(result.indexPlusOne, in: supertypes)
    }

    private static func lombokOwnerCode(_ owner: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: owner.rawValue))
    }

    private static func lombokKindCode(_ kind: SymbolKind?) -> UInt64 {
        switch kind {
        case .constructor: 1
        case .function: 2
        case .class: 3
        case .enumClass: 4
        default: 0
        }
    }

    private static func lombokSelectedSymbol(_ indexPlusOne: UInt64, in candidates: [SymbolID]) -> SymbolID? {
        guard indexPlusOne != 0 else { return nil }
        let index = Int(exactly: indexPlusOne - 1).flatMap { candidates.indices.contains($0) ? $0 : nil }
        return candidates[requireLeanResult(index)]
    }
}

// MARK: - LombokSupport

extension LeanParser {
    private static func appendLombokAccessorU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendLombokAccessorString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendLombokAccessorU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func readLombokAccessorU64(_ bytes: [UInt8], at index: Int) -> UInt64? {
        guard index + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for offset in 0 ..< 8 {
            value |= UInt64(bytes[index + offset]) << UInt64(offset * 8)
        }
        return value
    }

    private static func readLombokAccessorString(_ bytes: [UInt8], at index: Int) -> (String, Int)? {
        guard let count = readLombokAccessorU64(bytes, at: index), count <= UInt64(Int.max) else { return nil }
        let end = index + 8 + Int(count)
        guard end <= bytes.count else { return nil }
        return (String(decoding: bytes[(index + 8) ..< end], as: UTF8.self), end)
    }

    /// Returns getter and setter names planned by Lean. The scan output is a
    /// packed byte stream `[valid] + frame(base) + frame(getter) + frame(setter)`, where each
    /// frame is a little-endian byte count followed by UTF-8 bytes.
    static func lombokAccessorNames(
        propertyName: String,
        prefixes: [String],
        isBoolean: Bool,
        fluent: Bool,
        noIsPrefix: Bool
    ) -> (base: String, getter: String, setter: String)? {
        var input: [UInt8] = []
        appendLombokAccessorString(&input, propertyName)
        appendLombokAccessorU64(&input, UInt64(prefixes.count))
        for prefix in prefixes {
            appendLombokAccessorString(&input, prefix)
        }
        input.append(isBoolean ? 1 : 0)
        input.append(fluent ? 1 : 0)
        input.append(noIsPrefix ? 1 : 0)

        guard let result = runScan(
            LombokAccessorNamesInput(bytes: input),
            capacityBoost: input.count / 4 + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8, byteCount >= 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        guard bytes[0] == 1,
              let base = readLombokAccessorString(bytes, at: 1),
              let getter = readLombokAccessorString(bytes, at: base.1),
              let setter = readLombokAccessorString(bytes, at: getter.1),
              setter.1 == bytes.count
        else { return nil }
        return (base.0, getter.0, setter.0)
    }
}

extension LeanParser {
    private static func appendLombokConfigU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendLombokConfigString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendLombokConfigU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func readLombokConfigU64(_ bytes: [UInt8], at index: Int) -> UInt64? {
        guard index + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for offset in 0 ..< 8 {
            value |= UInt64(bytes[index + offset]) << UInt64(offset * 8)
        }
        return value
    }

    private static func readLombokConfigString(_ bytes: [UInt8], at index: Int) -> (String, Int)? {
        guard let count = readLombokConfigU64(bytes, at: index), count <= UInt64(Int.max) else { return nil }
        let end = index + 8 + Int(count)
        guard end <= bytes.count else { return nil }
        return (String(decoding: bytes[(index + 8) ..< end], as: UTF8.self), end)
    }

    /// Evaluates already-loaded lombok.config lines in file order through Lean.
    /// The packed output is `[valid] + seven booleans + prefix list + builder/log strings`.
    static func lombokConfig(files: [[String]]) -> (
        accessorsFluent: Bool,
        accessorsChain: Bool,
        accessorsPrefix: [String],
        getterNoIsPrefix: Bool,
        toStringIncludeFieldNames: Bool,
        toStringOnlyExplicitlyIncluded: Bool,
        equalsOnlyExplicitlyIncluded: Bool,
        builderClassName: String,
        logFieldName: String,
        logFieldIsStatic: Bool
    )? {
        var input: [UInt8] = []
        appendLombokConfigU64(&input, UInt64(files.count))
        for lines in files {
            appendLombokConfigU64(&input, UInt64(lines.count))
            for line in lines {
                appendLombokConfigString(&input, line)
            }
        }

        guard let result = runScan(
            LombokConfigInput(bytes: input),
            capacityBoost: input.count / 8 + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8, byteCount >= 8 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.words[1 + index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        guard bytes[0] == 1 else { return nil }
        func boolAt(_ index: Int) -> Bool { bytes[index] != 0 }
        var position = 8
        guard let prefixCountWord = readLombokConfigU64(bytes, at: position), prefixCountWord <= UInt64(Int.max) else { return nil }
        position += 8
        var prefixes: [String] = []
        prefixes.reserveCapacity(Int(prefixCountWord))
        for _ in 0 ..< Int(prefixCountWord) {
            guard let prefix = readLombokConfigString(bytes, at: position) else { return nil }
            prefixes.append(prefix.0)
            position = prefix.1
        }
        guard let builder = readLombokConfigString(bytes, at: position),
              let logField = readLombokConfigString(bytes, at: builder.1),
              logField.1 == bytes.count
        else { return nil }
        return (
            accessorsFluent: boolAt(1),
            accessorsChain: boolAt(2),
            accessorsPrefix: prefixes,
            getterNoIsPrefix: boolAt(3),
            toStringIncludeFieldNames: boolAt(4),
            toStringOnlyExplicitlyIncluded: boolAt(5),
            equalsOnlyExplicitlyIncluded: boolAt(6),
            builderClassName: builder.0,
            logFieldName: logField.0,
            logFieldIsStatic: boolAt(7)
        )
    }
}

extension LeanParser {
    /// Returns `[valid, count] + selected property indexes` from the Lean scan.
    static func lombokPropertySelection(bytes: [UInt8]) -> [Int]? {
        guard let result = runScan(
            LombokPropertySelectionInput(bytes: bytes),
            capacityBoost: bytes.count / 8 + 8
        ), result.words.count >= 2, result.words[0] == 1,
              result.words.count == 2 + Int(result.words[1])
        else { return nil }
        return result.words.dropFirst(2).map(Int.init)
    }
}

// MARK: - PluginSelection

private struct PluginSelectionInput {
    private(set) var bytes: [UInt8] = []

    init(triggers: [String], entityCount: Int) {
        appendAnnotations(triggers)
        appendWord(UInt64(entityCount))
    }

    mutating func appendWord(_ word: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64(shift)))
        }
    }

    mutating func appendAnnotations(_ annotations: [String]) {
        appendWord(UInt64(annotations.count))
        for annotation in annotations {
            let utf8 = annotation.utf8
            appendWord(UInt64(utf8.count))
            bytes.append(contentsOf: utf8)
        }
    }

    static func indexes(from words: [UInt64], entityCount: Int) -> [Int]? {
        guard let count = words.first, count == UInt64(words.count - 1),
              count <= UInt64(entityCount),
              words.dropFirst().allSatisfy({ $0 < UInt64(entityCount) })
        else { return nil }
        return words.dropFirst().map(Int.init)
    }
}

extension LeanParser {
    static func samWithReceiverSelection(
        triggers: [String]?,
        candidates: [(kind: SymbolKind, flags: SymbolFlags, annotations: [String])]
    ) -> [Int]? {
        // Normalize UTF-8 to preserve Swift String equality in the Lean comparison.
        var input = PluginSelectionInput(
            triggers: (triggers ?? []).map(\.precomposedStringWithCanonicalMapping),
            entityCount: candidates.count
        )
        for candidate in candidates {
            var flags: UInt64 = 0
            if candidate.kind == .interface { flags |= 1 << 0 }
            if candidate.flags.contains(.funInterface) { flags |= 1 << 1 }
            if candidate.flags.contains(.synthetic) { flags |= 1 << 2 }
            if candidate.flags.contains(.precomputedStdlibSynthetic) { flags |= 1 << 3 }
            input.appendWord(flags)
            input.appendAnnotations(candidate.annotations.map(\.precomposedStringWithCanonicalMapping))
        }
        let request = SamWithReceiverSelectionInput(bytes: input.bytes, matchAnnotations: triggers != nil)
        guard let result = runScan(request)
        else { return nil }
        return PluginSelectionInput.indexes(from: result.words, entityCount: candidates.count)
    }
}

// MARK: - CLITargetTriple

package func parseCLITargetTriple(_ value: String) -> TargetTriple? {
    let indices = Array(value.indices) + [value.endIndex]
    // The legacy separator is a whole Swift Character. A hyphen with a combining mark is not a separator.
    let graphemes = indices.dropLast().map { value[$0].asciiValue ?? UInt8.max }
    let result = requireLeanResult(LeanParser.runScan(CLITargetTripleInput(graphemes: graphemes)))
    switch result.kind {
    case 0:
        return nil
    case 1:
        return .wasmWASI
    case 2:
        return .wasmJS
    case 3:
        let end = UInt64(graphemes.count)
        precondition(
            result.archEnd < result.vendorEnd && result.vendorEnd < result.osEnd
                && result.versionEnd <= end
                && (result.osEnd < result.versionEnd || (result.osEnd == end && result.versionEnd == end)),
            "Lean returned invalid CLI target triple offsets"
        )
        let archEnd = Int(result.archEnd)
        let vendorEnd = Int(result.vendorEnd)
        let osEnd = Int(result.osEnd)
        let versionEnd = Int(result.versionEnd)
        return TargetTriple(
            arch: String(value[..<indices[archEnd]]),
            vendor: String(value[indices[archEnd + 1] ..< indices[vendorEnd]]),
            os: String(value[indices[vendorEnd + 1] ..< indices[osEnd]]),
            osVersion: osEnd == graphemes.count ? nil : String(value[indices[osEnd + 1] ..< indices[versionEnd]])
        )
    default:
        preconditionFailure("Lean returned an invalid CLI target triple kind")
    }
}

// MARK: - BatchManifest

package struct LeanBatchManifestJob: Equatable {
    package let stdout: String
    package let stderr: String
    package let exitCode: String
    package let arguments: [String]

    package static func parse(_ text: String) -> [Self] {
        requireLeanResult(LeanParser.batchManifestJobs(text))
    }
}

extension LeanParser {
    static func batchManifestJobs(_ text: String) -> [LeanBatchManifestJob]? {
        let source = Array(text.utf8)
        // Only single-byte graphemes can be delimiters. Preserve the original byte offsets.
        var graphemes: [UInt8] = []
        graphemes.reserveCapacity(source.count)
        for character in text {
            let bytes = character.utf8
            if bytes.count == 1, let byte = bytes.first {
                graphemes.append(byte)
            } else {
                graphemes.append(contentsOf: repeatElement(0, count: bytes.count))
            }
        }
        // A job with t tabs needs 2t + 3 output words and has at least three tabs.
        let capacity = graphemes.lazy.filter { $0 == 0x09 }.count * 3
        guard let result = runScan(BatchManifestInput(graphemes: graphemes), capacityBoost: capacity) else {
            return nil
        }

        var words = result.words[...]
        func readField() -> String? {
            guard let start = words.popFirst(), let end = words.popFirst(),
                  start <= end, end <= UInt64(source.count)
            else { return nil }
            return String(decoding: source[Int(start) ..< Int(end)], as: UTF8.self)
        }

        var jobs: [LeanBatchManifestJob] = []
        while let count = words.popFirst() {
            guard let stdout = readField(), let stderr = readField(), let exitCode = readField(),
                  count <= UInt64(words.count / 2)
            else { return nil }
            var arguments: [String] = []
            arguments.reserveCapacity(Int(count))
            for _ in 0 ..< Int(count) {
                guard let argument = readField() else { return nil }
                arguments.append(argument)
            }
            jobs.append(.init(stdout: stdout, stderr: stderr, exitCode: exitCode, arguments: arguments))
        }
        return jobs
    }
}

// MARK: - JavaCheckedList

extension LeanParser {
    private struct JavaCheckedListProjection {
        let liftArguments: (Int) -> [TypeArg]?
        var lastProjection: (index: Int, arguments: [TypeArg])?
    }

    private typealias JavaCheckedListArity = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias JavaCheckedListSearch = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, JavaCheckedListArity
    ) -> UInt64

    private static let javaCheckedListEntry = featureSymbol(
        "kswiftk_lean_parser_java_checked_list", as: JavaCheckedListSearch.self
    )

    private static let javaCheckedListArity: JavaCheckedListArity = { pointer, index in
        let projection = pointer.assumingMemoryBound(to: JavaCheckedListProjection.self)
        guard let arguments = projection.pointee.liftArguments(index) else { return 0 }
        projection.pointee.lastProjection = (index, arguments)
        return UInt64(arguments.count)
    }

    static func javaCheckedListArguments(_ input: [UInt64], liftArguments: (Int) -> [TypeArg]?) -> [TypeArg]? {
        guard let entry = javaCheckedListEntry else {
            preconditionFailure("Lean Java checkedList argument selection is unavailable")
        }
        return withoutActuallyEscaping(liftArguments) { liftArguments in
            var projection = JavaCheckedListProjection(liftArguments: liftArguments)
            let result = withUnsafeMutablePointer(to: &projection) { pointer in
                input.withUnsafeBufferPointer { input in
                    entry(input.baseAddress!, input.count, pointer, javaCheckedListArity)
                }
            }
            if result == 0 { return nil }
            guard let selected = projection.lastProjection, result == UInt64(selected.index) + 1 else {
                preconditionFailure("Lean Java checkedList argument selection returned an invalid result")
            }
            return selected.arguments
        }
    }
}

// MARK: - JavaCollectionsSignatures

extension LeanParser {
    typealias JavaCollectionsSignaturePosition = LeanBindings.Runtime.JavaCollectionsSignatureProjection.Position

    private static let javaCollectionsSignatureBinding = JavaCollectionsSignatureProjectionScalar(
        resolve: resolveFeatureSymbol
    )

    static func javaCollectionsSignatureUsesPlatformType(
        methodName: String,
        position: JavaCollectionsSignaturePosition,
        variance: TypeVariance,
        argumentKind: TypeKind
    ) -> Bool {
        let method: LeanBindings.Runtime.JavaCollectionsSignatureProjection.ViewMethod? = switch methodName {
        case "unmodifiableList": .unmodifiableList
        case "unmodifiableSet": .unmodifiableSet
        case "unmodifiableMap": .unmodifiableMap
        case "newSetFromMap": .newSetFromMap
        default: nil
        }
        let varianceCode: LeanBindings.Runtime.JavaCollectionsSignatureProjection.Variance = switch variance {
        case .invariant: .invariant
        case .out: .covariant
        case .in: .contravariant
        }
        let kind: LeanBindings.Runtime.JavaCollectionsSignatureProjection.ArgumentKind = switch argumentKind {
        case .typeParam: .typeParameter
        case .primitive(.boolean, _): .boolean
        default: .other
        }
        let decision = requireLeanResult(javaCollectionsSignatureBinding?.call(
            JavaCollectionsSignatureProjectionInput(
                method: method,
                position: position,
                variance: varianceCode,
                kind: kind
            )
        ))
        return decision.platform
    }
}

// MARK: - JsExportableType

extension LeanParser {
    static func jsExportableType(bytes: [UInt8], nodeCount: Int, edgeCount: Int) -> Bool? {
        guard let result = runScan(JsExportableTypeInput(
            bytes: bytes,
            nodeCount: UInt64(nodeCount),
            edgeCount: UInt64(edgeCount)
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 1 else {
            return nil
        }
        return result.words[0] == 1
    }
}

// MARK: - JsFileNameAnnotationArguments

extension LeanParser {
    typealias JsFileNameAnnotationKind = LeanBindings.JsFileNameAnnotationArguments.AnnotationKind
    typealias JsFileNameArgumentEvidence = LeanBindings.JsFileNameAnnotationArguments.ArgumentEvidence
    typealias JsFileNameArgumentDecision = LeanBindings.JsFileNameAnnotationArguments.Decision

    static func jsFileNameArgumentDecision(
        kind: JsFileNameAnnotationKind,
        argumentCount: Int,
        evidence: JsFileNameArgumentEvidence
    ) -> JsFileNameArgumentDecision {
        let result = runWordBatch([JsFileNameAnnotationArgumentsInput(
            kind: kind,
            argumentCount: UInt64(argumentCount),
            evidence: evidence
        )])?.first
        return requireLeanResult(result?.decision)
    }
}


// MARK: - JsStaticValidation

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

// MARK: - LinuxMappedPaths

package func linuxMappedPathsWithLean(_ maps: String) -> [String]? {
    let bytes = Array(maps.utf8)
    // A range uses two words per record, which needs at least twelve bytes including its newline.
    let rangeWordCapacity = bytes.count / 6 + 2
    guard let result = LeanParser.runScan(
        LinuxMappedPathsInput(bytes: bytes),
        capacityBoost: rangeWordCapacity
    ), result.words.count.isMultiple(of: 2) else {
        return nil
    }

    let words = result.words
    var paths: [String] = []
    paths.reserveCapacity(words.count / 2)
    for index in stride(from: 0, to: words.count, by: 2) {
        let start = words[index]
        let end = words[index + 1]
        guard start < end, end <= UInt64(bytes.count) else { return nil }
        paths.append(String(decoding: bytes[Int(start) ..< Int(end)], as: UTF8.self))
    }
    return paths
}

// MARK: - AndroidAAREntry

enum AndroidAAREntryKind: UInt8 {
    case ignored = 0
    case classpathJar = 1
    case resource = 2
    case asset = 3
    case nativeLibrary = 4
    case manifest = 5
}

extension LeanParser {
    static func classifyAndroidAAREntry(_ name: String) -> AndroidAAREntryKind {
        // Match ASCII rules on Swift character boundaries, including slashes with combining marks.
        let bytes = name.map { $0.asciiValue ?? UInt8.max }
        let result = requireLeanResult(runScan(AndroidAAREntryInput(bytes: bytes)))
        return requireLeanResult(AndroidAAREntryKind(rawValue: result.kind))
    }
}

// MARK: - AndroidJavaResources

package func shouldPackageAndroidJavaResourceWithLean(_ path: String) -> Bool {
    var bytes = resourcePathComparisonBytes(path)
    let pathLength = bytes.count
    bytes.append(contentsOf: resourcePathComparisonBytes(path.uppercased().precomposedStringWithCanonicalMapping))
    let request = AndroidJavaResourcesInput(bytes: bytes, pathLength: UInt64(pathLength))
    return requireLeanResult(LeanParser.runScan(request)).included
}

private func resourcePathComparisonBytes(_ path: String) -> [UInt8] {
    if path.utf8.allSatisfy({ $0 < 0x80 }) {
        return Array(path.utf8)
    }

    var bytes: [UInt8] = []
    bytes.reserveCapacity(path.utf8.count)
    for character in path {
        let utf8 = character.utf8
        if utf8.count == 1 {
            bytes.append(contentsOf: utf8)
        } else {
            // Keep literal ZIP separators and NUL bytes visible to the scanner.
            // Mask other ASCII bytes inside a grapheme so they cannot match an ASCII rule.
            for byte in utf8 {
                bytes.append(byte == 0 || byte == 0x2F || byte >= 0x80 ? byte : 0xFF)
            }
        }
    }
    return bytes
}

// MARK: - AndroidSupport

package enum AndroidResourceInputSelection: UInt8 {
    case none = 0
    case base = 1
    case overlay = 2
}

package struct AndroidResourceOverlayPlan: Equatable {
    package let resourceInputOrder: [Int]
    package let extraPackageIndices: [Int]
    package let appResourceInput: AndroidResourceInputSelection
    package let generatesR: Bool
}

/// Runs the typed Lean overlay planner. Package strings cross the boundary as
/// canonical UTF-8 comparison keys; Lean returns original resource-library
/// positions so the emitted `--extra-packages` value keeps the manifest's
/// spelling while ordering and deduplication remain in Lean.
package func androidResourceOverlayPlanWithLean(
    resourcePackages: [String?],
    appPackage: String,
    hasAppResources: Bool
) -> AndroidResourceOverlayPlan {
    func bytes(for package: String) -> [UInt8] {
        Array(package.precomposedStringWithCanonicalMapping.utf8)
    }

    var words: [UInt64] = [UInt64(resourcePackages.count)]
    for package in resourcePackages {
        guard let package else {
            words.append(0)
            words.append(0)
            continue
        }
        let packageBytes = bytes(for: package)
        words.append(1)
        words.append(UInt64(packageBytes.count))
        words.append(contentsOf: packageBytes.map(UInt64.init))
    }
    let appBytes = bytes(for: appPackage)
    words.append(UInt64(appBytes.count))
    words.append(contentsOf: appBytes.map(UInt64.init))

    let result = requireLeanResult(LeanParser.runScan(
        AndroidResourceOverlayInput(words: words, hasAppResources: hasAppResources)
    ))
    precondition(result.valid, "Invalid Lean Android resource overlay input")
    precondition(result.appResourceInput <= AndroidResourceInputSelection.overlay.rawValue)
    let inputCount = Int(result.inputCount)
    let extraPackageCount = Int(result.extraPackageCount)
    precondition(
        result.selections.count == inputCount + extraPackageCount,
        "Malformed Lean Android resource overlay selection"
    )
    let selections = result.selections.map(Int.init)
    return AndroidResourceOverlayPlan(
        resourceInputOrder: Array(selections.prefix(inputCount)),
        extraPackageIndices: Array(selections.dropFirst(inputCount)),
        appResourceInput: AndroidResourceInputSelection(rawValue: result.appResourceInput) ?? .none,
        generatesR: result.generatesR
    )
}

enum AndroidSDKPlatformSelection {
    case empty
    case selected(Int)
    case requestedMissing(String, installed: [Int])
}

extension LeanParser {
    private static let androidSDKPlatformEntry = featureSymbol(
        "kswiftk_lean_parser_android_sdk_platform", as: WordPlan.self
    )

    static func androidSDKPlatformSelection(
        _ versions: [String], requested: String?
    ) -> AndroidSDKPlatformSelection? {
        guard let entry = androidSDKPlatformEntry else { return nil }
        let candidateCount = UInt64(versions.count)
        var input: [UInt64] = [requested == nil ? 0 : 1, candidateCount]
        for version in versions {
            let bytes = version.utf8
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.lazy.map(UInt64.init))
        }
        if let requested {
            input.append(contentsOf: requested.utf8.lazy.map(UInt64.init))
        }

        let capacity = max(2, versions.count + 1)
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written > 0, written <= UInt64(capacity) else { return nil }

        switch output[0] {
        case 0:
            guard written == 1, requested == nil, versions.isEmpty else { return nil }
            return .empty
        case 1:
            guard written == 2, output[1] < candidateCount else { return nil }
            return .selected(Int(output[1]))
        case 2:
            guard let requested, written == candidateCount + 1 else { return nil }
            let installed = output[1 ..< Int(written)]
            guard installed.allSatisfy({ $0 < candidateCount }) else { return nil }
            return .requestedMissing(requested, installed: installed.map(Int.init))
        default:
            return nil
        }
    }
}

enum AndroidBuildToolsPlan {
    case useRequested(String)
    case missingRequested(String, installed: [Int])
    case probe([Int], fallback: Int)
    case empty
}

extension LeanParser {
    private static func androidSDKVersionDecision(operation: UInt64, _ lhs: String, _ rhs: String) -> Bool? {
        let leftBytes = Array(lhs.utf8)
        let rightBytes = Array(rhs.utf8)
        var input: [UInt64] = [operation, UInt64(leftBytes.count), UInt64(rightBytes.count)]
        input.append(contentsOf: leftBytes.map(UInt64.init))
        input.append(contentsOf: rightBytes.map(UInt64.init))
        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.result <= 1 else { return nil }
        return result.result == 1
    }

    static func androidSDKVersionAscending(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 1, lhs, rhs)
    }

    static func androidBuildToolsPlan(_ versions: [String], requested: String?) -> AndroidBuildToolsPlan? {
        var input: [UInt64] = [2, requested == nil ? 0 : 1, UInt64(versions.count)]
        for version in versions {
            let bytes = version.utf8
            // Swift String equality includes canonically equivalent Unicode spellings.
            input.append(version == requested ? 1 : 0)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.lazy.map(UInt64.init))
        }

        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: versions.count + 8
        ), result.valid != 0 else { return nil }
        let output = result.output
        guard let tag = output.first else { return nil }
        let payload = output.dropFirst()
        guard payload.allSatisfy({ $0 < UInt64(versions.count) }) else { return nil }

        switch tag {
        case 0:
            guard let requested, payload.isEmpty else { return nil }
            return .useRequested(requested)
        case 1:
            guard let requested, payload.count == versions.count else { return nil }
            return .missingRequested(requested, installed: payload.map(Int.init))
        case 2:
            guard requested == nil, let fallback = payload.first,
                  payload.count - 1 == versions.count, versions.count > 0
            else { return nil }
            return .probe(payload.dropFirst().map(Int.init), fallback: Int(fallback))
        case 3:
            guard requested == nil, versions.isEmpty, payload.isEmpty else { return nil }
            return .empty
        default:
            return nil
        }
    }

    static func androidBuildToolsSelection(executable: Int?, fallback: Int) -> Int? {
        let input: [UInt64] = [3, executable.map(UInt64.init) ?? UInt64.max, UInt64(fallback)]
        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.result <= UInt64(Int.max) else { return nil }
        return Int(result.result)
    }
}

extension LeanParser {
    private static let androidXMLAttributeOrderEntry = featureSymbol(
        "kswiftk_lean_parser_android_xml_attribute_order", as: WordPlan.self
    )

    static func androidXMLAttributeOrder(_ attributes: [(String, String)]) -> [(String, String)]? {
        guard attributes.count > 1 else { return attributes }
        guard let order = androidXMLAttributeOrderEntry else { return nil }

        let nameOrder = attributes.sorted { $0.0 < $1.0 }
        var input: [UInt64] = []
        for (name, _) in nameOrder {
            // Send one word per Swift Character so a combining mark can invalidate the xmlns prefix.
            // One character beyond android:name distinguishes an exact match from a longer name.
            let prefix = name.prefix(13)
            input.append(UInt64(prefix.count))
            input.append(contentsOf: prefix.lazy.map { UInt64($0.asciiValue ?? 0) })
        }
        var output = [UInt64](repeating: UInt64.max, count: attributes.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return order(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written == output.count, output.allSatisfy({ $0 < nameOrder.count }) else { return nil }
        return output.map { nameOrder[Int($0)] }
    }
}

extension LeanParser {
    /// Serializes one flattened Android XML event stream through the generated
    /// Lean scan binding. The packed result is `[byteCount] + byte words`.
    static func androidXMLSerializedDocument(events bytes: [UInt8], capacityBoost: Int) -> String? {
        guard let result = runScan(
            AndroidXMLSerializationInput(bytes: bytes),
            capacityBoost: capacityBoost
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max) else {
            return nil
        }
        let byteCount = Int(byteCountWord)
        guard byteCount > 0, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            let word = result.words[1 + index / 8]
            output.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        return String(decoding: output, as: UTF8.self)
    }
}

// MARK: - GlanceActivityAction

struct JVMGlanceActivityTargetScan: Equatable {
    let reifiedIndex: Int?
    let ordinaryIndex: Int?
    let defaultIndex: Int?

    var complete: (reified: Int, ordinary: Int, defaults: Int)? {
        guard let reifiedIndex, let ordinaryIndex, let defaultIndex else { return nil }
        return (reifiedIndex, ordinaryIndex, defaultIndex)
    }
}

enum JVMGlanceActivityCallRoute: Equatable {
    case none
    case ordinary
    case `default`
}

enum JVMGlanceActivityArgumentSlot: Equatable {
    case activity
    case explicitParameters
    case zeroParameters
    case defaultMask
    case zeroMarker
}

struct JVMGlanceActivityCallPlan: Equatable {
    let requiresDiagnostic: Bool
    let route: JVMGlanceActivityCallRoute
    let arguments: [JVMGlanceActivityArgumentSlot]
    let mask: UInt32
}

extension LeanParser {
    static func glanceActivityActionTargetScan(
        ordinaryMethods: [JVMForeignMethod],
        defaultArgumentMethods: [JVMForeignMethod]
    ) -> JVMGlanceActivityTargetScan? {
        var bytes: [UInt8] = []
        guard appendLength(ordinaryMethods.count, to: &bytes) else { return nil }
        for method in ordinaryMethods {
            guard appendFrame(method.owner, to: &bytes),
                  appendFrame(method.name, to: &bytes),
                  appendFrame(method.descriptor, to: &bytes)
            else { return nil }
            bytes.append(method.isStatic ? 1 : 0)
        }
        guard appendLength(defaultArgumentMethods.count, to: &bytes) else { return nil }
        for method in defaultArgumentMethods {
            guard appendFrame(method.name, to: &bytes),
                  appendFrame(method.descriptor, to: &bytes)
            else { return nil }
        }

        guard let result = runScan(GlanceActivityActionTargetInput(bytes: bytes)),
              result.words.count == 3,
              let reifiedIndex = decodeIndex(result.words[0], count: ordinaryMethods.count),
              let ordinaryIndex = decodeIndex(result.words[1], count: ordinaryMethods.count),
              let defaultIndex = decodeIndex(result.words[2], count: defaultArgumentMethods.count)
        else { return nil }
        return JVMGlanceActivityTargetScan(
            reifiedIndex: reifiedIndex,
            ordinaryIndex: ordinaryIndex,
            defaultIndex: defaultIndex
        )
    }

    static func glanceActivityActionCallPlan(
        hasTypeArgument: Bool,
        isConcreteClass: Bool,
        hasParametersArgument: Bool
    ) -> JVMGlanceActivityCallPlan? {
        guard let result = runWordBatch([GlanceActivityActionCallInput(
            hasTypeArgument: hasTypeArgument,
            isConcreteClass: isConcreteClass,
            hasParametersArgument: hasParametersArgument
        )])?.first,
              result.argumentCount <= 4,
              result.mask <= UInt64(UInt32.max)
        else { return nil }

        let count = Int(result.argumentCount)
        let encoded = [result.firstArgument, result.secondArgument, result.thirdArgument, result.fourthArgument]
        guard encoded[count...].allSatisfy({ $0 == 255 }) else { return nil }
        var arguments: [JVMGlanceActivityArgumentSlot] = []
        arguments.reserveCapacity(count)
        for word in encoded.prefix(count) {
            switch word {
            case 0: arguments.append(.activity)
            case 1: arguments.append(.explicitParameters)
            case 2: arguments.append(.zeroParameters)
            case 3: arguments.append(.defaultMask)
            case 4: arguments.append(.zeroMarker)
            default: return nil
            }
        }

        let route: JVMGlanceActivityCallRoute
        switch result.route {
        case 0: route = .none
        case 1: route = .ordinary
        case 2: route = .default
        default: return nil
        }
        guard result.requiresDiagnostic == (route == .none) else { return nil }
        return JVMGlanceActivityCallPlan(
            requiresDiagnostic: result.requiresDiagnostic,
            route: route,
            arguments: arguments,
            mask: UInt32(result.mask)
        )
    }

    private static func decodeIndex(_ word: UInt64, count: Int) -> Int?? {
        guard word != 0 else { return .some(nil) }
        guard word <= UInt64(count), let index = Int(exactly: word - 1) else { return nil }
        return .some(index)
    }

    private static func appendLength(_ value: Int, to bytes: inout [UInt8]) -> Bool {
        guard value >= 0, value <= Int(UInt32.max) else { return false }
        appendLE32(UInt32(value), to: &bytes)
        return true
    }

    private static func appendFrame(_ text: String, to bytes: inout [UInt8]) -> Bool {
        let frame = Array(text.utf8)
        guard appendLength(frame.count, to: &bytes) else { return false }
        bytes.append(contentsOf: frame)
        return true
    }

    private static func appendLE32(_ value: UInt32, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, to: 32, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }
}
