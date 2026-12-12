#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringABIAndPropertyRegressionTests {
    @Test
    func testListViewChecksPreserveLegacyABIAndCatchContinuation() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let receiver = arena.appendExpr(.temporary(0), type: types.nullableAnyType)
        let thrown = arena.appendExpr(.temporary(1), type: types.nullableAnyType)
        let forwardedThrown = arena.appendExpr(.temporary(2), type: types.nullableAnyType)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 7900), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                .call(callee: interner.intern(try loweringRuntimeABI("list_size").name), arguments: [receiver],
                      result: nil, canThrow: false, thrownResult: thrown),
                .copy(from: thrown, to: forwardedThrown),
                .jumpIfNotNull(value: forwardedThrown, target: 1),
                .call(callee: interner.intern(try loweringRuntimeABI("list_iterator").name), arguments: [receiver],
                      result: nil, canThrow: false, thrownResult: thrown),
                .jumpIfNotNull(value: thrown, target: 1),
                .label(1),
                .returnUnit,
            ],
            isSuspend: false, isInline: false
        )
        let id = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [id])], arena: arena)
        try runLowering(module: module, interner: interner, moduleName: "ListViewChecks")
        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let checkCallee = interner.intern(try loweringRuntimeABI("list_check_modification").name)
        let sizeCallee = interner.intern(try loweringRuntimeABI("list_size").name)
        let iteratorCallee = interner.intern(try loweringRuntimeABI("list_iterator").name)
        var checks = 0
        var legacyCalls = 0
        for (index, instruction) in lowered.body.enumerated() {
            guard case let .call(_, callee, args, _, canThrow, thrownResult, _, _) = instruction else { continue }
            switch callee {
            case checkCallee:
                checks += 1
                #expect(args == [receiver])
                #expect(canThrow && thrownResult == thrown)
                let continuation = lowered.body[(index + 1)...].prefix(2)
                #expect(continuation.contains {
                    if case .jumpIfNotNull(_, target: 1) = $0 { return true }
                    return false
                })
            case sizeCallee, iteratorCallee:
                legacyCalls += 1
                #expect(args == [receiver])
                #expect(!canThrow)
            default: break
            }
        }
        #expect(checks == 2)
        #expect(legacyCalls == 2)
    }

    @Test
    func testListViewChecksCloneTheSelectedPrefixForEachArgument() {
        let callee = StringInterner().intern("__kk_list_check_modification")
        let firstReceiver = KIRExprID(rawValue: 0)
        let secondReceiver = KIRExprID(rawValue: 1)
        let thrown = KIRExprID(rawValue: 2)
        let forwarded = KIRExprID(rawValue: 3)
        let finalSlot = KIRExprID(rawValue: 4)
        let unrelated = KIRExprID(rawValue: 5)
        let prefix: [KIRInstruction] = [
            .constValue(result: unrelated, value: .intLiteral(0)),
            .copy(from: unrelated, to: firstReceiver),
            .copy(from: thrown, to: forwarded),
            .copy(from: forwarded, to: finalSlot),
            .jumpIfNotNull(value: finalSlot, target: 7),
        ]
        let following = [.returnUnit] + prefix + [.label(7), .jumpIfNotNull(value: thrown, target: 8)]
        var emitted = KIRLoweringEmitContext()

        ABILoweringPass().appendListViewChecks(
            arguments: [firstReceiver, secondReceiver], checkedIndices: [0, 1], thrownResult: thrown,
            followingInstructions: following.dropFirst(), checkCallee: callee, newBody: &emitted
        )

        let expected = [firstReceiver, secondReceiver].flatMap { receiver in
            [KIRInstruction.call(callee: callee, arguments: [receiver], result: nil, canThrow: true, thrownResult: thrown)] + prefix
        }
        #expect(emitted.instructions == expected)
    }

    @Test
    func testListViewChecksOmitIncompleteOrUnrelatedContinuations() {
        let callee = StringInterner().intern("__kk_list_check_modification")
        let receiver = KIRExprID(rawValue: 0)
        let thrown = KIRExprID(rawValue: 1)
        let forwarded = KIRExprID(rawValue: 2)
        let copyThrown = KIRInstruction.copy(from: thrown, to: forwarded)
        let jumpIfThrown = KIRInstruction.jumpIfNotNull(value: thrown, target: 7)
        let jumpIfForwarded = KIRInstruction.jumpIfNotNull(value: forwarded, target: 7)
        let inputs: [(KIRExprID?, [KIRInstruction])] = [
            (nil, [jumpIfThrown]),
            (thrown, []),
            (thrown, [copyThrown]),
            (thrown, [.copy(from: receiver, to: forwarded), jumpIfForwarded, jumpIfThrown]),
            (thrown, [copyThrown, .label(7), jumpIfForwarded]),
        ]

        for (slot, following) in inputs {
            var emitted = KIRLoweringEmitContext()
            ABILoweringPass().appendListViewChecks(
                arguments: [receiver], checkedIndices: [0], thrownResult: slot,
                followingInstructions: following[...], checkCallee: callee, newBody: &emitted
            )
            #expect(emitted.instructions == [
                .call(callee: callee, arguments: [receiver], result: nil, canThrow: true),
            ])
        }
    }

    @Test
    func testListViewChecksCoverCollectionArgumentsWithoutInstrumentingUnrelatedCalls() throws {
        let interner = StringInterner()
        let checks = ABILoweringPass().listViewCheckedArguments(interner: interner)
        #expect(checks[interner.intern(try loweringRuntimeABI("collection_size").name)] == [0])
        #expect(checks[interner.intern(try loweringRuntimeABI("mutable_list_addAll").name)] == [0, 1])
        #expect(checks[interner.intern(try loweringRuntimeABI("range_iterator").name)] == [0])
        #expect(checks[interner.intern(try loweringRuntimeABI("map_size").name)] == nil)
        #expect(checks[interner.intern(try loweringRuntimeABI("list_check_modification").name)] == nil)
    }

    @Test
    func testListViewChecksRecognizeSourceBackedMembersButNotSameNamedUserMembers() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let remove = interner.intern("remove")
        let stdlibMember = symbols.define(
            kind: .function, name: remove,
            fqName: ["kotlin", "collections", "MutableList", "remove"].map(interner.intern),
            declSite: nil, visibility: .public
        )
        let userMember = symbols.define(
            kind: .function, name: remove,
            fqName: ["example", "MutableList", "remove"].map(interner.intern),
            declSite: nil, visibility: .public
        )
        let checkedGet = symbols.define(
            kind: .function, name: interner.intern("get"),
            fqName: ["kotlin", "collections", "MutableList", "get"].map(interner.intern),
            declSite: nil, visibility: .public
        )
        let members = ABILoweringPass().listViewMemberMatcher(symbols: symbols, interner: interner)
        #expect(members.contains(stdlibMember))
        #expect(!members.contains(userMember))
        #expect(!members.contains(checkedGet))
    }
}

extension LoweringABIAndPropertyRegressionTests {
    @Test(arguments: [PrimitiveType.float, .double])
    func testABILoweringUnboxesErasedFloatingReturn(primitive: PrimitiveType) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let primitiveType = types.make(.primitive(primitive, .nonNull))
        let genericType = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 2920))))
        for sourceType in [types.anyType, types.nullableAnyType, genericType,
                           types.makeNullable(primitiveType), primitiveType] {
            let arena = KIRArena()
            let sourceSymbol = SymbolID(rawValue: 2921)
            let value = arena.appendExpr(.symbolRef(sourceSymbol), type: sourceType)
            let callerID = arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 2922), name: interner.intern("caller"),
                params: [KIRParameter(symbol: sourceSymbol, type: sourceType)],
                returnType: primitiveType, body: [.returnValue(value)],
                isSuspend: false, isInline: false
            )))
            let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID])], arena: arena)
            try runLowering(module: module, interner: interner, moduleName: "ABIReturn",
                            sema: makeSemaModule(symbols: symbols, types: types).ctx)
            let lowered = try findKIRFunction(named: "caller", in: module, interner: interner)
            guard case let .returnValue(returned) = try #require(lowered.body.last) else {
                Issue.record("Expected primitive return")
                continue
            }
            if sourceType == primitiveType {
                #expect(returned == value, "Raw floating bits must not be unboxed again")
                #expect(lowered.body.count == 1)
            } else {
                #expect(returned != value)
                #expect(arena.exprType(returned) == primitiveType)
                let unbox = try #require(lowered.body.first { instruction in
                    if case let .call(_, _, args, result, _, _, _, _) = instruction {
                        return args == [value] && result == returned
                    }
                    return false
                })
                guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = unbox else { continue }
                let expected = try loweringBoxingABI(.unbox, for: primitive, nonNull: true, staticPrimitive: true)
                #expect(callee == interner.intern(expected.name))
                #expect(!canThrow && thrownResult == nil)
            }
        }
    }
}

extension LoweringABIAndPropertyRegressionTests {
    @Test
    func testSourceBackedDurationParsingDoesNotUseExternalBridges() throws {
        let source = """
        import kotlin.time.Duration

        fun parseDuration(value: String): Duration = Duration.parse(value)

        fun parseDurationOrNull(value: String): Duration? = Duration.parseOrNull(value)

        fun parseDurationIso(value: String): Duration = Duration.parseIsoString(value)

        fun parseDurationIsoOrNull(value: String): Duration? = Duration.parseIsoStringOrNull(value)
        """
        try withTemporaryFile(contents: source) { path in
            // Executable KIR includes bundled source bodies, which is necessary
            // to inspect the parser implementation reached through Duration.kt.
            let context = makeCompilationContext(inputs: [path], emit: .executable, includeStdlib: true)
            try runToLowering(context)
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let removedBridgeNames: Set<String> = [
                "kk_duration_parse",
                "kk_duration_parseOrNull",
                "kk_duration_parseIsoString",
                "kk_duration_parseIsoStringOrNull",
            ]
            var parserCallees: Set<String> = []
            var durationCallees: Set<String> = []
            var externalDurationCalls: [String] = []

            for function in findAllKIRFunctions(in: module) {
                for instruction in function.body {
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else {
                        continue
                    }
                    let calleeName = context.interner.resolve(callee)
                    if calleeName.localizedCaseInsensitiveContains("duration") ||
                        calleeName.localizedCaseInsensitiveContains("parse")
                    {
                        durationCallees.insert(calleeName)
                    }
                    if calleeName.contains("durationParseRawOrNull") {
                        parserCallees.insert(calleeName)
                    }
                    if removedBridgeNames.contains(where: { calleeName.contains($0) }) {
                        externalDurationCalls.append(calleeName)
                    } else if let symbol = instructionCallSymbol(instruction),
                              let linkName = sema.symbols.externalLinkName(for: symbol),
                              removedBridgeNames.contains(linkName)
                    {
                        externalDurationCalls.append(linkName)
                    }
                }
            }

            #expect(
                !parserCallees.isEmpty,
                "Expected durationParseRawOrNull in lowered duration parsing; duration-related callees: \(durationCallees.sorted())"
            )
            #expect(
                externalDurationCalls.isEmpty,
                "Duration parsing must not use removed runtime bridges: \(externalDurationCalls)"
            )
        }
    }

    private func instructionCallSymbol(_ instruction: KIRInstruction) -> SymbolID? {
        guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
        return symbol
    }
}
#endif
