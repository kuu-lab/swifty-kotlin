import Foundation

/// Lowers `@Composable` functions and call sites for the Compose compiler plugin
/// (`androidx.compose.compiler.plugins.kotlin`).
///
/// Runs after `InlineLoweringPass` (so `@Composable` inline helpers and lambda
/// arguments are expanded into their enclosing composable caller) and before
/// `ABILoweringPass`:
///   - Appends `$composer: androidx.compose.runtime.Composer?` and `$changed: kotlin.Int`
///     parameters to each `@Composable` `KIRFunction` and its `FunctionSignature`.
///   - Passes the enclosing `$composer` (or `null` outside `@Composable` scope) and
///     changed mask `0` at every `@Composable` `.call` / `.virtualCall` site.
final class ComposeLoweringPass: LoweringPass {
    static let name = "ComposeLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    func shouldRun(module _: KIRModule, ctx: KIRContext) -> Bool {
        guard let sema = ctx.sema,
              sema.composePluginEnabled,
              sema.composeComposerType != nil,
              !sema.composableFunctions.isEmpty
        else {
            return false
        }
        return true
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema,
              let composerType = sema.composeComposerType
        else {
            module.recordLowering(Self.name)
            return
        }

        let interner = ctx.interner
        let intType = sema.types.intType
        let composerName = interner.intern("$composer")
        let changedName = interner.intern("$changed")
        let composerSymNonNullType = sema.composeComposerSymbol.map {
            sema.types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull)))
        }

        var currentComposerGetterSymbols: Set<SymbolID> = []
        let currentComposerFQ = ["androidx", "compose", "runtime", "currentComposer"].map { interner.intern($0) }
        for propSym in sema.symbols.lookupAll(fqName: currentComposerFQ) {
            currentComposerGetterSymbols.insert(propSym)
            currentComposerGetterSymbols.insert(SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: propSym))
            if let extGetter = sema.symbols.extensionPropertyGetterAccessor(for: propSym) {
                currentComposerGetterSymbols.insert(extGetter)
            }
        }
        let currentComposerCalleeName = interner.intern("<get-currentComposer>")

        var injectedParamsByFunction: [SymbolID: (composer: SymbolID, changed: SymbolID)] = [:]
        var composableCalleeSymbols: Set<SymbolID> = []

        for symID in sema.composableFunctions {
            if let sym = sema.symbols.symbol(symID), sym.kind == .function || sym.kind == .constructor {
                composableCalleeSymbols.insert(symID)
            } else if SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(symID) {
                composableCalleeSymbols.insert(symID)
            }
        }

        for decl in module.arena.declarations {
            guard case let .function(fn) = decl,
                  sema.composableFunctions.contains(fn.symbol),
                  !fn.params.contains(where: { sema.symbols.symbol($0.symbol)?.name == composerName })
            else { continue }

            composableCalleeSymbols.insert(fn.symbol)
            let ownerFQName = sema.symbols.symbol(fn.symbol)?.fqName ?? [fn.name]
            let composerParamSym = sema.symbols.define(
                kind: .valueParameter,
                name: composerName,
                fqName: ownerFQName + [composerName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            let changedParamSym = sema.symbols.define(
                kind: .valueParameter,
                name: changedName,
                fqName: ownerFQName + [changedName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            sema.symbols.setParentSymbol(fn.symbol, for: composerParamSym)
            sema.symbols.setParentSymbol(fn.symbol, for: changedParamSym)

            if let existingSig = sema.symbols.functionSignature(for: fn.symbol) {
                let updatedSig = appendComposeSignatureParams(
                    existingSig,
                    composerSymbol: composerParamSym,
                    composerType: composerType,
                    changedSymbol: changedParamSym,
                    intType: intType
                )
                sema.symbols.setFunctionSignature(updatedSig, for: fn.symbol)
            }

            injectedParamsByFunction[fn.symbol] = (composerParamSym, changedParamSym)
        }

        guard !composableCalleeSymbols.isEmpty else {
            module.recordLowering(Self.name)
            return
        }

        let arena = module.arena
        arena.transformFunctions { function in
            let injected = injectedParamsByFunction[function.symbol]
            let newParams: [KIRParameter]
            if let injected {
                newParams = function.params + [
                    KIRParameter(symbol: injected.composer, type: composerType),
                    KIRParameter(symbol: injected.changed, type: intType),
                ]
            } else {
                newParams = function.params
            }

            let explicitComposer = function.params.first { param in
                param.type == composerType || param.type == composerSymNonNullType
            }
            let instructions = function.body.lazy.map { instruction -> LeanComposeLoweringPlanner.Instruction in
                let facts: LeanComposeLoweringPlanner.Instruction
                switch instruction {
                case .beginBlock:
                    facts = .beginBlock
                case let .call(symbol, callee, _, result, _, _, _, _):
                    facts = .direct(
                        composable: symbol.map(composableCalleeSymbols.contains) ?? false,
                        currentComposer: callee == currentComposerCalleeName
                            || (symbol.map(currentComposerGetterSymbols.contains) ?? false),
                        hasResult: result != nil
                    )
                case let .virtualCall(symbol, _, _, _, _, _, _, _):
                    facts = .virtual(composable: symbol.map(composableCalleeSymbols.contains) ?? false)
                default:
                    facts = .other
                }
                return facts
            }
            let plan = LeanComposeLoweringPlanner.plan(
                instructions: instructions,
                hasInjected: injected != nil,
                hasExplicit: explicitComposer != nil
            )
            guard plan != nil || injected != nil else { return function }

            let loweredBody: [KIRInstruction]
            let loweredLocations: [SourceRange?]
            if let plan {
                let composerValue: KIRExprKind
                let composerValueType: TypeID
                switch plan.composer {
                case .injected:
                    guard let injected else { preconditionFailure("Missing injected Compose parameter") }
                    composerValue = .symbolRef(injected.composer)
                    composerValueType = composerType
                case .explicit:
                    guard let explicitComposer else { preconditionFailure("Missing explicit Compose parameter") }
                    composerValue = .symbolRef(explicitComposer.symbol)
                    composerValueType = explicitComposer.type
                case .null:
                    composerValue = .null
                    composerValueType = composerType
                }
                (loweredBody, loweredLocations) = rewriteBody(
                    function,
                    plan: plan,
                    composerValue: composerValue,
                    composerType: composerValueType,
                    intType: intType,
                    arena: arena
                )
            } else {
                loweredBody = function.body
                loweredLocations = function.instructionLocations
            }

            return KIRFunction(
                symbol: function.symbol,
                name: function.name,
                params: newParams,
                returnType: function.returnType,
                body: loweredBody,
                isSuspend: function.isSuspend,
                isInline: function.isInline,
                isInlineOnly: function.isInlineOnly,
                isTailrec: function.isTailrec,
                sourceRange: function.sourceRange,
                instructionLocations: loweredLocations
            )
        }

        module.recordLowering(Self.name)
    }

    private func rewriteBody(
        _ function: KIRFunction,
        plan: LeanComposeLoweringPlanner.Plan,
        composerValue: KIRExprKind,
        composerType: TypeID,
        intType: TypeID,
        arena: KIRArena
    ) -> ([KIRInstruction], [SourceRange?]) {
        let composer = arena.appendExpr(composerValue, type: composerType)
        let changed = arena.appendExpr(.intLiteral(0), type: intType)
        let preamble: [KIRInstruction] = [
            .constValue(result: composer, value: composerValue),
            .constValue(result: changed, value: .intLiteral(0)),
        ]

        var body: [KIRInstruction] = []
        var locations: [SourceRange?] = []
        body.reserveCapacity(function.body.count + preamble.count)
        locations.reserveCapacity(function.body.count + preamble.count)
        let locationsByInstruction = function.instructionLocations
        for index in 0 ... function.body.count {
            if index == plan.preambleIndex {
                body.append(contentsOf: preamble)
                locations.append(contentsOf: repeatElement(function.sourceRange, count: preamble.count))
            }
            guard index < function.body.count else { break }

            let instruction = function.body[index]
            switch (plan.rewrites[index], instruction) {
            case (.keep, _):
                body.append(instruction)
            case (.drop, .call(_, _, _, nil, _, _, _, _)):
                continue
            case let (.copyComposer, .call(_, _, _, result?, _, _, _, _)):
                body.append(.copy(from: composer, to: result))
            case let (.appendArguments, .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType)):
                body.append(.call(
                    symbol: symbol,
                    callee: callee,
                    arguments: arguments + [composer, changed],
                    result: result,
                    canThrow: canThrow,
                    thrownResult: thrownResult,
                    isSuperCall: isSuperCall,
                    qualifiedSuperType: qualifiedSuperType
                ))
            case let (.appendArguments, .virtualCall(symbol, callee, receiver, arguments, result, canThrow, thrownResult, dispatch)):
                body.append(.virtualCall(
                    symbol: symbol,
                    callee: callee,
                    receiver: receiver,
                    arguments: arguments + [composer, changed],
                    result: result,
                    canThrow: canThrow,
                    thrownResult: thrownResult,
                    dispatch: dispatch
                ))
            default:
                preconditionFailure("Lean Compose lowering rewrite does not match the instruction")
            }
            locations.append(locationsByInstruction.indices.contains(index) ? locationsByInstruction[index] : nil)
        }
        return (body, locations)
    }

    private func appendComposeSignatureParams(
        _ signature: FunctionSignature,
        composerSymbol: SymbolID,
        composerType: TypeID,
        changedSymbol: SymbolID,
        intType: TypeID
    ) -> FunctionSignature {
        let originalCount = signature.parameterTypes.count
        var valueParams = signature.valueParameterSymbols
        while valueParams.count < originalCount {
            valueParams.append(composerSymbol)
        }
        valueParams.append(composerSymbol)
        valueParams.append(changedSymbol)

        var unsafeVariance = signature.valueParameterUnsafeVarianceTypeParameterSymbols
        if !unsafeVariance.isEmpty {
            while unsafeVariance.count < originalCount {
                unsafeVariance.append([])
            }
            unsafeVariance.append([])
            unsafeVariance.append([])
        }

        var hasDefaults = signature.valueParameterHasDefaultValues
        if !hasDefaults.isEmpty {
            while hasDefaults.count < originalCount {
                hasDefaults.append(false)
            }
            hasDefaults.append(false)
            hasDefaults.append(false)
        }

        var isVararg = signature.valueParameterIsVararg
        if !isVararg.isEmpty {
            while isVararg.count < originalCount {
                isVararg.append(false)
            }
            isVararg.append(false)
            isVararg.append(false)
        }

        var allowsNLR = signature.valueParameterAllowsNonLocalReturn
        if !allowsNLR.isEmpty {
            while allowsNLR.count < originalCount {
                allowsNLR.append(true)
            }
            allowsNLR.append(true)
            allowsNLR.append(true)
        }

        return FunctionSignature(
            receiverType: signature.receiverType,
            contextReceiverTypes: signature.contextReceiverTypes,
            contextParameterSymbols: signature.contextParameterSymbols,
            contextParameterTypes: signature.contextParameterTypes,
            parameterTypes: signature.parameterTypes + [composerType, intType],
            returnType: signature.returnType,
            isSuspend: signature.isSuspend,
            canThrow: signature.canThrow,
            valueParameterSymbols: valueParams,
            valueParameterUnsafeVarianceTypeParameterSymbols: unsafeVariance,
            valueParameterHasDefaultValues: hasDefaults,
            valueParameterIsVararg: isVararg,
            valueParameterAllowsNonLocalReturn: allowsNLR,
            hasExplicitInlineParameterMetadata: signature.hasExplicitInlineParameterMetadata,
            hasStableParameterNames: signature.hasStableParameterNames,
            typeParameterSymbols: signature.typeParameterSymbols,
            reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices,
            typeParameterUpperBounds: signature.typeParameterUpperBounds,
            typeParameterUpperBoundsList: signature.typeParameterUpperBoundsList,
            classTypeParameterCount: signature.classTypeParameterCount
        )
    }
}
