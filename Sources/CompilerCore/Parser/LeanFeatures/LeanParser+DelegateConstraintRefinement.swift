extension LeanParser {
    static func delegateConstraintRefinement(
        edges: [(subtype: TypeVarID, supertype: TypeVarID)],
        concreteTypes: [TypeID?],
        round: Int
    ) -> [VariableConstraint]? {
        // Variable IDs in this inference context are dense offsets into the solver snapshot.
        var words: [UInt64] = concreteTypes.map { $0 == nil ? 0 : 1 }
        for edge in edges {
            words.append(UInt64(edge.subtype.rawValue))
            words.append(UInt64(edge.supertype.rawValue))
        }
        guard let plan = runScan(DelegateConstraintRefinementInput(
            words: words,
            variableCount: UInt64(concreteTypes.count),
            round: UInt64(round)
        )) else { return nil }

        var constraints: [VariableConstraint] = []
        constraints.reserveCapacity(plan.actions.count)
        // The low bit denotes an upper bound and the other bits identify the edge.
        for action in plan.actions {
            let edgeIndex = action / 2
            guard edgeIndex < UInt64(edges.count) else { return nil }
            let edge = edges[Int(edgeIndex)]
            if action.isMultiple(of: 2) {
                guard let lower = concreteTypes[Int(edge.subtype.rawValue)] else { return nil }
                constraints.append(VariableConstraint(kind: .subtype, left: .type(lower), right: .variable(edge.supertype)))
            } else {
                guard let upper = concreteTypes[Int(edge.supertype.rawValue)] else { return nil }
                constraints.append(VariableConstraint(kind: .subtype, left: .variable(edge.subtype), right: .type(upper)))
            }
        }
        return constraints
    }
}
