#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct KIRLabelRelocationLeanTests {
    @Test
    func appendPreservesAlignedAndMalformedSidecarsWithoutChangingLabelSemantics() {
        let location = SourceLocation(file: FileID(rawValue: 2), offset: 7)
        let range = SourceRange(start: location, end: location)
        var body = KIRLoweringEmitContext()
        body.currentSourceRange = range
        body.append(.label(Int32.min))
        #expect(body.maxLabelID == Int32.min)
        body.append(.returnUnit)
        #expect(body.maxLabelID == Int32.min)
        #expect(body.instructionLocations == [range, range])

        // Existing direct instruction writes can leave a short sidecar; append
        // must still repair precisely the missing prefix with nil locations.
        body.instructionLocations.removeAll()
        body.append(.label(19))
        #expect(body.instructionLocations == [nil, nil, range])
        #expect(body.maxLabelID == 19)

        // An overlong sidecar retains its valid prefix, overwrites the current
        // location, and truncates the surplus exactly as before.
        body.instructionLocations += [range, range]
        body.currentSourceRange = nil
        body.append(.jump(22))
        #expect(body.instructionLocations == [nil, nil, range, nil])
        #expect(body.maxLabelID == 22)
        body.currentSourceRange = range
        body.append(.jump(KIRExternalLoopJump.marker(for: 31)))
        body.append(.returnUnit)
        #expect(body.instructionLocations == [nil, nil, range, nil, range, range])
        #expect(body.instructions == [.label(Int32.min), .returnUnit, .label(19), .jump(22),
                                     .jump(KIRExternalLoopJump.marker(for: 31)), .returnUnit])
        #expect(body.maxLabelID == 22)
    }

    @Test
    func bulkReplacementRepairsLocationsAndRecomputesRemovedMaxima() {
        let start = SourceLocation(file: FileID(rawValue: 2), offset: 7)
        let end = SourceLocation(file: start.file, offset: 15)
        let previous = SourceRange(start: start, end: start)
        let current = SourceRange(start: start, end: end)
        var body: KIRLoweringEmitContext = [.label(8), .jump(41), .returnUnit, .label(9)]
        body.instructionLocations = [previous]
        body.currentSourceRange = current
        body.replaceSubrange(1..<3, with: [.label(6), .jump(12), .returnUnit])
        #expect(body.instructions == [.label(8), .label(6), .jump(12), .returnUnit, .label(9)])
        #expect(body.instructionLocations == [previous, current, current, current, nil])
        #expect(body.maxLabelID == 12)

        body.instructionLocations += [previous, previous]
        body.currentSourceRange = nil
        body.replaceSubrange(2..<3, with: [.label(5)])
        #expect(body.instructionLocations == [previous, current, nil, current, nil])
        #expect(body.maxLabelID == 9)
        body.replaceSubrange(1..<1, with: [.jump(18), .label(20)])
        #expect(body.instructionLocations == [previous, nil, nil, current, nil, current, nil])
        #expect(body.maxLabelID == 20)
        body.replaceSubrange(1..<3, with: [])
        body.replaceSubrange(1..<1, with: [])
        #expect(body.instructions == [.label(8), .label(6), .label(5), .returnUnit, .label(9)])
        #expect(body.instructionLocations == [previous, current, nil, current, nil])
        #expect(body.maxLabelID == 9)
    }

    private func relocate(
        _ instructions: [KIRInstruction], existingMaxLabelID: Int32?
    ) -> [KIRInstruction] {
        KIRLabelRelocation.relocatingLabels(of: instructions, existingMaxLabelID: existingMaxLabelID)
    }

    private func labelIDs(in instructions: [KIRInstruction]) -> [Int32] {
        instructions.compactMap { instruction in
            if case let .label(id) = instruction { return id }
            return nil
        }
    }

    @Test
    func labelExtractionAndEmitContextInitializersPreserveBoundarySemantics() {
        let value = KIRExprID(rawValue: 0)
        let cases: [(KIRInstruction, Int32?)] = [
            (.label(12), 12),
            (.jump(13), 13),
            (.jump(KIRExternalLoopJump.marker(for: 14)), nil),
            (.jumpIfEqual(lhs: value, rhs: value, target: 15), 15),
            (.jumpIfNotNull(value: value, target: 16), 16),
            (.beginNonLocalReturnScope(value: value, target: 17), 17),
            (.returnValue(value), nil),
            (.label(Int32.min), Int32.min),
        ]
        for (instruction, expected) in cases {
            #expect(KIRLabelRelocation.maxLabelID(of: instruction) == expected)
            #expect(KIRLabelRelocation.labelIDs(of: instruction) == (expected.map { [$0] } ?? []))
        }
        // Preserve the existing aggregate sentinel behavior, not Swift's
        // optional maximum of a nonempty sequence.
        #expect(KIRLabelRelocation.maxLabelID(in: [.label(Int32.min)]) == nil)
        #expect(KIRLabelRelocation.maxLabelID(in: [.label(Int32.min), .label(-1)]) == -1)
        #expect(KIRLabelRelocation.maxLabelID(in: [.jump(KIRExternalLoopJump.marker(for: 14))]) == nil)
        let explicit = KIRLoweringEmitContext([.label(12), .jump(13)])
        let literal: KIRLoweringEmitContext = [.label(12), .jump(13)]
        let emptyLiteral: KIRLoweringEmitContext = []
        for context in [explicit, literal] {
            #expect(context.instructions == [.label(12), .jump(13)])
            #expect(context.instructionLocations == [nil, nil])
            #expect(context.currentSourceRange == nil)
            #expect(context.maxLabelID == 13)
        }
        for context in [KIRLoweringEmitContext(), KIRLoweringEmitContext([]), emptyLiteral] {
            #expect(context.instructions.isEmpty)
            #expect(context.instructionLocations.isEmpty)
            #expect(context.currentSourceRange == nil)
            #expect(context.maxLabelID == nil)
        }
    }

    @Test(arguments: [false, true])
    func nothingValueExceptionPreservesBothEmissionSinks(hasExceptionSymbol: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let expectedType: TypeID
        if hasExceptionSymbol {
            let symbol = defineSemanticSymbol(
                in: fixture, kind: .class, fqName: ["kotlin", "KotlinNothingValueException"]
            )
            expectedType = fixture.types.make(.classType(ClassType(classSymbol: symbol)))
        } else {
            expectedType = fixture.types.anyType
        }
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 4)
        let range = SourceRange(start: location, end: location)
        var raw: [KIRInstruction] = [.label(19)]
        var body: KIRLoweringEmitContext = [.label(19)]
        body.currentSourceRange = range
        fixture.driver.exprLowerer.emitNothingValueException(
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner
        ) { raw.append($0) }
        fixture.driver.exprLowerer.emitNothingValueException(
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner
        ) { body.append($0) }
        #expect(body.instructionLocations == [nil, range, range])
        #expect(body.maxLabelID == 19)
        for emitted in [raw, body.instructions] {
            try #require(emitted.count == 3)
            guard case let .call(symbol, _, arguments, exception?, canThrow, thrown, isSuper, qualifiedSuper) = emitted[1] else {
                Issue.record("Expected exception construction before rethrow")
                continue
            }
            #expect(symbol == nil && arguments.isEmpty && !canThrow && thrown == nil && !isSuper && qualifiedSuper == nil)
            #expect(fixture.kirArena.exprType(exception) == expectedType)
            #expect(emitted[2] == .rethrow(value: exception))
        }
    }

    @Test
    func nominalBoxingConstantsPreserveEmissionContext() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Value"], flags: [.valueType])
        let nominalType = fixture.types.make(
            .classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull))
        )
        let classID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: owner, symbols: fixture.symbols, interner: fixture.interner
        )
        let value = fixture.kirArena.appendExpr(.intLiteral(7), type: nominalType)
        let boxed = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let unboxed = fixture.kirArena.appendTemporary(type: nominalType)
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 4)
        let range = SourceRange(start: location, end: location)
        var body: KIRLoweringEmitContext = [.label(19)]
        body.currentSourceRange = range
        emitValueClassBoxCall(
            value: value, classSymbol: owner, result: boxed,
            types: fixture.types, symbols: fixture.symbols, interner: fixture.interner,
            arena: fixture.kirArena, into: &body
        )
        emitValueClassUnboxCall(
            value: boxed, classSymbol: owner, result: unboxed,
            types: fixture.types, symbols: fixture.symbols, interner: fixture.interner,
            arena: fixture.kirArena, into: &body
        )

        try #require(body.count == 5)
        #expect(body.maxLabelID == 19)
        #expect(body.instructionLocations == [nil, range, range, range, range])
        for (index, operand, result, expectedCallee) in [
            (1, value, boxed, "kk_value_class_box"),
            (3, boxed, unboxed, "kk_value_class_unbox")
        ] {
            guard case let .constValue(token, .intLiteral(bits)) = body[index],
                  case let .call(symbol, callee, arguments, callResult, canThrow, thrownResult, isSuper, qualifiedSuper) = body[index + 1]
            else {
                Issue.record("expected adjacent nominal token and call")
                continue
            }
            #expect(fixture.interner.resolve(callee) == expectedCallee)
            #expect(symbol == nil && !isSuper && qualifiedSuper == nil)
            #expect(bits == classID)
            #expect(fixture.kirArena.expr(token) == .intLiteral(classID))
            #expect(fixture.kirArena.exprType(token) == fixture.types.intType)
            #expect(token.rawValue == unboxed.rawValue + Int32((index + 1) / 2))
            #expect(arguments == [operand, token])
            #expect(callResult == result)
            #expect(!canThrow && thrownResult == nil)
        }
    }

    @Test
    func everyTargetKindRoundTripsThroughTheRelocationRows() {
        let value = KIRExprID(rawValue: 0)
        let body: [KIRInstruction] = [
            .label(10000),
            .constValue(result: value, value: .intLiteral(1)),
            .jumpIfEqual(lhs: value, rhs: value, target: 10000),
            .jump(KIRExternalLoopJump.marker(for: 10000)),
        ]
        #expect(relocate(body, existingMaxLabelID: 10000) == [
            .label(10001),
            body[1],
            .jumpIfEqual(lhs: value, rhs: value, target: 10001),
            .jump(KIRExternalLoopJump.marker(for: 10001)),
        ])
    }

    @Test
    func minimumJumpOperandFollowsItsLocalDefinitionThroughRelocation() {
        let marker = KIRExternalLoopJump.marker(for: .max)
        let instructions: [KIRInstruction] = [.jump(.min), .label(.min), .jump(marker), .jump(4), .label(4)]
        let start = SourceLocation(file: FileID(rawValue: 1), offset: 9)
        let range = SourceRange(start: start, end: start)
        var context = KIRLoweringEmitContext()
        for (index, instruction) in instructions.enumerated() {
            context.currentSourceRange = index.isMultiple(of: 2) ? range : nil
            context.append(instruction)
        }
        #expect(context.instructions == instructions)
        #expect(context.instructionLocations == [range, nil, range, nil, range])
        #expect(context.maxLabelID == 4)
        #expect(KIRExternalLoopJump.label(for: marker) == .max)
        #expect(KIRExternalLoopJump.label(for: .min) == nil)
        #expect(KIRExternalLoopJump.marker(for: .min) == .min)
        #expect(!KIRExternalLoopJump.containsExternalJump(in: [.jump(.min)]))
        #expect(KIRExternalLoopJump.resolvingTargets(in: instructions) == instructions)
        #expect(KIRExternalLoopJump.remappingTargets(in: instructions, mapping: [.min: 21, .max: 31]) == [
            .jump(.min), .label(.min), .jump(-31), .jump(4), .label(4),
        ])
        #expect(KIRLabelRelocation.maxLabelID(of: .jump(.min)) == .min)
        #expect(KIRLabelRelocation.maxLabelID(in: [.jump(.min)]) == nil)
        #expect(KIRLabelRelocation.rewriteLabels(of: .jump(.min), mapping: [.min: 21]) == .jump(21))
        #expect(relocate(instructions, existingMaxLabelID: 20) == [
            .jump(21), .label(21), .jump(marker), .jump(22), .label(22),
        ])
    }

    @Test
    func externalLoopResolutionOnlyRewritesDefinedNegativeJumps() {
        let value = KIRExprID(rawValue: 0)
        let unchanged: [KIRInstruction] = [
            .label(Int32.min), .jump(0), .jump(Int32.max),
            .jumpIfEqual(lhs: value, rhs: value, target: Int32.min),
            .jumpIfNotNull(value: value, target: -12),
            .beginNonLocalReturnScope(value: value, target: -12),
        ]
        #expect(KIRExternalLoopJump.resolvingTargets(in: []) == [])
        #expect(KIRExternalLoopJump.resolvingTargets(in: unchanged) == unchanged)

        let mixed: [KIRInstruction] = [
            .jump(-12), .jump(-77), .label(12), .jump(-12), .label(12),
            .label(-77), .jump(-Int32.max), .label(Int32.max),
        ] + unchanged
        let expected: [KIRInstruction] = [
            .jump(12), .jump(-77), .label(12), .jump(12), .label(12),
            .label(-77), .jump(Int32.max), .label(Int32.max),
        ] + unchanged
        #expect(KIRExternalLoopJump.resolvingTargets(in: mixed) == expected)
        #expect(KIRExternalLoopJump.resolvingTargets(in: expected) == expected)
        #expect(KIRExternalLoopJump.resolvingTargets(in: [.jump(-77), .label(-77)]) == [.jump(-77), .label(-77)])
    }

    @Test
    func boundaryAtExistingMaxTriggersAndOneAbovePassesThrough() {
        let body: [KIRInstruction] = [.label(10000), .jump(10000)]
        let triggered = relocate(body, existingMaxLabelID: 10000)
        #expect(triggered[0] == .label(10001))
        #expect(triggered[1] == .jump(10001))

        let clear = relocate(body, existingMaxLabelID: 9999)
        #expect(clear == body)

        #expect(relocate(body, existingMaxLabelID: nil) == body)
        #expect(relocate([], existingMaxLabelID: 3) == [])
    }

    @Test
    func loweredTopLevelInitializersHaveDistinctLabels() throws {
        let ctx = try kirContext(from: """
            val a = if (1 > 2) 1 else 2
            val b = when {
                a > 1 -> 10
                else -> 20
            }
            fun main() {
                val c = a + b
            }
            """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let main = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name) == "main" else { return nil }
            return function
        }.first)
        let labels = labelIDs(in: main.body)
        #expect(labels.count == Set(labels).count, "lowered main must not duplicate labels: \(labels)")
    }

    @Test
    func nestedInlineBreakContinueLowersWithConsistentLabels() throws {
        let source = """
        inline fun run(block: () -> Unit) { block() }
        inline fun repeat(times: Int, action: (Int) -> Unit) {
            var index = 0
            while (index < times) {
                action(index)
                index++
            }
        }

        fun caller() {
            var total = 0
            outer@ while (total < 100) {
                repeat(3) {
                    run {
                        if (total > 50) break@outer
                        if (total % 2 == 0) {
                            total++
                            return@repeat
                        }
                        total += 2
                    }
                }
                total += 10
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .kirDump, includeStdlib: false)
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let module = try #require(ctx.kir)
            let caller = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      ctx.interner.resolve(function.name) == "caller" else { return nil }
                return function
            }.first)
            let labels = labelIDs(in: caller.body)
            #expect(labels.count == Set(labels).count, "lowered caller must not duplicate labels: \(labels)")
            let defined = Set(labels)
            for instruction in caller.body {
                switch instruction {
                case let .jump(target):
                    if let external = KIRExternalLoopJump.label(for: target) {
                        #expect(!defined.contains(external),
                                "external marker target \(external) must not alias a local label after lowering")
                    } else {
                        #expect(defined.contains(target), "jump target \(target) must be defined")
                    }
                case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                    #expect(defined.contains(target), "conditional jump target \(target) must be defined")
                default:
                    break
                }
            }
            let failures = KIRVerifier.verify(module: module, symbols: nil, interner: ctx.interner)
            #expect(failures.isEmpty, "\(failures.map(\.message))")
        }
    }

}
#endif
