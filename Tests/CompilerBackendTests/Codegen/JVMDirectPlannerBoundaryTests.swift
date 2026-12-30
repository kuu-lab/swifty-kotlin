@testable import CompilerCore
import Testing

@Suite
struct JVMOverloadsPartitionTests {
    @Test
    func allSmallDefaultPatternsPreserveOrderedPartitions() throws {
        for count in 0 ... 4 {
            for mask in 0 ..< (1 << count) {
                let defaults = (0 ..< count).map { mask & (1 << $0) != 0 }
                let plans = try #require(LeanParser.jvmOverloadsPlans(defaults: defaults))
                let positions = defaults.indices.filter { defaults[$0] }
                let thresholds = Array(positions.reversed())
                try #require(plans.count == thresholds.count)
                for (plan, threshold) in zip(plans, thresholds) {
                    let omitted = positions.filter { $0 >= threshold }
                    #expect(plan.omitted == omitted)
                    #expect(plan.kept == defaults.indices.filter { !omitted.contains($0) })
                }
            }
        }
    }
}

@Suite
struct JVMClasspathDefaultTests {
    private func method(
        count: Int = 1, isStatic: Bool = false, receiver: Bool = false,
        suspend: Bool = false, context: Bool = false, hasDefault: Bool = true
    ) -> JVMForeignMethod {
        let leading = (receiver ? 1 : 0) + (context ? 1 : 0)
        let continuation = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
        let types = Array(repeating: JVMValueType.string, count: leading) + Array(repeating: .long, count: count)
            + (suspend ? [continuation] : [])
        let result: JVMValueType = suspend ? .reference("java/lang/Object", nullable: true) : .int
        var method = JVMForeignMethod(
            owner: "Part", name: "関数", descriptor: "(" + types.map(\.descriptor).joined() + ")" + result.descriptor,
            parameters: types, result: result, isStatic: isStatic, isInterface: false, isAbstract: false
        )
        let value = JVMKotlinFunction.Parameter(name: nil, sourceType: "Long", isVararg: false, hasDefaultValue: hasDefault)
        method.kotlinFunction = JVMKotlinFunction(
            name: "source", jvmName: "関数", descriptor: nil, result: "Int",
            parameters: Array(repeating: value, count: count), typeParameters: [],
            contextParameters: context ? [value] : [], receiver: receiver ? "String" : nil, isSuspend: suspend
        )
        return method
    }

    private func candidate(
        _ descriptor: String, name: String = "関数$default", isStatic: Bool = true, owner: String = "Facade"
    ) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: owner, name: name, descriptor: descriptor, parameters: [], result: .int,
            isStatic: isStatic, isInterface: false, isAbstract: false
        )
    }

    @Test
    func selectsFirstStaticHelperWithDispatchAndExactReturn() {
        let descriptor = "(L箱;JILjava/lang/Object;)I"
        let candidates = [
            candidate(descriptor, isStatic: false), candidate(descriptor, name: "source$default"),
            candidate("(JILjava/lang/Object;)I"), candidate("(L箱;JILjava/lang/Object;)J"),
            candidate(descriptor, owner: "first"), candidate(descriptor, owner: "second"),
        ]
        #expect(LeanJVMClasspathDefault.select(for: method(), owner: "箱", candidates: candidates)?.owner == "first")
    }

    @Test
    func extensionReceiverAndWideSlotsDoNotIncreaseMaskCount() {
        let prefix = "(Ljava/lang/String;" + String(repeating: "J", count: 32)
        let single = candidate(prefix + "ILjava/lang/Object;)I")
        let double = candidate(prefix + "JIILjava/lang/Object;)I")
        let exact = method(count: 32, isStatic: true, receiver: true)
        let over = method(count: 33, isStatic: true, receiver: true)
        let candidates = [candidate(prefix + "IILjava/lang/Object;)I"), single, double]
        #expect(LeanJVMClasspathDefault.select(for: exact, owner: "Part", candidates: candidates)?.descriptor == single.descriptor)
        #expect(LeanJVMClasspathDefault.select(for: over, owner: "Part", candidates: candidates)?.descriptor == double.descriptor)
    }

    @Test
    func suspendExtensionHasContinuationBeforeAllMaskWords() {
        let continuation = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
        let object = JVMValueType.reference("java/lang/Object", nullable: true)
        let logicalParameters = [.string] + Array(repeating: JVMValueType.long, count: 33) + [.int, .int, object]
        let prefix = "(" + JVMValueType.string.descriptor + String(repeating: "J", count: 33)
        let descriptor = prefix + continuation.descriptor + "IILjava/lang/Object;)Ljava/lang/Object;"
        let wrong = prefix + "II" + continuation.descriptor + "Ljava/lang/Object;)Ljava/lang/Object;"
        let source = method(count: 33, isStatic: true, receiver: true, suspend: true)
        #expect(LeanJVMClasspathDefault.select(for: source, owner: "Part",
                                               candidates: [candidate(wrong), candidate(descriptor)])?.descriptor == descriptor)
        var helper = JVMFunctionReference(name: "関数$default", parameters: logicalParameters, result: .int,
                                          owner: "Part", isSuspend: true)
        helper.suspendDefaultMasks = 2
        #expect(helper.suspendABI.descriptor == descriptor)
        #expect(helper.suspendABI.parameters[34] == continuation)
        #expect(helper.suspendABI.isSuspend == false)
    }

    @Test
    func excludesUnsupportedMetadataAndWrongPhysicalArity() {
        var missing = method()
        missing.kotlinFunction = nil
        var mismatch = method()
        mismatch.kotlinFunction = method(count: 2).kotlinFunction
        let candidates = [
            candidate("(L箱;JILjava/lang/Object;)I"),
            candidate("(L箱;Ljava/lang/String;JILjava/lang/Object;)I"),
        ]
        for item in [missing, mismatch, method(suspend: true), method(context: true), method(hasDefault: false)] {
            #expect(LeanJVMClasspathDefault.select(for: item, owner: "箱", candidates: candidates) == nil)
        }
        #expect(LeanJVMClasspathDefault.select(for: method(), owner: "箱", candidates: [candidate("()V")]) == nil)
    }
}

@Suite
struct JVMContextResolutionTests {
    @Test
    func emptyCandidateRangesOnlyProbeAnAvailableBoundSymbol() {
        expectResolution(bound: false, available: [.boundReceiver], probes: [], winner: nil,
                         scopeCount: 0, implicitCount: 0)
        expectResolution(bound: true, available: [.boundReceiver], probes: [.boundReceiver], winner: .boundReceiver,
                         scopeCount: 0, implicitCount: 0)
        expectResolution(bound: true, available: [], probes: [.boundReceiver], winner: nil,
                         scopeCount: 0, implicitCount: 0)
    }

    @Test
    func consultsBoundReceiverBeforeLocalsAndImplicitValues() {
        expectResolution(bound: true, available: [.boundReceiver, .local(2), .implicit(2)],
                         probes: [.boundReceiver], winner: .boundReceiver)
    }

    @Test
    func consultsLocalScopesFromInnermostOutward() {
        expectResolution(bound: true, available: [.local(0), .local(1), .implicit(2)],
                         probes: [.boundReceiver, .local(2), .local(1)], winner: .local(1))
    }

    @Test
    func fallsBackToLatestCompatibleImplicitValue() {
        expectResolution(bound: true, available: [.implicit(0), .implicit(1)],
                         probes: [.boundReceiver, .local(2), .local(1), .local(0), .implicit(2), .implicit(1)],
                         winner: .implicit(1))
        expectResolution(bound: false, available: [.boundReceiver, .local(2), .implicit(1)],
                         probes: [.implicit(2), .implicit(1)], winner: .implicit(1))
    }

    @Test
    func missingValueExhaustsOnlyApplicableCandidates() {
        expectResolution(bound: false, available: [], probes: [.implicit(2), .implicit(1), .implicit(0)],
                         winner: nil)
    }

    @Test
    func implicitReceiverAndPropertyRawDecisionsPreserveWireTags() {
        typealias Planner = LeanJVMImplicitReceiverProperty
        let receivers: [Planner.ReceiverDecision] = [
            .none, .runtimeClass, .contextual, .extensionReceiver, .instance, .missingReceiver,
        ]
        let actions: [Planner.ActionDecision] = [
            .none, .runtimeJavaClass, .textLength, .characterCode, .arraySize, .mapSize, .collectionSize,
        ]
        for raw in UInt8.min ... UInt8.max {
            let index = Int(raw)
            let receiver = Planner.ReceiverDecision(rawValue: raw)
            let action = Planner.ActionDecision(rawValue: raw)
            #expect(receiver == (receivers.indices.contains(index) ? receivers[index] : nil))
            #expect(action == (actions.indices.contains(index) ? actions[index] : nil))
        }

        let receiverMasks = [127, 126, 120, 104, 72, 8]
        for (mask, expected) in zip(receiverMasks, receivers) {
            #expect(Planner.receiver(
                localShadow: mask & 1 != 0, specialJavaClass: mask & 2 != 0,
                specialReceiverAvailable: mask & 4 != 0, memberNameMatches: mask & 8 != 0,
                contextualReceiverAvailable: mask & 16 != 0, extensionReceiverAvailable: mask & 32 != 0,
                thisReceiverAvailable: mask & 64 != 0
            ) == expected)
        }
        let propertyCases: [(String, Planner.JavaClassDeclaration, Int)] = [
            ("javaClass", .other, 0), ("javaClass", .canonical, 0),
            ("length", .unknown, 1), ("code", .unknown, 2),
            ("size", .unknown, 28), ("size", .unknown, 24), ("size", .unknown, 16),
        ]
        for ((property, declaration, mask), expected) in zip(propertyCases, actions) {
            #expect(Planner.action(
                property: property, javaClassDeclaration: declaration,
                receiverIsText: mask & 1 != 0, receiverIsChar: mask & 2 != 0,
                receiverIsArray: mask & 4 != 0, receiverIsMap: mask & 8 != 0,
                receiverIsCollection: mask & 16 != 0
            ) == expected)
        }
    }

    private func expectResolution(
        bound: Bool,
        available: [LeanParser.JVMContextQuery],
        probes: [LeanParser.JVMContextQuery],
        winner: LeanParser.JVMContextQuery?,
        scopeCount: Int = 3,
        implicitCount: Int = 3
    ) {
        var visited: [LeanParser.JVMContextQuery] = []
        let resolution = LeanParser.resolveJVMContextArgument(
            hasBoundSymbol: bound, scopeCount: scopeCount, implicitCount: implicitCount
        ) { query in
            visited.append(query)
            return available.contains(query) ? query : nil
        }
        #expect(visited == probes)
        switch resolution {
        case let .found(query): #expect(query == winner)
        case .missing: #expect(winner == nil)
        case .unavailable: Issue.record("The Lean JVM context resolver was unavailable.")
        }
    }
}

struct JVMInterfaceDefaultForwarderPlannerTests {
    @Test
    func rootsPreserveOrderAndOmitStrictSupertypes() {
        let base = SymbolID(rawValue: 3)
        let left = SymbolID(rawValue: 5)
        let right = SymbolID(rawValue: 8)
        let independent = SymbolID(rawValue: 13)
        let selection = LeanParser.mostSpecificInterfaceDefaults([base, left, right, independent]) { child, parent in
            child == parent || (parent == base && (child == left || child == right))
        }
        #expect(selection == [left, right, independent])
    }

    @Test
    func selectionsMatchOrderedForwarderPolicy() throws {
        let base = SymbolID(rawValue: 1)
        let child = SymbolID(rawValue: 2)
        let other = SymbolID(rawValue: 3)
        let candidateOrigins = [child, other]
        let declarations: [SymbolID?] = [nil, base, child]
        let existingPrivate: [[Bool]] = [[], [true], [false], [true, false]]
        typealias Group = LeanParser.InterfaceDefaultGroup
        typealias Candidate = LeanParser.InterfaceDefaultCandidate
        typealias Dispatch = LeanParser.InterfaceDefaultDispatch

        let candidates = candidateOrigins.flatMap { origin in
            declarations.flatMap { declaration in
                [
                    Candidate(origin: origin, declaration: declaration, isSource: true, isAbstract: false, isShadowed: false, hasLegacyDefault: false),
                    Candidate(origin: origin, declaration: declaration, isSource: true, isAbstract: true, isShadowed: false, hasLegacyDefault: false),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: true, hasLegacyDefault: true),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: false, hasLegacyDefault: true),
                    Candidate(origin: origin, declaration: declaration, isSource: false, isAbstract: false, isShadowed: false, hasLegacyDefault: false),
                ]
            }
        }
        let groups: [Group] = candidates.flatMap { first in
            candidates.map { second in
                Group(hasInheritedClassMethod: false, existingPrivate: [], candidates: [first, second])
            }
        } + [false, true].flatMap { inherited in
            existingPrivate.map { flags in
                Group(hasInheritedClassMethod: inherited, existingPrivate: flags, candidates: [candidates[0]])
            }
        } + [Group(hasInheritedClassMethod: false, existingPrivate: [], candidates: [])]

        func isSubtype(_ lhs: SymbolID, _ rhs: SymbolID) -> Bool {
            lhs == rhs || (lhs == child && rhs == base)
        }

        let selections = try #require(LeanParser.interfaceDefaultForwarderSelections(groups) { declaration in
            declaration == child ? [base] : []
        })
        try #require(selections.count == groups.count)
        for (group, actual) in zip(groups, selections) {
            let eligible = group.candidates.indices.filter { index in
                let candidate = group.candidates[index]
                return candidate.isSource ? !candidate.isAbstract : !candidate.isShadowed
            }
            let winningIndex = eligible.reduce(nil as Int?) { priorIndex, index in
                guard let priorIndex else { return index }
                let candidate = group.candidates[index]
                let prior = group.candidates[priorIndex]
                if let owner = candidate.declaration, let priorOwner = prior.declaration {
                    return owner != priorOwner && isSubtype(owner, priorOwner) ? index : priorIndex
                }
                return isSubtype(candidate.origin, prior.origin) ? index : priorIndex
            }
            guard !group.hasInheritedClassMethod, !group.existingPrivate.contains(false), let winningIndex else {
                #expect(actual == nil)
                continue
            }
            let winner = group.candidates[winningIndex]
            let dispatch: Dispatch = winner.isSource ? .source : (winner.hasLegacyDefault ? .foreignLegacy : .foreignSpecial)
            #expect(actual?.index == winningIndex)
            #expect(actual?.dispatch == dispatch)
        }
    }
}

struct JVMStackMapFramePlannerTests {
    @Test
    func leanPlannerSortsFramesAndComputesInverseDeltas() throws {
        let frames = try #require(LeanStackMapFramePlanner.frames([20, 3, 9, 128]))
        #expect(frames.map(\.pc) == [3, 9, 20, 128])
        #expect(frames.map(\.delta) == [3, 5, 10, 107])

        var previous = -1
        for frame in frames {
            #expect(frame.delta >= 0)
            #expect(previous + frame.delta + 1 == frame.pc)
            previous = frame.pc
        }
    }

    @Test
    func leanPlannerTreatsPCsAsASet() throws {
        let frames = try #require(LeanStackMapFramePlanner.frames([3, 3, 9, 3, 9]))
        #expect(frames.map(\.pc) == [3, 9])
        #expect(frames.map(\.delta) == [3, 5])
    }

    @Test
    func leanPlannerPreservesSeededFrameSets() throws {
        var state = UInt64(0x9E3779B97F4A7C15)
        func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        for _ in 0..<128 {
            let pcs = Set((0..<16).map { _ in Int(next() % 4096) })
            let frames = try #require(LeanStackMapFramePlanner.frames(pcs.map(UInt64.init)))
            let offsets = pcs.sorted()
            #expect(frames.map(\.pc) == offsets)
            var previous = -1
            #expect(frames.map(\.delta) == offsets.map { offset in
                let delta = offset - previous - 1
                previous = offset
                return delta
            })
        }
    }

    @Test
    func leanPlannerHandlesMaximumDenseFrameInput() throws {
        let pcs = (0..<65_535).map(UInt64.init)
        let frames = try #require(LeanStackMapFramePlanner.frames(pcs))
        #expect(frames.count == pcs.count)
        #expect(frames.first?.pc == 0)
        #expect(frames.last?.pc == 65_534)
        var previous = -1
        for frame in frames {
            #expect(previous + frame.delta + 1 == frame.pc)
            previous = frame.pc
        }
    }
}

@Suite
struct JVMUnsignedConversionPolicyTests {
    @Test func copyNeedsNullCheckOnlyForNullableUnsignedArrayConversions() {
        let nullableArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        #expect(LeanJVMUnsignedConversionPolicy.needsNullCheck(from: nullableArray, to: nullableObject))
        #expect(!LeanJVMUnsignedConversionPolicy.needsNullCheck(
            from: .reference("kotlin/UIntArray", nullable: true), to: nullableObject
        ))
        #expect(!LeanJVMUnsignedConversionPolicy.needsNullCheck(from: nullableArray, to: nullableArray))
    }

    @Test func callKeepsItsDestinationOrUsesTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let declared = JVMValueType.unsignedArray(.ubyte, nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: nullableArray, isSuspend: false),
            valueType: nullableArray, hasInlineContinuation: false
        ) == nil)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: declared, isSuspend: false),
            valueType: nullableArray, hasInlineContinuation: false
        ) == declared)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: declared, isSuspend: true),
            valueType: nullableArray, hasInlineContinuation: true
        ) == nullableObject)
    }

    @Test func arrayAndObjectBoundariesUseTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.ulong, nullable: true)
        let boxedArray = JVMValueType.reference("kotlin/ULongArray", nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        let cases: [(LeanJVMUnsignedConversionPolicy.Use, Bool, JVMValueType?)] = [
            (.arrayLoad, false, boxedArray),
            (.arrayStore(arrayType: .reference("[Ljava/lang/Object;", nullable: false)), false, boxedArray),
            (.arrayStore(arrayType: .unsignedArray(.ulong, nullable: false)), false, nil),
            (.arrayStore(arrayType: boxedArray), false, nil),
            (.print, false, nullableObject),
            (.returnValue, false, nil),
            (.returnValue, true, nullableObject),
        ]
        for (use, inlineContinuation, expected) in cases {
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: nullableArray, hasInlineContinuation: inlineContinuation
            ) == expected)
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: boxedArray, hasInlineContinuation: inlineContinuation
            ) == nil)
        }
    }
}

@Suite
struct JVMOverloadsPlannerBoundaryTests {
    @Test
    func mixedDefaultsKeepRequiredParametersAndWrapperOrder() throws {
        let plans = try #require(LeanParser.jvmOverloadsPlans(defaults: [true, false, true, false, true]))
        let kept = plans.map { $0.kept }
        let omitted = plans.map { $0.omitted }
        #expect(kept == [[0, 1, 2, 3], [0, 1, 3], [1, 3]])
        #expect(omitted == [[4], [2, 4], [0, 2, 4]])
        #expect(LeanParser.jvmOverloadsPlans(defaults: [])?.isEmpty == true)
        #expect(LeanParser.jvmOverloadsPlans(defaults: [false, false])?.isEmpty == true)
    }

    @Test
    func plannerCapacityAtMaximumValueParameterCount() throws {
        let parameterCount = 255
        let plans = try #require(LeanParser.jvmOverloadsPlans(
            defaults: Array(repeating: true, count: parameterCount)
        ))
        try #require(plans.count == parameterCount)
        for (index, plan) in plans.enumerated() {
            let threshold = parameterCount - 1 - index
            #expect(plan.kept == Array(0 ..< threshold))
            #expect(plan.omitted == Array(threshold ..< parameterCount))
        }
        let noDefaults = try #require(LeanParser.jvmOverloadsPlans(
            defaults: Array(repeating: false, count: parameterCount)
        ))
        #expect(noDefaults.isEmpty)
    }

    @Test(arguments: [256, 1_000])
    func rejectsExcessiveValueParameterCounts(count: Int) {
        #expect(LeanParser.jvmOverloadsPlans(defaults: Array(repeating: true, count: count)) == nil)
        #expect(LeanParser.jvmOverloadsPlans(defaults: Array(repeating: false, count: count)) == nil)
    }
}
