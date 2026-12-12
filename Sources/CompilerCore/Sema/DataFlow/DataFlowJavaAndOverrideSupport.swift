extension DataFlowSemaPhase {
    func javaCollectionsParameterTypes(
        _ parameters: [TypeID],
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> [TypeID] {
        guard parameters.count == 1,
              isJavaCollectionsViewMethod(fqName, interner: interner),
              case let .classType(parameter) = types.kind(of: parameters[0])
        else { return parameters }
        let args = parameter.args.map { argument -> TypeArg in
            switch argument {
            case let .invariant(type):
                return .invariant(javaCollectionsPlatformArgument(type, types: types))
            case let .out(type):
                if interner.resolve(fqName[3]) == "newSetFromMap",
                   case .primitive(.boolean, _) = types.kind(of: type) {
                    return .out(types.withNullability(.platformType, for: type))
                }
                return .out(javaCollectionsPlatformArgument(type, types: types))
            default: return argument
            }
        }
        return [types.make(.classType(ClassType(
            classSymbol: parameter.classSymbol,
            args: args,
            enclosingTypeArgs: parameter.enclosingTypeArgs,
            nullability: parameter.nullability
        )))]
    }

    func javaCollectionsReturnType(
        _ type: TypeID,
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        guard isJavaCollectionsViewMethod(fqName, interner: interner),
              case let .classType(result) = types.kind(of: type)
        else { return type }
        let args = result.args.map { argument -> TypeArg in
            guard case let .invariant(element) = argument else { return argument }
            return .invariant(javaCollectionsPlatformArgument(element, types: types))
        }
        return types.make(.classType(ClassType(
            classSymbol: result.classSymbol,
            args: args,
            enclosingTypeArgs: result.enclosingTypeArgs,
            nullability: result.nullability
        )))
    }

    private func javaCollectionsPlatformArgument(_ type: TypeID, types: TypeSystem) -> TypeID {
        guard case .typeParam = types.kind(of: type) else { return type }
        return types.withNullability(.platformType, for: type)
    }

    private func isJavaCollectionsViewMethod(_ fqName: [InternedString], interner: StringInterner) -> Bool {
        guard fqName.count == 4,
              ["unmodifiableList", "unmodifiableSet", "unmodifiableMap", "newSetFromMap"].contains(interner.resolve(fqName[3]))
        else { return false }
        return fqName.starts(with: KnownCompilerNames(interner: interner).javaUtilCollectionsPackageFQName)
    }
}

extension DataFlowSemaPhase {
    /// Keep user-declared Kotlin interfaces strict by applying this only to the
    /// compiler-owned bundled signature.
    func javaComparatorParameterTypes(
        _ parameters: [TypeID],
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> [TypeID] {
        guard fqName.count == 3,
              interner.resolve(fqName[0]) == "kotlin",
              interner.resolve(fqName[1]) == "Comparator",
              interner.resolve(fqName[2]) == "compare",
              parameters.count == 2,
              let first = comparatorTypeParameterSymbol(parameters[0], types: types),
              comparatorTypeParameterSymbol(parameters[1], types: types) == first
        else { return parameters }

        return parameters.map { types.withNullability(.platformType, for: $0) }
    }

    private func comparatorTypeParameterSymbol(_ type: TypeID, types: TypeSystem) -> SymbolID? {
        guard case let .typeParam(parameter) = types.kind(of: type) else { return nil }
        return parameter.symbol
    }
}

extension DataFlowSemaPhase {
    func javaPlatformNullReturnType(
        _ returnType: TypeID,
        ownerFQName: [String]?,
        memberName: String,
        classTypeParameterSymbols: [SymbolID],
        types: TypeSystem
    ) -> TypeID {
        guard let ownerFQName,
              let memberNames = Self.javaPlatformNullReturningMembers[ownerFQName],
              memberNames.contains(memberName)
        else { return returnType }
        let kind = types.kind(of: returnType)
        let isClassParameter = if case let .typeParam(element) = kind {
            classTypeParameterSymbols.contains(element.symbol)
        } else {
            false
        }
        switch LeanParser.javaPlatformNullReturnAdjustment(
            kind: kind,
            nullable: types.nullability(of: returnType) == .nullable,
            isClassParameter: isClassParameter
        ) {
        case .keep:
            return returnType
        case .makePlatform:
            return types.withNullability(.platformType, for: returnType)
        case .makePlatformWithArguments:
            guard case let .classType(classType) = kind else {
                preconditionFailure("Lean requested a Java platform argument adjustment for a non-class return")
            }
            return types.make(.classType(ClassType(
                classSymbol: classType.classSymbol,
                args: classType.args.map { argument in
                    argument.mapTypes { type in
                        LeanParser.javaPlatformNullArgumentAdjustment(kind: types.kind(of: type))
                            ? types.withNullability(.platformType, for: type) : type
                    }
                },
                enclosingTypeArgs: classType.enclosingTypeArgs,
                nullability: .platformType
            )))
        }
    }

    private static let javaPlatformNullReturningMembers: [[String]: Set<String>] = [
        ["java", "util", "Queue"]: ["peek", "poll"],
        ["java", "util", "LinkedList"]: ["peek", "peekFirst", "peekLast", "poll", "pollFirst", "pollLast"],
        ["java", "util", "ArrayDeque"]: ["peek", "peekFirst", "peekLast", "poll", "pollFirst", "pollLast"],
        ["java", "util", "PriorityQueue"]: ["comparator", "peek", "poll"],
        ["java", "util", "NavigableSet"]: ["ceiling", "floor", "higher", "lower", "pollFirst", "pollLast"],
        ["java", "util", "NavigableMap"]: [
            "ceilingKey", "firstEntry", "floorKey", "higherKey",
            "lastEntry", "lowerKey", "pollFirstEntry", "pollLastEntry",
        ],
        ["java", "util", "SortedMap"]: ["comparator"],
        ["java", "util", "SortedSet"]: ["comparator"],
        ["java", "util", "Properties"]: ["getProperty", "setProperty"],
        ["java", "util", "Objects"]: ["toString"],
        ["java", "util", "regex", "Matcher"]: ["group"],
        ["java", "util", "concurrent", "ConcurrentLinkedQueue"]: ["peek", "poll"],
        // kotlinc sees `ConcurrentMap.putIfAbsent`/`replace(K, V)` as `V?`,
        // not `V!`: the Kotlin compiler's JDK nullability data marks the
        // conditional-update returns nullable, so `map.putIfAbsent(k, v)`
        // flows into `println(Any?)` and prints "null" instead of raising the
        // platform null assertion (KUU-3059).
        ["java", "util", "concurrent", "ConcurrentHashMap"]: ["computeIfAbsent"],
    ]
}

extension DataFlowSemaPhase {
    func javaThreadLocalReturnType(
        _ type: TypeID,
        fqName: [InternedString],
        types: TypeSystem,
        interner: StringInterner
    ) -> TypeID {
        guard fqName.count == 4,
              fqName.starts(with: KnownCompilerNames(interner: interner).javaLangThreadLocalFQName),
              ["get", "initialValue"].contains(interner.resolve(fqName[3])),
              case .typeParam = types.kind(of: type)
        else { return type }
        return types.withNullability(.platformType, for: type)
    }
}

extension DataFlowSemaPhase {
    func inheritInfixModifierForOverrides(symbols: SymbolTable, types: TypeSystem) {
        inheritOverrideModifier(.infixFunction, symbols: symbols, types: types) { _ in true }
    }

    func inheritOperatorModifierForOverrides(
        symbols: SymbolTable,
        types: TypeSystem,
        sourceManager: SourceManager
    ) {
        inheritOverrideModifier(.operatorFunction, symbols: symbols, types: types) { symbol in
            guard let file = symbol.declSite?.start.file else { return false }
            // Marking bundled range overrides as operators can reroute runtime bridges to vtable calls.
            return sourceManager.origin(of: file)?.isBundledStdlib != true
        }
    }

    private func inheritOverrideModifier(
        _ modifier: SymbolFlags,
        symbols: SymbolTable,
        types: TypeSystem,
        canInherit: (SemanticSymbol) -> Bool
    ) {
        let pending = symbols.allSymbols().filter {
            $0.kind == .function && $0.flags.contains(.overrideMember)
                && !$0.flags.contains(modifier) && !$0.flags.contains(.importedLibrary)
                && canInherit($0)
        }
        guard !pending.isEmpty else { return }

        let root = 0
        var successors = [[Int]](repeating: [], count: pending.count + 1)
        var nodesBySymbol = Dictionary(uniqueKeysWithValues: pending.enumerated().map {
            ($0.element.id, $0.offset + 1)
        })
        for (offset, symbol) in pending.enumerated() {
            let target = offset + 1
            for base in nearestOverriddenFunctionCandidates(of: symbol.id, symbols: symbols, types: types) {
                let source: Int
                if let existingNode = nodesBySymbol[base] {
                    source = existingNode
                } else {
                    guard symbols.symbol(base)?.flags.contains(modifier) == true else { continue }
                    source = successors.count
                    nodesBySymbol[base] = source
                    successors.append([])
                    successors[root].append(source)
                }
                successors[source].append(target)
            }
        }

        let reachable = requireLeanResult(LeanParser.reachableGraphNodeOrder(successors))
        for node in reachable.dropFirst() where node <= pending.count {
            symbols.insertFlags(modifier, for: pending[node - 1].id)
        }
    }
}

enum OverrideVisibilityComparison: UInt8 {
    case equal = 0
    case narrower = 1
    case wider = 2
    case incomparable = 3

    static func compare(_ child: Visibility, _ base: Visibility) -> Self {
        requireLeanResult(compareInLean(child, base))
    }

    static func compareInLean(_ child: Visibility, _ base: Visibility) -> Self? {
        guard let code = LeanParser.compareOverrideVisibility(inputCode(child), inputCode(base)) else {
            return nil
        }
        return Self(rawValue: code)
    }

    private static func inputCode(_ visibility: Visibility) -> UInt8 {
        switch visibility {
        case .private: 0
        case .internal: 1
        case .protected: 2
        case .public: 3
        }
    }
}

/// Shared by `LayoutSynthesis` (named class/object/interface declarations,
/// processed during header validation) and `ExprTypeChecker+ObjectLiteralInference`
/// (object literal expressions, whose own members are only known once the
/// enclosing function body is type-checked — after `synthesizeNominalLayouts`
/// has already run for every named nominal). Both need the same "which
/// inherited vtable slot does this `override` member reuse" logic so an
/// override's vtable entry is never left pointing at the base class's own
/// implementation.
struct VtableMethodDispatchKey: Hashable {
    let name: InternedString
    let arity: Int
    let isSuspend: Bool
}

func vtableMethodDispatchKey(for method: SemanticSymbol, symbols: SymbolTable) -> VtableMethodDispatchKey {
    let signature = symbols.functionSignature(for: method.id)
    return VtableMethodDispatchKey(
        name: method.name,
        arity: signature?.parameterTypes.count ?? 0,
        isSuspend: signature?.isSuspend ?? false
    )
}

struct VtableOverrideCandidate {
    let method: SymbolID
    let parameterTypes: [TypeID]
    let slot: Int
}

func resolveOverriddenVtableSlot(
    method: SemanticSymbol,
    parameterTypes: [TypeID],
    candidates: [VtableOverrideCandidate],
    symbols: SymbolTable,
    types: TypeSystem
) -> Int? {
    let eligibleCandidates = candidates.filter { candidate in
        guard let source = symbols.functionSignature(for: candidate.method),
              let target = symbols.functionSignature(for: method.id),
              let owner = symbols.parentSymbol(for: method.id)
        else { return true }
        let sourceOwner = symbols.parentSymbol(for: candidate.method)
        guard methodUpperBoundsMatch(source: source, target: target,
                                     sourceOwner: sourceOwner, targetOwner: owner, types: types)
        else { return false }
        guard source.typeParameterSymbols.count > source.classTypeParameterCount else { return true }
        let alignedSource = alignedMethodParameterTypes(source: source, target: target,
                                                        sourceOwner: sourceOwner, instanceOwner: owner, types: types)
        return methodIdentityParameterTypesMatch(candidateParameterTypes: target.parameterTypes,
                                                 interfaceParameterTypes: alignedSource, types: types)
    }
    return selectVtableOverrideSlot(
        candidates: eligibleCandidates.map { ($0.slot, $0.parameterTypes) },
        overrideParameterTypes: parameterTypes,
        preferSoleCandidate: true,
        types: types
    )
}

func isOverrideVtableParameterMatch(
    candidateParameterTypes: [TypeID],
    overrideParameterTypes: [TypeID],
    types: TypeSystem
) -> Bool {
    selectVtableOverrideSlot(
        candidates: [(slot: 0, parameterTypes: candidateParameterTypes)],
        overrideParameterTypes: overrideParameterTypes,
        preferSoleCandidate: false,
        types: types
    ) != nil
}

private func selectVtableOverrideSlot(
    candidates: [(slot: Int, parameterTypes: [TypeID])],
    overrideParameterTypes: [TypeID],
    preferSoleCandidate: Bool,
    types: TypeSystem
) -> Int? {
    func typeWord(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue)) + 1
    }

    var words = [UInt64(overrideParameterTypes.count)]
    words.append(contentsOf: overrideParameterTypes.map(typeWord))
    words.append(UInt64(candidates.count))
    for candidate in candidates {
        words.append(UInt64(UInt(bitPattern: candidate.slot)))
        words.append(UInt64(candidate.parameterTypes.count))
        for type in candidate.parameterTypes {
            if case .typeParam = types.kind(of: type) {
                words.append(0)
            } else {
                words.append(typeWord(type))
            }
        }
    }
    let result = requireLeanResult(LeanParser.runScan(
        VtableOverrideMatchingInput(words: words, preferSoleCandidate: preferSoleCandidate ? 1 : 0)
    ).flatMap { $0.valid == 1 ? $0 : nil })
    return result.found == 1 ? Int(bitPattern: UInt(result.slot)) : nil
}

func vtableInheritedCandidatesByKey(
    inheritedVtableSlots: [SymbolID: Int],
    symbols: SymbolTable
) -> [VtableMethodDispatchKey: [VtableOverrideCandidate]] {
    var result: [VtableMethodDispatchKey: [VtableOverrideCandidate]] = [:]
    for methodID in inheritedVtableSlots.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
        guard let methodSymbol = symbols.symbol(methodID),
              let slot = inheritedVtableSlots[methodID]
        else { continue }
        let key = vtableMethodDispatchKey(for: methodSymbol, symbols: symbols)
        if result[key]?.contains(where: { $0.slot == slot }) == true {
            continue
        }
        let parameterTypes = symbols.functionSignature(for: methodID)?.parameterTypes ?? []
        result[key, default: []].append(VtableOverrideCandidate(method: methodID, parameterTypes: parameterTypes, slot: slot))
    }
    return result
}
