@testable import CompilerCore
import Testing

private struct NominalLUBFixture {
    let types = TypeSystem()
    let box = SymbolID(rawValue: 100)
    let module = SymbolID(rawValue: 101)
    let a = SymbolID(rawValue: 102)
    let b = SymbolID(rawValue: 103)
    let unrelated = SymbolID(rawValue: 104)

    init(variance: TypeVariance = .out) {
        types.setNominalTypeParameterVariances([variance], for: box)
        types.setNominalDirectSupertypes([module], for: a)
        types.setNominalDirectSupertypes([module], for: b)
    }

    func nominal(_ symbol: SymbolID) -> TypeID {
        types.make(.classType(ClassType(classSymbol: symbol)))
    }

    func applied(_ argument: TypeArg) -> TypeID {
        types.make(.classType(ClassType(classSymbol: box, args: [argument])))
    }
}

extension TypeSystemTests {
    // Invariant and `out`-declared positions both join to a covariant
    // argument (`lub(Box<A>, Box<B>) == Box<out Module>` in kotlinc); only
    // an `in`-declared position still approximates to `Any`.
    @Test(arguments: [TypeVariance.out, .invariant, .in])
    func nominalLUBCombinesOutBoundablePositions(variance: TypeVariance) {
        let fixture = NominalLUBFixture(variance: variance)
        let types = fixture.types
        let left = fixture.applied(.invariant(fixture.nominal(fixture.a)))
        let right = fixture.applied(.invariant(fixture.nominal(fixture.b)))
        let expected = variance == .in
            ? types.anyType : fixture.applied(.out(fixture.nominal(fixture.module)))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        #expect(types.isSubtype(left, expected))
        #expect(types.isSubtype(right, expected))
        if variance != .out {
            #expect(!types.isSubtype(left, fixture.applied(.invariant(fixture.nominal(fixture.module)))))
        }
    }

    /// KUU-3919: `KSerializer<Any?>` joined with `KSerializer<out Any>` on
    /// the invariant `KSerializer<T>` must produce `KSerializer<out Any?>`
    /// (Ktor `TypeInfo.serializer()`'s `?:` branch). Previously the
    /// invariant composed projection bailed out and the join fell back to
    /// `Any`, failing the `KSerializer<out Any?>` return-type check.
    @Test
    func nominalLUBJoinsInvariantAndUseSiteOutArgument() {
        let fixture = NominalLUBFixture(variance: .invariant)
        let types = fixture.types
        let left = fixture.applied(.invariant(types.nullableAnyType))
        let right = fixture.applied(.out(types.anyType))
        let expected = fixture.applied(.out(types.nullableAnyType))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        #expect(types.isSubtype(left, expected))
        #expect(types.isSubtype(right, expected))
    }

    @Test
    func nominalLUBCombinesUseSiteOutProjections() {
        let fixture = NominalLUBFixture(variance: .invariant)
        let left = fixture.applied(.out(fixture.nominal(fixture.a)))
        let right = fixture.applied(.out(fixture.nominal(fixture.b)))
        let expected = fixture.applied(.out(fixture.nominal(fixture.module)))
        #expect(fixture.types.lub([left, right]) == expected)
        #expect(fixture.types.lub([right, left]) == expected)
    }

    @Test
    func nominalLUBKeepsUnrelatedArgumentsAtAny() {
        let fixture = NominalLUBFixture()
        let left = fixture.applied(.invariant(fixture.nominal(fixture.a)))
        let right = fixture.applied(.invariant(fixture.nominal(fixture.unrelated)))
        let expected = fixture.applied(.out(fixture.types.anyType))
        #expect(fixture.types.lub([left, right]) == expected)
        #expect(fixture.types.lub([right, left]) == expected)
        #expect(!fixture.types.isSubtype(expected, fixture.applied(.invariant(fixture.nominal(fixture.module)))))
    }

    @Test(arguments: [false, true])
    func nominalLUBPreservesInnerAndOuterNullability(nullableArgument: Bool) {
        let fixture = NominalLUBFixture()
        let types = fixture.types
        let a = fixture.nominal(fixture.a)
        let b = fixture.nominal(fixture.b)
        let module = fixture.nominal(fixture.module)
        let left = fixture.applied(.invariant(nullableArgument ? types.makeNullable(a) : a))
        let right = fixture.applied(.invariant(b))
        let expected = fixture.applied(.out(nullableArgument ? types.makeNullable(module) : module))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        #expect(types.lub([types.makeNullable(left), right]) == types.makeNullable(expected))
        #expect(types.lub([right, types.makeNullable(left)]) == types.makeNullable(expected))
        #expect(types.lub([left, right, types.nullableNothingType]) == types.makeNullable(expected))
    }

    @Test
    func nominalLUBLiftsInheritedGenericArgumentsBeforeCombining() {
        let fixture = NominalLUBFixture()
        let types = fixture.types
        let middle = SymbolID(rawValue: 105)
        let leftChild = SymbolID(rawValue: 106)
        let rightChild = SymbolID(rawValue: 107)
        for child in [middle, leftChild, rightChild] {
            let parameter = SymbolID(rawValue: child.rawValue + 100)
            let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter)))
            types.setNominalTypeParameterSymbols([parameter], for: child)
            types.setNominalTypeParameterVariances([.out], for: child)
            let parent = child == middle ? fixture.box : middle
            types.setNominalDirectSupertypes([parent], for: child)
            types.setNominalSupertypeTypeArgs([.invariant(parameterType)], for: child, supertype: parent)
        }
        let left = types.make(.classType(ClassType(classSymbol: leftChild, args: [.invariant(fixture.nominal(fixture.a))])))
        let right = types.make(.classType(ClassType(classSymbol: rightChild, args: [.invariant(fixture.nominal(fixture.b))])))
        let expected = types.make(.classType(ClassType(classSymbol: middle, args: [.out(fixture.nominal(fixture.module))])))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        #expect(types.isSubtype(left, expected))
        #expect(types.isSubtype(right, expected))
    }

    @Test(arguments: [2, TypeSystem.maxNominalLUBDepth])
    func nominalLUBCombinesNestedInstancesOfTheSameConstructor(depth: Int) {
        let fixture = NominalLUBFixture()
        var left = fixture.nominal(fixture.a)
        var right = fixture.nominal(fixture.b)
        var expected = fixture.nominal(fixture.module)
        for _ in 0 ..< depth {
            left = fixture.applied(.invariant(left))
            right = fixture.applied(.invariant(right))
            expected = fixture.applied(.out(expected))
        }
        #expect(fixture.types.lub([left, right]) == expected)
        #expect(fixture.types.lub([right, left]) == expected)
    }

    @Test
    func nominalLUBTerminatesForRecursiveGenericSupertypes() {
        let fixture = NominalLUBFixture()
        let types = fixture.types
        for child in [fixture.a, fixture.b] {
            types.setNominalDirectSupertypes([fixture.box], for: child)
            types.setNominalSupertypeTypeArgs([.invariant(fixture.nominal(child))], for: child, supertype: fixture.box)
        }
        let left = fixture.nominal(fixture.a)
        let right = fixture.nominal(fixture.b)
        let expected = fixture.applied(.out(types.anyType))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        #expect(types.isSubtype(left, expected))
        #expect(types.isSubtype(right, expected))
        #expect(types.activeNominalLUBInputs.isEmpty)
    }

    @Test
    func nominalLUBUsesSoundApproximationForDeepNesting() {
        let fixture = NominalLUBFixture()
        var left = fixture.nominal(fixture.a)
        var right = fixture.nominal(fixture.b)
        for _ in 0 ..< TypeSystem.maxNominalLUBDepth + 1 {
            left = fixture.applied(.invariant(left))
            right = fixture.applied(.invariant(right))
        }
        for inputs in [[left, right], [right, left]] {
            let result = fixture.types.lub(inputs)
            #expect(result != fixture.types.anyType)
            #expect(inputs.allSatisfy { fixture.types.isSubtype($0, result) })
            #expect(fixture.types.activeNominalLUBInputs.isEmpty)
        }
    }

    @Test
    func nominalLUBPreservesUnchangedInvariantAndContravariantPositions() {
        let fixture = NominalLUBFixture()
        let types = fixture.types
        types.setNominalTypeParameterVariances([.invariant, .in, .out], for: fixture.box)
        func applied(_ argument: TypeID, first: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: fixture.box, args: [
                .invariant(first), .invariant(types.intType), .invariant(argument),
            ])))
        }
        let left = applied(fixture.nominal(fixture.a), first: types.stringType)
        let right = applied(fixture.nominal(fixture.b), first: types.stringType)
        let expected = types.make(.classType(ClassType(classSymbol: fixture.box, args: [
            .invariant(types.stringType), .invariant(types.intType), .out(fixture.nominal(fixture.module)),
        ])))
        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
        let incompatible = applied(fixture.nominal(fixture.b), first: types.intType)
        // Differing arguments on an invariant position join covariantly
        // (`Box<out Any>` for `Box<String>` vs `Box<Int>`), matching
        // kotlinc; the identical `in` and differing `out` positions are
        // unchanged.
        let incompatibleExpected = types.make(.classType(ClassType(classSymbol: fixture.box, args: [
            .out(types.anyType), .invariant(types.intType), .out(fixture.nominal(fixture.module)),
        ])))
        #expect(types.lub([left, incompatible]) == incompatibleExpected)
        #expect(types.lub([incompatible, left]) == incompatibleExpected)
        #expect(types.isSubtype(left, incompatibleExpected))
        #expect(types.isSubtype(incompatible, incompatibleExpected))
    }

    @Test
    func nominalLUBTerminatesWhenRecursiveArgumentsGrow() {
        let fixture = NominalLUBFixture()
        let types = fixture.types
        for child in [fixture.a, fixture.b] {
            let parameter = SymbolID(rawValue: child.rawValue + 100)
            let parameterType = types.make(.typeParam(TypeParamType(symbol: parameter)))
            types.setNominalTypeParameterSymbols([parameter], for: child)
            types.setNominalTypeParameterVariances([.out], for: child)
            let expanded = types.make(.classType(ClassType(classSymbol: child, args: [
                .invariant(fixture.applied(.invariant(parameterType))),
            ])))
            types.setNominalDirectSupertypes([fixture.box], for: child)
            types.setNominalSupertypeTypeArgs([.invariant(expanded)], for: child, supertype: fixture.box)
        }
        let left = types.make(.classType(ClassType(classSymbol: fixture.a, args: [.invariant(types.stringType)])))
        let right = types.make(.classType(ClassType(classSymbol: fixture.b, args: [.invariant(types.stringType)])))
        for inputs in [[left, right], [right, left]] {
            let result = types.lub(inputs)
            guard case let .classType(joined) = types.kind(of: result) else {
                Issue.record("Expected the recursive common constructor")
                return
            }
            #expect(joined.classSymbol == fixture.box)
            #expect(inputs.allSatisfy { types.isSubtype($0, result) })
            #expect(types.activeNominalLUBInputs.isEmpty)
        }
    }
}

extension TypeSystemTests {
    @Test
    func lubUsesNullableTypeParameterUpperBoundForNonNullInputs() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        let numberSymbol = SymbolID(rawValue: 100)
        let parameterSymbol = SymbolID(rawValue: 101)
        types.numberClassSymbol = numberSymbol

        let nullableNumber = types.make(.classType(ClassType(
            classSymbol: numberSymbol,
            nullability: .nullable
        )))
        symbols.setTypeParameterUpperBounds([nullableNumber], for: parameterSymbol)

        let nullableParameter = types.make(.typeParam(TypeParamType(
            symbol: parameterSymbol,
            nullability: .nullable
        )))
        // `t ?: 1` joins `T & Any` (Kotlin's definitely-non-null view of the
        // lhs) with `Int` — the bound's non-null projection `Number`.
        let definitelyNonNullParameter = types.definitelyNonNullForm(of: nullableParameter)
        let result = types.lub([definitelyNonNullParameter, types.intType])
        let expected = types.make(.classType(ClassType(classSymbol: numberSymbol)))

        #expect(result == expected)
        // Kotlin also permits ordinary Number returns/arguments from T & Any,
        // not only the non-null LUB used by the Elvis expression.
        #expect(types.isSubtype(definitelyNonNullParameter, expected))
        #expect(!types.isSubtype(nullableParameter, expected))
    }

    @Test
    func lubExpandsTypeParameterUpperBoundsThroughCycles() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        let numberSymbol = SymbolID(rawValue: 200)
        let firstParameter = SymbolID(rawValue: 201)
        let secondParameter = SymbolID(rawValue: 202)
        types.numberClassSymbol = numberSymbol

        let firstType = types.make(.typeParam(TypeParamType(symbol: firstParameter)))
        let secondType = types.make(.typeParam(TypeParamType(symbol: secondParameter)))
        let nullableNumber = types.make(.classType(ClassType(
            classSymbol: numberSymbol,
            nullability: .nullable
        )))
        symbols.setTypeParameterUpperBounds([secondType], for: firstParameter)
        symbols.setTypeParameterUpperBounds([firstType, nullableNumber], for: secondParameter)

        let definitelyNonNullParameter = types.definitelyNonNullForm(of: firstType)
        let result = types.lub([definitelyNonNullParameter, types.intType])
        let expected = types.make(.classType(ClassType(classSymbol: numberSymbol)))

        #expect(result == expected)
        #expect(types.isSubtype(definitelyNonNullParameter, expected))
        #expect(!types.isSubtype(definitelyNonNullParameter, types.stringType))
    }

    @Test
    func definitelyNonNullCapturedUpperBoundRequiresProof() {
        let types = TypeSystem()
        let capture = types.makeCapturedType(
            parameter: SymbolID(rawValue: 250), lower: types.nothingType, upper: types.makeNullable(types.stringType)
        )
        let nullable = types.makeNullable(capture)
        let nonNull = types.definitelyNonNullForm(of: nullable)
        #expect(!types.isSubtype(nullable, types.stringType))
        #expect(types.isSubtype(nonNull, types.stringType))
        #expect(!types.isSubtype(nonNull, types.intType))
    }

    @Test
    func lubJoinsUnrelatedTypeParametersAtNullableAny() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        // Unbounded Kotlin type parameters have an implicit `Any?` upper
        // bound, so `arrayOf(k, v)` joins at `Any?` — not `Any` (KUU-2693).
        let firstType = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 300))))
        let secondType = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 301))))

        #expect(types.lub([firstType, secondType]) == types.nullableAnyType)
        #expect(types.lub([firstType, types.intType]) == types.nullableAnyType)
    }

    @Test
    func lubKeepsNullableBoundOfTypeParameter() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        let numberSymbol = SymbolID(rawValue: 400)
        let parameterSymbol = SymbolID(rawValue: 401)
        types.numberClassSymbol = numberSymbol

        let nullableNumber = types.make(.classType(ClassType(
            classSymbol: numberSymbol,
            nullability: .nullable
        )))
        symbols.setTypeParameterUpperBounds([nullableNumber], for: parameterSymbol)

        // `arrayOf(t, 1)` for `T : Number?` joins at `Number?` — the
        // parameter can hold `null` through its bound (KUU-2693).
        let parameter = types.make(.typeParam(TypeParamType(symbol: parameterSymbol)))
        let expected = types.make(.classType(ClassType(
            classSymbol: numberSymbol,
            nullability: .nullable
        )))
        #expect(types.lub([parameter, types.intType]) == expected)
    }

    @Test
    func nullableViewOfDefinitelyNonNullParameterDropsAnyConjunct() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        let parameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 500))))
        let nonNull = types.definitelyNonNullForm(of: parameter)

        // `T & Any` is definitely non-null; its nullable view is `T?` —
        // `if (t != null) t else null` joins at `T?`, not `Any?` (KUU-2693).
        #expect(types.isDefinitelyNonNull(nonNull))
        #expect(types.makeNullable(nonNull) == types.makeNullable(parameter))
    }

    @Test
    func nullNarrowedIntersectionStaysAssignableToBothBounds() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        types.symbolTable = symbols

        let parameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 600))))
        // `k == null` narrows `k` to `Nothing? & K`: assignable to `Nothing?`
        // and to `K`, but the type itself is nullable (KUU-2693).
        let narrowed = types.make(.intersection([types.nullableNothingType, parameter]))

        #expect(types.nullability(of: narrowed) == .nullable)
        #expect(!types.isDefinitelyNonNull(narrowed))
        #expect(types.isSubtype(narrowed, types.nullableNothingType))
        #expect(types.isSubtype(narrowed, parameter))
        #expect(types.lub([narrowed, types.make(.typeParam(TypeParamType(
            symbol: SymbolID(rawValue: 601)
        )))]) == types.nullableAnyType)
    }
}

extension TypeSystemTests {
    @Test(arguments: [TypeVariance.out, .invariant])
    func nominalJoinRespectsVarianceAndBranchOrder(variance: TypeVariance) {
        let types = TypeSystem()
        let result = SymbolID(rawValue: 0)
        let success = SymbolID(rawValue: 1)
        let failure = SymbolID(rawValue: 2)
        let successParameter = SymbolID(rawValue: 3)
        let returnParameter = SymbolID(rawValue: 4)
        let successArgument = types.make(.typeParam(TypeParamType(symbol: successParameter)))
        let returnArgument = types.make(.typeParam(TypeParamType(symbol: returnParameter)))
        types.setNominalTypeParameterVariances([variance], for: result)
        types.setNominalTypeParameterSymbols([successParameter], for: success)
        types.setNominalDirectSupertypes([result], for: success)
        types.setNominalDirectSupertypes([result], for: failure)
        types.setNominalSupertypeTypeArgs([.invariant(successArgument)], for: success, supertype: result)
        types.setNominalSupertypeTypeArgs([.invariant(types.nothingType)], for: failure, supertype: result)

        let successType = types.make(.classType(ClassType(classSymbol: success, args: [.invariant(returnArgument)])))
        let failureType = types.make(.classType(ClassType(classSymbol: failure, args: [])))
        let expected = types.make(.classType(ClassType(classSymbol: result, args: [.invariant(returnArgument)])))
        #expect(types.isSubtype(failureType, expected) == (variance == .out))
        // An invariant position joins the differing lifted arguments
        // covariantly: `Result<R>` ∪ `Result<Nothing>` is `Result<out R>`,
        // matching kotlinc's projection of the common supertype.
        let joined = if variance == .out {
            expected
        } else {
            types.make(.classType(ClassType(classSymbol: result, args: [.out(returnArgument)])))
        }
        #expect(types.lub([failureType, successType]) == joined)
        #expect(types.lub([successType, failureType]) == joined)
        #expect(types.lub([types.makeNullable(failureType), successType]) == types.makeNullable(joined))
    }
}

extension TypeSystemTests {
    @Test
    func covariantStarSupertypeLiftingUsesAllDeclaredUpperBounds() {
        let types = TypeSystem()
        let base = SymbolID(rawValue: 1600)
        let child = SymbolID(rawValue: 1601)
        let baseParameter = SymbolID(rawValue: 1602)
        let childParameter = SymbolID(rawValue: 1603)
        let marker = SymbolID(rawValue: 1604)
        let secondBound = SymbolID(rawValue: 1605)
        let unrelated = SymbolID(rawValue: 1606)

        func nominal(_ symbol: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol)))
        }

        types.setNominalTypeParameterSymbols([baseParameter], for: base)
        types.setNominalTypeParameterVariances([.out], for: base)
        types.setNominalTypeParameterSymbols([childParameter], for: child)
        types.setNominalTypeParameterVariances([.out], for: child)
        types.setNominalTypeParameterUpperBounds([[nominal(marker), nominal(secondBound)]], for: child)
        types.setNominalDirectSupertypes([base], for: child)
        let childParameterType = types.make(.typeParam(TypeParamType(symbol: childParameter)))
        types.setNominalSupertypeTypeArgs([.invariant(childParameterType)], for: child, supertype: base)

        let projectedChild = types.make(.classType(ClassType(classSymbol: child, args: [.star])))
        let baseWithBound = types.make(.classType(ClassType(classSymbol: base, args: [.invariant(nominal(marker))])))
        let baseWithSecondBound = types.make(.classType(ClassType(classSymbol: base, args: [.invariant(nominal(secondBound))])))
        let baseWithUnrelatedArgument = types.make(.classType(ClassType(classSymbol: base, args: [.invariant(nominal(unrelated))])))

        #expect(types.isSubtype(projectedChild, baseWithBound))
        #expect(types.isSubtype(projectedChild, baseWithSecondBound))
        #expect(!types.isSubtype(projectedChild, baseWithUnrelatedArgument))
    }
}

extension TypeSystemTests {
    @Test
    func nominalLUBUsesInvariantFallbackWhenVarianceMetadataIsMissing() {
        let types = TypeSystem()
        let box = SymbolID(rawValue: 100)
        let module = SymbolID(rawValue: 101)
        let leftArgument = SymbolID(rawValue: 102)
        let rightArgument = SymbolID(rawValue: 103)
        types.setNominalDirectSupertypes([module], for: leftArgument)
        types.setNominalDirectSupertypes([module], for: rightArgument)

        func nominal(_ symbol: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol)))
        }
        func applied(_ argument: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: box, args: [.invariant(argument)])))
        }

        let left = applied(nominal(leftArgument))
        let right = applied(nominal(rightArgument))
        let expected = types.make(.classType(ClassType(
            classSymbol: box,
            args: [.out(nominal(module))]
        )))

        #expect(types.lub([left, right]) == expected)
        #expect(types.lub([right, left]) == expected)
    }
}
