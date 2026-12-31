import Foundation

public enum LeanCaptureVariancePlanner {
    public enum Variance: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
    }

    public static func compose(_ outer: Variance, with inner: Variance) -> Variance {
        func map(_ variance: Variance) -> LeanBindings.CaptureVariance {
            switch variance {
            case .invariant: .invariant
            case .out: .out
            case .in: .input
            }
        }
        if let variance = LeanParser.captureVarianceComposition(outer: map(outer), inner: map(inner)) {
            return switch variance {
            case .invariant: .invariant
            case .out: .out
            case .input: .in
            }
        }
        preconditionFailure("LeanCaptureVariancePlanner did not return a valid result")
    }
}

public enum LeanConstraintBoundPlanner {
    /// Mirrors `appendNonRedundantLowerBound`: returns the resulting bound
    /// list after inserting `value` given the precomputed subtype relations
    /// (valueIsSubtypeOf / isSubtypeOfValue per existing bound, in order).
    public static func insert(
        bounds: [UInt64],
        value: UInt64,
        valueIsSubtypeOf: [Bool],
        isSubtypeOfValue: [Bool]
    ) -> [UInt64] {
        if valueIsSubtypeOf.dropFirst(bounds.count).contains(true) { return bounds }
        var input: [UInt64] = [UInt64(bounds.count)] + bounds + [value]
        for index in bounds.indices {
            input.append(valueIsSubtypeOf.indices.contains(index) && valueIsSubtypeOf[index] ? 1 : 0)
            input.append(isSubtypeOfValue.indices.contains(index) && isSubtypeOfValue[index] ? 1 : 0)
        }
        if let output = LeanParser.constraintBoundInsert(input: input, capacity: bounds.count + 2),
           output.count >= 1,
           Int(output[0]) == output.count - 1 {
            return Array(output.dropFirst())
        }
        preconditionFailure("LeanConstraintBoundPlanner did not return a valid result")
    }
}

public enum LeanFunctionSubtypePlanner {
    public static func accepted(
        callableReferenceMismatch: Bool,
        countsEqual: Bool,
        suspendEqual: Bool,
        nullabilityOk: Bool,
        paramContravariant: [Bool],
        returnCovariant: Bool
    ) -> Bool {
        var flags: UInt64 = 0
        if callableReferenceMismatch { flags += 1 }
        if countsEqual { flags += 2 }
        if suspendEqual { flags += 4 }
        if nullabilityOk { flags += 8 }
        var input: [UInt64] = [flags, returnCovariant ? 1 : 0, UInt64(paramContravariant.count)]
        input.append(contentsOf: paramContravariant.map { $0 ? 1 : 0 })
        guard let result = LeanParser.runScan(FunctionSubtypeInput(words: input)), result.valid != 0 else {
            preconditionFailure("LeanFunctionSubtypePlanner did not return a valid result")
        }
        return result.accepted != 0
    }
}

public enum LeanGlbPlanner {
    public enum Result: UInt64 {
        case errorType = 0
        case singleType = 1
        case nullableNothing = 2
        case nothing = 3
        case intersection = 4
    }

    public static func decide(
        isEmpty: Bool,
        allEqual: Bool,
        containsNothing: Bool,
        containsNullableNothing: Bool,
        nullableNothingSubsumesAll: Bool
    ) -> Result {
        if let decision = LeanParser.glbSelection(
            isEmpty: isEmpty, allEqual: allEqual, containsNothing: containsNothing,
            containsNullableNothing: containsNullableNothing, nullableNothingSubsumesAll: nullableNothingSubsumesAll
        ) {
            return switch decision {
            case .errorType: .errorType
            case .singleType: .singleType
            case .nullableNothing: .nullableNothing
            case .nothing: .nothing
            case .intersection: .intersection
            }
        }
        preconditionFailure("LeanGlbPlanner did not return a valid result")
    }
}

public enum LeanLubNullabilityPlanner {
    public static func shouldWrap(anyMarked: Bool, anyCapable: Bool, baseCapable: Bool) -> Bool {
        return requireLeanResult(LeanParser.lubNullabilityDecision(
            anyMarked: anyMarked, anyCapable: anyCapable, baseCapable: baseCapable
        )) == .wrapped
    }
}

public enum LeanNullabilitySubtypePlanner {
    public typealias Tag = Nullability

    // The linked Lean model owns the complete, immutable three-by-three
    // nullability relation. Initialize its exact answers once (Swift static
    // initialization is thread safe), rather than crossing the FFI for every
    // subtype check. There are no type IDs, solver state or callbacks here.
    private static let decisions: [Bool] = {
        let tags: [LeanBindings.Nullability] = [.nonNull, .nullable, .platformType]
        return tags.flatMap { lhs in
            tags.map { rhs in
                requireLeanResult(LeanParser.nullabilitySubtypeDecision(lhs: lhs, rhs: rhs))
            }
        }
    }()

    private static func index(_ tag: Tag) -> Int {
        switch tag {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    public static func accepted(lhs: Tag, rhs: Tag) -> Bool {
        decisions[index(lhs) * 3 + index(rhs)]
    }
}

public enum LeanProjectionSubtypePlanner {
    public enum Kind: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case invalid = 4
    }

    public static func accepted(
        lhs: Kind, rhs: Kind, forward: Bool, backward: Bool
    ) -> Bool {
        func map(_ kind: Kind) -> LeanBindings.ProjectionKind {
            switch kind {
            case .invariant: .invariant
            case .out: .out
            case .in: .input
            case .star: .star
            case .invalid: .invalid
            }
        }
        return requireLeanResult(LeanParser.projectionSubtypeDecision(
            lhs: map(lhs), rhs: map(rhs),
            oracleForward: forward, oracleBackward: backward
        ))
    }
}

enum LeanSignatureVariancePlanner {
    static func prefix(
        kind: Int,
        declVariance: Int,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool = false,
        forcedWildcard: Bool = false
    ) -> String? {
        let leanKind: LeanBindings.ArgKind = switch kind {
        case 0: .invariant
        case 1: .inKind
        case 2: .outKind
        default: .star
        }
        let leanVariance: LeanBindings.Variance = switch declVariance {
        case 0: .vInvariant
        case 1: .vIn
        default: .vOut
        }
        return LeanParser.signatureVarianceScalar(
            kind: leanKind,
            declVariance: leanVariance,
            parameterPosition: parameterPosition,
            suppressed: suppressed,
            argumentFinal: argumentFinal,
            forcedWildcard: forcedWildcard
        ).map {
            switch $0 {
            case .plus: "+"
            case .minus: "-"
            case .starPrefix: "*"
            case .empty: ""
            }
        }
    }

    static func authoritativePrefix(
        kind: Int,
        declVariance: Int,
        parameterPosition: Bool,
        suppressed: Bool,
        argumentFinal: Bool = false,
        forcedWildcard: Bool = false
    ) -> String {
        requireLeanResult(prefix(
            kind: kind,
            declVariance: declVariance,
            parameterPosition: parameterPosition,
            suppressed: suppressed,
            argumentFinal: argumentFinal,
            forcedWildcard: forcedWildcard
        ))
    }
}

public enum LeanSubstituteNullabilityPlanner {
    public enum Outcome: UInt64 {
        case original = 0
        case wrapNullable = 1
        case useConcretePlain = 2
        case adjustToPlatform = 3
        case useConcreteNonNull = 4
    }

    public enum ParamNullability: UInt64 {
        case nullable = 0
        case platformType = 1
        case nonNull = 2
    }

    public static func decide(
        hasCapture: Bool, hasEntry: Bool,
        nullability: ParamNullability, concreteNullable: Bool
    ) -> Outcome {
        let leanNullability: LeanBindings.ParamNullability = switch nullability {
        case .nullable: .nullable
        case .platformType: .platformType
        case .nonNull: .nonNull
        }
        guard let outcome = LeanParser.substituteNullabilityDecision(
            hasCapture: hasCapture, hasEntry: hasEntry,
            nullability: leanNullability, concreteNullable: concreteNullable
        ) else {
            preconditionFailure("LeanSubstituteNullabilityPlanner did not return a valid result")
        }
        return switch outcome {
        case .original: .original
        case .wrapNullable: .wrapNullable
        case .useConcretePlain: .useConcretePlain
        case .adjustToPlatform: .adjustToPlatform
        case .useConcreteNonNull: .useConcreteNonNull
        }
    }
}

public enum LeanSubtypeDecompositionPlanner {
    public enum SubtypeShape: UInt64 {
        case typeParamNonNull = 0
        case typeParamOther = 1
        case nothingNullable = 2
        case other = 3
    }

    public enum Decomposition: UInt64 {
        case varToVar = 0
        case nothingToVar = 1
        case nonNullSubtypeToVar = 2
        case subtypeToVar = 3
    }

    public static func decide(rightIsNullable: Bool, shape: SubtypeShape) -> Decomposition {
        let leanShape: LeanBindings.SubtypeShape = switch shape {
        case .typeParamNonNull: .typeParamNonNull
        case .typeParamOther: .typeParamOther
        case .nothingNullable: .nothingNullable
        case .other: .other
        }
        guard let decomposition = LeanParser.subtypeDecompositionDecision(
            rightIsNullable: rightIsNullable, shape: leanShape
        ) else {
            preconditionFailure("LeanSubtypeDecompositionPlanner did not return a valid result")
        }
        return switch decomposition {
        case .varToVar: .varToVar
        case .nothingToVar: .nothingToVar
        case .nonNullSubtypeToVar: .nonNullSubtypeToVar
        case .subtypeToVar: .subtypeToVar
        }
    }
}

public enum LeanSignatureClassRefsPlanner {
    public static func classReferences(in signature: String) -> Set<String>? {
        let bytes = Array(signature.utf8)
        var input: [UInt64] = [UInt64(bytes.count)]
        for byte in bytes {
            input.append(UInt64(byte))
        }
        // Nested generic signatures can repeat outer name segments in each
        // emitted nested-class reference. Bound that duplication by the maximum
        // generic nesting depth; one length word is needed per possible `Lx;`
        // reference, plus the output-count header.
        var depth = 0
        var maxDepth = 0
        for byte in bytes {
            if byte == UInt8(ascii: "<") {
                depth += 1
                maxDepth = max(maxDepth, depth)
            } else if byte == UInt8(ascii: ">") {
                depth = max(0, depth - 1)
            }
        }
        let outputCapacity = 2 + bytes.count * (maxDepth + 1) + bytes.count / 3
        guard let output = LeanParser.signatureClassRefs(input, outputCapacity: outputCapacity),
              let header = output.first, let refCount = Int(exactly: header), refCount < output.count
        else { return nil }
        var references: Set<String> = []
        var index = 1
        for _ in 0 ..< refCount {
            guard index < output.count else { return nil }
            guard let nameLength = Int(exactly: output[index]) else { return nil }
            index += 1
            guard nameLength <= output.count - index else { return nil }
            let nameBytes = output[index ..< index + nameLength].map { UInt8(truncatingIfNeeded: $0) }
            guard let name = String(bytes: nameBytes, encoding: .utf8) else { return nil }
            if !name.isEmpty {
                references.insert(name)
            }
            index += nameLength
        }
        return index == output.count ? references : nil
    }

    public static func authoritativeClassReferences(in signature: String) -> Set<String> {
        requireLeanResult(classReferences(in: signature))
    }
}

public enum LeanMethodUpperBoundSetPlanner {
    /// Order-independent matching of upper-bound sets. `equivalentPairs`
    /// holds every ordered pair (lhs, rhs) — lhs from the first set, rhs from
    /// the second — for which the type-equivalence oracle holds.
    public static func matchSets(
        _ source: [[UInt64]],
        _ target: [[UInt64]],
        equivalentPairs: [(UInt64, UInt64)]
    ) -> Bool {
        guard source.count == target.count else { return false }
        var input: [UInt64] = [UInt64(equivalentPairs.count)]
        for (a, b) in equivalentPairs {
            input.append(a)
            input.append(b)
        }
        input.append(UInt64(source.count))
        for index in source.indices {
            input.append(UInt64(source[index].count))
            input.append(contentsOf: source[index])
            input.append(UInt64(target[index].count))
            input.append(contentsOf: target[index])
        }
        guard let result = LeanParser.runScan(MethodUpperBoundSetsInput(words: input)), result.valid != 0 else {
            preconditionFailure("LeanMethodUpperBoundSetPlanner did not return a valid result")
        }
        return result.matched != 0
    }
}

public enum LeanNominalAlignmentPlanner {
    public enum Decision: UInt64 {
        case reject = 0
        case direct = 1
        case lifted = 2
    }

    public static func decide(nullabilityOk: Bool, sameSymbol: Bool, reachable: Bool) -> Decision {
        if let alignment = LeanParser.nominalAlignmentDecision(
            nullabilityOk: nullabilityOk, sameSymbol: sameSymbol, reachable: reachable
        ) {
            return switch alignment {
            case .reject: .reject
            case .direct: .direct
            case .lifted: .lifted
            }
        }
        preconditionFailure("LeanNominalAlignmentPlanner did not return a valid result")
    }
}

struct LeanRangeSourceMemberResolution: Equatable {
    let markerKind: MemberDispatchReceiverKind?
    let receiverKind: MemberDispatchReceiverKind?
    let lookupTypeKind: MemberDispatchReceiverKind?
}

enum LeanRangeSourceMemberResolutionPlanner {
    enum PrimitiveType: UInt8 {
        case none = 0
        case int = 1
        case long = 2
        case uint = 3
        case ulong = 4
    }

    private static let orderedReceiverKinds: [MemberDispatchReceiverKind] = [
        .intRange, .longRange, .charRange, .uintRange, .ulongRange,
        .intProgression, .longProgression, .charProgression, .uintProgression, .ulongProgression,
        .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence,
    ]

    static func resolve(
        hasClassType: Bool,
        nominalKind: MemberDispatchReceiverKind?,
        isRangeExpr: Bool,
        allowSyntacticRangeExpression: Bool,
        isFloatingPointRangeExpr: Bool,
        isCharRangeExpr: Bool,
        isULongRangeExpr: Bool,
        isUIntRangeExpr: Bool,
        primitiveType: PrimitiveType,
        isDownTo: Bool
    ) -> LeanRangeSourceMemberResolution {
        guard let result = LeanParser.runWordBatch([RangeSourceMemberResolutionInput(
            hasClassType: hasClassType,
            nominalKind: tag(for: nominalKind),
            isRangeExpr: isRangeExpr,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: isFloatingPointRangeExpr,
            isCharRangeExpr: isCharRangeExpr,
            isULongRangeExpr: isULongRangeExpr,
            isUIntRangeExpr: isUIntRangeExpr,
            primitiveType: primitiveType.rawValue,
            isDownTo: isDownTo
        )])?.first else {
            preconditionFailure("LeanRangeSourceMemberResolutionPlanner did not return a valid result")
        }
        return LeanRangeSourceMemberResolution(
            markerKind: receiverKind(forTag: result.markerKind),
            receiverKind: receiverKind(forTag: result.receiverKind),
            lookupTypeKind: receiverKind(forTag: result.lookupTypeKind)
        )
    }

    private static func tag(for kind: MemberDispatchReceiverKind?) -> UInt8 {
        guard let kind,
              let index = orderedReceiverKinds.firstIndex(of: kind),
              index < Int(UInt8.max)
        else {
            return 0
        }
        return UInt8(index + 1)
    }

    private static func receiverKind(forTag tag: UInt8) -> MemberDispatchReceiverKind? {
        guard tag > 0, Int(tag) <= orderedReceiverKinds.count else {
            return nil
        }
        return orderedReceiverKinds[Int(tag) - 1]
    }
}

/// Typed bridge for the Lean-proved text callable-reference target selection
/// (`ParserProofs.TextReferenceSelection`). The planner encodes the query and
/// the operation table into the scan byte layout documented in
/// `ParserProofs/Runtime/TextReferenceSelection.lean`; the decision itself is
/// made entirely in Lean.
package enum LeanTextReferenceTargetPlanner {
    package enum Decision: Equatable {
        case none
        case charIteratorNext
        case facade
        case operation(Int)
        case regexExtension
    }

    package struct LibraryFacts {
        /// 0 = none, 1 = `charIteratorNext`, 2 = unsupported, 3 = verified Regex extension.
        var adaptation: UInt64
        var hasExtensionReceiver: Bool
        var methodIsStatic: Bool
        var methodIsConstructor: Bool
        var methodIsSuspend: Bool
        var owner: String
        var name: String
        var anyVarargDeclarations: Bool

        package init(
            adaptation: UInt64,
            hasExtensionReceiver: Bool,
            methodIsStatic: Bool,
            methodIsConstructor: Bool,
            methodIsSuspend: Bool,
            owner: String,
            name: String,
            anyVarargDeclarations: Bool
        ) {
            self.adaptation = adaptation
            self.hasExtensionReceiver = hasExtensionReceiver
            self.methodIsStatic = methodIsStatic
            self.methodIsConstructor = methodIsConstructor
            self.methodIsSuspend = methodIsSuspend
            self.owner = owner
            self.name = name
            self.anyVarargDeclarations = anyVarargDeclarations
        }
    }

    package struct Query {
        var isTextOperationEligible: Bool
        var receiverReferenceName: String?
        var receiverIsNullable: Bool
        var functionName: String
        var parameterDescriptors: [String]

        package init(
            isTextOperationEligible: Bool,
            receiverReferenceName: String?,
            receiverIsNullable: Bool,
            functionName: String,
            parameterDescriptors: [String]
        ) {
            self.isTextOperationEligible = isTextOperationEligible
            self.receiverReferenceName = receiverReferenceName
            self.receiverIsNullable = receiverIsNullable
            self.functionName = functionName
            self.parameterDescriptors = parameterDescriptors
        }
    }

    private static func appendU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendFlag(_ bytes: inout [UInt8], _ value: Bool) {
        appendU64(&bytes, value ? 1 : 0)
    }

    private static func appendOptionalString(_ bytes: inout [UInt8], _ string: String?) {
        appendU64(&bytes, string == nil ? 0 : 1)
        appendString(&bytes, string ?? "")
    }

    package struct OperationTable {
        fileprivate let bytes: [UInt8]
        fileprivate let count: Int
    }

    /// The caller can cache this immutable suffix once for its operation table.
    package static func makeOperationTable<Operation, Parameter>(
        _ operations: [Operation],
        name: (Operation) -> String,
        receiver: (Operation) -> String,
        parameters: (Operation) -> [Parameter],
        descriptor: (Parameter) -> String,
        variadic: (Parameter) -> Bool,
        hasFallback: (Parameter) -> Bool
    ) -> OperationTable {
        var bytes: [UInt8] = []
        appendU64(&bytes, UInt64(operations.count))
        for operation in operations {
            appendString(&bytes, name(operation))
            appendString(&bytes, receiver(operation))
            appendU64(&bytes, UInt64(parameters(operation).count))
            for parameter in parameters(operation) {
                appendString(&bytes, descriptor(parameter))
                appendFlag(&bytes, variadic(parameter))
                appendFlag(&bytes, hasFallback(parameter))
            }
        }
        return OperationTable(bytes: bytes, count: operations.count)
    }

    static func encodeQuery(library: LibraryFacts?, query: Query) -> [UInt8] {
        var bytes: [UInt8] = []
        if let library {
            appendU64(&bytes, 1)
            appendU64(&bytes, library.adaptation)
            appendFlag(&bytes, library.hasExtensionReceiver)
            appendFlag(&bytes, library.methodIsStatic)
            appendFlag(&bytes, library.methodIsConstructor)
            appendFlag(&bytes, library.methodIsSuspend)
            appendString(&bytes, library.owner)
            appendString(&bytes, library.name)
            appendFlag(&bytes, library.anyVarargDeclarations)
        } else {
            appendU64(&bytes, 0)
        }
        appendFlag(&bytes, query.isTextOperationEligible)
        appendOptionalString(&bytes, query.receiverReferenceName)
        appendFlag(&bytes, query.receiverIsNullable)
        appendString(&bytes, query.functionName)
        appendU64(&bytes, UInt64(query.parameterDescriptors.count))
        for descriptor in query.parameterDescriptors {
            appendString(&bytes, descriptor)
        }
        return bytes
    }

    /// Runs the Lean selection. Returns nil only when the bridge itself is
    /// unavailable or produces a malformed answer; a legitimate non-match is
    /// `.none`.
    package static func select(
        library: LibraryFacts?, query: Query, operations: @autoclosure () -> OperationTable
    ) -> Decision? {
        let queryBytes = encodeQuery(library: library, query: query)
        let table = operations()
        let input = TextReferenceSelectionInput(bytes: queryBytes + table.bytes)
        guard let result = LeanParser.runScan(input, capacityBoost: 0),
              result.valid == 1
        else { return nil }
        switch result.decision {
        case 0: return Decision.none
        case 1: return .charIteratorNext
        case 2: return .facade
        case 3:
            guard result.operationIndexPlusOne > 0 else { return nil }
            let index = Int(result.operationIndexPlusOne - 1)
            guard index < table.count else { return nil }
            return .operation(index)
        case 4: return .regexExtension
        default: return nil
        }
    }

    package static func authoritativeSelect(
        library: LibraryFacts?, query: Query, operations: @autoclosure () -> OperationTable
    ) -> Decision {
        requireLeanResult(select(library: library, query: query, operations: operations()))
    }
}

enum LeanAdaptedReferenceRoutingPlanner {
    enum RouteKind: Int {
        case missingDefault = 0
        case varargSpread = 1
        case varargSingle = 2
        case direct = 3
        case unfilled = 4
    }

    static func routes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind]? {
        var input: [UInt64] = [UInt64(inputCount), UInt64(paramCount)]
        for inputIndex in 0 ..< inputCount {
            input.append(targetOf[inputIndex].map { UInt64($0 + 1) } ?? 0)
        }
        for paramIndex in 0 ..< paramCount {
            var flags: UInt64 = 0
            if hasDefault[paramIndex] { flags |= 1 }
            if isVararg[paramIndex] { flags |= 2 }
            input.append(flags)
        }
        guard let output = LeanParser.adaptedReferenceRouting(input, paramCount: paramCount),
              output.count == paramCount
        else { return nil }
        let routes = output.compactMap { Int(exactly: $0).flatMap(RouteKind.init(rawValue:)) }
        return routes.count == output.count ? routes : nil
    }

    static func authoritativeRoutes(
        inputCount: Int, paramCount: Int, targetOf: [Int?], hasDefault: [Bool], isVararg: [Bool]
    ) -> [RouteKind] {
        requireLeanResult(routes(inputCount: inputCount, paramCount: paramCount, targetOf: targetOf, hasDefault: hasDefault, isVararg: isVararg))
    }
}

enum LeanAdaptedReferenceTargetPlanner {
    enum TargetKind: UInt8 {
        case none = 0
        case source = 1
        case collectionMap = 2
        case foreign = 3
        case text = 4
    }

    struct CandidateFacts: Equatable {
        var present = false
        var isConstructor = false
        var isStatic = false
        var ownerIsInner = false
    }

    struct Facts: Equatable {
        var source = CandidateFacts()
        var collection = CandidateFacts()
        var collectionSupported = false
        var foreign = CandidateFacts()
        var text = CandidateFacts()
        var hasReference = false
        var extensionInProgram = false
        var extensionInImports = false
        var textExtensionReceiver = false
        var unbound = false
    }

    struct Plan: Equatable {
        let target: TargetKind
        let constructor: Bool
        let member: Bool
        let extensionMember: Bool
        let innerConstructor: Bool
        let needsBound: Bool
        let needsDispatch: Bool
        let missingTarget: Bool
    }

    static func plan(facts: Facts) -> Plan? {
        guard let output = LeanParser.adaptedReferenceTarget(AdaptedReferenceTargetInput(
            sourcePresent: facts.source.present,
            sourceConstructor: facts.source.isConstructor,
            sourceStatic: facts.source.isStatic,
            sourceOwnerInner: facts.source.ownerIsInner,
            collectionPresent: facts.collection.present,
            collectionConstructor: facts.collection.isConstructor,
            collectionStatic: facts.collection.isStatic,
            collectionOwnerInner: facts.collection.ownerIsInner,
            collectionSupported: facts.collectionSupported,
            foreignPresent: facts.foreign.present,
            foreignConstructor: facts.foreign.isConstructor,
            foreignStatic: facts.foreign.isStatic,
            foreignOwnerInner: facts.foreign.ownerIsInner,
            textPresent: facts.text.present,
            textConstructor: facts.text.isConstructor,
            textStatic: facts.text.isStatic,
            textOwnerInner: facts.text.ownerIsInner,
            hasReference: facts.hasReference,
            extensionInProgram: facts.extensionInProgram,
            extensionInImports: facts.extensionInImports,
            textExtensionReceiver: facts.textExtensionReceiver,
            unbound: facts.unbound
        )), let target = TargetKind(rawValue: output.target) else { return nil }
        return Plan(
            target: target,
            constructor: output.constructor,
            member: output.member,
            extensionMember: output.extensionMember,
            innerConstructor: output.innerConstructor,
            needsBound: output.needsBound,
            needsDispatch: output.needsDispatch,
            missingTarget: output.missingTarget
        )
    }

    static func authoritativePlan(facts: Facts) -> Plan {
        requireLeanResult(plan(facts: facts))
    }
}
