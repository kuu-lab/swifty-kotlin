enum LowerBoundMark: Equatable {
    case declared
    case literal(IntegerLiteralProvenance)
}

struct ConstraintBounds: Equatable {
    var lower: [TypeID] = []
    var upper: [TypeID] = []
    var lowerMarks: [TypeID: LowerBoundMark] = [:]
}

enum LeanConstraintBoundPropagation {
    private enum Field: UInt8 {
        case lower = 0
        case upper = 1
        case mark = 2
        case edge = 3
    }

    private final class Context {
        let typeSystem: TypeSystem
        let literals: [IntegerLiteralProvenance]
        var rows: [ConstraintBounds]
        var isValid = true

        init(typeSystem: TypeSystem, literals: [IntegerLiteralProvenance], rowCount: Int) {
            self.typeSystem = typeSystem
            self.literals = literals
            rows = Array(repeating: ConstraintBounds(), count: rowCount)
        }

        func emit(field: UInt8, row: Int, type: TypeID, origin: UInt64) {
            guard rows.indices.contains(row), let field = Field(rawValue: field) else {
                isValid = false
                return
            }
            switch field {
            case .lower:
                rows[row].lower.append(type)
            case .upper:
                rows[row].upper.append(type)
            case .mark:
                if origin == 0 {
                    rows[row].lowerMarks[type] = .declared
                } else if origin <= UInt64(literals.count) {
                    rows[row].lowerMarks[type] = .literal(literals[Int(origin) - 1])
                } else {
                    isValid = false
                }
            case .edge:
                isValid = false
            }
        }
    }

    static func propagate(
        _ bounds: inout [TypeVarID: ConstraintBounds],
        along edges: [(left: TypeVarID, right: TypeVarID)],
        variableCount: Int,
        typeSystem: TypeSystem
    ) -> Bool {
        guard !edges.isEmpty else { return true }

        var variables: [TypeVarID] = []
        var indices: [TypeVarID: Int] = [:]
        func index(of variable: TypeVarID) -> Int {
            if let index = indices[variable] { return index }
            let index = variables.count
            variables.append(variable)
            indices[variable] = index
            return index
        }

        // Each input record contains four words: field, row, value, and literal origin.
        var records: [UInt64] = []
        func append(_ field: Field, _ row: Int, _ value: UInt64, origin: UInt64 = 0) {
            records.append(UInt64(field.rawValue))
            records.append(UInt64(row))
            records.append(value)
            records.append(origin)
        }
        for edge in edges {
            append(.edge, index(of: edge.left), UInt64(index(of: edge.right)))
        }

        var literals: [IntegerLiteralProvenance] = []
        for (row, variable) in variables.enumerated() {
            guard let input = bounds[variable] else { continue }
            for type in input.lower {
                append(.lower, row, encodeType(type))
            }
            for type in input.upper {
                append(.upper, row, encodeType(type))
            }
            for (type, mark) in input.lowerMarks {
                var origin: UInt64 = 0
                if case let .literal(value) = mark {
                    literals.append(value)
                    origin = UInt64(literals.count)
                }
                append(.mark, row, encodeType(type), origin: origin)
            }
        }

        let context = Context(typeSystem: typeSystem, literals: literals, rowCount: variables.count)
        let ok = withExtendedLifetime(context) {
            LeanParser.propagateConstraintBounds(
                records,
                rowCount: variables.count,
                variableCount: variableCount,
                context: Unmanaged.passUnretained(context).toOpaque(),
                isSubtype: { context, left, right in
                    let state = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
                    let leftType = LeanConstraintBoundPropagation.decodeType(left)
                    let rightType = LeanConstraintBoundPropagation.decodeType(right)
                    return state.typeSystem.isSubtype(leftType, rightType) ? 1 : 0
                },
                emit: { context, field, row, type, origin in
                    let state = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
                    state.emit(field: field, row: row, type: LeanConstraintBoundPropagation.decodeType(type), origin: origin)
                }
            )
        }
        guard ok, context.isValid else { return false }
        for (index, variable) in variables.enumerated() {
            bounds[variable] = context.rows[index]
        }
        return true
    }

    private static func encodeType(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue))
    }

    private static func decodeType(_ raw: UInt32) -> TypeID {
        TypeID(rawValue: Int32(bitPattern: raw))
    }
}
