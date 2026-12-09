extension LeanParser {
    enum AliasConstructorOwnerArgument {
        case star
        case concrete
        case parameter(SymbolID)

        var word: UInt64 {
            switch self {
            case .star: UInt64.max
            case .concrete: UInt64.max - 1
            case let .parameter(symbol): UInt64(UInt32(bitPattern: symbol.rawValue))
            }
        }
    }

    struct AliasConstructorPlan {
        let aliasBoundTargets: [Int?]
        let constructorIndices: [Int]
        let reifiedIndices: Set<Int>
    }

    private static let typeAliasConstructorPlanEntry = featureSymbol(
        "kswiftk_lean_parser_type_alias_constructor_plan", as: WordPlan.self
    )

    static func typeAliasConstructorPlan(
        classCount: Int,
        parameterCount: Int,
        ownerArguments: [AliasConstructorOwnerArgument],
        aliasSymbols: [SymbolID],
        reifiedIndices: Set<Int>
    ) -> AliasConstructorPlan? {
        guard let classCount = UInt64(exactly: classCount) else { return nil }
        let entry = requireLeanResult(typeAliasConstructorPlanEntry)
        var input = [classCount, UInt64(parameterCount), UInt64(ownerArguments.count), UInt64(aliasSymbols.count)]
        input.append(contentsOf: ownerArguments.map(\.word))
        input.append(contentsOf: aliasSymbols.map { UInt64(UInt32(bitPattern: $0.rawValue)) })
        input.append(contentsOf: reifiedIndices.compactMap(UInt64.init(exactly:)))
        var output = [UInt64](repeating: 0, count: 2 + parameterCount + reifiedIndices.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if written == 1, output[0] == 0 { return nil }
        let constructorStart = 2 + ownerArguments.count
        precondition(written >= UInt64(constructorStart) && written <= UInt64(output.count) && output[0] == 1,
                     "Invalid Lean type alias constructor plan")
        precondition(output[1] <= written - UInt64(constructorStart), "Invalid Lean constructor parameter count")
        let reifiedStart = constructorStart + Int(output[1])
        return AliasConstructorPlan(
            aliasBoundTargets: output[2 ..< constructorStart].map { $0 == UInt64.max ? nil : Int($0) },
            constructorIndices: output[constructorStart ..< reifiedStart].map(Int.init),
            reifiedIndices: Set(output[reifiedStart ..< Int(written)].map(Int.init))
        )
    }
}
