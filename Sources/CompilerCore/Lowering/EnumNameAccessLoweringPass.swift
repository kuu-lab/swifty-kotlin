import Foundation

/// Only caches the pure typed Lean parser result; owner/property/helper
/// lookup and the per-call rewrite plan still query live state.
final class EnumConstructorPropertyParseMemo {
    private struct Key: Hashable {
        let callee: InternedString
        let argumentCount: Int
        let symbolIsNil: Bool
    }

    private var outcomes: [Key: EnumConstructorPropertyParseOutcome] = [:]
    private let interner: StringInterner
    private let lock: NSLock?

    init(interner: StringInterner, synchronized: Bool) {
        self.interner = interner
        lock = synchronized ? NSLock() : nil
    }

    func parse(callee: InternedString, argumentCount: Int, symbolIsNil: Bool)
        -> EnumConstructorPropertyParseOutcome?
    {
        lock?.lock()
        defer { lock?.unlock() }
        let key = Key(callee: callee, argumentCount: argumentCount, symbolIsNil: symbolIsNil)
        if let cached = outcomes[key] { return cached }
        let name = interner.resolve(callee)
        let outcome = LeanParser.enumConstructorPropertyParse(
            callee: name, argumentCount: argumentCount, symbolIsNil: symbolIsNil
        )
        // An unresolved positive ID also resolves as empty and may become
        // valid later. Only nonempty, already-interned names are immutable.
        if let outcome, !name.isEmpty { outcomes[key] = outcome }
        return outcome
    }
}

final class EnumNameAccessLoweringPass: LoweringPass {
    static let name = "EnumNameAccessLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    func shouldRun(module: KIRModule, ctx: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        let nameCallee = ctx.interner.intern("name")
        let ordinalCallee = ctx.interner.intern("ordinal")
        let kkAnyMemberToStringCallee = ctx.interner.intern("kk_any_member_to_string")
        let helperPrefixes = [EnumPropertyHelperNames.getterPrefix, EnumPropertyHelperNames.setterPrefix]
        return module.usedCallees.contains(nameCallee)
            || module.usedCallees.contains(ordinalCallee)
            || module.usedCallees.contains(kkAnyMemberToStringCallee)
            || module.usedCallees.contains(ctx.interner.intern("__kk_any_member_to_string_throwing"))
            || module.usedCallees.contains(where: { callee in
                let name = ctx.interner.resolve(callee)
                return helperPrefixes.contains(where: { name.hasPrefix($0) })
            })
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }
        let nameCallee = ctx.interner.intern("name")
        let ordinalCallee = ctx.interner.intern("ordinal")
        let kkAnyMemberToStringCallee = ctx.interner.intern("kk_any_member_to_string")
        let stringType = sema.types.stringType
        let intType = sema.types.intType
        let parseMemo = EnumConstructorPropertyParseMemo(
            interner: ctx.interner, synchronized: module.arena.isParallelTransformActive
        )

        module.arena.transformFunctions { function in
            var newBody = KIRLoweringEmitContext()
            var producerIndex = ProducerIndex()
            for (index, instruction) in function.body.enumerated() {
                newBody.currentSourceRange = index < function.instructionLocations.count
                    ? function.instructionLocations[index]
                    : nil
                if let rewritten = rewriteEnumStringConversionCall(
                    instruction: instruction,
                    sema: sema,
                    arena: module.arena,
                    interner: ctx.interner,
                    precedingInstructions: newBody.instructions,
                    producerIndex: &producerIndex,
                    kkAnyMemberToStringCallee: kkAnyMemberToStringCallee
                ) {
                    newBody.append(contentsOf: rewritten)
                    continue
                }
                if let rewritten = rewriteEnumConstructorPropertyCall(
                    instruction: instruction,
                    sema: sema,
                    arena: module.arena,
                    interner: ctx.interner,
                    parseMemo: parseMemo
                ) {
                    newBody.append(contentsOf: rewritten)
                    continue
                }
                let selectedAccess: (SymbolID?, InternedString, KIRExprID, KIRExprID?)? = switch instruction {
                case let .call(symbol, callee, arguments, result, _, _, _, _):
                    if callee == nameCallee || callee == ordinalCallee, arguments.count == 1 {
                        (symbol, callee, arguments[0], result)
                    } else {
                        nil
                    }
                case let .virtualCall(symbol, callee, receiver, _, result, _, _, _):
                    if callee == nameCallee || callee == ordinalCallee {
                        (symbol, callee, receiver, result)
                    } else {
                        nil
                    }
                default:
                    nil
                }
                guard let (selectedSymbol, accessorCallee, receiver, result) = selectedAccess else {
                    newBody.append(instruction)
                    continue
                }
                // A selected source function is not a property accessor,
                // even when its name and enum receiver resemble one.
                if let selectedSymbol,
                   sema.symbols.symbol(selectedSymbol)?.kind == .function,
                   sema.symbols.isSourceBackedSymbol(selectedSymbol),
                   !sema.symbols.isSyntheticStubSymbol(selectedSymbol)
                {
                    newBody.append(instruction)
                    continue
                }
                let classSymbol: SymbolID? = {
                    if let argType = module.arena.exprType(receiver),
                       let (classType, sym) = resolveClassTypeSymbol(argType, sema: sema),
                       sym.kind == .enumClass
                    {
                        return classType.classSymbol
                    }
                    if let propSym = selectedSymbol,
                       let propInfo = sema.symbols.symbol(propSym),
                       propInfo.kind == .property || propInfo.kind == .field,
                       propInfo.name == accessorCallee,
                       let parent = sema.symbols.parentSymbol(for: propSym),
                       let parentInfo = sema.symbols.symbol(parent),
                       parentInfo.kind == .enumClass
                    {
                        return parent
                    }
                    return nil
                }()
                guard let classSymbol else {
                    newBody.append(instruction)
                    continue
                }
                if accessorCallee == ordinalCallee {
                    let targetResult = result ?? module.arena.appendTemporary(type: intType)
                    newBody.append(.call(
                        callee: ctx.interner.intern("kk_unbox_int"),
                        arguments: [receiver],
                        result: targetResult,
                        canThrow: false,
                        isSuperCall: false
                    ))
                    continue
                }
                if let classSym = sema.symbols.symbol(classSymbol) {
                    let helperName = NameMangler.enumOrdinalToNameHelperName(for: classSym, interner: ctx.interner)
                    let fqName = classSym.fqName + [helperName]
                    if let helperSymbol = sema.symbols.lookupAll(fqName: fqName).first(where: { id in
                        sema.symbols.symbol(id).map { $0.kind == .function } ?? false
                    }) {
                        let targetResult = result ?? module.arena.appendTemporary(type: stringType
                        )
                        newBody.append(.call(
                            symbol: helperSymbol,
                            callee: helperName,
                            arguments: [receiver],
                            result: targetResult,
                            canThrow: false,
                            isSuperCall: false
                        ))
                        continue
                    }
                }
                newBody.append(instruction)
            }
            var updated = function
            updated.replaceBody(newBody)
            return updated
        }
        module.recordLowering(Self.name)
    }

    private func rewriteEnumStringConversionCall(
        instruction: KIRInstruction,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        precedingInstructions: [KIRInstruction],
        producerIndex: inout ProducerIndex,
        kkAnyMemberToStringCallee: InternedString
    ) -> [KIRInstruction]? {
        guard case let .call(_, callee, arguments, result, _, thrownResult, _, _) = instruction,
              callee == kkAnyMemberToStringCallee
              || callee == interner.intern("__kk_any_member_to_string_throwing"),
              arguments.count == 1,
              let classSymbol = enumClassSymbol(
                  for: arguments[0],
                  sema: sema,
                  arena: arena,
                  instructions: precedingInstructions,
                  producerIndex: &producerIndex
              ),
              let classSym = sema.symbols.symbol(classSymbol),
              let target = enumStringConversionTarget(
                  for: classSym, symbols: sema.symbols, interner: interner, allowingOrdinalFallback: true
              )
        else {
            return nil
        }

        let conversion = KIRInstruction.call(
            symbol: target.symbol,
            callee: target.name,
            arguments: [arguments[0]],
            result: result,
            canThrow: false,
            isSuperCall: false
        )
        guard let thrownResult else { return [conversion] }
        return [.constValue(result: thrownResult, value: .null), conversion]
    }

    private func rewriteEnumConstructorPropertyCall(
        instruction: KIRInstruction,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        parseMemo: EnumConstructorPropertyParseMemo
    ) -> [KIRInstruction]? {
        guard case let .call(symbol, callee, arguments, result, _, _, _, _) = instruction else {
            return nil
        }
        guard let parseOutcome = parseMemo.parse(
            callee: callee,
            argumentCount: arguments.count,
            symbolIsNil: symbol == nil
        ) else {
            preconditionFailure("Lean enum constructor-property parser did not return a valid result")
        }
        guard case let .match(placeholder) = parseOutcome else {
            return nil
        }

        let classSymbol = SymbolID(rawValue: Int32(bitPattern: placeholder.classIDBits))
        let classSym = sema.symbols.symbol(classSymbol)
        let classIsEnum = classSym?.kind == .enumClass
        let propertyName = interner.intern(placeholder.propertyName)
        let helperName = interner.intern(placeholder.helperName)
        var propertyTypeAvailable = false
        var propertyType = sema.types.anyType
        var helperSymbol: SymbolID?

        if classIsEnum, let classSym {
            let propSymbol = sema.symbols.lookupAll(fqName: classSym.fqName + [propertyName])
                .first { id in
                    sema.symbols.symbol(id).map { $0.kind == .property } ?? false
                }
            if let propSymbol, let resolvedPropertyType = sema.symbols.propertyType(for: propSymbol) {
                propertyTypeAvailable = true
                propertyType = resolvedPropertyType
            }
            helperSymbol = sema.symbols.lookupAll(fqName: classSym.fqName + [helperName])
                .first { id in
                    sema.symbols.symbol(id).map { $0.kind == .function } ?? false
                }
        }

        // The placeholder callee embeds the caller-side class symbol rawValue,
        // which is re-assigned across .kklib boundaries. Lean parses that ID
        // only for the local lookup and emits the stable, ID-free helper name
        // scoped by the enum fqName. Missing owner/helper resolution is a
        // proven no-rewrite plan, so the original instruction is preserved.
        guard let plan = LeanParser.enumConstructorPropertyRewritePlan(
            access: placeholder.access,
            classIsEnum: classIsEnum,
            helperFound: helperSymbol != nil,
            resultExists: result != nil,
            propertyTypeAvailable: propertyTypeAvailable,
            propertyType: propertyType,
            anyType: sema.types.anyType,
            unitType: sema.types.unitType
        ) else {
            preconditionFailure("Lean enum constructor-property planner did not return a valid result")
        }
        guard plan.rewrite, let helperSymbol else { return nil }

        let targetResult: KIRExprID
        if plan.useExistingResult {
            guard let result else {
                preconditionFailure("Lean enum constructor-property planner selected a missing result")
            }
            targetResult = result
        } else {
            targetResult = arena.appendTemporary(
                type: TypeID(rawValue: Int32(bitPattern: plan.resultTypeBits))
            )
        }
        return [.call(
            symbol: helperSymbol,
            callee: helperName,
            arguments: arguments,
            result: targetResult,
            canThrow: false,
            isSuperCall: false
        )]
    }

    private func enumClassSymbol(
        for exprID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        instructions: [KIRInstruction],
        producerIndex: inout ProducerIndex
    ) -> SymbolID? {
        // If the value was produced by an anonymous runtime call (symbol == nil),
        // such as kk_array_get, it may already contain a name string rather than a
        // raw ordinal — skip the $enumOrdinalToName transform to avoid double-conversion.
        producerIndex.extend(with: instructions)
        let producer = producerIndex.latestProducer(of: exprID, in: instructions)
        if case let .call(symbol, _, _, _, _, _, _, _)? = producer, symbol == nil {
            return nil
        }
        if let argType = arena.exprType(exprID),
           let (classType, sym) = resolveClassTypeSymbol(argType, sema: sema),
           sym.kind == .enumClass
        {
            return classType.classSymbol
        }
        return enumClassSymbolFromProducer(
            producer, sema: sema, instructions: instructions, producerIndex: producerIndex
        )
    }

    // The rewritten prefix is append-only. Index it only on conversion demand,
    // and keep the last matching call or copy for each result (not other writes).
    private struct ProducerIndex {
        private var indexedCount = 0
        private var latestOffsets: [KIRExprID: Int] = [:]

        mutating func extend(with instructions: [KIRInstruction]) {
            for index in indexedCount..<instructions.count {
                switch instructions[index] {
                case let .call(_, _, _, result?, _, _, _, _):
                    latestOffsets[result] = index
                case let .copy(_, to):
                    latestOffsets[to] = index
                default:
                    break
                }
            }
            indexedCount = instructions.count
        }

        func latestProducer(of exprID: KIRExprID, in instructions: [KIRInstruction]) -> KIRInstruction? {
            latestOffsets[exprID].map { instructions[$0] }
        }
    }

    private func enumClassSymbolFromProducer(
        _ producer: KIRInstruction?,
        sema: SemaModule,
        instructions: [KIRInstruction],
        producerIndex: ProducerIndex
    ) -> SymbolID? {
        switch producer {
        case let .call(symbol, _, _, _, _, _, _, _)?:
            return symbol.flatMap { enumClassAncestor(of: $0, sema: sema) }
        case let .copy(from, _)?:
            return enumClassSymbolFromProducer(
                producerIndex.latestProducer(of: from, in: instructions),
                sema: sema, instructions: instructions, producerIndex: producerIndex
            )
        default:
            return nil
        }
    }

    private func enumClassAncestor(of symbol: SymbolID, sema: SemaModule) -> SymbolID? {
        // A declared return type is authoritative: a function nested in an enum
        // (e.g. a companion member `EnumClass.f(): Int`) does not produce an
        // enum ordinal just because an enum class is one of its ancestors.
        if let signature = sema.symbols.functionSignature(for: symbol) {
            guard let (classType, returnSym) = resolveClassTypeSymbol(signature.returnType, sema: sema),
                  returnSym.kind == .enumClass
            else {
                return nil
            }
            return classType.classSymbol
        }
        return sema.symbols.nearestEnumClassAncestor(of: symbol)
    }
}

func enumToStringOverrideHelper(
    for classSym: SemanticSymbol,
    symbols: SymbolTable,
    interner: StringInterner
) -> (symbol: SymbolID, name: InternedString)? {
    enumStringConversionTarget(for: classSym, symbols: symbols, interner: interner, allowingOrdinalFallback: false)
}

private func enumStringConversionTarget(
    for classSym: SemanticSymbol,
    symbols: SymbolTable,
    interner: StringInterner,
    allowingOrdinalFallback: Bool
) -> (symbol: SymbolID, name: InternedString)? {
    func lookupHelper(_ name: InternedString) -> (symbol: SymbolID, name: InternedString)? {
        symbols.lookupAll(fqName: classSym.fqName + [name]).first {
            symbols.symbol($0)?.kind == .function
        }.map { ($0, name) }
    }

    func dispatchHelper(for member: SemanticSymbol) -> (symbol: SymbolID, name: InternedString)? {
        lookupHelper(NameMangler.enumEntryDispatchHelperName(for: member, interner: interner))
    }

    let toStringName = interner.intern("toString")
    let directOverride = symbols.lookupAll(fqName: classSym.fqName + [toStringName]).lazy
        .compactMap { id -> SemanticSymbol? in
            guard let info = symbols.symbol(id),
                  info.kind == .function,
                  !info.flags.contains(.synthetic),
                  symbols.parentSymbol(for: id) == classSym.id
            else { return nil }
            return info
        }
        .first
    // EnumEntryBodyHeaders keys dispatch on the class member when it exists.
    let classDispatch = directOverride.flatMap { dispatchHelper(for: $0) }
    let baseDispatch = symbols.lookup(
        fqName: [interner.intern("kotlin"), interner.intern("Enum"), toStringName]
    ).flatMap { symbols.symbol($0) }.flatMap { dispatchHelper(for: $0) }
    let ordinalFallback = allowingOrdinalFallback
        ? lookupHelper(NameMangler.enumOrdinalToNameHelperName(for: classSym, interner: interner))
        : nil

    switch LeanParser.enumStringConversionTarget(
        hasClassDispatch: classDispatch != nil,
        hasDirectOverride: directOverride != nil,
        hasBaseDispatch: baseDispatch != nil,
        hasOrdinalFallback: ordinalFallback != nil
    ) {
    case .classDispatch: return classDispatch
    case .directOverride: return directOverride.map { ($0.id, toStringName) }
    case .baseDispatch: return baseDispatch
    case .ordinalFallback: return ordinalFallback
    case .unchanged: return nil
    }
}
