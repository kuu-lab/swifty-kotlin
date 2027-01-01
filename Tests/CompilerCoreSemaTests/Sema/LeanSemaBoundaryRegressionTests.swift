@testable import CompilerCore
import Testing

@Suite("Compound contextual argument Lean migration")
struct CompoundContextualArgumentPlannerTests {
    private typealias Planner = LeanCompoundContextualArgumentPlanner
    private typealias CandidateFacts = Planner.CandidateFacts
    private typealias ProjectionFact = Planner.ProjectionFact

    private func concreteCandidate(
        _ type: TypeID,
        projections: [ProjectionFact] = [],
        hasConcreteExpectedType: Bool = true,
        hasClassTypePair: Bool = true
    ) -> CandidateFacts {
        CandidateFacts(
            hasUnarySignature: true,
            hasParameterType: true,
            typeVariableFree: true,
            hasConcreteExpectedType: hasConcreteExpectedType,
            hasClassTypePair: hasClassTypePair,
            expectedType: type,
            projections: projections
        )
    }

    @Test("Retry gate requires an inferable Nothing/error value, candidates, and a failed original resolution")
    func retryGateConditions() {
        let retry = Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: false
        )
        #expect(retry.eligible)
        #expect(retry.shouldRetry)

        #expect(!Planner.gate(
            isInferableNestedCall: false,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: false,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: false,
            originalResolutionClean: false
        ).shouldRetry)
        #expect(!Planner.gate(
            isInferableNestedCall: true,
            originalIsError: false,
            originalContainsNothing: true,
            hasCandidates: true,
            originalResolutionClean: true
        ).shouldRetry)
        #expect(Planner.gate(
            isInferableNestedCall: true,
            originalIsError: true,
            originalContainsNothing: false,
            hasCandidates: true,
            originalResolutionClean: false
        ).shouldRetry)
    }

    @Test("Equal expected type IDs converge while distinct IDs remain ambiguous")
    func expectedTypeConvergence() {
        let first = TypeID(rawValue: 71)
        let second = TypeID(rawValue: 72)

        let converged = Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(first), concreteCandidate(first)]
        )
        #expect(converged.hasUniqueExpected)
        #expect(converged.expectedType == first)

        let ambiguous = Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(first), concreteCandidate(second)]
        )
        #expect(!ambiguous.hasUniqueExpected)
        #expect(ambiguous.expectedType == nil)
    }

    @Test("Nothing accepts non-star projection mismatch; equality and star rules stay structural")
    func projectionCompatibility() {
        let type = TypeID(rawValue: 73)
        let nothingMismatch = ProjectionFact(
            original: .invariant,
            expected: .out,
            payloadContainsNothing: true,
            projectionsEqual: false
        )
        #expect(Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [nothingMismatch])]
        ).expectedType == type)

        let plainMismatch = ProjectionFact(
            original: .invariant,
            expected: .out,
            payloadContainsNothing: false,
            projectionsEqual: false
        )
        #expect(!Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [plainMismatch])]
        ).hasUniqueExpected)

        let exactMismatchShape = ProjectionFact(
            original: .out,
            expected: .out,
            payloadContainsNothing: false,
            projectionsEqual: true
        )
        #expect(Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [exactMismatchShape])]
        ).expectedType == type)

        let starNothingMismatch = ProjectionFact(
            original: .star,
            expected: .invariant,
            payloadContainsNothing: true,
            projectionsEqual: false
        )
        #expect(!Planner.expectedPlan(
            originalIsError: false,
            candidates: [concreteCandidate(type, projections: [starNothingMismatch])]
        ).hasUniqueExpected)
    }

    @Test("Error original types use the parameter type without concrete projection facts")
    func errorOriginalBypassesProjectionMatch() {
        let type = TypeID(rawValue: 74)
        let candidate = CandidateFacts(
            hasUnarySignature: true,
            hasParameterType: true,
            typeVariableFree: true,
            hasConcreteExpectedType: false,
            hasClassTypePair: false,
            expectedType: type,
            projections: []
        )
        let plan = Planner.expectedPlan(originalIsError: true, candidates: [candidate])
        #expect(plan.hasUniqueExpected)
        #expect(plan.expectedType == type)
    }

    @Test("Diagnostic restoration requires a recovered type that is or contains an error")
    func diagnosticRestoreConditions() {
        #expect(Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: true,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
        #expect(Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: false,
            recoveredContainsError: true,
            hasRemovedDiagnostics: true
        ))
        #expect(!Planner.shouldRestoreDiagnostics(
            retryEmittedError: false,
            recoveredIsError: false,
            recoveredContainsError: false,
            hasRemovedDiagnostics: true
        ))
    }
}

@Suite("Range source-backed member resolution")
struct RangeSourceBackedMemberResolutionTests {
    private typealias Planner = LeanRangeSourceMemberResolutionPlanner
    private typealias PrimitiveType = LeanRangeSourceMemberResolutionPlanner.PrimitiveType

    private func resolve(
        hasClassType: Bool = false,
        nominalKind: MemberDispatchReceiverKind? = nil,
        isRangeExpr: Bool = true,
        allowSyntacticRangeExpression: Bool = false,
        isFloatingPointRangeExpr: Bool = false,
        isCharRangeExpr: Bool = false,
        isULongRangeExpr: Bool = false,
        isUIntRangeExpr: Bool = false,
        primitiveType: PrimitiveType = .none,
        isDownTo: Bool = false
    ) -> LeanRangeSourceMemberResolution {
        Planner.resolve(
            hasClassType: hasClassType,
            nominalKind: nominalKind,
            isRangeExpr: isRangeExpr,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: isFloatingPointRangeExpr,
            isCharRangeExpr: isCharRangeExpr,
            isULongRangeExpr: isULongRangeExpr,
            isUIntRangeExpr: isUIntRangeExpr,
            primitiveType: primitiveType,
            isDownTo: isDownTo
        )
    }

    @Test("Nominal class receiver kind wins over syntax and scalar type evidence")
    func nominalClassPriority() {
        let result = resolve(
            hasClassType: true,
            nominalKind: .longRange,
            isFloatingPointRangeExpr: true,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == .longRange)
        #expect(result.receiverKind == .longRange)
        #expect(result.lookupTypeKind == .longRange)
    }

    @Test("A non-range class receiver does not use the scalar syntactic fallback")
    func userDefinedRangeClassSuppression() {
        let result = resolve(
            hasClassType: true,
            nominalKind: nil,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == nil)
        #expect(result.receiverKind == nil)
        #expect(result.lookupTypeKind == nil)
    }

    @Test("Syntactic range evidence is gated and floating point ranges are excluded")
    func syntacticGateAndFloatingPointExclusion() {
        #expect(resolve(isRangeExpr: false, primitiveType: .int).lookupTypeKind == nil)
        #expect(resolve(
            isRangeExpr: false,
            allowSyntacticRangeExpression: true,
            primitiveType: .int
        ).lookupTypeKind == .intRange)
        #expect(resolve(isFloatingPointRangeExpr: true, primitiveType: .int).lookupTypeKind == nil)
    }

    @Test("Unsigned range markers precede signed primitive fallback types")
    func unsignedPriority() {
        #expect(resolve(isULongRangeExpr: true, primitiveType: .int).lookupTypeKind == .ulongRange)
        #expect(resolve(isUIntRangeExpr: true, primitiveType: .long).lookupTypeKind == .uintRange)
        #expect(resolve(primitiveType: .ulong).lookupTypeKind == .ulongRange)
        #expect(resolve(primitiveType: .uint).lookupTypeKind == .uintRange)
    }

    @Test("downTo promotes range lookup types to progression types")
    func downToProgressionPromotion() {
        let intResult = resolve(primitiveType: .int, isDownTo: true)
        #expect(intResult.markerKind == .intRange)
        #expect(intResult.receiverKind == .intProgression)
        #expect(intResult.lookupTypeKind == .intProgression)

        let uintResult = resolve(isUIntRangeExpr: true, primitiveType: .uint, isDownTo: true)
        #expect(uintResult.markerKind == .uintRange)
        #expect(uintResult.receiverKind == .uintProgression)
        #expect(uintResult.lookupTypeKind == .uintProgression)
    }

    @Test("Lookup type selection rejects collection-like receiver kinds")
    func lookupTypeRejectsNonRangeKinds() {
        let result = resolve(hasClassType: true, nominalKind: .iterable)
        #expect(result.markerKind == .iterable)
        #expect(result.receiverKind == .iterable)
        #expect(result.lookupTypeKind == nil)
    }

}

@Suite
struct TypeVariableContainmentTests {
    @Test func findsVariablesInProjectedAndEnclosingTypeArguments() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let nominal = SymbolID(rawValue: 2)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: parameter,
            capture: CapturedTypeBounds(
                identity: 1, lower: types.nothingType, upper: variable, writeForbidden: true
            )
        )))
        let distinct = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 3))))
        let capturedDistinct = types.make(.typeParam(TypeParamType(
            symbol: SymbolID(rawValue: 3),
            capture: CapturedTypeBounds(
                identity: 2, lower: types.nothingType, upper: distinct, writeForbidden: true
            )
        )))
        let concrete = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star, .in(captured), .out(distinct)]
        )))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.out(variable)]
        )))
        let reflective = types.makeKClassType(argument: enclosing)
        let intersection = types.make(.intersection([concrete, reflective]))

        let containing = [variable, enclosing, reflective, intersection] + [
            TypeArg.invariant(variable), .in(variable), .out(variable),
        ].map { types.make(.classType(ClassType(classSymbol: nominal, args: [$0]))) }
        for type in containing {
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        for type in [captured, distinct, capturedDistinct, concrete, types.anyType, TypeID.invalid] {
            #expect(!resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        #expect(!resolver.containsTypeVariable(intersection, typeVarBySymbol: [:], typeSystem: types))
    }

    @Test func compoundRootsWithoutChildIDsUseTheSameContainmentRule() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let nominal = SymbolID(rawValue: 2)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let plain = types.make(.classType(ClassType(classSymbol: nominal)))
        let stars = types.make(.classType(ClassType(classSymbol: nominal, args: [.star, .star])))
        let enclosingStars = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.star]
        )))
        let emptyIntersection = types.make(.intersection([]))
        let concreteChild = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.invariant(types.intType)]
        )))
        let enclosingVariable = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.out(variable)]
        )))
        let functionVariable = types.make(.functionType(FunctionType(
            params: [], returnType: types.unitType, throws: [variable]
        )))
        let reflectiveVariable = types.makeKClassType(argument: enclosingVariable)

        // Initialize the existing terminal authority before repeated queries.
        #expect(!resolver.containsTypeVariable(types.anyType, typeVarBySymbol: mapping, typeSystem: types))
        for _ in 0..<32 {
            for root in [plain, stars, enclosingStars, emptyIntersection, concreteChild] {
                #expect(!resolver.containsTypeVariable(root, typeVarBySymbol: mapping, typeSystem: types))
            }
            for root in [enclosingVariable, functionVariable, reflectiveVariable, variable] {
                #expect(resolver.containsTypeVariable(root, typeVarBySymbol: mapping, typeSystem: types))
            }
        }
    }

    @Test func findsVariablesInEveryFunctionTypePosition() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let concrete = types.anyType
        let functions = [
            FunctionType(contextReceivers: [concrete, variable], params: [], returnType: concrete),
            FunctionType(receiver: variable, params: [], returnType: concrete),
            FunctionType(params: [], returnType: variable),
            FunctionType(params: [concrete, variable], returnType: concrete),
            FunctionType(params: [], returnType: concrete, throws: [concrete, variable]),
        ]
        for function in functions {
            let type = types.make(.functionType(function))
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
    }

}

#if canImport(Testing)
@Suite
struct TypeSubstitutionNoOpTests {
    @Test
    func unchangedFreeAndCapturedTypesFollowLeanTheorems() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let other = SymbolID(rawValue: 6)
        let varID = TypeVarID(rawValue: 0)
        let variables = [parameter: varID]
        let capture = CapturedTypeBounds(identity: 7, lower: types.nothingType, upper: types.nullableAnyType)
        let nullabilities: [(Nullability, LeanSubstituteNullabilityPlanner.ParamNullability)] = [
            (.nonNull, .nonNull), (.nullable, .nullable), (.platformType, .platformType),
        ]
        for (swiftNullability, leanNullability) in nullabilities {
            let free = types.make(.typeParam(TypeParamType(symbol: other, nullability: swiftNullability)))
            let captured = types.make(.typeParam(TypeParamType(
                symbol: parameter, nullability: swiftNullability, capture: capture
            )))
            let mapped = types.make(.typeParam(TypeParamType(
                symbol: parameter, nullability: swiftNullability
            )))
            for concrete in [types.intType, types.makeNullable(types.intType)] {
                let replacement = [varID: concrete]
                let nullable = types.nullability(of: concrete) == .nullable
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: false, hasEntry: false,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: true, hasEntry: true,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: true, hasEntry: false,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(types.substituteTypeParameters(
                    in: free, substitution: replacement, typeVarBySymbol: variables
                ) == free)
                #expect(types.substituteTypeParameters(
                    in: captured, substitution: replacement, typeVarBySymbol: variables
                ) == captured)
                let mappedOutcome = LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: false, hasEntry: true,
                    nullability: leanNullability, concreteNullable: nullable
                )
                let expected: TypeID = switch mappedOutcome {
                case .original: mapped
                case .wrapNullable: types.makeNullable(concrete)
                case .adjustToPlatform: types.withNullability(.platformType, for: concrete)
                case .useConcretePlain, .useConcreteNonNull: concrete
                }
                #expect(types.substituteTypeParameters(
                    in: mapped, substitution: replacement, typeVarBySymbol: variables
                ) == expected)
            }
        }
    }

    @Test
    func resolverTypeParameterSearchIncludesCapturedShapesWithoutChangingOrdinarySearch() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let nominal = SymbolID(rawValue: 6)
        let free = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: parameter, capture: CapturedTypeBounds(
                identity: 7, lower: types.nothingType, upper: types.nullableAnyType
            )
        )))
        func shapes(_ leaf: TypeID) -> [TypeID] {
            [
                leaf,
                types.make(.classType(ClassType(classSymbol: nominal, args: [.invariant(leaf)]))),
                types.make(.classType(ClassType(classSymbol: nominal, args: [.out(leaf)]))),
                types.make(.classType(ClassType(classSymbol: nominal, args: [.star], enclosingTypeArgs: [.in(leaf)]))),
                types.makeKClassType(argument: leaf),
                types.make(.intersection([types.intType, leaf])),
                types.make(.functionType(FunctionType(contextReceivers: [leaf], params: [], returnType: types.intType))),
                types.make(.functionType(FunctionType(receiver: leaf, params: [], returnType: types.intType))),
                types.make(.functionType(FunctionType(params: [leaf], returnType: types.intType))),
                types.make(.functionType(FunctionType(params: [], returnType: leaf))),
            ]
        }
        for type in shapes(free) {
            #expect(types.typeContainsAnyTypeParam(type))
            #expect(types.typeContainsTypeParam(type, symbol: parameter))
            #expect(types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
        for type in shapes(captured) {
            #expect(!types.typeContainsAnyTypeParam(type))
            #expect(!types.typeContainsTypeParam(type, symbol: parameter))
            #expect(types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
        let starOnly = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        for type in [types.intType, starOnly] {
            #expect(!types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
    }

    @Test
    func emptySubstitutionPreservesEveryCompositeAndNonemptyStillReplaces() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let nominal = SymbolID(rawValue: 6)
        let varID = TypeVarID(rawValue: 0)
        let variables = [parameter: varID]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let projected = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.out(variable), .star], enclosingTypeArgs: [.in(variable)]
        )))
        let token = types.make(.kClassType(KClassType(argument: variable)))
        let intersection = types.make(.intersection([token, projected]))
        let nested = types.make(.functionType(FunctionType(
            contextReceivers: [projected], receiver: variable, params: [token], returnType: intersection
        )))
        for type in [variable, projected, token, intersection, nested] {
            #expect(types.substituteTypeParameters(
                in: type, substitution: [:], typeVarBySymbol: variables
            ) == type)
            #expect(types.substituteTypeParameters(
                in: type, substitution: [varID: types.intType], typeVarBySymbol: [:]
            ) == type)
        }
        let substituted = types.substituteTypeParameters(
            in: nested, substitution: [varID: types.intType], typeVarBySymbol: variables
        )
        guard case let .functionType(function) = types.kind(of: substituted) else {
            Issue.record("Function substitution lost its shape")
            return
        }
        #expect(function.receiver == types.makeNullable(types.intType))
        #expect(substituted != nested)
    }
}
#endif
