
final class DataEnumSealedSynthesisPass: LoweringPass {
    static let name = "DataEnumSealedSynthesis"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    typealias EnumGlobalInventory = (symbols: Set<SymbolID>, scannedDeclarationCount: Int)

    func run(module: KIRModule, ctx: KIRContext) throws {
        module.arena.transformFunctions { function in
            var updated = function
            if updated.body.isEmpty {
                updated.replaceBody([.nop, .returnUnit], locations: [nil, nil])
            }
            return updated
        }

        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }

        rewriteExpectEnumEntryReferences(module: module, sema: sema)

        appendEnumNominalsForReferencedNameHelpers(module: module, sema: sema, interner: ctx.interner)

        appendReferencedBundledEnumNominalsIfNeeded(
            module: module,
            sema: sema,
            interner: ctx.interner
        )

        let intType = sema.types.make(.primitive(.int, .nonNull))
        var existingFunctionSymbols: Set<SymbolID> = []
        var nominalSymbols: [SymbolID] = []
        for decl in module.arena.declarations {
            switch decl {
            case let .function(function):
                existingFunctionSymbols.insert(function.symbol)
            case let .nominalType(nominal):
                nominalSymbols.append(nominal.symbol)
            default:
                break
            }
        }

        var enumStaticInitCallees: [(name: InternedString, symbol: SymbolID, owner: SymbolID)] = []
        var enumGlobalInventory: EnumGlobalInventory = ([], 0)

        for nominalSymbolID in nominalSymbols {
            guard let nominalSymbol = sema.symbols.symbol(nominalSymbolID) else {
                continue
            }
            // Expect enums describe the common API; only the actual enum owns
            // runtime helpers. Synthesizing both creates ambiguous bare-name
            // calls from enum boxing and reflection invoke wrappers.
            if nominalSymbol.kind == .enumClass,
               !nominalSymbol.flags.contains(.expectDeclaration)
            {
                if let initializer = synthesizeEnumHelpers(
                    nominalSymbol: nominalSymbol, intType: intType,
                    module: module, sema: sema,
                    existingFunctionSymbols: existingFunctionSymbols,
                    globalInventory: &enumGlobalInventory, ctx: ctx
                ) {
                    enumStaticInitCallees.append((initializer.name, initializer.symbol, nominalSymbolID))
                }
            }
            if nominalSymbol.flags.contains(.sealedType) {
                synthesizeSealedHelper(
                    nominalSymbol: nominalSymbol, intType: intType,
                    module: module, sema: sema,
                    existingFunctionSymbols: existingFunctionSymbols, ctx: ctx
                )
            }
            if nominalSymbol.flags.contains(.valueType) {
                let toStringName = ctx.interner.intern("toString")
                let syntheticToString = syntheticMember(toStringName, of: nominalSymbol, sema: sema)
                appendSyntheticDataClassToStringIfNeeded(
                    name: toStringName, owner: nominalSymbol,
                    properties: dataClassPropertySymbols(owner: nominalSymbol, symbols: sema.symbols),
                    existingSymbol: syntheticToString, module: module, sema: sema,
                    existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
                )
                // A value class implementing an interface stays boxed as a
                // nominal object for polymorphic dispatch. Boxed instances
                // need the structural equals/hashCode data classes get, or
                // == falls back to reference equality and hashCode to identity.
                if sema.symbols.valueClassImplementsInterface(nominalSymbol.id) {
                    let equalsName = ctx.interner.intern("equals")
                    let syntheticEquals = syntheticMember(equalsName, of: nominalSymbol, sema: sema)
                    appendSyntheticDataClassEqualsIfNeeded(
                        owner: nominalSymbol,
                        properties: dataClassPropertySymbols(owner: nominalSymbol, symbols: sema.symbols),
                        existingSymbol: syntheticEquals, module: module, sema: sema,
                        existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
                    )
                    let hashCodeName = ctx.interner.intern("hashCode")
                    let syntheticHashCode = syntheticMember(hashCodeName, of: nominalSymbol, sema: sema)
                    appendSyntheticDataClassHashCodeIfNeeded(
                        owner: nominalSymbol, existingSymbol: syntheticHashCode,
                        module: module, sema: sema,
                        existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
                    )
                }
            }
            if nominalSymbol.kind == .annotationClass {
                synthesizeAnnotationHelpers(
                    nominalSymbol: nominalSymbol, module: module, sema: sema,
                    existingFunctionSymbols: existingFunctionSymbols, ctx: ctx
                )
            }
            if nominalSymbol.flags.contains(.dataType) {
                synthesizeDataHelpers(
                    nominalSymbol: nominalSymbol,
                    module: module, sema: sema,
                    existingFunctionSymbols: existingFunctionSymbols, ctx: ctx
                )
            }
        }

        // Enum ordinal slots and renderers must be initialized before use.
        // Consumers initialize exported enums through their nominal metadata;
        // hidden enums instead need the library's exported initializer, even
        // when there are no stored top-level properties to create one. Hidden
        // (non-public) singleton objects are not in the metadata either, so
        // their eager handle allocation is routed through the same entry point.
        let mainName = ctx.interner.intern("main")
        let unitType = sema.types.unitType
        let libraryInitName = ctx.interner.intern("__kk_library_top_level_init_\(ctx.options.moduleName)")
        let libraryCallees: [(name: InternedString, symbol: SymbolID, owner: SymbolID)]
        if ctx.options.emit == .library, !ctx.options.stdlibOnly {
            let isHiddenLibraryOwner: (SymbolID) -> Bool = { ownerID in
                var owner: SymbolID? = ownerID
                while let current = owner, let symbol = sema.symbols.symbol(current) {
                    switch symbol.kind {
                    case .class, .interface, .object, .enumClass, .annotationClass:
                        if symbol.visibility != .public && symbol.visibility != .protected { return true }
                    default:
                        break
                    }
                    owner = sema.symbols.parentSymbolIfKnown(for: current)
                }
                return false
            }
            let objectInitPrefix = "__object_init_"
            let hiddenObjectInitCallees: [(name: InternedString, symbol: SymbolID, owner: SymbolID)] =
                module.arena.declarations.compactMap { declaration in
                    guard case let .function(function) = declaration else { return nil }
                    let functionName = ctx.interner.resolve(function.name)
                    guard functionName.hasPrefix(objectInitPrefix),
                          let rawOwner = Int32(functionName.dropFirst(objectInitPrefix.count))
                    else { return nil }
                    let owner = SymbolID(rawValue: rawOwner)
                    guard sema.symbols.symbol(owner)?.kind == .object, isHiddenLibraryOwner(owner) else {
                        return nil
                    }
                    return (function.name, function.symbol, owner)
                }
            libraryCallees = hiddenObjectInitCallees
                + enumStaticInitCallees.filter { isHiddenLibraryOwner($0.owner) }
        } else {
            libraryCallees = []
        }
        if !enumStaticInitCallees.isEmpty || !libraryCallees.isEmpty {
            if !libraryCallees.isEmpty,
               !module.arena.declarations.contains(where: { declaration in
                   if case let .function(function) = declaration { return function.name == libraryInitName }
                   return false
               }) {
                let symbol = sema.symbols.define(
                    kind: .function, name: libraryInitName, fqName: [libraryInitName],
                    declSite: nil, visibility: .private, flags: [.synthetic, .static]
                )
                sema.symbols.setFunctionSignature(FunctionSignature(
                    parameterTypes: [], returnType: unitType, isSuspend: false
                ), for: symbol)
                _ = module.arena.appendDecl(.function(KIRFunction(
                    symbol: symbol, name: libraryInitName, params: [], returnType: unitType,
                    body: [.beginBlock, .returnUnit, .endBlock], isSuspend: false, isInline: false
                )))
            }
            module.arena.transformFunctions { function in
                let callees = function.name == mainName ? enumStaticInitCallees
                    : function.name == libraryInitName ? libraryCallees : []
                guard !callees.isEmpty else {
                    return function
                }
                var initInstructions: [KIRInstruction] = []
                for callee in callees {
                    let result = module.arena.appendTemporary(type: unitType)
                    initInstructions.append(.call(symbol: callee.symbol, callee: callee.name, arguments: [], result: result, canThrow: false))
                }
                var updated = function
                let initLocations = Array(repeating: SourceRange?.none, count: initInstructions.count)
                if let first = updated.body.first, case .beginBlock = first {
                    updated.replaceBody(
                        [first] + initInstructions + updated.body.dropFirst(),
                        locations: Array(updated.instructionLocations.prefix(1))
                            + initLocations
                            + updated.instructionLocations.dropFirst()
                    )
                } else {
                    updated.replaceBody(
                        initInstructions + updated.body,
                        locations: initLocations + updated.instructionLocations
                    )
                }
                return updated
            }
        }

        rewriteSyntheticEnumEntryRefs(module: module, sema: sema)

        module.recordLowering(Self.name)
    }

    private func appendEnumNominalsForReferencedNameHelpers(
        module: KIRModule,
        sema: SemaModule,
        interner: StringInterner
    ) {
        var referencedCallees: Set<InternedString> = []
        var definedFunctions: Set<InternedString> = []
        var declaredNominals: Set<SymbolID> = []
        for declaration in module.arena.declarations {
            switch declaration {
            case let .function(function):
                definedFunctions.insert(function.name)
                for case let .call(_, callee, _, _, _, _, _, _) in function.body {
                    referencedCallees.insert(callee)
                }
            case let .nominalType(nominal):
                declaredNominals.insert(nominal.symbol)
            default:
                break
            }
        }
        // Already defined names need no nominal, and repeated direct calls
        // need only one prefix check per unresolved callee ID.
        referencedCallees.subtract(definedFunctions)
        let referencedHelpers = referencedCallees.filter {
            interner.resolve($0).hasPrefix("$enumOrdinalToName$")
        }
        guard !referencedHelpers.isEmpty else { return }

        for symbol in sema.symbols.symbolRecords(ofKind: .enumClass) {
            guard !declaredNominals.contains(symbol.id),
                  !symbol.flags.contains(.expectDeclaration),
                  sema.symbols.isSourceBackedSymbol(symbol.id)
            else { continue }
            let helperName = NameMangler.enumOrdinalToNameHelperName(for: symbol, interner: interner)
            guard referencedHelpers.contains(helperName) else { continue }
            let hasExternalHelper = sema.symbols.lookupAll(fqName: symbol.fqName + [helperName]).contains {
                sema.symbols.externalLinkNameIfKnown(for: $0) != nil
            }
            guard !hasExternalHelper else { continue }
            _ = module.arena.appendDecl(.nominalType(KIRNominalType(symbol: symbol.id)))
        }
    }

    /// Boxing can be introduced by ABI lowering after the ordinary enum
    /// synthesis pass. Materialize only the requested source name helpers,
    /// not the unused enum's full nominal/member/initializer inventory.
    /// The caller ABI-lowers the newly appended functions.
    func appendLateEnumOrdinalNameHelpers(
        module: KIRModule, sema: SemaModule, interner: StringInterner
    ) -> [KIRFunction] {
        let arena = module.arena
        let owners = arena.enumOrdinalNameHelperDemands.sorted { $0.rawValue < $1.rawValue }
        guard !owners.isEmpty else { return [] }
        let start = arena.declarations.count
        var existingFunctionSymbols: Set<SymbolID>?

        // Accept only the exact existing compiler-generated helper declaration.
        // SymbolTable.define can otherwise create a second function at the same
        // FQName instead of supplying the original call's missing body.
        func helperState(
            owner: SemanticSymbol, name: InternedString, parameters: [TypeID]
        ) -> (symbol: SymbolID?, complete: Bool)? {
            let rows = sema.symbols.lookupAll(fqName: owner.fqName + [name]).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            if rows.isEmpty { return (nil, false) }
            guard rows.count == 1, let info = sema.symbols.symbol(rows[0]),
                  info.flags.contains([.synthetic, .static]),
                  !info.flags.contains(.importedLibrary),
                  sema.symbols.parentSymbolIfKnown(for: info.id) == owner.id,
                  let signature = sema.symbols.functionSignature(for: info.id),
                  signature.receiverType == nil, signature.parameterTypes == parameters,
                  signature.returnType == sema.types.stringType, !signature.isSuspend,
                  signature.typeParameterSymbols.isEmpty,
                  signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty
            else { return nil }
            return (info.id, arena.function(for: info.id) != nil
                    || sema.symbols.externalLinkNameIfKnown(for: info.id) != nil)
        }

        for ownerID in owners {
            guard let owner = sema.symbols.symbol(ownerID),
                  owner.kind == .enumClass, owner.declSite != nil,
                  owner.flags.intersection([.synthetic, .importedLibrary, .expectDeclaration]).isEmpty
            else { continue }
            let name = NameMangler.enumOrdinalToNameHelperName(for: owner, interner: interner)
            guard let ordinal = helperState(owner: owner, name: name, parameters: [sema.types.intType]),
                  !ordinal.complete
            else { continue }
            let entries = enumEntrySymbols(owner: owner, symbols: sema.symbols)
            let entryStates = entries.compactMap { entry -> (SemanticSymbol, InternedString, SymbolID?, Bool)? in
                let entryName = NameMangler.enumEntryNameHelperName(for: entry, interner: interner)
                guard let state = helperState(owner: owner, name: entryName, parameters: []) else { return nil }
                return (entry, entryName, state.symbol, state.complete)
            }
            guard entryStates.count == entries.count else { continue }

            let existing = existingFunctionSymbols ?? Set(arena.declarations.compactMap {
                guard case let .function(function) = $0 else { return nil }
                return function.symbol
            })
            existingFunctionSymbols = existing
            for (entry, entryName, symbol, complete) in entryStates where !complete {
                appendSyntheticConstantFunctionIfNeeded(
                    name: entryName, owner: owner, value: .stringLiteral(entry.name),
                    returnType: sema.types.stringType, module: module, sema: sema,
                    existingFunctionSymbols: existing, reuseSymbol: symbol
                )
            }
            appendSyntheticEnumOrdinalToNameIfNeeded(
                owner: owner, entries: entries, module: module, sema: sema,
                existingFunctionSymbols: existing, interner: interner,
                reuseSymbol: ordinal.symbol
            )
        }
        return arena.declarations.dropFirst(start).compactMap {
            guard case let .function(function) = $0 else { return nil }
            return function
        }
    }

    private struct BundledEnumSpec {
        let pathSegments: [String]
        let requiresSourceBacked: Bool
        let ownMemberNames: [String]
        let companionMemberNames: [String]
        let checksExprTypes: Bool

        init(
            pathSegments: [String],
            requiresSourceBacked: Bool = true,
            ownMemberNames: [String] = ["values"],
            companionMemberNames: [String] = ["entries", "valueOf"],
            checksExprTypes: Bool = true
        ) {
            self.pathSegments = pathSegments
            self.requiresSourceBacked = requiresSourceBacked
            self.ownMemberNames = ownMemberNames
            self.companionMemberNames = companionMemberNames
            self.checksExprTypes = checksExprTypes
        }
    }

    private struct BundledEnumProbe {
        let classSymbol: SymbolID
        let memberSymbols: Set<SymbolID>
        let checksExprTypes: Bool
    }

    private func appendReferencedBundledEnumNominalsIfNeeded(
        module: KIRModule,
        sema: SemaModule,
        interner: StringInterner
    ) {
        let specs: [BundledEnumSpec] = [
            BundledEnumSpec(pathSegments: ["kotlinx", "serialization", "EncodeDefault", "Mode"]),
            BundledEnumSpec(pathSegments: ["kotlin", "coroutines", "intrinsics", "CoroutineSingletons"]),
            BundledEnumSpec(
                pathSegments: ["kotlin", "native", "MemoryModel"],
                requiresSourceBacked: false,
                ownMemberNames: ["entries", "valueOf", "values"],
                companionMemberNames: [],
                checksExprTypes: false
            ),
            BundledEnumSpec(pathSegments: ["kotlin", "native", "OsFamily"]),
            BundledEnumSpec(pathSegments: ["kotlin", "reflect", "KVariance"]),
            BundledEnumSpec(pathSegments: ["kotlin", "reflect", "KParameter", "Kind"]),
            BundledEnumSpec(pathSegments: ["kotlin", "text", "CharCategory"]),
            BundledEnumSpec(pathSegments: ["kotlin", "text", "CharDirectionality"]),
            BundledEnumSpec(pathSegments: ["kotlin", "native", "CpuArchitecture"]),
        ]

        var probes: [BundledEnumProbe] = []
        for spec in specs {
            let enumFQName = spec.pathSegments.map { interner.intern($0) }
            guard let classSymbol = sema.symbols.lookup(fqName: enumFQName),
                  let classInfo = sema.symbols.symbol(classSymbol),
                  classInfo.kind == .enumClass,
                  !spec.requiresSourceBacked || sema.symbols.isSourceBackedSymbol(classSymbol)
            else {
                continue
            }

            var memberSymbols = Set(spec.ownMemberNames.flatMap { name in
                sema.symbols.lookupAll(fqName: enumFQName + [interner.intern(name)])
            })
            if let generated = sema.symbols.generatedEnumStaticFunction(
                for: classSymbol, named: interner.intern("valueOf"), types: sema.types, interner: interner
            ) {
                memberSymbols.insert(generated)
            }
            if let companionSymbol = sema.symbols.companionObjectSymbolIfKnown(for: classSymbol),
               let companion = sema.symbols.symbol(companionSymbol)
            {
                memberSymbols.formUnion(spec.companionMemberNames.flatMap { name in
                    sema.symbols.lookupAll(fqName: companion.fqName + [interner.intern(name)])
                })
            }
            guard !memberSymbols.isEmpty else {
                continue
            }
            probes.append(BundledEnumProbe(
                classSymbol: classSymbol,
                memberSymbols: memberSymbols,
                checksExprTypes: spec.checksExprTypes
            ))
        }
        guard !probes.isEmpty else {
            return
        }

        let declaredNominalSymbols = Set(module.arena.declarations.compactMap { declaration -> SymbolID? in
            guard case let .nominalType(nominal) = declaration else {
                return nil
            }
            return nominal.symbol
        })
        // Keep probe discovery above: it may resolve generated members.
        // Only still-missing declarations can consume the reference scans.
        probes.removeAll { declaredNominalSymbols.contains($0.classSymbol) }
        guard !probes.isEmpty else { return }

        var memberToProbes: [SymbolID: [Int]] = [:]
        for (index, probe) in probes.enumerated() {
            for member in probe.memberSymbols {
                memberToProbes[member, default: []].append(index)
            }
        }
        var classToProbes: [SymbolID: [Int]] = [:]
        for (index, probe) in probes.enumerated() where probe.checksExprTypes {
            classToProbes[probe.classSymbol, default: []].append(index)
        }

        var isReferenced = [Bool](repeating: false, count: probes.count)
        for symbol in sema.bindings.identifierSymbols.values {
            for index in memberToProbes[symbol] ?? [] {
                isReferenced[index] = true
            }
        }
        for binding in sema.bindings.callBindings.values {
            for index in memberToProbes[binding.chosenCallee] ?? [] {
                isReferenced[index] = true
            }
        }
        if !classToProbes.isEmpty {
            for type in sema.bindings.exprTypes.values {
                guard case let .classType(classType) = sema.types.kind(of: type) else {
                    continue
                }
                for index in classToProbes[classType.classSymbol] ?? [] {
                    isReferenced[index] = true
                }
            }
        }

        for (index, probe) in probes.enumerated() where isReferenced[index] {
            _ = module.arena.appendDecl(.nominalType(KIRNominalType(symbol: probe.classSymbol)))
        }
    }

    private func rewriteSyntheticEnumEntryRefs(
        module: KIRModule,
        sema: SemaModule
    ) {
        // Use `isSourceBackedSymbol` rather than the `synthetic` flag so that
        // real source-backed enum entries (including those imported from a
        // precompiled .kklib) keep their global-object symbolRef; only
        // compiler-synthesised enum entries (e.g. RegexOption.DOT_MATCHES_ALL)
        // are inlined as raw ordinals.
        var syntheticEntriesByParent: [[InternedString]: [SymbolID]] = [:]
        for symbolID in referencedEntrySymbols(in: module) {
            guard let sym = sema.symbols.symbol(symbolID),
                  sym.kind == .field,
                  !sema.symbols.isSourceBackedSymbol(sym.id),
                  sym.fqName.count >= 2
            else {
                continue
            }
            syntheticEntriesByParent[Array(sym.fqName.dropLast()), default: []].append(sym.id)
        }

        var syntheticEntryOrdinal: [SymbolID: Int] = [:]
        for (parentFQ, entryIDs) in syntheticEntriesByParent {
            guard let parentSymbol = sema.symbols.lookup(fqName: parentFQ),
                  let parentInfo = sema.symbols.symbol(parentSymbol),
                  parentInfo.kind == .enumClass,
                  !sema.symbols.isSourceBackedSymbol(parentSymbol)
            else {
                continue
            }
            let siblings = sema.symbols.declaredChildren(of: parentSymbol)
                .filter { id in
                    guard let s = sema.symbols.symbol(id) else { return false }
                    return s.kind == .field
                }
                .sorted(by: { $0.rawValue < $1.rawValue })
            let entrySet = Set(entryIDs)
            for (ordinal, sibling) in siblings.enumerated() where entrySet.contains(sibling) {
                syntheticEntryOrdinal[sibling] = ordinal
            }
        }
        guard !syntheticEntryOrdinal.isEmpty else { return }

        module.arena.transformFunctions { function in
            var newBody = function.body
            var changed = false
            for (index, instruction) in function.body.enumerated() {
                guard case let .constValue(result, .symbolRef(sym)) = instruction,
                      let ordinal = syntheticEntryOrdinal[sym]
                else { continue }
                changed = true
                newBody[index] = .constValue(result: result, value: .intLiteral(Int64(ordinal)))
            }
            if changed {
                var updated = function
                updated.replaceBody(newBody, locations: function.instructionLocations)
                return updated
            }
            return function
        }
    }

    private func synthesizeEnumHelpers(
        nominalSymbol: SemanticSymbol,
        intType: TypeID,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        globalInventory: inout EnumGlobalInventory,
        ctx: KIRContext
    ) -> (name: InternedString, symbol: SymbolID)? {
        let entries = enumEntrySymbols(owner: nominalSymbol, symbols: sema.symbols)
        let helperName = ctx.interner.intern("\(ctx.interner.resolve(nominalSymbol.name))$enumValuesCount")
        appendSyntheticConstantFunctionIfNeeded(
            name: helperName, owner: nominalSymbol, value: .intLiteral(Int64(entries.count)),
            returnType: intType, module: module, sema: sema,
            existingFunctionSymbols: existingFunctionSymbols
        )
        let stringType = sema.types.stringType
        for (ordinal, entry) in entries.enumerated() {
            appendSyntheticConstantFunctionIfNeeded(
                name: NameMangler.enumEntryOrdinalHelperName(for: entry, interner: ctx.interner),
                owner: nominalSymbol, value: .intLiteral(Int64(ordinal)),
                returnType: intType, module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols
            )
            appendSyntheticConstantFunctionIfNeeded(
                name: NameMangler.enumEntryNameHelperName(for: entry, interner: ctx.interner),
                owner: nominalSymbol, value: .stringLiteral(entry.name),
                returnType: stringType, module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols
            )
        }
        appendSyntheticEnumValuesIfNeeded(
            name: ctx.interner.intern("values"), owner: nominalSymbol,
            entries: entries,
            module: module, sema: sema, existingFunctionSymbols: existingFunctionSymbols,
            interner: ctx.interner
        )
        appendSyntheticEnumOrdinalToNameIfNeeded(
            owner: nominalSymbol,
            entries: entries,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            interner: ctx.interner
        )
        appendSyntheticEnumEntryDispatchesIfNeeded(
            owner: nominalSymbol,
            entries: entries,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            interner: ctx.interner
        )
        let entriesOwner: SemanticSymbol = if let companionSymbol = sema.symbols.companionObjectSymbolIfKnown(for: nominalSymbol.id),
                                              let companionSym = sema.symbols.symbol(companionSymbol)
        {
            companionSym
        } else {
            nominalSymbol
        }
        appendSyntheticEnumEntriesGetterIfNeeded(
            owner: entriesOwner,
            enumSymbol: nominalSymbol,
            entries: entries,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            interner: ctx.interner
        )
        appendSyntheticEnumValueOfIfNeeded(
            name: ctx.interner.intern("valueOf"),
            owner: nominalSymbol,
            enumName: nominalSymbol.fqName.map(ctx.interner.resolve).joined(separator: "."),
            enumType: sema.types.make(.classType(ClassType(
                classSymbol: nominalSymbol.id,
                args: [],
                nullability: .nonNull
            ))),
            entries: entries,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            interner: ctx.interner
        )
        return appendSyntheticEnumStaticInitIfNeeded(
            owner: nominalSymbol,
            entries: entries,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            globalInventory: &globalInventory,
            interner: ctx.interner
        )
    }

    private func synthesizeSealedHelper(
        nominalSymbol: SemanticSymbol,
        intType: TypeID,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        ctx: KIRContext
    ) {
        let subtypeCount = Int64(sema.symbols.directSubtypes(of: nominalSymbol.id).count)
        let helperName = ctx.interner.intern("\(ctx.interner.resolve(nominalSymbol.name))$sealedSubtypeCount")
        appendSyntheticConstantFunctionIfNeeded(
            name: helperName, owner: nominalSymbol, value: .intLiteral(subtypeCount),
            returnType: intType, module: module, sema: sema,
            existingFunctionSymbols: existingFunctionSymbols
        )
    }

    private func syntheticMember(_ name: InternedString, of owner: SemanticSymbol, sema: SemaModule) -> SymbolID? {
        sema.symbols.lookupAll(fqName: owner.fqName + [name]).first {
            sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
        }
    }

    private func synthesizeDataHelpers(
        nominalSymbol: SemanticSymbol,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        ctx: KIRContext
    ) {
        let copyName = ctx.interner.intern("copy")
        let existingCopySymbol = syntheticMember(copyName, of: nominalSymbol, sema: sema)
        appendSyntheticDataCopyIfNeeded(
            name: copyName,
            owner: nominalSymbol, module: module, sema: sema,
            existingSymbol: existingCopySymbol,
            existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner,
            diagnostics: ctx.diagnostics,
            cache: ctx.nominalDispatchCache
        )
        let hashCodeName = ctx.interner.intern("hashCode")
        let existingHashCodeSymbol = syntheticMember(hashCodeName, of: nominalSymbol, sema: sema)
        if nominalSymbol.kind == .object {
            appendSyntheticDataObjectHashCodeIfNeeded(
                owner: nominalSymbol, objectName: nominalSymbol.name,
                existingSymbol: existingHashCodeSymbol,
                module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
        } else if nominalSymbol.kind == .class {
            appendSyntheticDataClassHashCodeIfNeeded(
                owner: nominalSymbol, existingSymbol: existingHashCodeSymbol,
                module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
        }
        synthesizeDataClassComponentN(
            nominalSymbol: nominalSymbol,
            module: module,
            sema: sema,
            existingFunctionSymbols: existingFunctionSymbols,
            ctx: ctx
        )
        let toStringName = ctx.interner.intern("toString")
        let existingToStringSymbol = syntheticMember(toStringName, of: nominalSymbol, sema: sema)
        let equalsName = ctx.interner.intern("equals")
        let existingEqualsSymbol = syntheticMember(equalsName, of: nominalSymbol, sema: sema)

        if nominalSymbol.kind == .object {
            appendSyntheticDataObjectToStringIfNeeded(
                name: toStringName, owner: nominalSymbol, objectName: nominalSymbol.name,
                existingSymbol: existingToStringSymbol, module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
            appendSyntheticDataObjectEqualsIfNeeded(
                owner: nominalSymbol, existingSymbol: existingEqualsSymbol,
                module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
        } else if nominalSymbol.kind == .class {
            let properties = dataClassPropertySymbols(owner: nominalSymbol, symbols: sema.symbols)
            appendSyntheticDataClassToStringIfNeeded(
                name: toStringName, owner: nominalSymbol, properties: properties,
                existingSymbol: existingToStringSymbol, module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
            appendSyntheticDataClassEqualsIfNeeded(
                owner: nominalSymbol, properties: properties,
                existingSymbol: existingEqualsSymbol, module: module, sema: sema,
                existingFunctionSymbols: existingFunctionSymbols, interner: ctx.interner
            )
        }
    }

    func dataClassPropertySymbols(owner: SemanticSymbol, symbols: SymbolTable) -> [SemanticSymbol] {
        let primaryConstructorParamNames: [InternedString] = primaryConstructorSymbol(owner: owner, symbols: symbols)
            .flatMap { constructor in
                symbols.functionSignature(for: constructor.id)?.valueParameterSymbols.compactMap { paramSymbol in
                    symbols.symbol(paramSymbol)?.name
                }
            } ?? []
        guard !primaryConstructorParamNames.isEmpty else {
            return []
        }

        let childProperties = symbols.children(of: owner.id).compactMap { childID -> SemanticSymbol? in
            guard let symbol = symbols.symbol(childID),
                  symbol.kind == .property, !symbol.flags.contains(.synthetic)
            else { return nil }
            return symbol
        }
        let propertiesByName = firstStoredPropertiesByName(childProperties, symbols: symbols)
        return primaryConstructorParamNames.compactMap { propertiesByName[$0] }
    }

    func primaryConstructorSymbol(owner: SemanticSymbol, symbols: SymbolTable) -> SemanticSymbol? {
        var earliest: SemanticSymbol?
        for childID in symbols.children(of: owner.id) {
            guard let candidate = symbols.symbol(childID), candidate.kind == .constructor else { continue }
            if let current = earliest {
                let candidateOffset = candidate.declSite?.start.offset ?? Int.max
                let currentOffset = current.declSite?.start.offset ?? Int.max
                if candidateOffset < currentOffset
                    || (candidateOffset == currentOffset && candidate.id.rawValue < current.id.rawValue)
                {
                    earliest = candidate
                }
            } else {
                earliest = candidate
            }
        }
        return earliest
    }

    private func firstStoredPropertiesByName(
        _ properties: [SemanticSymbol], symbols: SymbolTable
    ) -> [InternedString: SemanticSymbol] {
        var result: [InternedString: SemanticSymbol] = [:]
        for property in properties where !symbols.hasExtensionPropertyReceiver(property.id) {
            result.merge(CollectionOfOne((property.name, property))) { first, _ in first }
        }
        return result
    }

    private func synthesizeDataClassComponentN(
        nominalSymbol: SemanticSymbol,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        ctx: KIRContext
    ) {
        let interner = ctx.interner

        let componentSymbols = syntheticDataClassComponentSymbols(
            owner: nominalSymbol,
            sema: sema,
            interner: interner
        )

        guard !componentSymbols.isEmpty else { return }

        let propertySymbols = primaryConstructorPropertySymbols(
            owner: nominalSymbol,
            sema: sema
        )

        let layout = sema.symbols.nominalLayout(for: nominalSymbol.id)

        for (componentIndex, functionSymbol, signature) in componentSymbols {
            guard !existingFunctionSymbols.contains(functionSymbol) else { continue }

            let componentName = interner.intern("component\(componentIndex)")
            let returnType = signature.returnType
            let fqName = nominalSymbol.fqName + [componentName]
            let receiverType = signature.receiverType ?? sema.types.make(.classType(ClassType(
                classSymbol: nominalSymbol.id,
                args: [],
                nullability: .nonNull
            )))

            let selfParamName = interner.intern("$self")
            let selfParamSymbol = sema.symbols.define(
                kind: .valueParameter,
                name: selfParamName,
                fqName: fqName + [selfParamName],
                declSite: nominalSymbol.declSite,
                visibility: .private,
                flags: [.synthetic]
            )
            let selfParam = KIRParameter(symbol: selfParamSymbol, type: receiverType)

            let selfRef = module.arena.appendExpr(.symbolRef(selfParamSymbol), type: receiverType)

            var body: [KIRInstruction] = []
            body.append(.constValue(result: selfRef, value: .symbolRef(selfParamSymbol)))

            let propertyIndex = componentIndex - 1
            let resultExpr = module.arena.appendTemporary(type: returnType
            )

            let fieldOffset: Int?
            if let layout = layout,
               propertyIndex < propertySymbols.count,
               let propertySymbol = propertySymbols[propertyIndex]
            {
                let backingField = sema.symbols.backingFieldSymbol(for: propertySymbol.id) ?? propertySymbol.id
                fieldOffset = layout.fieldOffsets[backingField] ?? layout.fieldOffsets[propertySymbol.id]
            } else {
                fieldOffset = nil
            }

            if let fieldOffset {
                let offsetExpr = module.arena.appendExpr(
                    .intLiteral(Int64(fieldOffset)),
                    type: sema.types.make(.primitive(.int, .nonNull))
                )
                body.append(.constValue(result: offsetExpr, value: .intLiteral(Int64(fieldOffset))))
                body.append(.call(
                    callee: interner.intern("kk_array_get_inbounds"),
                    arguments: [selfRef, offsetExpr],
                    result: resultExpr,
                    canThrow: false
                ))
            } else {
                body.append(.call(callee: interner.intern("kk_abort_unreachable"), arguments: [], result: resultExpr, canThrow: false))
            }
            body.append(.returnValue(resultExpr))

            appendSyntheticFunctionWithSymbol(
                functionSymbol: functionSymbol,
                name: componentName,
                module: module,
                sema: sema,
                signature: signature,
                params: [selfParam],
                body: body
            )
        }
    }

    private func syntheticDataClassComponentSymbols(
        owner: SemanticSymbol,
        sema: SemaModule,
        interner: StringInterner
    ) -> [(index: Int, symbolID: SymbolID, signature: FunctionSignature)] {
        sema.symbols.children(of: owner.id)
            .compactMap { childID -> (Int, SymbolID, FunctionSignature)? in
                guard let sym = sema.symbols.symbol(childID),
                      sym.kind == .function,
                      sym.flags.contains(.synthetic),
                      let signature = sema.symbols.functionSignature(for: childID),
                      signature.parameterTypes.isEmpty
                else {
                    return nil
                }

                let name = interner.resolve(sym.name)
                guard name.hasPrefix("component"),
                      let index = Int(name.dropFirst("component".count)),
                      index >= 1
                else {
                    return nil
                }

                return (index, childID, signature)
            }
            .sorted { lhs, rhs in
                if lhs.0 == rhs.0 {
                    return lhs.1.rawValue < rhs.1.rawValue
                }
                return lhs.0 < rhs.0
            }
    }

    func primaryConstructorPropertySymbols(
        owner: SemanticSymbol,
        sema: SemaModule
    ) -> [SemanticSymbol?] {
        let childProperties = sema.symbols.children(of: owner.id)
            .compactMap { childID -> SemanticSymbol? in
                guard let symbol = sema.symbols.symbol(childID), symbol.kind == .property else {
                    return nil
                }
                return symbol
            }
        // A member extension can share the constructor property's name, but it
        // is not the stored property represented by that constructor parameter.
        let propertiesByName = firstStoredPropertiesByName(childProperties, symbols: sema.symbols)

        var primaryCtorSymbol: SymbolID?
        for childID in sema.symbols.children(of: owner.id) {
            guard let symbol = sema.symbols.symbol(childID),
                  symbol.kind == .constructor,
                  symbol.declSite == owner.declSite
            else { continue }
            if primaryCtorSymbol == nil {
                primaryCtorSymbol = childID
            }
        }
        guard let primaryCtorSymbol,
              let primaryCtorSignature = sema.symbols.functionSignature(for: primaryCtorSymbol)
        else {
            return []
        }

        return primaryCtorSignature.valueParameterSymbols.map { paramSymbol in
            guard let param = sema.symbols.symbol(paramSymbol) else {
                return nil
            }
            return propertiesByName[param.name]
        }
    }

    private func enumEntrySymbols(owner: SemanticSymbol, symbols: SymbolTable) -> [SemanticSymbol] {
        symbols.orderedEnumEntrySymbols(owner: owner.id)
    }

    private func appendSyntheticConstantFunctionIfNeeded(
        name: InternedString,
        owner: SemanticSymbol,
        value: KIRExprKind,
        returnType: TypeID,
        module: KIRModule,
        sema: SemaModule,
        existingFunctionSymbols: Set<SymbolID>,
        reuseSymbol: SymbolID? = nil
    ) {
        let signature = FunctionSignature(parameterTypes: [], returnType: returnType, isSuspend: false)
        let resultExpr = module.arena.appendTemporary(type: returnType
        )
        let body: [KIRInstruction] = [
            .constValue(result: resultExpr, value: value),
            .returnValue(resultExpr),
        ]
        if let reuseSymbol {
            appendSyntheticFunctionWithSymbol(
                functionSymbol: reuseSymbol, name: name, module: module, sema: sema,
                signature: signature, params: [], body: body
            )
            return
        }
        appendSyntheticFunctionIfNeeded(
            name: name,
            owner: owner,
            module: module,
            sema: sema,
            signature: signature,
            params: [],
            body: body,
            existingFunctionSymbols: existingFunctionSymbols
        )
    }

    func appendSyntheticFunctionWithSymbol(
        functionSymbol: SymbolID,
        name: InternedString,
        module: KIRModule,
        sema: SemaModule,
        signature: FunctionSignature,
        params: [KIRParameter],
        body: [KIRInstruction]
    ) {
        let effectiveSignature: FunctionSignature = if
            signature.classTypeParameterCount == 0,
            let existingSignature = sema.symbols.functionSignature(for: functionSymbol),
            existingSignature.classTypeParameterCount > 0
        {
            FunctionSignature(
                receiverType: existingSignature.receiverType,
                parameterTypes: signature.parameterTypes,
                returnType: existingSignature.returnType,
                isSuspend: signature.isSuspend,
                canThrow: signature.canThrow,
                valueParameterSymbols: signature.valueParameterSymbols,
                valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues,
                valueParameterIsVararg: signature.valueParameterIsVararg,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn,
                hasStableParameterNames: existingSignature.hasStableParameterNames,
                typeParameterSymbols: existingSignature.typeParameterSymbols,
                reifiedTypeParameterIndices: existingSignature.reifiedTypeParameterIndices,
                typeParameterUpperBounds: existingSignature.typeParameterUpperBounds,
                typeParameterUpperBoundsList: existingSignature.typeParameterUpperBoundsList,
                classTypeParameterCount: existingSignature.classTypeParameterCount
            )
        } else {
            signature
        }
        sema.symbols.setFunctionSignature(effectiveSignature, for: functionSymbol)
        _ = module.arena.appendDecl(.function(
            KIRFunction(
                symbol: functionSymbol,
                name: name,
                params: params,
                returnType: effectiveSignature.returnType,
                body: body,
                isSuspend: false,
                isInline: false
            )
        ))
    }

    func appendSyntheticFunctionIfNeeded(
        name: InternedString,
        owner: SemanticSymbol,
        module: KIRModule,
        sema: SemaModule,
        signature: FunctionSignature,
        params: [KIRParameter],
        body: [KIRInstruction],
        existingFunctionSymbols: Set<SymbolID>
    ) {
        let fqName = owner.fqName + [name]
        let nonSyntheticConflict = sema.symbols.lookupAll(fqName: fqName).contains { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID) else {
                return false
            }
            return symbol.kind == .function && !symbol.flags.contains(.synthetic)
        }
        if nonSyntheticConflict {
            return
        }

        let functionSymbol = sema.symbols.define(
            kind: .function,
            name: name,
            fqName: fqName,
            declSite: owner.declSite,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        sema.symbols.setParentSymbol(owner.id, for: functionSymbol)
        if existingFunctionSymbols.contains(functionSymbol) {
            return
        }
        sema.symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: signature.receiverType,
                parameterTypes: signature.parameterTypes,
                returnType: signature.returnType,
                isSuspend: signature.isSuspend,
                valueParameterSymbols: params.map(\.symbol),
                valueParameterHasDefaultValues: signature.valueParameterHasDefaultValues.isEmpty
                    ? params.map { _ in false }
                    : signature.valueParameterHasDefaultValues,
                valueParameterIsVararg: signature.valueParameterIsVararg.isEmpty
                    ? params.map { _ in false }
                    : signature.valueParameterIsVararg,
                valueParameterAllowsNonLocalReturn: signature.valueParameterAllowsNonLocalReturn.isEmpty
                    ? params.map { _ in true }
                    : signature.valueParameterAllowsNonLocalReturn,
                hasStableParameterNames: signature.hasStableParameterNames,
                typeParameterSymbols: []
            ),
            for: functionSymbol
        )
        _ = module.arena.appendDecl(.function(
            KIRFunction(
                symbol: functionSymbol,
                name: name,
                params: params,
                returnType: signature.returnType,
                body: body,
                isSuspend: false,
                isInline: false
            )
        ))
    }
}
