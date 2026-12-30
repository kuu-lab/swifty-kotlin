import RuntimeABI

extension ABILoweringPass {
    struct ListViewMemberMatcher {
        let symbols: SymbolTable?
        let interner: StringInterner
        let kotlin: InternedString
        let collections: InternedString

        func contains(_ id: SymbolID) -> Bool {
            guard let symbols, let symbol = symbols.symbol(id) else { return false }
            let fqName = symbol.fqName
            guard fqName.count == 4, fqName[0] == kotlin, fqName[1] == collections else { return false }
            return LeanParser.listViewMemberNeedsCheck(
                owner: interner.resolve(fqName[2]), member: interner.resolve(symbol.name)
            )
        }
    }

    func listViewMemberMatcher(symbols: SymbolTable?, interner: StringInterner) -> ListViewMemberMatcher {
        ListViewMemberMatcher(
            symbols: symbols,
            interner: interner,
            kotlin: interner.intern("kotlin"),
            collections: interner.intern("collections")
        )
    }

    private static let listViewABIArguments: [(name: String, indices: [Int])] =
        RuntimeABISpec.allFunctions.compactMap { spec in
            // An explicit empty entry is authoritative: the selected runtime
            // bridge validates its own native view after source dispatch.
            // Absence alone would let the nominal-member fallback reinsert a
            // backing check ahead of a source-linked property reference.
            if LeanParser.listViewBridgeChecksItself(spec.name) { return (spec.name, []) }
            let indices = spec.parameters.indices.filter {
                LeanParser.listViewArgumentNeedsCheck(spec.parameters[$0].name)
            }
            return indices.isEmpty ? nil : (spec.name, indices)
        }

    func listViewCheckedArguments(interner: StringInterner) -> [InternedString: [Int]] {
        var result: [InternedString: [Int]] = [:]
        for (name, indices) in Self.listViewABIArguments {
            result[interner.intern(name)] = indices
        }
        result[interner.intern("__kk_range_iterator")] = [0]
        result[interner.intern("__kk_range_for_in_iterator")] = [0]
        return result
    }

    func appendListViewChecks(
        arguments: [KIRExprID],
        checkedIndices: [Int],
        thrownResult: KIRExprID?,
        followingInstructions: ArraySlice<KIRInstruction>,
        checkCallee: InternedString,
        newBody: inout KIRLoweringEmitContext
    ) {
        // Reuse the original call's catch/rethrow continuation before invoking
        // the legacy bridge, which may not have an exception channel at all.
        let continuationLength = thrownResult.map {
            requireLeanResult(LeanParser.listViewCheckContinuationLength(followingInstructions, thrown: $0))
        } ?? 0
        let continuation = followingInstructions.prefix(continuationLength)
        for index in checkedIndices where arguments.indices.contains(index) {
            let receiver = arguments[index]
            let check = KIRInstruction.call(
                callee: checkCallee,
                arguments: [receiver],
                result: nil,
                canThrow: true,
                thrownResult: continuation.isEmpty ? nil : thrownResult
            )
            // An imported inline body can already contain this exact check.
            // Only a direct, identical exception edge is safe to reuse: a
            // longer continuation can write the receiver or its thrown slot.
            if let thrownResult, thrownResult != receiver,
               continuation.count == 1,
               case let .jumpIfNotNull(value, _) = continuation[continuation.startIndex],
               value == thrownResult,
               newBody.count >= 2,
               newBody[newBody.endIndex - 2] == check,
               newBody[newBody.endIndex - 1] == continuation[continuation.startIndex]
            {
                continue
            }
            newBody.append(check)
            newBody.append(contentsOf: continuation)
        }
    }
}

extension ABILoweringPass {
    func nonThrowingCallees(interner: StringInterner) -> Set<InternedString> {
        Set(RuntimeABISpec.nonThrowingRuntimeCalleeNames.map { interner.intern($0) })
    }
}

extension ABILoweringPass {
    func rawBooleanReturnCallees(interner: StringInterner) -> Set<InternedString> {
        Set(RuntimeABISpec.rawBooleanReturnCalleeNames.map { interner.intern($0) })
    }
}

final class AssertionsModeLoweringPass: LoweringPass {
    static let name = "AssertionsModeLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    private static let assertionsEnabledCallee = "__kk_assertions_enabled"

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        guard ctx.options.assertionsMode.forcedState != nil else { return false }
        module.ensureFeaturesScanned()
        return module.usedCallees.contains(ctx.interner.intern(Self.assertionsEnabledCallee))
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let forcedState = ctx.options.assertionsMode.forcedState else {
            module.recordLowering(Self.name)
            return
        }
        let callee = ctx.interner.intern(Self.assertionsEnabledCallee)
        module.arena.transformFunctions { function in
            var updated = function
            var newBody = KIRLoweringEmitContext()
            newBody.instructions.reserveCapacity(function.body.count)
            for (index, instruction) in function.body.enumerated() {
                newBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                if case let .call(_, callCallee, _, result, _, _, _, _) = instruction,
                   callCallee == callee, let result {
                    newBody.append(.constValue(result: result, value: .boolLiteral(forcedState)))
                    continue
                }
                newBody.append(instruction)
            }
            updated.replaceBody(newBody)
            return updated
        }
        module.recordLowering(Self.name)
    }
}

final class ForLoweringPass: LoweringPass {
    static let name = "ForLowering"
    static let requiredStage: KIRStage = .desugared
    static let producedStage: KIRStage = .desugared

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        return module.usedCallees.contains(ctx.interner.intern("kk_for_lowered"))
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        let marker = ctx.interner.intern("kk_for_lowered")
        let hasNext = ctx.interner.intern("__kk_range_hasNext")
        let next = ctx.interner.intern("__kk_range_next")

        module.arena.transformFunctions { (function: KIRFunction) -> KIRFunction in
            var updated = function
            var rewrittenBody = KIRLoweringEmitContext()
            var didRewrite = false

            for (index, instruction) in function.body.enumerated() {
                rewrittenBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                guard case let .call(symbol, callee, arguments, result, _, _, _, _) = instruction,
                      callee == marker,
                      let iteratorValue = arguments.first
                else {
                    rewrittenBody.append(instruction)
                    continue
                }

                didRewrite = true
                let hasNextResult = module.arena.appendTemporary()
                rewrittenBody.append(.call(callee: hasNext, arguments: [iteratorValue], result: hasNextResult, canThrow: false))
                rewrittenBody.append(.call(symbol: symbol, callee: next, arguments: [iteratorValue], result: result, canThrow: false))
            }

            if didRewrite {
                updated.replaceBody(rewrittenBody)
            }
            return updated
        }

        module.recordLowering(Self.name)
    }
}

final class NormalizeBlocksPass: LoweringPass {
    static let name = "NormalizeBlocks"
    static let requiredStage: KIRStage = .tailrecLowered
    static let producedStage: KIRStage = .desugared

    func shouldRun(module: KIRModule, ctx _: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        return !module.features.isDisjoint(with: [.hasBeginEndBlock, .hasNonTerminatedFunction])
    }

    func run(module: KIRModule, ctx _: KIRContext) throws {
        module.arena.transformFunctions { function in
            var updated = function
            let endsInReturn: Bool
            if let last = function.body.last {
                switch last {
                case .returnUnit, .returnValue:
                    endsInReturn = true
                default:
                    endsInReturn = false
                }
            } else {
                endsInReturn = false
            }
            let needsLocationRepair = function.instructionLocations.count != function.body.count
            guard !endsInReturn || needsLocationRepair || function.body.contains(where: { instruction in
                switch instruction {
                case .beginBlock, .endBlock: return true
                default: return false
                }
            }) else {
                return updated
            }
            let kinds = function.body.map { instruction -> UInt8 in
                switch instruction {
                case .beginBlock: 0
                case .endBlock: 1
                case .returnUnit: 2
                case .returnValue: 3
                default: 4
                }
            }
            let plan = requireLeanResult(LeanBlockNormalizationPlanner.plan(kinds: kinds))
            var normalizedBody: [KIRInstruction] = []
            var normalizedLocations: [SourceRange?] = []
            normalizedBody.reserveCapacity(plan.count)
            normalizedLocations.reserveCapacity(plan.count)
            for entry in plan {
                if entry == 0 {
                    normalizedBody.append(.returnUnit)
                    normalizedLocations.append(nil)
                } else {
                    let sourceIndex = entry - 1
                    normalizedBody.append(function.body[sourceIndex])
                    normalizedLocations.append(
                        sourceIndex < function.instructionLocations.count
                            ? function.instructionLocations[sourceIndex]
                            : nil
                    )
                }
            }
            updated.replaceBody(normalizedBody, locations: normalizedLocations)
            return updated
        }
        module.recordLowering(Self.name)
    }
}

typealias StdlibDelegateKind = LeanBindings.StdlibDelegateFactory.Kind

extension StdlibDelegateKind {
    private typealias Shape = LeanBindings.StdlibDelegateFactory.Shape

    static func detect(
        delegateExpr: ExprID?,
        ast: ASTModule,
        interner: StringInterner
    ) -> StdlibDelegateKind {
        guard let delegateExpr, let expr = ast.arena.expr(delegateExpr) else { return .custom }

        let (shape, name) = factorySyntax(expr, in: ast.arena)
        let input = StdlibDelegateFactoryInput(
            shape: shape,
            name: UInt32(bitPattern: name.rawValue),
            lazyName: UInt32(bitPattern: interner.intern("lazy").rawValue),
            observableName: UInt32(bitPattern: interner.intern("observable").rawValue),
            vetoableName: UInt32(bitPattern: interner.intern("vetoable").rawValue),
            notNullName: UInt32(bitPattern: interner.intern("notNull").rawValue)
        )
        return requireLeanResult(LeanParser.bindings?.scalars.stdlibDelegateFactory.call(input)?.kind)
    }

    private static func factorySyntax(_ expr: Expr, in arena: ASTArena) -> (Shape, InternedString) {
        switch expr {
        case let .nameRef(name, _):
            return (.bareName, name)
        case let .call(callee, _, _, _):
            switch arena.expr(callee) {
            case let .nameRef(name, _):
                return (.bareCall, name)
            case let .memberCall(_, name, _, _, _):
                return (.callOfMember, name)
            default:
                return (.other, .invalid)
            }
        case let .memberCall(_, name, _, _, _):
            return (.memberCall, name)
        default:
            return (.other, .invalid)
        }
    }
}
