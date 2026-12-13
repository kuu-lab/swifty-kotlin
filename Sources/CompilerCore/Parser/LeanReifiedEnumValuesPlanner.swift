enum LeanReifiedEnumValuesAction: UInt64 {
    case passThrough = 0
    case concreteEnum = 1
    case runtimeToken = 2
    case keepWithDiagnostic = 3
    case keepWithoutDiagnostic = 4
}

struct LeanReifiedEnumValuesRow {
    let action: LeanReifiedEnumValuesAction
    let token: Int64?
}

enum LeanReifiedEnumValuesPlanner {
    private static let rowWidth = 12

    private static func encode(_ id: KIRExprID) -> UInt64 {
        UInt64(UInt32(bitPattern: id.rawValue))
    }

    private static func encode(_ value: Int64) -> UInt64 {
        UInt64(bitPattern: value)
    }

    /// Encodes only instruction facts needed by the Lean model. Symbol/type
    /// identity, interned callee identity, and arena expression lookup stay in
    /// Swift; provenance propagation and lowering actions are decided by Lean.
    static func plan(
        function: KIRFunction,
        arena: KIRArena,
        sema: SemaModule,
        concreteTokens: [Int64],
        captureLoad: InternedString,
        pairFirst: InternedString
    ) -> [LeanReifiedEnumValuesRow]? {
        let parameterSymbols = Set(function.params.map(\.symbol))
        var words: [UInt64] = [UInt64(function.body.count)]
        words.reserveCapacity(1 + function.body.count * rowWidth + concreteTokens.count + 1)

        for instruction in function.body {
            var row = Array(repeating: UInt64(0), count: rowWidth)
            switch instruction {
            case let .constValue(result, .intLiteral(value)):
                row[0] = 1
                row[1] = encode(result)
                row[2] = encode(value)
            case let .constValue(result, .symbolRef(symbol)):
                row[0] = 2
                row[1] = encode(result)
                row[11] = parameterSymbols.contains(symbol) ? 1 : 0
            case let .copy(source, destination):
                row[0] = 3
                row[1] = encode(source)
                row[2] = encode(destination)
            case let .call(symbol, callee, arguments, result, _, _, _, _):
                row[0] = 4
                if let argument = arguments.first {
                    row[1] = encode(argument)
                    row[5] = 1
                    if case let .intLiteral(value)? = arena.expr(argument) {
                        row[9] = 1
                        row[10] = encode(value)
                    }
                }
                if let result {
                    row[2] = encode(result)
                    row[6] = 1
                }
                row[3] = callee == captureLoad ? 1 : callee == pairFirst ? 2 : 0
                row[4] = UInt64(arguments.count)
                row[7] = symbol == nil ? 0 : 1
                row[8] = sema.wellKnownSymbols.enumIntrinsic(for: symbol) == .enumValues ? 1 : 0
            default:
                break
            }
            words.append(contentsOf: row)
        }

        words.append(UInt64(concreteTokens.count))
        words.append(contentsOf: concreteTokens.map(encode))
        guard let result = LeanParser.runScan(ReifiedEnumValuesLoweringInput(
            words: words,
            isInline: function.isInline
        )), result.valid else {
            return nil
        }
        let rowCount = function.body.count
        guard result.rows.count == rowCount * 3 else { return nil }

        var rows: [LeanReifiedEnumValuesRow] = []
        rows.reserveCapacity(rowCount)
        var diagnosticCount = 0
        for index in 0 ..< rowCount {
            let offset = index * 3
            guard let action = LeanReifiedEnumValuesAction(rawValue: result.rows[offset]) else { return nil }
            let hasToken = result.rows[offset + 1] == 1
            if action == .keepWithDiagnostic { diagnosticCount += 1 }
            rows.append(LeanReifiedEnumValuesRow(
                action: action,
                token: hasToken ? Int64(bitPattern: result.rows[offset + 2]) : nil
            ))
        }
        guard result.diagnostics == UInt64(diagnosticCount) else { return nil }
        return rows
    }
}
