import Foundation

extension LeanParser {
    private typealias CapturedUpperBoundEntry = @convention(c) (UnsafePointer<UInt8>?, Int, UInt8) -> UInt8

    private static let capturedUpperBoundEntry = featureSymbol(
        "kswiftk_lean_parser_captured_upper_bound",
        as: CapturedUpperBoundEntry.self
    )

    static func capturedUpperBoundApproximation(_ input: [UInt8], position: UInt8) -> Bool? {
        guard let call = capturedUpperBoundEntry else { return nil }
        return input.withUnsafeBufferPointer { buffer in
            switch call(buffer.baseAddress, buffer.count, position) {
            case 0: false
            case 1: true
            default: nil
            }
        }
    }
}

extension LeanParser {
    private typealias DiagnoseMissingActual = @convention(c) (UInt8, UInt8, UInt8) -> UInt64

    private static let expectOrderEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_order", as: LeanBatchCall.EntryPoint.self
    )
    private static let actualCandidatesEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_candidates", as: LeanBatchCall.EntryPoint.self
    )
    private static let missingActualEntry = featureSymbol(
        "kswiftk_lean_parser_expect_actual_missing", as: DiagnoseMissingActual.self
    )

    static func orderExpectDeclarations(
        _ expects: [(symbol: SemanticSymbol, nestingDepth: Int)]
    ) -> [SemanticSymbol]? {
        guard !expects.isEmpty else { return [] }
        var input: [UInt64] = []
        input.reserveCapacity(expects.count * 2)
        for (symbol, depth) in expects {
            input.append(UInt64(depth))
            input.append(expectActualOrderKey(symbol.id))
        }
        guard case let .success(indices) = LeanBatchCall.invoke(
            expectOrderEntry, input: input, outputCapacity: expects.count
        ), indices.count == expects.count,
            indices.allSatisfy({ $0 < expects.count })
        else { return nil }
        return indices.map { expects[Int($0)].symbol }
    }

    static func planActualCandidates(
        expect: SemanticSymbol,
        direct: [SemanticSymbol],
        aliasMembers: [SemanticSymbol]
    ) -> (candidates: [SemanticSymbol], hasDirectActual: Bool)? {
        let candidates = direct + aliasMembers
        guard !candidates.isEmpty else { return ([], false) }
        let expectFlags = flag(expect.kind == .class, bit: 0)
            | flag(expect.kind == .annotationClass, bit: 1)
            | flag(expect.flags.contains(.importedLibrary), bit: 2)
        var input: [UInt64] = [expectFlags, UInt64(direct.count)]
        input.reserveCapacity(2 + candidates.count * 2)
        for candidate in candidates {
            input.append(expectActualOrderKey(candidate.id))
            input.append(
                flag(candidate.kind == expect.kind, bit: 0)
                    | flag(candidate.kind == .typeAlias, bit: 1)
                    | flag(candidate.flags.contains(.actualDeclaration), bit: 2)
                    | flag(candidate.flags.contains(.importedLibrary), bit: 3)
            )
        }

        guard case let .success(output) = LeanBatchCall.invoke(
            actualCandidatesEntry, input: input, outputCapacity: candidates.count + 1
        ), let hasDirectActual = output.first, hasDirectActual <= 1
        else { return nil }
        let indices = output.dropFirst()
        guard indices.allSatisfy({ $0 < candidates.count }) else { return nil }
        return (indices.map { candidates[Int($0)] }, hasDirectActual == 1)
    }

    static func shouldDiagnoseMissingActual(
        commonModule: Bool, hasDirectActual: Bool, optionalExpectation: Bool
    ) -> Bool? {
        guard let result = missingActualEntry?(
            commonModule ? 1 : 0, hasDirectActual ? 1 : 0, optionalExpectation ? 1 : 0
        ), result <= 1 else { return nil }
        return result == 1
    }

    private static func expectActualOrderKey(_ id: SymbolID) -> UInt64 {
        UInt64(Int64(id.rawValue) - Int64(Int32.min))
    }

    private static func flag(_ value: Bool, bit: Int) -> UInt64 {
        value ? 1 << bit : 0
    }
}

/// Typed bridge for the per-tier step of the inherited nested classifier
/// walk. The transport layout is documented in
/// `Sources/LeanParser/ParserProofs/Runtime/InheritedNestedClassifiers.lean`;
/// the kind and visibility codes mirror the constants in
/// `ParserProofs/InheritedNestedClassifiers.lean`.
///
/// Symbols travel as sign-extended raw values so every legal `SymbolID` —
/// including the negative raw values of synthetic symbols — round-trips
/// bit-exactly through the word transport.
struct InheritedNestedClassifierCandidateFacts: Equatable {
    let symbol: UInt64
    let kind: UInt64
    let parent: UInt64?
    let isExpect: Bool
    let hasActual: Bool
    let visibility: UInt64
    let externallyAccessible: Bool
}

struct InheritedNestedClassifierOwnerFacts {
    let symbol: UInt64
    let supers: [(symbol: UInt64, kind: UInt64)]
    let candidates: [InheritedNestedClassifierCandidateFacts]
}

struct InheritedNestedClassifierTierOutcome: Equatable {
    let found: [UInt64]
    let nextOwners: [UInt64]
    let visited: [UInt64]
}

extension LeanParser {
    /// Runs one tier of the walk. A bridge failure here is never a input-dependent
    /// condition — the output is bounded by the input word count and the host
    /// encodes the input itself — so it is a hard invariant violation, exactly
    /// like the other fully migrated production bridges.
    static func inheritedNestedClassifierTier(
        visited: [UInt64],
        owners: [InheritedNestedClassifierOwnerFacts]
    ) -> InheritedNestedClassifierTierOutcome {
        var tokens: [UInt64] = [UInt64(visited.count)]
        tokens.append(contentsOf: visited)
        tokens.append(UInt64(owners.count))
        for owner in owners {
            tokens.append(owner.symbol)
            tokens.append(UInt64(owner.supers.count))
            for supertype in owner.supers {
                tokens.append(supertype.symbol)
                tokens.append(supertype.kind)
            }
            tokens.append(UInt64(owner.candidates.count))
            for candidate in owner.candidates {
                tokens.append(candidate.symbol)
                tokens.append(candidate.kind)
                tokens.append(candidate.parent == nil ? 0 : 1)
                tokens.append(candidate.parent ?? 0)
                tokens.append(candidate.isExpect ? 1 : 0)
                tokens.append(candidate.hasActual ? 1 : 0)
                tokens.append(candidate.visibility)
                tokens.append(candidate.externallyAccessible ? 1 : 0)
            }
        }
        guard let result = runScan(InheritedNestedClassifiersInput(tokens: tokens)) else {
            preconditionFailure("Lean inherited nested classifier tier scan is unavailable")
        }
        guard result.valid == 1 else {
            preconditionFailure("Lean inherited nested classifier tier scan rejected the encoded input")
        }
        guard let outcome = decodeInheritedNestedClassifierTier(result.words) else {
            preconditionFailure("Lean inherited nested classifier tier scan returned a malformed outcome")
        }
        return outcome
    }

    private static func decodeInheritedNestedClassifierTier(_ words: [UInt64]) -> InheritedNestedClassifierTierOutcome? {
        func section(_ start: Int) -> (values: [UInt64], next: Int)? {
            guard start < words.count else { return nil }
            let count = Int(words[start])
            guard count >= 0, start + 1 + count <= words.count else { return nil }
            return (Array(words[(start + 1) ..< (start + 1 + count)]), start + 1 + count)
        }
        guard let found = section(0),
              let nextOwners = section(found.next),
              let visited = section(nextOwners.next),
              visited.next == words.count
        else {
            return nil
        }
        return InheritedNestedClassifierTierOutcome(
            found: found.values,
            nextOwners: nextOwners.values,
            visited: visited.values
        )
    }
}

extension LeanParser {
    private typealias ReadPropertyFact = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> UInt64
    private typealias LoadPropertyIDs = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int
    private typealias ReadPropertyID = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias ResolvePropertyVisibility = @convention(c) (
        UnsafeMutableRawPointer, ReadPropertyFact, LoadPropertyIDs, ReadPropertyID, UInt32
    ) -> UInt64

    private static let resolvePropertyVisibility = featureSymbol(
        "kswiftk_lean_parser_inherited_property_visibility", as: ResolvePropertyVisibility.self
    )

    private enum PropertyFact: UInt8 {
        case member
        case owner
        case sourceProperty
    }

    private final class PropertyVisibilityLookup {
        let symbols: SymbolTable
        let sourceProperty: (SymbolID) -> PropertyDecl?
        var ids: [SymbolID] = []

        init(symbols: SymbolTable, sourceProperty: @escaping (SymbolID) -> PropertyDecl?) {
            self.symbols = symbols
            self.sourceProperty = sourceProperty
        }

        func read(_ fact: PropertyFact, for id: SymbolID) -> UInt64 {
            switch fact {
            case .member:
                guard let symbol = symbols.symbol(id) else { return 0 }
                guard symbol.kind == .property else { return 1 }
                return UInt64(UInt32(bitPattern: symbol.name.rawValue)) << 32
                    | UInt64(symbol.visibility.transportOrdinal + 2)
            case .owner:
                return symbols.parentSymbol(for: id).map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
            case .sourceProperty:
                guard let property = sourceProperty(id) else { return .max }
                return UInt64(UInt32(bitPattern: property.name.rawValue)) << 32
                    | UInt64(UInt32(bitPattern: property.modifiers.rawValue))
            }
        }
    }

    static func inheritedPropertyVisibility(
        of property: SymbolID,
        symbols: SymbolTable,
        sourceProperty: @escaping (SymbolID) -> PropertyDecl?
    ) -> Visibility? {
        let resolve = requireLeanResult(resolvePropertyVisibility)
        let lookup = PropertyVisibilityLookup(symbols: symbols, sourceProperty: sourceProperty)
        let code = withExtendedLifetime(lookup) {
            resolve(
                Unmanaged.passUnretained(lookup).toOpaque(),
                { context, node, field in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    return lookup.read(PropertyFact(rawValue: field)!, for: SymbolID(rawValue: Int32(bitPattern: node)))
                },
                { context, node, children in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    let id = SymbolID(rawValue: Int32(bitPattern: node))
                    lookup.ids = children == 0
                        ? lookup.symbols.directSupertypes(for: id)
                        : lookup.symbols.declaredChildren(of: id)
                    return lookup.ids.count
                },
                { context, index in
                    let lookup = Unmanaged<PropertyVisibilityLookup>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: lookup.ids[index].rawValue)
                },
                UInt32(bitPattern: property.rawValue)
            )
        }
        guard code != 0 else { return nil }
        return requireLeanResult(Int(exactly: code).flatMap { Visibility(rawValue: $0 - 1) })
    }
}

extension LeanParser {
    /// Decodes Lean `@IntroducedAt` overload plans. The input uses three bytes
    /// per value parameter: flags bit 0 = versioned, bit 1 = has default,
    /// bit 2 = vararg, followed by the little-endian sorted version rank + 1.
    /// Remaining input bytes are ignored padding that reserves enough scan
    /// output capacity for the quadratic wrapper-index stream.
    static func introducedAtOverloadPlans(
        parameters: [(versionRank: Int?, hasDefault: Bool, isVararg: Bool)],
        versionCount: Int,
        hasJvmOverloads: Bool
    ) -> [(indices: [Int], preservesDefaultValues: Bool)]? {
        let parameterCount = parameters.count
        guard versionCount >= 0, versionCount <= UInt16.max - 1 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(parameterCount * 3)
        for parameter in parameters {
            var flags: UInt8 = 0
            if parameter.versionRank != nil { flags |= 1 }
            if parameter.hasDefault { flags |= 2 }
            if parameter.isVararg { flags |= 4 }
            let versionCode = parameter.versionRank.map { $0 + 1 } ?? 0
            guard versionCode >= 0, versionCode <= UInt16.max else { return nil }
            bytes.append(flags)
            bytes.append(UInt8(versionCode & 0xff))
            bytes.append(UInt8((versionCode >> 8) & 0xff))
        }

        let paddedCount = max(bytes.count, 16 * parameterCount * (parameterCount + 2))
        if paddedCount > bytes.count {
            bytes.append(contentsOf: repeatElement(0, count: paddedCount - bytes.count))
        }

        guard let result = runScan(IntroducedAtPlansInput(
            bytes: bytes,
            parameterCount: UInt64(parameterCount),
            versionCount: UInt64(versionCount),
            hasJvmOverloads: hasJvmOverloads ? 1 : 0
        )), let planCountWord = result.words.first,
              planCountWord <= UInt64(Int.max)
        else { return nil }

        let planCount = Int(planCountWord)
        var offset = 1
        var plans: [(indices: [Int], preservesDefaultValues: Bool)] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 2 <= result.words.count,
                  result.words[offset] <= 1,
                  result.words[offset + 1] <= UInt64(Int.max)
            else { return nil }
            let preservesDefaults = result.words[offset] == 1
            let indexCount = Int(result.words[offset + 1])
            offset += 2
            guard offset + indexCount <= result.words.count else { return nil }

            var indices: [Int] = []
            indices.reserveCapacity(indexCount)
            for _ in 0 ..< indexCount {
                let word = result.words[offset]
                guard word <= UInt64(Int.max) else { return nil }
                let index = Int(word)
                guard index >= 0, index < parameterCount else { return nil }
                indices.append(index)
                offset += 1
            }
            guard indices == indices.sorted(), indices.count == Set(indices).count else { return nil }
            plans.append((indices: indices, preservesDefaultValues: preservesDefaults))
        }
        guard offset == result.words.count else { return nil }
        return plans
    }
}

extension LeanParser {
    /// Compares two ASCII `@IntroducedAt` version strings through Lean.
    /// Result encoding is 0 = less, 1 = equal, 2 = greater. Non-ASCII input
    /// returns nil so callers keep the Unicode-aware compatibility path.
    static func introducedAtVersionOrdering(_ left: String, _ right: String) -> Int? {
        guard left.allSatisfy(\.isASCII), right.allSatisfy(\.isASCII) else { return nil }
        let leftBytes = Array(left.utf8)
        let rightBytes = Array(right.utf8)
        guard let result = runScan(IntroducedAtVersionInput(
            bytes: leftBytes + rightBytes,
            leftLength: UInt64(leftBytes.count)
        )), result.words.count == 1 else { return nil }
        switch result.words[0] {
        case 0: return -1
        case 1: return 0
        case 2: return 1
        default: return nil
        }
    }
}

extension LeanParser {
    enum LateinitQuery: UInt8 {
        case valueIsKProperty0 = 0
        case isUnbound = 1
        case propertyFlags = 2
        case owner = 3
        case declaringFile = 4
        case parent = 5
    }

    enum LateinitIsInitializedDecision: Int32 {
        case deferToMemberLookup = 0
        case accept = 1
        case requiresPropertyLiteral = 2
        case requiresLateinitProperty = 3
        case inaccessibleBackingField = 4
    }

    private typealias LateinitQueryBody = (LateinitQuery, UInt64) -> UInt64
    private typealias ReadLateinitFact = @convention(c) (UnsafeRawPointer, UInt8, UInt64) -> UInt64
    private typealias ComputeLateinitDecision = @convention(c) (
        UnsafeRawPointer, UInt8, UInt64, UInt64, Int, ReadLateinitFact
    ) -> Int32

    private static let lateinitDecisionEntry = featureSymbol(
        "kswiftk_lean_parser_lateinit_is_initialized", as: ComputeLateinitDecision.self
    )

    static let absentLateinitID = UInt64.max
    static let lateinitPackageOwner = UInt64.max - 1

    static func lateinitID(_ value: Int32?) -> UInt64 {
        value.map { UInt64(UInt32(bitPattern: $0)) } ?? absentLateinitID
    }

    static func lateinitIsInitializedDecision(
        literal: Bool, file: FileID, enclosingClass: SymbolID?, symbolCount: Int,
        query: (LateinitQuery, UInt64) -> UInt64
    ) -> LateinitIsInitializedDecision {
        let compute = requireLeanResult(lateinitDecisionEntry)
        return withoutActuallyEscaping(query) { query in
            withUnsafePointer(to: query) { context in
                let raw = compute(
                    UnsafeRawPointer(context), literal ? 1 : 0, lateinitID(file.rawValue),
                    lateinitID(enclosingClass?.rawValue), symbolCount,
                    { context, kind, id in
                        let read = context.assumingMemoryBound(to: LateinitQueryBody.self).pointee
                        return read(requireLeanResult(LateinitQuery(rawValue: kind)), id)
                    }
                )
                return requireLeanResult(LateinitIsInitializedDecision(rawValue: raw))
            }
        }
    }
}

extension LeanParser {
    private typealias LoadOverrideMembers = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int
    private typealias ReadOverrideMember = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitOverrideCandidate = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias CollectOverrideCandidates = @convention(c) (
        UInt32, UnsafeMutableRawPointer, LoadOverrideMembers, ReadOverrideMember, EmitOverrideCandidate
    ) -> Int32

    private static let nearestOverrideCandidatesEntry = featureSymbol(
        "kswiftk_lean_parser_nearest_override_candidates", as: CollectOverrideCandidates.self
    )

    private final class OverrideCandidateLookup {
        let parents: (SymbolID) -> [SymbolID]
        let matches: (SymbolID) -> [SymbolID]
        var members: [SymbolID] = []
        var candidates: [SymbolID] = []

        init(parents: @escaping (SymbolID) -> [SymbolID], matches: @escaping (SymbolID) -> [SymbolID]) {
            self.parents = parents
            self.matches = matches
        }
    }

    static func nearestOverrideCandidates(
        owner: SymbolID,
        parents: @escaping (SymbolID) -> [SymbolID],
        matches: @escaping (SymbolID) -> [SymbolID]
    ) -> [SymbolID]? {
        guard let collect = nearestOverrideCandidatesEntry else { return nil }
        let lookup = OverrideCandidateLookup(parents: parents, matches: matches)
        let success = withExtendedLifetime(lookup) {
            collect(
                UInt32(bitPattern: owner.rawValue), Unmanaged.passUnretained(lookup).toOpaque(),
                { context, rawOwner, wantMatches in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    let owner = SymbolID(rawValue: Int32(bitPattern: rawOwner))
                    lookup.members = wantMatches == 0 ? lookup.parents(owner) : lookup.matches(owner)
                    return lookup.members.count
                },
                { context, index in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: lookup.members[index].rawValue)
                },
                { context, rawCandidate in
                    let lookup = Unmanaged<OverrideCandidateLookup>.fromOpaque(context).takeUnretainedValue()
                    lookup.candidates.append(SymbolID(rawValue: Int32(bitPattern: rawCandidate)))
                }
            )
        }
        return success == 1 ? lookup.candidates : nil
    }
}

extension LeanParser {
    private static let nominalLayoutOrderEntry = featureSymbol("kswiftk_lean_parser_nominal_layout_order", as: ComputeNominalLayoutOrder.self)

    private typealias LoadNominalParents = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Int
    private typealias ReadNominalParent = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias EmitNominalLayout = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias ComputeNominalLayoutOrder = @convention(c) (
        UnsafePointer<UInt32>, Int, UInt64, UInt64, UnsafeMutableRawPointer,
        LoadNominalParents, ReadNominalParent, EmitNominalLayout
    ) -> Int32

    enum NominalLayoutIssue: UInt8 {
        case cycle = 1
        case depth = 2
        case count = 3
    }

    private final class NominalLayoutIO {
        let parents: (SymbolID) -> [SymbolID]
        let report: (NominalLayoutIssue, SymbolID) -> Void
        var currentParents: [SymbolID] = []
        var order: [SymbolID] = []

        init(
            parents: @escaping (SymbolID) -> [SymbolID],
            report: @escaping (NominalLayoutIssue, SymbolID) -> Void
        ) {
            self.parents = parents
            self.report = report
        }
    }

    static func nominalLayoutOrder(
        roots: [SymbolID], maxDepth: Int, maxTypes: Int,
        parents: @escaping (SymbolID) -> [SymbolID],
        report: @escaping (NominalLayoutIssue, SymbolID) -> Void
    ) -> [SymbolID]? {
        guard !roots.isEmpty else { return [] }
        guard let nominalLayoutOrder = nominalLayoutOrderEntry else { return nil }
        let io = NominalLayoutIO(parents: parents, report: report)
        let rootIDs = roots.map { UInt32(bitPattern: $0.rawValue) }
        let success = withExtendedLifetime(io) {
            rootIDs.withUnsafeBufferPointer { rootBuffer in
                nominalLayoutOrder(
                    rootBuffer.baseAddress!, rootBuffer.count, UInt64(clamping: maxDepth),
                    UInt64(clamping: maxTypes), Unmanaged.passUnretained(io).toOpaque(),
                    { context, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        io.currentParents = io.parents(SymbolID(rawValue: Int32(bitPattern: node)))
                        return io.currentParents.count
                    },
                    { context, index in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        return UInt32(bitPattern: io.currentParents[index].rawValue)
                    },
                    { context, code, node in
                        let io = Unmanaged<NominalLayoutIO>.fromOpaque(context).takeUnretainedValue()
                        let symbol = SymbolID(rawValue: Int32(bitPattern: node))
                        if let issue = NominalLayoutIssue(rawValue: code) {
                            io.report(issue, symbol)
                        } else {
                            io.order.append(symbol)
                        }
                    }
                )
            }
        }
        return success == 1 ? io.order : nil
    }
}

extension LeanParser {
    enum CompletionShape: UInt8 {
        case leaf = 0
        case returnExpr = 1
        case primary = 2
        case pair = 3
        case ifExpr = 4
        case whenExpr = 5
        case tryExpr = 6
        case block = 7
        case indexed = 8
        case call = 9
    }

    enum CompletionQuery: UInt8 {
        case isNothing = 0
        case returnsThroughLambda = 1
        case hasLambdaReturnTarget = 2
        case primary = 3
        case secondary = 4
        case tail = 5
        case alternative = 6
        case isExhaustive = 7
        case finallyBody = 8
        case directBlockReturn = 9
        case containsBlockReturn = 10
        case guardedReceiver = 11
        case hasInlineSignature = 12
        case inlineBodyCompletes = 13
    }

    private typealias CompletionOracle = (CompletionQuery, Int) -> Bool
    private typealias CompletionCallback = @convention(c) (UnsafeRawPointer, UInt8, Int) -> UInt8
    private typealias CompletionEntry = @convention(c) (
        UnsafeRawPointer, CompletionCallback, UInt8, UInt8, Int
    ) -> UInt64

    private static let completionEntry = featureSymbol(
        "kswiftk_lean_parser_normal_completion", as: CompletionEntry.self
    )

    static func normalCompletion(
        _ shape: CompletionShape, inlined: Bool = false, count: Int = 0,
        ask: (CompletionQuery, Int) -> Bool
    ) -> Bool {
        guard let completionEntry else {
            preconditionFailure("Lean normal completion is unavailable")
        }
        // The bridge calls the oracle synchronously and never retains its address.
        let result = withoutActuallyEscaping(ask) { oracle in
            withUnsafePointer(to: oracle) { pointer in
                completionEntry(pointer, { context, tag, index in
                    guard let query = CompletionQuery(rawValue: tag) else {
                        preconditionFailure("Unknown normal completion query")
                    }
                    let ask = context.assumingMemoryBound(to: CompletionOracle.self).pointee
                    return ask(query, index) ? 1 : 0
                }, shape.rawValue, inlined ? 1 : 0, count)
            }
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Invalid Lean normal completion result")
        }
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding. A
    /// missing symbol disables only this planner and leaves the Swift
    /// compatibility decision in place.
    private static let reifiedPatchPlanScalarBinding: ReifiedPatchPlanScalar? = {
        ReifiedPatchPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func reifiedPatchPlanAction(_ input: ReifiedPatchPlanInput) -> LeanBindings.ReifiedPatchPlan.PatchAction? {
        reifiedPatchPlanScalarBinding?.call(input)?.action
    }
}

extension LeanParser {
    static func suspensionContextLambdaFlags(suppliesSuspension: Bool, inheritsInline: Bool) -> UInt64 {
        var flags: UInt64 = 0
        if suppliesSuspension { flags |= 1 }
        if inheritsInline { flags |= 2 }
        return flags
    }

    static func suspensionContextAllowsSuspension(functionIsSuspend: Bool, lambdaFlags: [UInt64]) -> Bool? {
        guard let result = runScan(SuspensionContextsInput(values: lambdaFlags, functionIsSuspend: functionIsSuspend)),
              result.valid
        else { return nil }
        return result.allowed
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let symbolRecognitionScalarBinding: SymbolRecognitionScalar? = {
        SymbolRecognitionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Keeps the legacy call shape used by the lexer: the packed result is
    /// `consumed * 256 + symbolCode + 1`, zero when nothing matches.
    static func recognizeSymbol(
        _ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8, _ fifth: UInt8,
        count: UInt8
    ) -> UInt64? {
        guard let result = symbolRecognitionScalarBinding?.call(
            SymbolRecognitionInput(first: first, second: second, third: third, fourth: fourth, fifth: fifth, count: count)
        ) else { return nil }
        guard result.matched != 0 else { return 0 }
        return UInt64(result.consumed) * 256 + UInt64(result.symbolCode) + 1
    }
}

extension LeanParser {
    static func tailResultConversionRoute(
        bytes: [UInt8],
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> UInt8? {
        runScan(TailResultConversionInput(
            bytes: bytes,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ))?.route
    }
}
