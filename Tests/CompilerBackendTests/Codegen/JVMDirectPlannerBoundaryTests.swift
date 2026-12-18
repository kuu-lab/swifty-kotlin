@testable import CompilerCore
import Testing

@Suite
struct JVMArrayAccessLeanTests {
    @Test
    func preservesPrimitiveUnsignedReferenceAndNestedElements() {
        #expect(LeanJVMArrayAccess.element(of: .reference("[Z", nullable: false)) == .element(.boolean))
        #expect(LeanJVMArrayAccess.element(of: .unsignedArray(.ulong, nullable: true)) == .element(.ulong))
        #expect(LeanJVMArrayAccess.element(of: .reference("[[I", nullable: false)) == .element(.reference("[I", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[L漢字;", nullable: false)) == .element(.reference("漢字", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[Ljava/lang/String", nullable: false)) == .unsupported)
        #expect(LeanJVMArrayAccess.element(of: .string) == .notArray)
    }

    @Test
    func emitsLoadAndStoreOpcodesForAllCarriers() {
        let families: [(JVMValueType, UInt8, UInt8)] = [
            (.int, 0x2e, 0x4f), (.uint, 0x2e, 0x4f), (.ulong, 0x2f, 0x50),
            (.float, 0x30, 0x51), (.double, 0x31, 0x52), (.string, 0x32, 0x53),
            (.boolean, 0x33, 0x54), (.ubyte, 0x33, 0x54), (.char, 0x34, 0x55), (.ushort, 0x35, 0x56),
        ]
        for (type, load, store) in families {
            #expect(LeanJVMArrayAccess.opcode(for: type, store: false) == load)
            #expect(LeanJVMArrayAccess.opcode(for: type, store: true) == store)
        }
    }
}

@Suite
struct JVMBinaryEmissionLeanTests {
    @Test
    func preservesSignedUnsignedAndWideOpcodeSelection() {
        #expect(LeanJVMBinaryEmission.plan(.divide, left: .uint) == .unsignedDivision(remainder: false))
        #expect(LeanJVMBinaryEmission.plan(.modulo, left: .ulong) == .unsignedDivision(remainder: true))
        #expect(LeanJVMBinaryEmission.plan(.shr, left: .long) == .opcode(0x7b))
        #expect(LeanJVMBinaryEmission.plan(.shr, left: .ulong) == .opcode(0x7d))
        #expect(LeanJVMBinaryEmission.plan(.ushr, left: .int) == .opcode(0x7c))
        #expect(LeanJVMBinaryEmission.plan(.divide, left: .double) == .opcode(0x6f))
    }

    @Test
    func preservesNaNComparePolarityAndReferenceEquality() {
        #expect(LeanJVMBinaryEmission.plan(.lessThan, left: .float) ==
                .numericComparison(branch: 0x9b, prelude: 0x96, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.greaterThan, left: .double) ==
                .numericComparison(branch: 0x9d, prelude: 0x97, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.equal, left: .boolean) ==
                .numericComparison(branch: 0x9f, prelude: nil, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.lessThan, left: .uint) ==
                .numericComparison(branch: 0x9b, prelude: nil, unsigned: true))
        #expect(LeanJVMBinaryEmission.plan(.notEqual, left: .string) == .referenceEquality(negated: true))
        #expect(LeanJVMBinaryEmission.plan(.elvis, left: .int) == .unsupported)
    }
}

@Suite
struct JVMClasspathDefaultTests {
    private func method(
        count: Int = 1, isStatic: Bool = false, receiver: Bool = false,
        suspend: Bool = false, context: Bool = false, hasDefault: Bool = true
    ) -> JVMForeignMethod {
        let leading = (receiver ? 1 : 0) + (context ? 1 : 0)
        let types = Array(repeating: JVMValueType.string, count: leading) + Array(repeating: .long, count: count)
        var method = JVMForeignMethod(
            owner: "Part", name: "関数", descriptor: "(" + types.map(\.descriptor).joined() + ")I",
            parameters: types, result: .int, isStatic: isStatic, isInterface: false, isAbstract: false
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

struct JVMCollectionDelegationPlanTests {
    @Test
    func existingSignaturesAndFirstEligibleCandidateDetermineThePlan() {
        let map = JVMProgramBuilder.collectionMethods("java/util/Map")
        let list = JVMProgramBuilder.collectionMethods("java/util/List")
        let listGet = list.first { $0.name == "get" }!
        let mapGet = map.first { $0.name == "get" }!
        let getOrDefault = map.first { $0.name == "getOrDefault" }!
        let mapDefaults = map.filter { $0.name == "replace" }
        let clear = list.first { $0.name == "clear" }!
        let toArray = list.filter { $0.name == "toArray" }
        func candidate(_ method: JVMProgramBuilder.CollectionMethod, mutable: Bool) -> LeanJVMCollectionDelegation.Candidate {
            .init(target: method.method, isMutable: mutable, isMutating: method.mutating, isReadOnlyOnly: method.readOnlyOnly)
        }

        let actions = LeanJVMCollectionDelegation.actions(
            existing: [.init(name: listGet.name, parameters: listGet.parameters, result: listGet.result)],
            candidates: [
                candidate(listGet, mutable: false),
                candidate(mapGet, mutable: false),
                candidate(getOrDefault, mutable: false),
            ] + mapDefaults.map { candidate($0, mutable: true) }
                + mapDefaults.map { candidate($0, mutable: false) }
                + [candidate(clear, mutable: true), candidate(clear, mutable: false)]
                + toArray.map { candidate($0, mutable: false) }
        )
        #expect(actions == [
            nil, .forward, nil, nil, nil, .unsupported, .unsupported,
            .forward, nil, .arrayHelper, .typedArrayHelper,
        ])
    }
}

@Suite
struct JVMContextResolutionTests {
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

    private func expectResolution(
        bound: Bool,
        available: [LeanParser.JVMContextQuery],
        probes: [LeanParser.JVMContextQuery],
        winner: LeanParser.JVMContextQuery?
    ) {
        var visited: [LeanParser.JVMContextQuery] = []
        let resolution = LeanParser.resolveJVMContextArgument(
            hasBoundSymbol: bound, scopeCount: 3, implicitCount: 3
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

@Suite struct JVMImportedContextArgumentModeTests {
    @Test
    func explicitFacadeCountsContextAndExtensionReceiverAsParameters() {
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 0,
            signatureParameterCount: 6, hasReceiver: true, hasContextMapping: false
        ) == .explicit)
    }

    @Test
    func implicitContextRequiresMatchingContextCountAndNoExplicitMapping() {
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: false, hasContextMapping: false
        ) == .implicit)
        #expect(LeanParser.jvmImportedContextArgumentMode(
            contextCount: 2, sourceCount: 3, signatureContextCount: 2, signatureParameterCount: 3,
            hasReceiver: false, hasContextMapping: true
        ) == .invalid)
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

#if canImport(Testing)
extension JVMBackendTests {
    @Test
    func methodDescriptorBoundariesAgreeWithClassReader() throws {
        let deepArray = String(repeating: "[", count: 255)
        let valid = [
            "()V", "(BSCIJFDZ)I", "([[ILpkg/Outer$Inner;)[[Ljava/lang/String;",
            "(L_0/A1;)[Z", "()\(deepArray)I",
        ]
        let invalid = [
            "", "(", "()", "()VI", "()Ldep/C", "(Ldep/C)V", "(V)I", "()[V",
            "()L;", "()L/a;", "()La//b;", "()La$1;", "()Ldep/\u{212A};", "()\(deepArray)[I",
        ]
        for (expectedValid, descriptors) in [(true, valid), (false, invalid)] {
            for var descriptor in descriptors {
                try descriptor.withUTF8 { bytes in
                    let ends = try #require(LeanParser.methodDescriptorEnds(bytes))
                    #expect(!ends.isEmpty == expectedValid)
                }
                let actual = try? JVMDescriptor.parse(descriptor)
                #expect((actual != nil) == expectedValid)
                if let (params, result) = actual {
                    #expect("(" + params.map(\.descriptor).joined() + ")" + result.descriptor == descriptor)
                }
            }
        }
    }
}
#endif
