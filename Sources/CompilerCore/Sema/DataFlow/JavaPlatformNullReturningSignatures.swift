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
