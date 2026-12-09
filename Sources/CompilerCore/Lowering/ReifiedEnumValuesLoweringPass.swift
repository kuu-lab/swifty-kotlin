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
        let enumTypesByToken = Dictionary(uniqueKeysWithValues: sema.symbols.allSymbols().compactMap { symbol -> (Int64, TypeID)? in
            guard symbol.kind == .enumClass else { return nil }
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
                        callee: ctx.interner.intern("kk_enum_values_for_token"),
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
                        classType: classType, nominalSymbol: nominalSymbol, boundType: arrayType, runtimeCalleeName: "kk_enum_make_values_array",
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
