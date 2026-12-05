enum LeanArrayConstructorTargetPlanner {
    enum ArrayKind: UInt64 {
        case array = 0
        case booleanArray = 1
        case byteArray = 2
        case charArray = 3
        case doubleArray = 4
        case floatArray = 5
        case intArray = 6
        case longArray = 7
        case shortArray = 8
        case ubyteArray = 9
        case uintArray = 10
        case ulongArray = 11
        case ushortArray = 12

        func internedName(using knownNames: KnownCompilerNames) -> InternedString {
            switch self {
            case .array: knownNames.array
            case .booleanArray: knownNames.booleanArray
            case .byteArray: knownNames.byteArray
            case .charArray: knownNames.charArray
            case .doubleArray: knownNames.doubleArray
            case .floatArray: knownNames.floatArray
            case .intArray: knownNames.intArray
            case .longArray: knownNames.longArray
            case .shortArray: knownNames.shortArray
            case .ubyteArray: knownNames.ubyteArray
            case .uintArray: knownNames.uintArray
            case .ulongArray: knownNames.ulongArray
            case .ushortArray: knownNames.ushortArray
            }
        }
    }

    enum CandidatePlan {
        case noMatch
        case builtin(ArrayKind)
        case aliases([Int])
    }

    enum FirstArgument {
        case none
        case star
        case value(typeParameterSymbol: UInt64?)
    }

    enum ElementTypePlan {
        case none
        case expanded
        case any
    }

    struct AliasPlan {
        let arrayKind: ArrayKind
        let elementType: ElementTypePlan
    }

    static func select(
        calleeName: String,
        scopeFirstNamespaces: [String?],
        visibleDeclarationKinds: [UInt64]
    ) -> CandidatePlan {
        var words: [UInt64] = [0]
        appendText(calleeName, to: &words)
        words.append(UInt64(scopeFirstNamespaces.count))
        for namespace in scopeFirstNamespaces {
            words.append(namespace == nil ? 0 : 1)
            appendText(namespace ?? "", to: &words)
        }
        words.append(UInt64(visibleDeclarationKinds.count))
        words.append(contentsOf: visibleDeclarationKinds)
        let result = requireLeanResult(LeanParser.runScan(ArrayConstructorTargetInput(words: words)))
        guard result.words.count >= 4, result.words[0] == 1,
              let mode = Int(exactly: result.words[1]),
              let arrayKindWord = UInt64(exactly: result.words[2]),
              let itemCount = Int(exactly: result.words[3]),
              result.words.count == 4 + itemCount
        else {
            preconditionFailure("Lean array constructor candidate planner returned an invalid result")
        }
        switch mode {
        case 0:
            guard itemCount == 0 else {
                preconditionFailure("Lean array constructor no-match plan contains candidates")
            }
            return .noMatch
        case 1:
            guard itemCount == 0, let arrayKind = ArrayKind(rawValue: arrayKindWord) else {
                preconditionFailure("Lean array constructor builtin plan has an invalid array kind")
            }
            return .builtin(arrayKind)
        case 2:
            let aliases = result.words.dropFirst(4).compactMap(Int.init(exactly:))
            guard aliases.count == itemCount else {
                preconditionFailure("Lean array constructor alias plan contains an invalid candidate")
            }
            return .aliases(aliases)
        default:
            preconditionFailure("Lean array constructor candidate planner returned an unknown mode")
        }
    }

    static func planAlias(
        isClassType: Bool,
        isNonNull: Bool,
        fqName: [String],
        symbolName: String,
        firstArgument: FirstArgument,
        typeParameterSymbols: [UInt64]
    ) -> AliasPlan? {
        var words: [UInt64] = [1, isClassType ? 1 : 0, isNonNull ? 1 : 0, UInt64(fqName.count)]
        for component in fqName {
            appendText(component, to: &words)
        }
        appendText(symbolName, to: &words)
        switch firstArgument {
        case .none:
            words.append(0)
            words.append(0)
        case .star:
            words.append(1)
            words.append(0)
        case let .value(typeParameterSymbol):
            words.append(typeParameterSymbol == nil ? 2 : 3)
            words.append(typeParameterSymbol ?? 0)
        }
        words.append(UInt64(typeParameterSymbols.count))
        words.append(contentsOf: typeParameterSymbols)
        let result = requireLeanResult(LeanParser.runScan(ArrayConstructorTargetInput(words: words)))
        guard result.words.count == 4, result.words[0] == 1 else {
            preconditionFailure("Lean array constructor alias planner returned an invalid result")
        }
        guard result.words[1] == 1 else { return nil }
        guard let arrayKind = ArrayKind(rawValue: result.words[2]) else {
            preconditionFailure("Lean array constructor alias planner returned an invalid array kind")
        }
        let elementType: ElementTypePlan = switch result.words[3] {
        case 0: .none
        case 1: .expanded
        case 2: .any
        default: preconditionFailure("Lean array constructor alias planner returned an invalid element type plan")
        }
        return AliasPlan(arrayKind: arrayKind, elementType: elementType)
    }

    private static func appendText(_ text: String, to words: inout [UInt64]) {
        let bytes = Array(text.utf8)
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.map(UInt64.init))
    }
}
