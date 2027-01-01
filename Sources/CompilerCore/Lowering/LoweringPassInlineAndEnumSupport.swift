import Foundation

extension DataEnumSealedSynthesisPass {
    func synthesizeAnnotationHelpers(
        nominalSymbol: SemanticSymbol,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        ctx: KIRContext
    ) {
        func generatedMember(_ method: GeneratedAnnotationValueMethod) -> SymbolID? {
            let fqName = nominalSymbol.fqName + [ctx.interner.intern(method.rawValue)]
            return sema.symbols.lookupAll(fqName: fqName).first { id in
                guard sema.symbols.parentSymbol(for: id) == nominalSymbol.id,
                      let member = sema.symbols.symbol(id)
                else { return false }
                return member.generatedAnnotationValueMethod(
                    symbols: sema.symbols, types: sema.types, interner: ctx.interner
                ) == method
            }
        }
        let properties = dataClassPropertySymbols(owner: nominalSymbol, symbols: sema.symbols)
        appendSyntheticDataClassEqualsIfNeeded(
            owner: nominalSymbol, properties: properties,
            existingSymbol: generatedMember(.equals), module: module, sema: sema,
            existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
        )
        appendSyntheticDataClassHashCodeIfNeeded(
            owner: nominalSymbol, existingSymbol: generatedMember(.hashCode),
            module: module, sema: sema,
            existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
        )
        appendSyntheticDataClassToStringIfNeeded(
            name: ctx.interner.intern("toString"), owner: nominalSymbol,
            properties: properties,
            existingSymbol: generatedMember(.toString), module: module, sema: sema,
            existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
        )
    }

    func annotationCanonicalMemberValue(
        _ value: KIRExprID, type: TypeID, module: KIRModule, sema: SemaModule,
        interner: StringInterner, body: inout [KIRInstruction]
    ) -> KIRExprID {
        let callee: String
        switch sema.types.kind(of: type) {
        case .primitive(.float, .nonNull): callee = "__kk_float_toBits"
        case .primitive(.double, .nonNull): callee = "__kk_double_toBits"
        default: return value
        }
        let bits = module.arena.appendTemporary(type: sema.types.longType)
        body.append(.call(callee: interner.intern(callee), arguments: [value], result: bits, canThrow: false))
        return bits
    }

    func isAnnotationArrayType(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(sema.types.makeNonNullable(type), sema: sema) else {
            return false
        }
        return symbol.fqName == [interner.intern("kotlin"), symbol.name]
            && KnownCompilerNames(interner: interner).isArrayLikeName(symbol.name)
    }
}

struct InlineDefinedExprIndex {
    private var scannedCount = 0
    private var definedExprs: Set<KIRExprID> = []
    let stats: InlinePerfStats?

    init(stats: InlinePerfStats? = nil) {
        self.stats = stats
    }

    mutating func contains(_ expr: KIRExprID, in instructions: [KIRInstruction]) -> Bool {
        stats?.definedQueries += 1
        while scannedCount < instructions.count {
            Self.forEachDefinedExpr(of: instructions[scannedCount]) { definedExprs.insert($0) }
            scannedCount += 1
            stats?.definedScans += 1
        }
        return definedExprs.contains(expr)
    }

    static func forEachDefinedExpr(
        of instruction: KIRInstruction,
        _ body: (KIRExprID) -> Void
    ) {
        switch instruction {
        case let .constValue(result, _),
             let .binary(_, _, _, result),
             let .unary(_, _, result),
             let .nullAssert(_, result),
             let .loadGlobal(result, _):
            body(result)
        case let .call(_, _, _, result, _, thrownResult, _, _),
             let .virtualCall(_, _, _, _, result, _, thrownResult, _):
            if let result { body(result) }
            if let thrownResult { body(thrownResult) }
        case let .copy(_, to):
            body(to)
        case let .beginNonLocalReturnScope(value, _, function):
            if function != nil { body(value) }
        default:
            break
        }
    }
}

struct InlineCallerBodyIndex {
    struct CallSite {
        let callee: InternedString
        let arguments: [KIRExprID]
    }

    private var producerCountByExpr: [KIRExprID: Int] = [:]
    private var symbolRefByExpr: [KIRExprID: SymbolID] = [:]
    private var callSitesByResult: [KIRExprID: [CallSite]] = [:]

    init(body: [KIRInstruction], stats: InlinePerfStats? = nil) {
        stats?.resolveLambdaScans += body.count
        for instruction in body {
            InlineDefinedExprIndex.forEachDefinedExpr(of: instruction) { defined in
                producerCountByExpr[defined, default: 0] += 1
            }
            switch instruction {
            case let .constValue(result, .symbolRef(symbol)):
                if symbolRefByExpr[result] == nil {
                    symbolRefByExpr[result] = symbol
                }
            case let .call(_, callee, arguments, result, _, _, _, _):
                if let result {
                    callSitesByResult[result, default: []].append(
                        CallSite(callee: callee, arguments: arguments)
                    )
                }
            default:
                break
            }
        }
    }

    func producerCount(of expr: KIRExprID) -> Int {
        producerCountByExpr[expr] ?? 0
    }

    func symbolRefBound(to expr: KIRExprID) -> SymbolID? {
        symbolRefByExpr[expr]
    }

    func callSites(producing expr: KIRExprID) -> [CallSite] {
        callSitesByResult[expr] ?? []
    }
}

enum InlineExprCloning {
    static func cloneNonLocalReturnInstruction(
        _ instruction: KIRInstruction,
        aliases: [KIRExprID: KIRExprID]
    ) -> KIRInstruction {
        switch instruction {
        case let .nonLocalReturn(value, target):
            if let value {
                return .nonLocalReturn(InlineExprAliasing.resolveAlias(of: value, aliases: aliases), target: target)
            }
            return .nonLocalReturn(nil, target: target)

        case let .resumeNonLocalReturn(value):
            return .resumeNonLocalReturn(InlineExprAliasing.resolveAlias(of: value, aliases: aliases))

        case .nop, .beginBlock, .endBlock, .label, .jump, .jumpIfEqual, .constValue,
             .binary, .unary, .nullAssert, .call, .virtualCall, .jumpIfNotNull, .copy,
             .storeGlobal, .loadGlobal, .rethrow, .returnIfEqual, .returnUnit, .returnValue,
             .beginNonLocalReturnScope, .endNonLocalReturnScope, .beginFinallyCleanup,
             .endFinallyCleanup, .beginFinallyGuard, .endFinallyGuard:
            preconditionFailure("Expected an inline nonlocal return instruction")
        }
    }

    /// Clones `source` into a fresh caller-scoped expression the first time it
    /// is encountered within a single inline expansion, and returns that same
    /// clone for every later occurrence of `source`. It is also used for
    /// `result` so that imported inline-KIR bodies (which are serialized after
    /// lowerings such as `IntegerNarrowingPass` and may reuse a single
    /// `KIRExprID` as a mutable loop variable) preserve writes across
    /// back-edges. `thrownResult` is routed this way because it is the field
    /// where the callee's own KIR intentionally reuses one physical expression
    /// -- a try/catch's shared exception slot -- as the `thrownResult` of
    /// every protected call inside the same try body (see
    /// `ControlFlowLowerer.appendThrowAwareInstructions`, which rewrites each
    /// protected call's `thrownResult` to the same pre-allocated
    /// `exceptionSlot`, while leaving `result` untouched). Cloning that slot
    /// independently on each occurrence would fragment one physical register
    /// into several disconnected ones, losing track of writes made through
    /// earlier clones.
    static func cloneOrReuseExpr(
        _ source: KIRExprID,
        localExprMap: inout [KIRExprID: KIRExprID],
        in arena: KIRArena,
        substituteType: (TypeID?) -> TypeID? = { $0 }
    ) -> KIRExprID {
        if let existing = localExprMap[source] {
            return existing
        }
        let cloned = cloneExpr(source, in: arena, substituteType: substituteType)
        localExprMap[source] = cloned
        return cloned
    }

    static func cloneExpressionInstruction(
        _ instruction: KIRInstruction,
        localExprMap: inout [KIRExprID: KIRExprID],
        in arena: KIRArena,
        substituteType: (TypeID?) -> TypeID? = { $0 }
    ) -> KIRInstruction {
        switch instruction {
        case let .binary(op, lhs, rhs, result):
            let loweredResult = cloneOrReuseExpr(result, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            return .binary(
                op: op,
                lhs: InlineExprAliasing.resolveAlias(of: lhs, aliases: localExprMap),
                rhs: InlineExprAliasing.resolveAlias(of: rhs, aliases: localExprMap),
                result: loweredResult
            )

        case let .virtualCall(symbol, callee, receiver, args, result, canThrow, thrownResult, dispatch):
            let loweredResult = result.map { expr -> KIRExprID in
                cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            }
            let loweredThrownResult = thrownResult.map { expr -> KIRExprID in
                cloneOrReuseExpr(expr, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            }
            return .virtualCall(
                symbol: symbol,
                callee: callee,
                receiver: InlineExprAliasing.resolveAlias(of: receiver, aliases: localExprMap),
                arguments: args.map { InlineExprAliasing.resolveAlias(of: $0, aliases: localExprMap) },
                result: loweredResult,
                canThrow: canThrow,
                thrownResult: loweredThrownResult,
                dispatch: dispatch
            )

        case let .storeGlobal(value, symbol):
            return .storeGlobal(
                value: InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap),
                symbol: symbol
            )

        case let .loadGlobal(result, symbol):
            let loweredResult = cloneOrReuseExpr(result, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            return .loadGlobal(result: loweredResult, symbol: symbol)

        case let .rethrow(value):
            return .rethrow(value: InlineExprAliasing.resolveAlias(of: value, aliases: localExprMap))

        case let .unary(op, operand, result):
            let loweredResult = cloneOrReuseExpr(result, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            return .unary(
                op: op,
                operand: InlineExprAliasing.resolveAlias(of: operand, aliases: localExprMap),
                result: loweredResult
            )

        case let .nullAssert(operand, result):
            let loweredResult = cloneOrReuseExpr(result, localExprMap: &localExprMap, in: arena, substituteType: substituteType)
            return .nullAssert(
                operand: InlineExprAliasing.resolveAlias(of: operand, aliases: localExprMap),
                result: loweredResult
            )

        case .nop, .label, .jump, .jumpIfEqual, .jumpIfNotNull,
             .beginBlock, .endBlock, .returnUnit, .returnValue, .returnIfEqual, .constValue,
             .call, .copy, .nonLocalReturn, .resumeNonLocalReturn, .beginNonLocalReturnScope,
             .endNonLocalReturnScope, .beginFinallyGuard, .endFinallyGuard,
             .beginFinallyCleanup, .endFinallyCleanup:
            preconditionFailure("Expected an inline expression instruction")
        }
    }

    private static func cloneExpr(
        _ source: KIRExprID,
        in arena: KIRArena,
        substituteType: (TypeID?) -> TypeID?
    ) -> KIRExprID {
        let type = substituteType(arena.exprType(source))
        guard let expr = arena.expr(source) else {
            return arena.appendTemporary(type: type)
        }
        return arena.appendExpr(expr, type: type)
    }
}

final class InlinePerfStats {
    var expandRounds = 0
    var expandRoundInstructions = 0

    var callExpansions = 0
    var callExpansionInput = 0
    var lambdaExpansions = 0

    var resolveLambdaCalls = 0
    var resolveLambdaScans = 0

    var definedQueries = 0
    var definedScans = 0

    var indexNanos: UInt64 = 0
    var nestedBodylessNanos: UInt64 = 0
    var transformNanos: UInt64 = 0
    var residueNanos: UInt64 = 0

    static var enabled: Bool {
        ProcessInfo.processInfo.environment["KSWIFTK_INLINE_STATS"] != nil
    }

    func takeSplit() -> UInt64 {
        let now = DispatchTime.now().uptimeNanoseconds
        defer { splitMark = now }
        return now - splitMark
    }

    private var splitMark = DispatchTime.now().uptimeNanoseconds

    func printIfEnabled() {
        guard Self.enabled else { return }
        FileHandle.standardError.write(Data(report().utf8))
    }

    private func report() -> String {
        func ms(_ nanos: UInt64) -> String {
            String(format: "%.1f", Double(nanos) / 1_000_000)
        }
        return """
        InlineLowering stats:
          sections: index=\(ms(indexNanos))ms nestedBodyless=\(ms(nestedBodylessNanos))ms transform=\(ms(transformNanos))ms residue=\(ms(residueNanos))ms
          expandInlineCalls: rounds=\(expandRounds) inputInstructions=\(expandRoundInstructions)
          expandInlineCall=\(callExpansions) inputInstructions=\(callExpansionInput) expandLambdaBody=\(lambdaExpansions)
          resolveLambdaFunction: calls=\(resolveLambdaCalls) scannedInstructions=\(resolveLambdaScans)
          exprIsDefined: queries=\(definedQueries) scannedInstructions=\(definedScans)
        """
    }
}

final class ReifiedEnumValuesLoweringPass: LoweringPass {
    static let name = "ReifiedEnumValuesLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    private static func isEnumValuesCall(_ instruction: KIRInstruction, sema: SemaModule) -> Bool {
        guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction else { return false }
        return arguments.count == 1 && sema.wellKnownSymbols.enumIntrinsic(for: symbol) == .enumValues
    }

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        guard let sema = ctx.sema else { return false }
        return module.arena.declarations.contains { declaration in
            guard case let .function(function) = declaration else { return false }
            return function.body.contains { Self.isEnumValuesCall($0, sema: sema) }
        }
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }
        let enumTypesByToken = Dictionary(uniqueKeysWithValues: sema.symbols.symbolRecords(ofKind: .enumClass).map { symbol -> (Int64, TypeID) in
            let type = sema.types.make(.classType(ClassType(classSymbol: symbol.id, args: [], nullability: .nonNull)))
            return (RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner), type)
        })
        let pairFirst = ctx.interner.intern("__kk_pair_first")
        let captureLoad = ctx.interner.intern("kk_array_get_inbounds")
        let concreteTokens = enumTypesByToken.keys.sorted()
        module.arena.transformFunctions { function in
            guard function.body.contains(where: { Self.isEnumValuesCall($0, sema: sema) }) else {
                return function
            }
            let plan = requireLeanResult(LeanReifiedEnumValuesPlanner.plan(
                function: function,
                arena: module.arena,
                sema: sema,
                concreteTokens: concreteTokens,
                captureLoad: captureLoad,
                pairFirst: pairFirst
            ))
            precondition(plan.count == function.body.count, "Lean enumValues plan must be parallel to the KIR body")

            var body = KIRLoweringEmitContext()
            for (index, instruction) in function.body.enumerated() {
                body.currentSourceRange = index < function.instructionLocations.count ? function.instructionLocations[index] : nil
                switch plan[index].action {
                case .passThrough, .keepWithoutDiagnostic:
                    body.append(instruction)
                case .keepWithDiagnostic:
                    ctx.diagnostics.error(
                        "KSWIFTK-INL-0001",
                        "Reified enumValues requires a concrete enum type after inline expansion.",
                        range: body.currentSourceRange ?? function.sourceRange
                    )
                    body.append(instruction)
                case .runtimeToken:
                    guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                          arguments.count == 1
                    else {
                        preconditionFailure("Lean selected runtime enumValues lowering for a non-call instruction")
                    }
                    body.append(.call(
                        callee: ctx.interner.intern("__kk_enum_values_for_token"),
                        arguments: [arguments[0]],
                        result: result,
                        canThrow: false
                    ))
                case .concreteEnum:
                    guard case let .call(_, _, arguments, result?, _, _, _, _) = instruction,
                          arguments.count == 1,
                          let token = plan[index].token,
                          let enumType = enumTypesByToken[token],
                          case let .classType(classType) = sema.types.kind(of: enumType),
                          let nominalSymbol = sema.symbols.symbol(classType.classSymbol)
                    else {
                        preconditionFailure("Lean selected concrete enumValues lowering without a concrete enum token")
                    }
                    var generated: [KIRInstruction] = []
                    let arrayType = sema.symbols.lookup(fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("Array")]).map {
                        sema.types.make(.classType(ClassType(classSymbol: $0, args: [.invariant(enumType)], nullability: .nonNull)))
                    } ?? sema.types.anyType
                    let values = emitEnumEntryCollection(
                        nominalSymbol: nominalSymbol, boundType: arrayType, runtimeCalleeName: "__kk_enum_make_values_array",
                        sema: sema, arena: module.arena, interner: ctx.interner, instructions: &generated
                    )
                    for generatedInstruction in generated { body.append(generatedInstruction) }
                    body.append(.copy(from: values, to: result))
                }
            }
            var updated = function
            updated.replaceBody(body)
            return updated
        }
        module.recordLowering(Self.name)
    }
}
