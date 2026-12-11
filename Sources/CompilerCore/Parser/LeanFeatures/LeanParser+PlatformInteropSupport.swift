import Foundation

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
        let decision = requireLeanResult(bindings?.scalars.erasedBridgeCastDecision.call(
            ErasedBridgeCastDecisionInput(dispatchIsSubtype: dispatchIsSubtype ? 1 : 0)
        ))
        precondition(decision.needsCast <= 1, "Lean returned an invalid erased bridge cast decision")
        return decision.needsCast == 1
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
    enum JVMMutableCollectionSelection: UInt8 {
        case none = 0
        case mutableIterable = 1
        case mutableIterator = 2
        case mutableCollection = 3
        case mutableList = 4
        case mutableSet = 5
        case mutableMap = 6

        init?(kind: String) {
            switch kind {
            case "MutableIterable": self = .mutableIterable
            case "MutableIterator": self = .mutableIterator
            case "MutableCollection": self = .mutableCollection
            case "MutableList": self = .mutableList
            case "MutableSet": self = .mutableSet
            case "MutableMap": self = .mutableMap
            default: return nil
            }
        }
    }

    enum JVMCastSelectionRoute: UInt8 {
        case runtimeToken = 0
        case inlineReified = 1
        case mutableUnsafeNullable = 2
        case mutableUnsafeNonNull = 3
        case mutableSafe = 4
        case referenceUnsafeNullError = 5
        case referenceUnsafeConvert = 6
        case referenceSafeInstanceOf = 7
        case unsupportedSafeCast = 8
    }

    enum JVMInstanceCheckSelectionRoute: UInt8 {
        case runtimeToken = 0
        case inlineReified = 1
        case needReferenceFacts = 2
        case mutableCollectionCheck = 3
        case referenceInstanceOf = 4
        case unsupported = 5
    }

    private static let jvmCastSelectionBinding = JVMCastSelectionScalar(resolve: resolveFeatureSymbol)
    private static let jvmInstanceCheckSelectionBinding = JVMInstanceCheckSelectionScalar(resolve: resolveFeatureSymbol)

    static func jvmCastSelection(_ input: JVMCastSelectionInput) -> (route: JVMCastSelectionRoute, inlineOperation: UInt8) {
        let result = jvmCastSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        guard let route = JVMCastSelectionRoute(rawValue: output.route) else {
            preconditionFailure("Lean returned an invalid JVM cast selection")
        }
        return (route, output.inlineOperation)
    }

    // Instance checks deliberately use a two-step oracle. Erasing the target
    // type can fail and must not be forced while a runtime-token or
    // inline-reified route wins.
    static func jvmInstanceCheckSelection(_ input: JVMInstanceCheckSelectionInput) -> (route: JVMInstanceCheckSelectionRoute, nullIsInstance: Bool) {
        let result = jvmInstanceCheckSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        guard let route = JVMInstanceCheckSelectionRoute(rawValue: output.route) else {
            preconditionFailure("Lean returned an invalid JVM instance-check selection")
        }
        return (route, output.nullIsInstance != 0)
    }
}

enum JVMVarargElementAction: UInt8 {
    case erased = 0
    case specialized = 1
    case needsSubstitution = 2
}

extension LeanParser {
    private static let jvmVarargElementSelectionScalarBinding: JVMVarargElementSelectionScalar? = {
        JVMVarargElementSelectionScalar(resolve: resolveFeatureSymbol)
    }()
    private static let jvmVarargSpreadPlanScalarBinding: JVMVarargSpreadPlanScalar? = {
        JVMVarargSpreadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmVarargElementAction(_ input: JVMVarargElementSelectionInput) -> JVMVarargElementAction? {
        jvmVarargElementSelectionScalarBinding?.call(input).flatMap { JVMVarargElementAction(rawValue: $0.action) }
    }

    static func jvmVarargCopiesSpreadArray(spread: Bool, componentIsReference: Bool) -> Bool? {
        let input = JVMVarargSpreadPlanInput(spread: spread ? 1 : 0, componentIsReference: componentIsReference ? 1 : 0)
        switch jvmVarargSpreadPlanScalarBinding?.call(input)?.copyArray {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}

extension LeanParser {
    private enum JavaPlatformNullTypeKind: UInt8 {
        case other = 0
        case typeParameter = 1
        case classType = 2
        case stringOrAny = 3

        init(_ kind: TypeKind) {
            switch kind {
            case .typeParam: self = .typeParameter
            case .classType: self = .classType
            case .stringStruct, .any: self = .stringOrAny
            default: self = .other
            }
        }
    }

    enum JavaPlatformNullReturnAdjustment: UInt8 {
        case keep = 0
        case makePlatform = 1
        case makePlatformWithArguments = 2
    }

    private static let javaPlatformNullReturnBinding = JavaPlatformNullReturnScalar(resolve: resolveFeatureSymbol)
    private static let javaPlatformNullArgumentBinding = JavaPlatformNullArgumentScalar(resolve: resolveFeatureSymbol)

    static func javaPlatformNullReturnAdjustment(
        kind: TypeKind,
        nullable: Bool,
        isClassParameter: Bool
    ) -> JavaPlatformNullReturnAdjustment {
        let input = JavaPlatformNullReturnInput(
            kind: JavaPlatformNullTypeKind(kind).rawValue,
            nullable: nullable ? 1 : 0,
            isClassParameter: isClassParameter ? 1 : 0
        )
        guard let result = javaPlatformNullReturnBinding?.call(input),
              let adjustment = JavaPlatformNullReturnAdjustment(rawValue: result.adjustment)
        else { preconditionFailure("Lean did not return a valid Java platform return adjustment") }
        return adjustment
    }

    static func javaPlatformNullArgumentAdjustment(kind: TypeKind) -> Bool {
        let input = JavaPlatformNullArgumentInput(kind: JavaPlatformNullTypeKind(kind).rawValue)
        switch javaPlatformNullArgumentBinding?.call(input)?.makePlatform {
        case 0?: return false
        case 1?: return true
        default: preconditionFailure("Lean did not return a valid Java platform argument adjustment")
        }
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
        let kindTag: UInt8 = switch kind {
        case .enumClass: 1
        case .annotationClass: 2
        case .interface: 3
        default: 0
        }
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
