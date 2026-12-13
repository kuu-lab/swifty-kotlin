#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension ConstraintSolverTests {
    @Test func testSolutionInitStoresAllFields() {
        let sub: [TypeVarID: TypeID] = [TypeVarID(rawValue: 0): TypeID(rawValue: 5)]
        let diag = Diagnostic(
            severity: .error,
            code: "TEST",
            message: "test",
            primaryRange: nil,
            secondaryRanges: []
        )
        let solution = Solution(substitution: sub, isSuccess: false, failure: diag)
        #expect(solution.substitution[TypeVarID(rawValue: 0)] == TypeID(rawValue: 5))
        #expect(!(solution.isSuccess))
        #expect(solution.failure?.code == "TEST")
    }

    @Test func testSolveVarToVarConvergesWithoutChange() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 92)
        let t1 = TypeVarID(rawValue: 93)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t1)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
        #expect(solution.substitution[t1] == intType)
    }

    @Test func testConstraintInitWithBlameRange() {
        let blame = makeRange(start: 10, end: 20)
        let constraint = Constraint(
            kind: .equal,
            left: TypeID(rawValue: 1),
            right: TypeID(rawValue: 2),
            blameRange: blame
        )
        #expect(constraint.kind == .equal)
        #expect(constraint.blameRange == blame)
    }

    @Test func testConstraintInitWithoutBlameRange() {
        let constraint = Constraint(
            kind: .subtype,
            left: TypeID(rawValue: 1),
            right: TypeID(rawValue: 2)
        )
        #expect(constraint.blameRange == nil)
    }

    @Test func testVariableConstraintInitWithBlameRange() {
        let blame = makeRange(start: 0, end: 5)
        let vc = VariableConstraint(
            kind: .supertype,
            left: .variable(TypeVarID(rawValue: 1)),
            right: .type(TypeID(rawValue: 2)),
            blameRange: blame
        )
        #expect(vc.kind == .supertype)
        #expect(vc.blameRange == blame)
    }

    @Test func testVariableConstraintInitWithoutBlameRange() {
        let vc = VariableConstraint(
            kind: .equal,
            left: .type(TypeID(rawValue: 1)),
            right: .variable(TypeVarID(rawValue: 2))
        )
        #expect(vc.blameRange == nil)
    }

    @Test func testSolveBothBoundsUsesLowerCandidate() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 60)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveErrorCandidateReportsFailure() throws {
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 70)
        let blame = makeRange(start: 5, end: 8)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(types.errorType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("Failed to infer type variable"))
    }

    @Test func testSolveMultipleVarRelationsConverge() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 80)
        let t1 = TypeVarID(rawValue: 81)
        let t2 = TypeVarID(rawValue: 82)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .variable(t2)),
            VariableConstraint(kind: .subtype, left: .variable(t2), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1, t2], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
    }

    @Test func testTypeVarIDInvalidAndEquality() {
        #expect(TypeVarID.invalid.rawValue == -1)
        #expect(TypeVarID() == TypeVarID.invalid)
        #expect(TypeVarID().rawValue == -1)
        #expect(TypeVarID(rawValue: 0) != TypeVarID(rawValue: 1))
    }

    @Test func testConstraintOperandEquality() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let op1 = ConstraintOperand.type(intType)
        let op2 = ConstraintOperand.type(intType)
        let op3 = ConstraintOperand.variable(TypeVarID(rawValue: 1))
        let op4 = ConstraintOperand.variable(TypeVarID(rawValue: 1))

        #expect(op1 == op2)
        #expect(op3 == op4)
        #expect(op1 != op3)
    }

    @Test func testSolveSupertypeConstraintViolationReportsFailure() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 90)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .type(intType), right: .type(boolType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
    }

    @Test func testFirstRelevantBlameRangeFindsRightSideVariable() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 100)
        let blame = makeRange(start: 20, end: 25)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        #expect(solution.failure?.primaryRange == blame)
    }

    @Test func testSolveUnresolvedVariableInConstraintProducesFailure() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 60)
        let tUnknown = TypeVarID(rawValue: 99)
        let blame = makeRange(start: 1, end: 2)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(tUnknown), right: .type(intType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("unresolved variables"))
    }

    @Test func testSolveConflictingBoundsWithMixedTypeTypeConstraints() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 95)
        let blame = makeRange(start: 5, end: 8)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .type(anyType)),
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
    }

    @Test func testSolveCandidateErrorTypeFromUpperBoundsOnly() throws {
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 101)
        let blame = makeRange(start: 0, end: 1)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(types.errorType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("Failed to infer"))
    }

    @Test func testSolveRenderBoundsIncludesEmptyMarker() throws {
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 110)
        let blame = makeRange(start: 60, end: 65)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(types.errorType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)
        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("lower=[-]"))
    }
}

extension ConstraintSolverTests {
    @Test func testSolveTypeTypeFailurePlusVariableConflict() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 290)
        let blame = makeRange(start: 120, end: 125)

        // type-type constraint fails first: Bool <: Int (false)
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(boolType), right: .type(intType), blameRange: blame),
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        #expect(solution.substitution[t0] == types.errorType)
    }

    @Test func testSolvePostSubstitutionSupertypeViolation() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 295)
        let blame = makeRange(start: 130, end: 135)

        // `equal` binds t0 to intType directly (it is the only source of
        // `.equal` on a variable: an explicit type argument), bypassing the
        // lub/glb bound pool entirely. The conflict with the unrelated
        // `boolType` supertype bound therefore only surfaces in the
        // post-substitution constraint check, not as "Conflicting bounds".
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("not satisfied"))
    }

    @Test func testSolveAllVariablesGetErrorTypeOnEarlyFailure() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 300)
        let t1 = TypeVarID(rawValue: 301)
        let t2 = TypeVarID(rawValue: 302)

        // type-type constraint fails immediately; all vars should be errorType
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(boolType), right: .type(intType)),
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .equal, left: .variable(t1), right: .type(intType)),
            VariableConstraint(kind: .equal, left: .variable(t2), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0, t1, t2], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        #expect(solution.substitution[t0] == types.errorType)
        #expect(solution.substitution[t1] == types.errorType)
        #expect(solution.substitution[t2] == types.errorType)
    }

    // MARK: - Complex variable dependencies

    @Test func testSolveDiamondDependencyPattern() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 310)
        let t1 = TypeVarID(rawValue: 311)
        let t2 = TypeVarID(rawValue: 312)
        let t3 = TypeVarID(rawValue: 313)

        // Diamond: t0 → t1 → t3, t0 → t2 → t3
        // intType feeds in at t0, anyType caps at t3
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t2)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .variable(t3)),
            VariableConstraint(kind: .subtype, left: .variable(t2), right: .variable(t3)),
            VariableConstraint(kind: .subtype, left: .variable(t3), right: .type(anyType)),
        ]
        let solution = solver.solve(
            vars: [t0, t1, t2, t3],
            constraints: constraints,
            typeSystem: types
        )

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
        // t1, t2 propagated intType lower from t0
        #expect(solution.substitution[t1] == intType)
        #expect(solution.substitution[t2] == intType)
        #expect(solution.substitution[t3] == intType)
    }

    @Test func testSolveLongChainDependency() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 320)
        let t1 = TypeVarID(rawValue: 321)
        let t2 = TypeVarID(rawValue: 322)
        let t3 = TypeVarID(rawValue: 323)
        let t4 = TypeVarID(rawValue: 324)

        // Chain: intType → t0 → t1 → t2 → t3 → t4 → anyType
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .variable(t2)),
            VariableConstraint(kind: .subtype, left: .variable(t2), right: .variable(t3)),
            VariableConstraint(kind: .subtype, left: .variable(t3), right: .variable(t4)),
            VariableConstraint(kind: .subtype, left: .variable(t4), right: .type(anyType)),
        ]
        let solution = solver.solve(
            vars: [t0, t1, t2, t3, t4],
            constraints: constraints,
            typeSystem: types
        )

        #expect(solution.isSuccess)
        for v in [t0, t1, t2, t3, t4] {
            #expect(solution.substitution[v] == intType)
        }
    }

    @Test func testSolveMultipleIndependentVariableGroups() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType
        let t0 = TypeVarID(rawValue: 330)
        let t1 = TypeVarID(rawValue: 331)
        let t2 = TypeVarID(rawValue: 332)
        let t3 = TypeVarID(rawValue: 333)

        // Group 1: t0 → t1 with intType
        // Group 2: t2 → t3 with stringType
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .type(stringType), right: .variable(t2)),
            VariableConstraint(kind: .subtype, left: .variable(t2), right: .variable(t3)),
        ]
        let solution = solver.solve(
            vars: [t0, t1, t2, t3],
            constraints: constraints,
            typeSystem: types
        )

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
        #expect(solution.substitution[t1] == intType)
        #expect(solution.substitution[t2] == stringType)
        #expect(solution.substitution[t3] == stringType)
    }

    @Test func testSolveVariableDependencyWithEqualAndSubtype() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 340)
        let t1 = TypeVarID(rawValue: 341)

        // t0 == intType, t0 <: t1, t1 <: anyType
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
        #expect(solution.substitution[t1] == intType)
    }

    // MARK: - Coverage: relationOperator (private helper exposed as internal for testability)

    @Test func testRelationOperatorReturnsCorrectSymbols() {
        let solver = ConstraintSolver()
        #expect(solver.relationOperator(for: .subtype) == "<:")
        #expect(solver.relationOperator(for: .equal) == "==")
        #expect(solver.relationOperator(for: .supertype) == ":>")
    }

    // MARK: - Coverage: firstRelevantBlameRange returns nil

    @Test func testSolveBlameRangeIsNilWhenVariableOnlyOnRightOfVarVarConstraint() throws {
        // When a variable only appears on the RIGHT side of a variable-to-variable
        // constraint, the firstRelevantBlameRange helper cannot find it because
        // the first switch case (.variable(let lhs), _) matches but lhs != target.
        // This exercises the `return nil` path in firstRelevantBlameRange.
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 400)
        let t1 = TypeVarID(rawValue: 401)

        // errorType propagates from t0 → t1 through var-var relation.
        // t1 is processed first (listed first in vars), so firstRelevantBlameRange
        // searches for t1 but only finds t0 on the left of the var-var constraint.
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(types.errorType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
        ]
        let solution = solver.solve(vars: [t1, t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("Failed to infer"))
        // blameRange should be nil since firstRelevantBlameRange couldn't find t1
        #expect(failure.primaryRange == nil)
    }

    @Test func testSolveDiamondWithConflictingLeafBoundsFails() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 350)
        let t1 = TypeVarID(rawValue: 351)
        let t2 = TypeVarID(rawValue: 352)
        let blame = makeRange(start: 200, end: 205)

        // t0 → t1, t0 → t2; t1 upper-bounded by boolType, t2 lower-bounded by intType
        // t0 gets propagated lower intType from t2 and upper boolType from t1 → conflict
        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t2), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(boolType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t2)),
        ]
        let solution = solver.solve(vars: [t0, t1, t2], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.code == "KSWIFTK-TYPE-0001")
    }
}
#endif
