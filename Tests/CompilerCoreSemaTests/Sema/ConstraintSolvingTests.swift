@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstraintSolverTests {
    func makeDeps() -> (solver: ConstraintSolver, types: TypeSystem) {
        (ConstraintSolver(), TypeSystem())
    }

    @Test func testSolveInitializesSubstitutionForAllVariables() {
        let (solver, types) = makeDeps()
        let vars = [TypeVarID(rawValue: 1), TypeVarID(rawValue: 2), TypeVarID(rawValue: 1)]
        let constraints: [Constraint] = []

        let solution = solver.solve(vars: vars, constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
        #expect(solution.substitution[vars[0]] == types.errorType)
        #expect(solution.substitution[vars[1]] == types.errorType)
        #expect(Set(solution.substitution.keys) == Set(vars))
    }

    @Test func testSolveSupportsSubtypeEqualAndSupertypeConstraints() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let nullableAny = types.nullableAnyType

        let constraints = [
            Constraint(kind: .subtype, left: intType, right: nullableAny),
            Constraint(kind: .equal, left: boolType, right: boolType),
            Constraint(kind: .supertype, left: nullableAny, right: intType),
        ]

        let solution = solver.solve(
            vars: [TypeVarID(rawValue: 3)],
            constraints: constraints,
            typeSystem: types
        )

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
    }

    @Test func testSolveReturnsFailureDiagnosticForUnsatisfiedConstraint() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let variable = TypeVarID(rawValue: 4)
        let blameRange = makeRange(start: 2, end: 5)

        let solution = solver.solve(
            vars: [variable],
            constraints: [Constraint(kind: .subtype, left: boolType, right: intType, blameRange: blameRange)],
            typeSystem: types
        )

        #expect(!(solution.isSuccess))
        #expect(solution.substitution[variable] == types.errorType)
        #expect(solution.failure?.severity == .error)
        #expect(solution.failure?.code == "KSWIFTK-TYPE-0001")
        #expect(solution.failure?.primaryRange == blameRange)
        #expect(solution.failure?.message == "Type constraint could not be satisfied.")
        let argument = solver.solve(
            vars: [variable],
            constraints: [VariableConstraint(
                kind: .supertype, left: .type(boolType), right: .type(intType),
                blameRange: blameRange, origin: .callArgument
            )],
            typeSystem: types
        )
        #expect(!argument.isSuccess)
        #expect(argument.failure?.code == "KSWIFTK-SEMA-0473")
        #expect(argument.failure?.message == "Argument type mismatch.")
        #expect(argument.failure?.primaryRange == blameRange)
    }

    @Test func testSolveVariableConstraintsBindsTypeVariablesFromEqualityAndBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 10)
        let t1 = TypeVarID(rawValue: 11)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .supertype, left: .variable(t1), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.failure == nil)
        #expect(solution.substitution[t0] == intType)
        #expect(solution.substitution[t1] == intType)
    }

    @Test func testSolveVariableToVariableRelationPropagatesBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 20)
        let t1 = TypeVarID(rawValue: 21)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .variable(t1)),
            VariableConstraint(kind: .subtype, left: .variable(t1), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0, t1], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolvePostSubstitutionConstraintVerificationFailure() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 30)
        let blame = makeRange(start: 0, end: 3)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .equal, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.code == "KSWIFTK-TYPE-0001")
        // With corrected intersection subtype rules (P5-97), the solver now detects
        // the conflict at the bound-checking phase rather than post-substitution.
        #expect(failure.message.contains("not satisfied") || failure.message.contains("not a subtype"))
    }

    @Test func testSolveSupertypeConstraintKindSatisfaction() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 40)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
            VariableConstraint(kind: .supertype, left: .type(anyType), right: .variable(t0)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveOnlyUpperBoundsUsesGLB() {
        let (solver, types) = makeDeps()
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 50)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] != nil)
    }

    @Test func testSolveVariableConstraintsFailsOnConflictingBounds() throws {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 12)
        let blame = makeRange(start: 9, end: 12)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(boolType), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.code == "KSWIFTK-TYPE-0001")
        #expect(failure.primaryRange == blame)
        #expect(failure.message.contains("Conflicting bounds for type variable #12"))
        #expect(solution.substitution[t0] == types.errorType)
    }

    @Test func testSolveSupertypeConstraintAddsLowerBound() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 31)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .supertype, left: .variable(t0), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveFailsWhenCandidateIsErrorType() throws {
        let (solver, types) = makeDeps()
        let t0 = TypeVarID(rawValue: 41)
        let blame = makeRange(start: 40, end: 45)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(types.errorType), right: .variable(t0), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        let failure = try #require(solution.failure)
        #expect(failure.message.contains("Failed to infer"))
    }

    @Test func testSolveResolvesVariableWithOnlyUpperBound() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 51)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(intType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveResolvesVariableWithCompatibleLowerAndUpperBounds() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let t0 = TypeVarID(rawValue: 61)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .variable(t0), right: .type(anyType)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testConstraintOperandEquatable() {
        let a: ConstraintOperand = .type(TypeID(rawValue: 1))
        let b: ConstraintOperand = .type(TypeID(rawValue: 1))
        let c: ConstraintOperand = .variable(TypeVarID(rawValue: 2))
        #expect(a == b)
        #expect(a != c)
    }

    @Test func testSolveDuplicateBoundsAreDeduped() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let t0 = TypeVarID(rawValue: 70)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0)),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(solution.isSuccess)
        #expect(solution.substitution[t0] == intType)
    }

    @Test func testSolveBlameRangeFromRightSideVariable() {
        let (solver, types) = makeDeps()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let t0 = TypeVarID(rawValue: 80)
        let blame = makeRange(start: 50, end: 55)

        let constraints: [VariableConstraint] = [
            VariableConstraint(kind: .subtype, left: .type(intType), right: .type(boolType), blameRange: blame),
            VariableConstraint(kind: .subtype, left: .type(intType), right: .variable(t0), blameRange: blame),
        ]
        let solution = solver.solve(vars: [t0], constraints: constraints, typeSystem: types)

        #expect(!(solution.isSuccess))
        #expect(solution.failure?.primaryRange == blame)
    }
}

extension ConstraintSolverTests {

    @Test func dependentBoundsPreserveCalleeAndInferredTypes() throws {
        let ctx = try semaContext(
            from: """
            fun <R, T : R, V : T> relay(value: V): R = value
            fun accepted(value: Int): Number = relay(value)
            """,
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let relay = try #require(ctx.symbol("relay"))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            return sema.bindings.callBinding(for: id)?.chosenCallee == relay ? id : nil
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let int = sema.types.make(.primitive(.int, .nonNull))
        #expect(sema.bindings.exprType(for: call) == int)
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [int, int, int])
    }

    @Test func dependentBoundsPreserveUpperBoundDiagnostic() throws {
        _ = try semaContext(
            from: """
            interface Marker
            fun <R : Marker, T : R, V : T> relay(value: V): R = value
            fun rejected(value: Int) = relay(value)
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND", containing: "Type argument does not satisfy upper bound constraint.")],
            includeStdlib: false
        )
    }
}

