enum LeanConstraintSolutionSelection {
    enum Step {
        case selected(row: Int, candidate: TypeID)
        case conflictingBounds(row: Int, lower: TypeID, upper: TypeID)
        case candidateError(row: Int, candidate: TypeID)

        var row: Int {
            switch self {
            case let .selected(row, _), let .conflictingBounds(row, _, _), let .candidateError(row, _):
                row
            }
        }

        var isFailure: Bool {
            switch self {
            case .selected: false
            case .conflictingBounds, .candidateError: true
            }
        }
    }

    private final class Context {
        let variables: [TypeVarID]
        let bounds: [TypeVarID: ConstraintBounds]
        let typeSystem: TypeSystem
        var steps: [Step] = []
        var isValid = true
        var didFail = false

        init(variables: [TypeVarID], bounds: [TypeVarID: ConstraintBounds], typeSystem: TypeSystem) {
            self.variables = variables
            self.bounds = bounds
            self.typeSystem = typeSystem
        }

        func lowerCandidate(row: Int) -> TypeID {
            guard variables.indices.contains(row) else {
                isValid = false
                return typeSystem.errorType
            }
            let variableBounds = bounds[variables[row], default: ConstraintBounds()]
            var integerLiterals: [TypeID: IntegerLiteralProvenance] = [:]
            for (bound, mark) in variableBounds.lowerMarks {
                if case let .literal(provenance) = mark {
                    integerLiterals[bound] = provenance
                }
            }
            return typeSystem.inferenceLubRetainingSharedSupertypes(
                variableBounds.lower,
                integerLiterals: integerLiterals
            )
        }

        func upperCandidate(row: Int) -> TypeID {
            guard variables.indices.contains(row) else {
                isValid = false
                return typeSystem.errorType
            }
            return typeSystem.glb(bounds[variables[row], default: ConstraintBounds()].upper)
        }

        func append(kind: UInt8, row: Int, candidate: TypeID, other: TypeID) {
            guard !didFail, variables.indices.contains(row), row == steps.count else {
                isValid = false
                return
            }
            switch kind {
            case 0:
                steps.append(.selected(row: row, candidate: candidate))
            case 1:
                steps.append(.conflictingBounds(row: row, lower: candidate, upper: other))
                didFail = true
            case 2:
                steps.append(.candidateError(row: row, candidate: candidate))
                didFail = true
            default:
                isValid = false
            }
        }
    }

    private static let lowerCandidateCallback: LeanParser.ConstraintSolutionCandidate = { state, row in
        let context = Unmanaged<Context>.fromOpaque(state).takeUnretainedValue()
        return encodeType(context.lowerCandidate(row: row))
    }

    private static let upperCandidateCallback: LeanParser.ConstraintSolutionCandidate = { state, row in
        let context = Unmanaged<Context>.fromOpaque(state).takeUnretainedValue()
        return encodeType(context.upperCandidate(row: row))
    }

    private static let subtypeCallback: LeanParser.ConstraintSolutionSubtype = { state, lower, upper in
        let context = Unmanaged<Context>.fromOpaque(state).takeUnretainedValue()
        return context.typeSystem.isSubtype(decodeType(lower), decodeType(upper)) ? 1 : 0
    }

    private static let emitCallback: LeanParser.ConstraintSolutionEmit = { state, kind, row, candidate, other in
        let context = Unmanaged<Context>.fromOpaque(state).takeUnretainedValue()
        context.append(
            kind: kind,
            row: row,
            candidate: decodeType(candidate),
            other: decodeType(other)
        )
    }

    static func select(
        variables: [TypeVarID],
        explicitBindings: [TypeVarID: TypeID],
        bounds: [TypeVarID: ConstraintBounds],
        typeSystem: TypeSystem
    ) -> [Step]? {
        let (inputCapacity, overflow) = variables.count.multipliedReportingOverflow(by: 4)
        guard !overflow else { return nil }
        var input: [UInt64] = []
        input.reserveCapacity(inputCapacity)
        for variable in variables {
            let explicit = explicitBindings[variable]
            let variableBounds = bounds[variable, default: ConstraintBounds()]
            input.append(explicit == nil ? 0 : 1)
            input.append(UInt64(explicit.map(encodeType) ?? 0))
            input.append(variableBounds.lower.isEmpty ? 0 : 1)
            input.append(variableBounds.upper.isEmpty ? 0 : 1)
        }

        let context = Context(variables: variables, bounds: bounds, typeSystem: typeSystem)
        let didComplete = withExtendedLifetime(context) {
            LeanParser.selectConstraintSolutions(
                input: input,
                rowCount: variables.count,
                errorType: encodeType(typeSystem.errorType),
                context: Unmanaged.passUnretained(context).toOpaque(),
                lowerCandidate: lowerCandidateCallback,
                upperCandidate: upperCandidateCallback,
                isSubtype: subtypeCallback,
                emit: emitCallback
            )
        }
        guard didComplete, context.isValid,
              context.steps.enumerated().allSatisfy({ $0.offset == $0.element.row })
        else { return nil }
        if let last = context.steps.last, last.isFailure {
            guard context.steps.count == last.row + 1 else { return nil }
        } else {
            guard context.steps.count == variables.count else { return nil }
        }
        return context.steps
    }

    private static func encodeType(_ type: TypeID) -> UInt32 {
        UInt32(bitPattern: type.rawValue)
    }

    private static func decodeType(_ raw: UInt32) -> TypeID {
        TypeID(rawValue: Int32(bitPattern: raw))
    }
}
