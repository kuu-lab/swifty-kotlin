#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct DataFlowAnalyzerTests {
    // MARK: - VariableFlowState

    @Test
    func testVariableFlowStateEquality() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let state1 = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)
        let state2 = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)
        let state3 = VariableFlowState(possibleTypes: [intType], nullability: .nullable, isStable: true)
        #expect(state1 == state2)
        #expect(state1 != state3)
    }

    @Test
    func testVariableFlowStateStableFlag() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let stable = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)
        let unstable = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: false)
        #expect(stable != unstable)
    }

    // MARK: - DataFlowState

    @Test
    func testDataFlowStateDefaultIsEmpty() {
        let state = DataFlowState()
        #expect(state.variables.isEmpty)
    }

    @Test
    func testDataFlowStateWithVariables() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sym = SymbolID(rawValue: 0)
        let flow = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)
        let state = DataFlowState(variables: [sym: flow])
        #expect(state.variables.count == 1)
        #expect(state.variables[sym] == flow)
    }

    @Test
    func testDataFlowStateEquality() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sym = SymbolID(rawValue: 0)
        let flow = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)
        let s1 = DataFlowState(variables: [sym: flow])
        let s2 = DataFlowState(variables: [sym: flow])
        #expect(s1 == s2)
    }

    // MARK: - WhenBranchSummary

    @Test
    func testWhenBranchSummaryDefaults() {
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: false)
        #expect(!summary.hasElse)
        #expect(!summary.hasNullCase)
        #expect(!summary.hasTrueCase)
        #expect(!summary.hasFalseCase)
    }

    @Test
    func testWhenBranchSummaryWithElse() {
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: true)
        #expect(summary.hasElse)
    }

    @Test
    func testWhenBranchSummaryWithNullCase() {
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasNullCase: true)
        #expect(summary.hasNullCase)
    }

    @Test
    func testWhenBranchSummaryWithTrueFalse() {
        let summary = WhenBranchSummary(
            coveredSymbols: [],
            hasElse: false,
            hasTrueCase: true,
            hasFalseCase: true
        )
        #expect(summary.hasTrueCase)
        #expect(summary.hasFalseCase)
    }

    @Test
    func testWhenBranchSummaryAutoDetectsTrueFalseFromCoveredSymbols() {
        // WhenBranchSummary.init hardcodes InternedString(rawValue: 1) as "true"
        // and InternedString(rawValue: 2) as "false" (see DataFlowAnalysis.swift:38-39).
        // This test verifies that auto-detection logic.
        let trueStr = InternedString(rawValue: 1)
        let falseStr = InternedString(rawValue: 2)
        let summary = WhenBranchSummary(coveredSymbols: [trueStr, falseStr], hasElse: false)
        #expect(summary.hasTrueCase)
        #expect(summary.hasFalseCase)

        // Verify explicit parameters override auto-detection
        let overridden = WhenBranchSummary(
            coveredSymbols: [trueStr, falseStr],
            hasElse: false,
            hasTrueCase: false,
            hasFalseCase: false
        )
        #expect(!overridden.hasTrueCase)
        #expect(!overridden.hasFalseCase)
    }

    // MARK: - ConditionBranch

    @Test
    func testConditionBranchEquality() {
        let base = DataFlowState()
        let branch1 = ConditionBranch(trueState: base, falseState: base)
        let branch2 = ConditionBranch(trueState: base, falseState: base)
        #expect(branch1 == branch2)
    }

    @Test
    func testNullComparisonAndBooleanLiteralNegationPreserveBranchFacts() {
        let analyzer = DataFlowAnalyzer()
        let (sema, symbols, types, interner) = makeSemaModule()
        let range = makeRange()
        let name = interner.intern("value")
        let symbol = symbols.define(kind: .local, name: name, fqName: [name], declSite: nil, visibility: .private)
        let nullableInt = types.makeNullable(types.intType)
        let locals: LocalBindings = [name: (nullableInt, symbol, false, true)]
        let arena = ASTArena()
        let reference = arena.appendExpr(.nameRef(name, range))
        let null = arena.appendExpr(.nullLiteral(range))
        let condition = arena.appendExpr(.binary(op: .equal, lhs: reference, rhs: null, range: range))
        sema.bindings.bindExprType(condition, type: types.booleanType)
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let scope = FunctionScope(parent: nil, symbols: symbols)

        func branch(_ id: ExprID) -> ConditionBranch {
            analyzer.branchOnCondition(id, base: DataFlowState(), locals: locals,
                                       ast: ast, sema: sema, interner: interner, scope: scope)
        }
        let original = branch(condition)
        #expect(original.trueState.variables[symbol]?.valueFacts.possibleValues == [.null])
        #expect(original.falseState.variables[symbol]?.nullability == .nonNull)
        #expect(original.falseState.variables[symbol]?.valueFacts.excludedValues.contains(.null) == true)
        let negation = branch(arena.appendExpr(.unaryExpr(op: .not, operand: condition, range: range)))
        #expect(negation.trueState == original.falseState)
        #expect(negation.falseState == original.trueState)

        let comparisons: [(BinaryOp, Bool, Bool)] = [
            (.equal, true, true), (.equal, false, false),
            (.notEqual, true, false), (.notEqual, false, true),
            (.identityEqual, true, true), (.identityEqual, false, false),
            (.notIdentityEqual, true, false), (.notIdentityEqual, false, true),
        ]
        for (op, value, keepsOriginal) in comparisons {
            let literal = arena.appendExpr(.boolLiteral(value, range))
            for (lhs, rhs) in [(condition, literal), (literal, condition)] {
                let result = branch(arena.appendExpr(.binary(op: op, lhs: lhs, rhs: rhs, range: range)))
                #expect(result.trueState == (keepsOriginal ? original.trueState : original.falseState))
                #expect(result.falseState == (keepsOriginal ? original.falseState : original.trueState))
            }
        }
    }

    // MARK: - Merge

    @Test
    func testMergeEmptyStates() {
        let analyzer = DataFlowAnalyzer()
        let lhs = DataFlowState()
        let rhs = DataFlowState()
        let result = analyzer.merge(lhs, rhs)
        #expect(result.variables.isEmpty)
    }

    @Test
    func testMergeOnlyKeepsSharedSymbols() {
        let analyzer = DataFlowAnalyzer()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sym1 = SymbolID(rawValue: 0)
        let sym2 = SymbolID(rawValue: 1)
        let flow = VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)

        let lhs = DataFlowState(variables: [sym1: flow, sym2: flow])
        let rhs = DataFlowState(variables: [sym1: flow])
        let result = analyzer.merge(lhs, rhs)
        #expect(result.variables.count == 1)
        #expect(result.variables[sym1] != nil)
        #expect(result.variables[sym2] == nil)
    }

    @Test
    func testMergeUnionsPossibleTypes() throws {
        let analyzer = DataFlowAnalyzer()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType
        let sym = SymbolID(rawValue: 0)

        let lhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)])
        let rhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [stringType], nullability: .nonNull, isStable: true)])
        let result = analyzer.merge(lhs, rhs)
        #expect(result.variables[sym]?.possibleTypes.count == 2)
        #expect(result.variables[sym]?.possibleTypes.contains(intType) == true)
        #expect(result.variables[sym]?.possibleTypes.contains(stringType) == true)
    }

    @Test
    func testMergeNullabilityIsNullableIfEitherIsNullable() {
        let analyzer = DataFlowAnalyzer()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sym = SymbolID(rawValue: 0)

        let lhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)])
        let rhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [intType], nullability: .nullable, isStable: true)])
        let result = analyzer.merge(lhs, rhs)
        #expect(result.variables[sym]?.nullability == .nullable)
    }

    @Test
    func testMergeStabilityIsFalseIfEitherUnstable() throws {
        let analyzer = DataFlowAnalyzer()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sym = SymbolID(rawValue: 0)

        let lhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: true)])
        let rhs = DataFlowState(variables: [sym: VariableFlowState(possibleTypes: [intType], nullability: .nonNull, isStable: false)])
        let result = analyzer.merge(lhs, rhs)
        #expect(result.variables[sym]?.isStable == false)
    }

    // MARK: - isWhenExhaustive

    @Test
    func testIsWhenExhaustiveWithElseReturnsTrue() {
        let analyzer = DataFlowAnalyzer()
        let (sema, _, types, _) = makeSemaModule()
        let intType = types.make(.primitive(.int, .nonNull))
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: true)
        #expect(analyzer.isWhenExhaustive(subjectType: intType, branches: summary, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveBooleanNonNull() {
        let analyzer = DataFlowAnalyzer()
        let (sema, _, types, _) = makeSemaModule()
        let boolType = types.make(.primitive(.boolean, .nonNull))

        let incomplete = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasTrueCase: true, hasFalseCase: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: boolType, branches: incomplete, sema: sema))

        let complete = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasTrueCase: true, hasFalseCase: true)
        #expect(analyzer.isWhenExhaustive(subjectType: boolType, branches: complete, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveBooleanNullable() {
        let analyzer = DataFlowAnalyzer()
        let (sema, _, types, _) = makeSemaModule()
        let nullableBool = types.make(.primitive(.boolean, .nullable))

        let withoutNull = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasTrueCase: true, hasFalseCase: true)
        #expect(!analyzer.isWhenExhaustive(subjectType: nullableBool, branches: withoutNull, sema: sema))

        let withNull = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasNullCase: true, hasTrueCase: true, hasFalseCase: true)
        #expect(analyzer.isWhenExhaustive(subjectType: nullableBool, branches: withNull, sema: sema))
        #expect(analyzer.isWhenExhaustive(
            subjectType: nullableBool, branches: withoutNull, sema: sema,
            valueFacts: DataFlowValueFacts(excludedValues: [.null])
        ))
        let trueOnly = WhenBranchSummary(coveredSymbols: [], hasElse: false, hasTrueCase: true, hasFalseCase: false)
        #expect(analyzer.isWhenExhaustive(
            subjectType: nullableBool, branches: trueOnly, sema: sema,
            valueFacts: DataFlowValueFacts(possibleValues: [.boolean(true)])
        ))
        #expect(!analyzer.isWhenExhaustive(
            subjectType: nullableBool, branches: trueOnly, sema: sema,
            valueFacts: DataFlowValueFacts(possibleValues: [.boolean(true), .boolean(false)])
        ))
        let platformBool = types.make(.primitive(.boolean, .platformType))
        #expect(!analyzer.isWhenExhaustive(subjectType: platformBool, branches: withNull, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveNonBoolNonClassReturnsFalse() {
        let analyzer = DataFlowAnalyzer()
        let (sema, _, types, _) = makeSemaModule()
        let intType = types.make(.primitive(.int, .nonNull))
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: intType, branches: summary, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveNullableAnyReturnsFalse() {
        let analyzer = DataFlowAnalyzer()
        let (sema, _, types, _) = makeSemaModule()
        let summary = WhenBranchSummary(coveredSymbols: [], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: types.nullableAnyType, branches: summary, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveEnumClass() {
        let analyzer = DataFlowAnalyzer()
        let (sema, symbols, types, interner) = makeSemaModule()

        let enumName = interner.intern("Color")
        let enumSym = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public)

        let redName = interner.intern("RED")
        let greenName = interner.intern("GREEN")
        let blueName = interner.intern("BLUE")

        _ = symbols.define(kind: .field, name: redName, fqName: [enumName, redName], declSite: nil, visibility: .public)
        _ = symbols.define(kind: .field, name: greenName, fqName: [enumName, greenName], declSite: nil, visibility: .public)
        _ = symbols.define(kind: .field, name: blueName, fqName: [enumName, blueName], declSite: nil, visibility: .public)
        let delegatedPropertyName = interner.intern("label")
        let delegatedProperty = symbols.define(
            kind: .property,
            name: delegatedPropertyName,
            fqName: [enumName, delegatedPropertyName],
            declSite: nil,
            visibility: .public
        )
        let delegateStorageName = interner.intern("$delegate_label")
        let delegateStorage = symbols.define(
            kind: .field,
            name: delegateStorageName,
            fqName: [enumName, delegateStorageName],
            declSite: nil,
            visibility: .private
        )
        symbols.setDelegateStorageSymbol(delegateStorage, for: delegatedProperty)

        let enumType = types.make(.classType(ClassType(classSymbol: enumSym)))

        // Missing BLUE
        let incomplete = WhenBranchSummary(coveredSymbols: [redName, greenName], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: enumType, branches: incomplete, sema: sema))

        // All entries covered
        let complete = WhenBranchSummary(coveredSymbols: [redName, greenName, blueName], hasElse: false)
        #expect(analyzer.isWhenExhaustive(subjectType: enumType, branches: complete, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveNullableEnumClass() {
        let analyzer = DataFlowAnalyzer()
        let (sema, symbols, types, interner) = makeSemaModule()

        let enumName = interner.intern("Status")
        let enumSym = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public)
        let okName = interner.intern("OK")
        _ = symbols.define(kind: .field, name: okName, fqName: [enumName, okName], declSite: nil, visibility: .public)

        let nullableEnumType = types.make(.classType(ClassType(classSymbol: enumSym, nullability: .nullable)))

        // All entries but no null case
        let withoutNull = WhenBranchSummary(coveredSymbols: [okName], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: nullableEnumType, branches: withoutNull, sema: sema))

        // All entries and null case
        let withNull = WhenBranchSummary(coveredSymbols: [okName], hasElse: false, hasNullCase: true)
        #expect(analyzer.isWhenExhaustive(subjectType: nullableEnumType, branches: withNull, sema: sema))
        #expect(analyzer.isWhenExhaustive(
            subjectType: nullableEnumType, branches: withoutNull, sema: sema,
            valueFacts: DataFlowValueFacts(excludedValues: [.null])
        ))
    }

    @Test
    func testIsWhenExhaustiveSealedClass() {
        let analyzer = DataFlowAnalyzer()
        let (sema, symbols, types, interner) = makeSemaModule()

        let sealedName = interner.intern("Result")
        let sealedSym = symbols.define(
            kind: .class, name: sealedName, fqName: [sealedName],
            declSite: nil, visibility: .public, flags: .sealedType
        )

        let successName = interner.intern("Success")
        let failureName = interner.intern("Failure")
        let successSym = symbols.define(kind: .class, name: successName, fqName: [successName], declSite: nil, visibility: .public)
        let failureSym = symbols.define(kind: .class, name: failureName, fqName: [failureName], declSite: nil, visibility: .public)
        symbols.setDirectSupertypes([sealedSym], for: successSym)
        symbols.setDirectSupertypes([sealedSym], for: failureSym)

        let sealedType = types.make(.classType(ClassType(classSymbol: sealedSym)))

        // Missing Failure
        let incomplete = WhenBranchSummary(coveredSymbols: [successName], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: sealedType, branches: incomplete, sema: sema))

        // All subtypes
        let complete = WhenBranchSummary(coveredSymbols: [successName, failureName], hasElse: false)
        #expect(analyzer.isWhenExhaustive(subjectType: sealedType, branches: complete, sema: sema))
    }

    @Test
    func testIsWhenExhaustiveNullableSealedClass() {
        let analyzer = DataFlowAnalyzer()
        let (sema, symbols, types, interner) = makeSemaModule()

        let sealedName = interner.intern("R")
        let sealedSym = symbols.define(
            kind: .class, name: sealedName, fqName: [sealedName],
            declSite: nil, visibility: .public, flags: .sealedType
        )
        let subName = interner.intern("S")
        let subSym = symbols.define(kind: .class, name: subName, fqName: [subName], declSite: nil, visibility: .public)
        symbols.setDirectSupertypes([sealedSym], for: subSym)

        let nullableSealedType = types.make(.classType(ClassType(classSymbol: sealedSym, nullability: .nullable)))

        let withoutNull = WhenBranchSummary(coveredSymbols: [subName], hasElse: false)
        #expect(!analyzer.isWhenExhaustive(subjectType: nullableSealedType, branches: withoutNull, sema: sema))

        let withNull = WhenBranchSummary(coveredSymbols: [subName], hasElse: false, hasNullCase: true)
        #expect(analyzer.isWhenExhaustive(subjectType: nullableSealedType, branches: withNull, sema: sema))
    }
}

// MARK: - List<String> + String plus-operator inference

// Targets: TypeCheck/ExprTypeChecker+BinaryAndFlowInference.swift

extension DataFlowAndSemaRegressionTests {

    // MARK: - Shared Sema context

    private static let sharedSources: [String] = [
        """
        package sample0
        fun main() {
            val items: List<String> = listOf("a", "b")
            val x: List<String> = items + "x"
            println(x)
        }
        """,
        """
        package sample1
        data class Meta(val tags: List<String> = emptyList())

        fun addTag(meta: Meta, tag: String): Meta =
            meta.copy(tags = meta.tags + tag)

        fun main() {
            println(addTag(Meta(), "x").tags)
        }
        """,
        """
        package sample2
        fun main() {
            val greeting: String = "hi" + "there"
            println(greeting)
        }
        """
    ]

    private func sharedCtx() throws -> (CompilationContext, [String]) {
        var result: (CompilationContext, [String])?
        try withTemporaryFiles(contents: Self.sharedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            result = (ctx, paths)
        }
        return try #require(result)
    }
    // DEBT-DIFF-006: `someList + "x"` where someList is a List<String> was
    // misinterpreted as string concatenation (`Any.toString() + String`)
    // whenever the RHS happened to be a String, because the string-concat
    // short-circuit (`isString(lhs) || isString(rhs)`) ran before the
    // List/Sequence plus/minus fallback check. This is a plain type-inference
    // bug, independent of data classes, `copy()`, or objects: any
    // `List<String> + String` expression (element type coincides with the
    // RHS's type) was affected. Fixed by reordering the two checks so the
    // collection fallback (which only looks at the LHS's static type) runs
    // first.
    //
    // All three shared sources are checked by this one test:
    // - sample0: the plain `List<String> + String` case above.
    // - sample1: the same bug via a data-class `copy()` named argument with no
    //   intermediate local, matching the exact shape that reaches
    //   `PluginRegistry.update`'s lambda body in
    //   Tests/SharedFixtures/Kotlin/compiler_plugin_api.kt (`m.registeredExtensions +
    //   "$kind:$name"`, `m.generatedModules + moduleName`, etc.).
    // - sample2: control — plain `String + String` concatenation must keep
    //   inferring String; the fix only reorders the check relative to
    //   List/Sequence-typed receivers.
    @Test func testListOfStringPlusStringInfersListNotString() throws {
        let (ctx, paths) = try sharedCtx()
        let diagnostics = paths.flatMap { diagnosticsForPath($0, in: ctx) }
        #expect(diagnostics.isEmpty, "Unexpected diagnostics: \(diagnostics.map(\.code))")
    }
}
#endif
