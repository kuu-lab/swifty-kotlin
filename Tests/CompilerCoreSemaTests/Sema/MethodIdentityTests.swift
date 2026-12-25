@testable import CompilerCore
import Testing

@Suite
struct MethodIdentityTests {
    @Test
    func onlyInterfaceBindersAreWildcardsAndRigidCapturesCompareExactly() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 100)
        let plain = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let bounded = types.make(.typeParam(TypeParamType(
            symbol: symbol,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.intType)
        )))
        let differentBound = types.make(.typeParam(TypeParamType(
            symbol: symbol,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.stringType)
        )))
        let enclosing = SymbolID(rawValue: 101)
        func nested(_ type: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: enclosing, args: [.invariant(type)])))
        }

        #expect(match(nested(types.intType), nested(plain), types: types, wildcards: true))
        #expect(match(nested(types.intType), nested(bounded), types: types, wildcards: true))
        #expect(!match(nested(bounded), nested(types.intType), types: types, wildcards: true))
        #expect(!match(nested(types.intType), nested(plain), types: types))
        #expect(match(bounded, types.withNullability(.platformType, for: bounded), types: types))
        #expect(!match(bounded, differentBound, types: types))
        #expect(!methodUpperBoundSetsMatch([[bounded]], [[differentBound]], types: types))
    }

    @Test
    func composesNominalProjectionsAndDistinguishesInvalidProjections() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 100)
        types.setNominalTypeParameterVariances([.out], for: symbol)
        func box(_ arg: TypeArg, _ nullability: Nullability = .nonNull) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: [arg], nullability: nullability)))
        }

        let platformUnit = types.withNullability(.platformType, for: types.unitType)
        let nullableUnit = types.makeNullable(types.unitType)
        #expect(match(box(.invariant(types.unitType)), box(.out(platformUnit)), types: types))
        #expect(match(box(.out(platformUnit)), box(.invariant(nullableUnit)), types: types))
        #expect(!match(box(.invariant(types.unitType)), box(.out(nullableUnit)), types: types))
        #expect(match(box(.star), box(.star, .platformType), types: types))
        #expect(!match(box(.star), box(.out(platformUnit)), types: types))
        #expect(!match(box(.in(platformUnit)), box(.in(platformUnit), .platformType), types: types))
        #expect(methodUpperBoundSetsMatch([[box(.invariant(types.unitType))]], [[box(.out(platformUnit))]], types: types))
    }

    @Test
    func normalizesNominalAliasesAndUsesTheCandidateDeclarationVariance() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let boxName = interner.intern("Box")
        let aliasName = interner.intern("Alias")
        let box = symbols.define(kind: .class, name: boxName, fqName: [boxName], declSite: nil, visibility: .public)
        let alias = symbols.define(kind: .typeAlias, name: aliasName, fqName: [aliasName], declSite: nil, visibility: .public)
        types.setNominalTypeParameterVariances([.out], for: box)
        symbols.setTypeAliasUnderlyingType(types.make(.classType(ClassType(classSymbol: box))), for: alias)

        let concrete = types.make(.classType(ClassType(classSymbol: box, args: [.invariant(types.intType)])))
        let throughAlias = types.make(.classType(ClassType(classSymbol: alias, args: [.out(types.intType)])))
        #expect(match(concrete, throughAlias, types: types))
        #expect(!match(throughAlias, concrete, types: types))
        withExtendedLifetime(symbols) {}
    }

    @Test
    func comparesFunctionChildrenInTheirOwnRoles() {
        let types = TypeSystem()
        let unit = types.unitType
        let platformUnit = types.withNullability(.platformType, for: unit)
        func function(
            contexts: [TypeID]? = nil, receiver: TypeID?, params: [TypeID]? = nil,
            result: TypeID? = nil, errors: [TypeID]? = nil, suspend: Bool = true, callableReference: Bool = false
        ) -> TypeID {
            types.make(.functionType(FunctionType(
                contextReceivers: contexts ?? [unit], receiver: receiver, params: params ?? [unit],
                returnType: result ?? unit, isSuspend: suspend,
                isCallableReference: callableReference, throws: errors ?? [unit]
            )))
        }
        let concrete = function(receiver: unit)
        let flexible = function(
            contexts: [platformUnit], receiver: platformUnit, params: [platformUnit],
            result: platformUnit, errors: [platformUnit], callableReference: true
        )
        #expect(match(concrete, flexible, types: types))
        let mismatches = [
            function(contexts: [], receiver: unit),
            function(receiver: nil),
            function(receiver: types.intType),
            function(receiver: unit, params: []),
            function(receiver: unit, result: types.intType),
            function(receiver: unit, errors: [types.intType]),
            function(receiver: unit, errors: []),
            function(receiver: unit, suspend: false),
        ]
        for mismatch in mismatches {
            #expect(!match(concrete, mismatch, types: types))
        }

        let reflected = types.make(.kClassType(KClassType(argument: concrete)))
        let reflectedFlexible = types.make(.kClassType(KClassType(argument: flexible, nullability: .platformType)))
        #expect(match(reflected, reflectedFlexible, types: types))
    }

    @Test
    func rejectsMalformedRecursiveTypePair() throws {
        let types = TypeSystem()
        // Construct deliberately invalid, distinct self-referential types.
        // Normal TypeSystem clients intern children before their parent.
        let lhsID = TypeID(rawValue: Int32(types.internedTypeCount))
        let lhs = types.make(.kClassType(KClassType(argument: lhsID)))
        try #require(lhs == lhsID)
        let rhsID = TypeID(rawValue: Int32(types.internedTypeCount))
        let rhs = types.make(.kClassType(KClassType(argument: rhsID)))
        try #require(rhs == rhsID)
        try #require(lhs != rhs)

        #expect(!match(lhs, rhs, types: types))
        // Exact identity is still the original fast path.
        #expect(match(lhs, lhs, types: types))
    }

    @Test
    func deepDistinctTypePairsRemainComparable() {
        let types = TypeSystem()
        var lhs = types.stringType
        var rhs = types.withNullability(.platformType, for: types.stringType)
        for _ in 0 ..< 1024 {
            lhs = types.make(.kClassType(KClassType(argument: lhs)))
            rhs = types.make(.kClassType(KClassType(argument: rhs, nullability: .platformType)))
        }
        #expect(match(lhs, rhs, types: types))
    }

    private func match(_ lhs: TypeID, _ rhs: TypeID, types: TypeSystem, wildcards: Bool = false) -> Bool {
        methodIdentityParameterTypesMatch(
            candidateParameterTypes: [lhs], interfaceParameterTypes: [rhs], types: types,
            allowTypeParameterWildcards: wildcards
        )
    }
}
