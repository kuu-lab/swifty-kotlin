public struct TypeVarID: Hashable, Sendable {
    public let rawValue: Int32

    public static let invalid = TypeVarID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

enum ConstraintKind {
    case subtype
    case equal
    case supertype
}

struct Constraint {
    let kind: ConstraintKind
    let left: TypeID
    let right: TypeID
    let blameRange: SourceRange?

    init(kind: ConstraintKind, left: TypeID, right: TypeID, blameRange: SourceRange? = nil) {
        self.kind = kind
        self.left = left
        self.right = right
        self.blameRange = blameRange
    }
}

enum ConstraintOperand: Equatable {
    case type(TypeID)
    case variable(TypeVarID)
}

enum VariableConstraintOrigin: Equatable {
    case general
    case callArgument
}

enum IntegerLiteralProvenance: Equatable {
    case signed(Int64)
    case unsigned(UInt64)
}

struct VariableConstraint {
    let kind: ConstraintKind
    let left: ConstraintOperand
    let right: ConstraintOperand
    let blameRange: SourceRange?
    let origin: VariableConstraintOrigin
    let integerLiteral: IntegerLiteralProvenance?

    init(
        kind: ConstraintKind,
        left: ConstraintOperand,
        right: ConstraintOperand,
        blameRange: SourceRange? = nil,
        origin: VariableConstraintOrigin = .general,
        integerLiteral: IntegerLiteralProvenance? = nil
    ) {
        self.kind = kind
        self.left = left
        self.right = right
        self.blameRange = blameRange
        self.origin = origin
        self.integerLiteral = integerLiteral
    }

    func withOrigin(_ origin: VariableConstraintOrigin) -> VariableConstraint {
        VariableConstraint(
            kind: kind,
            left: left,
            right: right,
            blameRange: blameRange,
            origin: origin,
            integerLiteral: integerLiteral
        )
    }

    func withIntegerLiteral(_ integerLiteral: IntegerLiteralProvenance) -> VariableConstraint {
        VariableConstraint(
            kind: kind,
            left: left,
            right: right,
            blameRange: blameRange,
            origin: origin,
            integerLiteral: integerLiteral
        )
    }
}

struct Solution {
    let substitution: [TypeVarID: TypeID]
    let isSuccess: Bool
    let failure: Diagnostic?
}

final class ConstraintSolver {
    init() {}

    func solve(
        vars: [TypeVarID],
        constraints: [Constraint],
        typeSystem: TypeSystem
    ) -> Solution {
        let converted = constraints.map { constraint in
            VariableConstraint(
                kind: constraint.kind,
                left: .type(constraint.left),
                right: .type(constraint.right),
                blameRange: constraint.blameRange
            )
        }
        return solve(vars: vars, constraints: converted, typeSystem: typeSystem)
    }

    func solve(
        vars: [TypeVarID],
        constraints: [VariableConstraint],
        typeSystem: TypeSystem
    ) -> Solution {
        typeSystem.attribution?.increment(.constraintSolves)
        typeSystem.attribution?.increment(.constraintsSolved, by: constraints.count)
        return withAttributionTiming(.constraintSolve, attribution: typeSystem.attribution) {
            solveInner(vars: vars, constraints: constraints, typeSystem: typeSystem)
        }
    }

    private func solveInner(
        vars: [TypeVarID],
        constraints: [VariableConstraint],
        typeSystem: TypeSystem
    ) -> Solution {
        var bounds: [TypeVarID: ConstraintBounds] = [:]
        var varRelations: [(left: TypeVarID, right: TypeVarID)] = []
        // A variable equated to a concrete type (only ever produced for an
        // explicit type argument, e.g. `mapOf<Any?, Number?>(...)`) is
        // authoritative: its value is that type, full stop. Recorded here so
        // the substitution loop below can bind it directly instead of folding
        // it into the same lub/glb computation as argument-derived bounds.
        var explicitBindings: [TypeVarID: TypeID] = [:]

        for constraint in constraints {
            if constraint.kind == .equal {
                if case let .variable(variable) = constraint.left, case let .type(boundType) = constraint.right {
                    explicitBindings[variable] = boundType
                } else if case let .type(boundType) = constraint.left, case let .variable(variable) = constraint.right {
                    explicitBindings[variable] = boundType
                }
            }
            let relations = normalize(constraint)
            for relation in relations {
                switch (relation.left, relation.right) {
                case let (.type(leftType), .type(rightType)):
                    if !typeSystem.isSubtype(leftType, rightType) {
                        return failureSolution(
                            vars: vars,
                            typeSystem: typeSystem,
                            blameRange: relation.blame,
                            code: constraint.origin == .callArgument
                                ? "KSWIFTK-SEMA-0473"
                                : nil,
                            message: constraint.origin == .callArgument
                                ? "Argument type mismatch."
                                : nil
                        )
                    }

                case let (.variable(variable), .type(boundType)):
                    appendUnique(boundType, to: &bounds[variable, default: ConstraintBounds()].upper)

                case let (.type(boundType), .variable(variable)):
                    // Keep equivalent or weaker lower bounds out of the set.
                    // In particular, a covariant projection such as
                    // `List<out Int>` and its invariant spelling `List<Int>`
                    // are mutually subtypes. Retaining both makes the LUB
                    // widen to `Any`, which can then conflict with the
                    // expected return-type upper bound.
                    appendNonRedundantLowerBound(
                        boundType,
                        to: &bounds[variable, default: ConstraintBounds()].lower,
                        typeSystem: typeSystem
                    )
                    let mark: LowerBoundMark = constraint.integerLiteral
                        .map(LowerBoundMark.literal) ?? .declared
                    // A declared contribution stays authoritative: deduplication
                    // can drop the literal constraint while the rigid one keeps
                    // the same TypeID in the bound pool.
                    if bounds[variable]?.lowerMarks[boundType] != .declared {
                        bounds[variable, default: ConstraintBounds()].lowerMarks[boundType] = mark
                    }

                case let (.variable(leftVar), .variable(rightVar)):
                    varRelations.append((leftVar, rightVar))
                }
            }
        }

        guard LeanConstraintBoundPropagation.propagate(
            &bounds, along: varRelations, variableCount: vars.count, typeSystem: typeSystem
        ) else {
            return failureSolution(
                vars: vars,
                typeSystem: typeSystem,
                blameRange: nil,
                message: "Unable to run the bundled Lean constraint bound propagation."
            )
        }

        var substitution: [TypeVarID: TypeID] = [:]
        for variable in vars {
            if let explicitBinding = explicitBindings[variable], explicitBinding != typeSystem.errorType {
                substitution[variable] = explicitBinding
                continue
            }

            let variableBounds = bounds[variable, default: ConstraintBounds()]
            let lowers = variableBounds.lower
            let uppers = variableBounds.upper
            if lowers.isEmpty, uppers.isEmpty {
                substitution[variable] = typeSystem.errorType
                continue
            }

            var integerLiterals: [TypeID: IntegerLiteralProvenance] = [:]
            for (bound, mark) in variableBounds.lowerMarks {
                if case let .literal(provenance) = mark {
                    integerLiterals[bound] = provenance
                }
            }

            let candidate: TypeID
            if lowers.isEmpty {
                candidate = typeSystem.glb(uppers)
            } else if uppers.isEmpty {
                candidate = typeSystem.inferenceLubRetainingSharedSupertypes(
                    lowers,
                    integerLiterals: integerLiterals
                )
            } else {
                let lowerCandidate = typeSystem.inferenceLubRetainingSharedSupertypes(
                    lowers,
                    integerLiterals: integerLiterals
                )
                let upperCandidate = typeSystem.glb(uppers)
                guard typeSystem.isSubtype(lowerCandidate, upperCandidate) else {
                    let blameRange = firstRelevantBlameRange(for: variable, relations: constraints)
                    let message = """
                    Conflicting bounds for type variable #\(variable.rawValue): \
                    inferred \(typeSystem.renderConstraintType(lowerCandidate)) is not a subtype of \(typeSystem.renderConstraintType(upperCandidate)). \
                    lower=[\(renderBounds(lowers, typeSystem: typeSystem))], upper=[\(renderBounds(uppers, typeSystem: typeSystem))]
                    """
                    return failureSolution(
                        vars: vars,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        message: message
                    )
                }
                candidate = lowerCandidate
            }

            if candidate == typeSystem.errorType {
                let blameRange = firstRelevantBlameRange(for: variable, relations: constraints)
                let message = """
                Failed to infer type variable #\(variable.rawValue) from bounds: \
                lower=[\(renderBounds(lowers, typeSystem: typeSystem))], upper=[\(renderBounds(uppers, typeSystem: typeSystem))]
                """
                return failureSolution(
                    vars: vars,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    message: message
                )
            }
            substitution[variable] = candidate
        }

        for constraint in constraints {
            guard let left = resolve(constraint.left, substitution: substitution),
                  let right = resolve(constraint.right, substitution: substitution)
            else {
                return failureSolution(
                    vars: vars,
                    typeSystem: typeSystem,
                    blameRange: constraint.blameRange,
                    message: "Type inference left unresolved variables while checking constraints."
                )
            }
            let ok = isConstraintSatisfied(
                kind: constraint.kind,
                left: left,
                right: right,
                typeSystem: typeSystem
            )
            if !ok {
                let relation = relationOperator(for: constraint.kind)
                let message = "Type constraint is not satisfied: \(typeSystem.renderType(left)) \(relation) \(typeSystem.renderType(right))."
                return failureSolution(
                    vars: vars,
                    typeSystem: typeSystem,
                    blameRange: constraint.blameRange,
                    message: message
                )
            }
        }

        for variable in vars where substitution[variable] == nil {
            substitution[variable] = typeSystem.errorType
        }
        return Solution(substitution: substitution, isSuccess: true, failure: nil)
    }

    private func normalize(_ constraint: VariableConstraint) -> [(left: ConstraintOperand, right: ConstraintOperand, blame: SourceRange?)] {
        switch constraint.kind {
        case .subtype:
            [(constraint.left, constraint.right, constraint.blameRange)]
        case .equal:
            [
                (constraint.left, constraint.right, constraint.blameRange),
                (constraint.right, constraint.left, constraint.blameRange),
            ]
        case .supertype:
            [(constraint.right, constraint.left, constraint.blameRange)]
        }
    }

    private func isConstraintSatisfied(
        kind: ConstraintKind,
        left: TypeID,
        right: TypeID,
        typeSystem: TypeSystem
    ) -> Bool {
        switch kind {
        case .subtype:
            typeSystem.isSubtype(left, right)
        case .equal:
            typeSystem.isSubtype(left, right) && typeSystem.isSubtype(right, left)
        case .supertype:
            typeSystem.isSubtype(right, left)
        }
    }

    private func resolve(_ operand: ConstraintOperand, substitution: [TypeVarID: TypeID]) -> TypeID? {
        switch operand {
        case let .type(type):
            type
        case let .variable(variable):
            substitution[variable]
        }
    }

    private func appendUnique(_ value: TypeID, to array: inout [TypeID]) {
        if !array.contains(value) {
            array.append(value)
        }
    }

    private func appendNonRedundantLowerBound(
        _ value: TypeID,
        to array: inout [TypeID],
        typeSystem: TypeSystem
    ) {
        let valueIsSubtypeOf = array.map { typeSystem.isSubtype(value, $0) }
        let isSubtypeOfValue = array.map { typeSystem.isSubtype($0, value) }
        let planned = LeanConstraintBoundPlanner.insert(
            bounds: array.map { UInt64(bitPattern: Int64($0.rawValue)) },
            value: UInt64(bitPattern: Int64(value.rawValue)),
            valueIsSubtypeOf: valueIsSubtypeOf,
            isSubtypeOfValue: isSubtypeOfValue
        )
        array = planned.map { TypeID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: $0))) }
    }

    private func firstRelevantBlameRange(
        for variable: TypeVarID,
        relations: [VariableConstraint]
    ) -> SourceRange? {
        for relation in relations {
            switch (relation.left, relation.right) {
            case let (.variable(lhs), _):
                if lhs == variable {
                    return relation.blameRange
                }
            case let (_, .variable(rhs)):
                if rhs == variable {
                    return relation.blameRange
                }
            default:
                continue
            }
        }
        return nil
    }

    private func failureSolution(
        vars: [TypeVarID],
        typeSystem: TypeSystem,
        blameRange: SourceRange?,
        code: String? = nil,
        message: String? = nil
    ) -> Solution {
        var substitution: [TypeVarID: TypeID] = [:]
        for variable in vars {
            substitution[variable] = typeSystem.errorType
        }
        let diagnostic = Diagnostic(
            severity: .error,
            code: code ?? "KSWIFTK-TYPE-0001",
            message: message ?? "Type constraint could not be satisfied.",
            primaryRange: blameRange,
            secondaryRanges: []
        )
        return Solution(substitution: substitution, isSuccess: false, failure: diagnostic)
    }

    func relationOperator(for kind: ConstraintKind) -> String {
        switch kind {
        case .subtype:
            "<:"
        case .equal:
            "=="
        case .supertype:
            ":>"
        }
    }

    private func renderBounds(_ bounds: [TypeID], typeSystem: TypeSystem) -> String {
        if bounds.isEmpty {
            return "-"
        }
        return bounds
            .map(typeSystem.renderType)
            .sorted()
            .joined(separator: ", ")
    }
}
