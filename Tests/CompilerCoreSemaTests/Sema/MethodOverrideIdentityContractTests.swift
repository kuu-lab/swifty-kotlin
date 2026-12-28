@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
    func overrideSignatureIdentityIgnoresReturnTypeButNotParameters() {
        let (_, symbols, types, interner) = makeSemaModule()
        func member(_ ownerName: String, result: TypeID, parameter: TypeID) -> (SymbolID, SymbolID) {
            let name = interner.intern(ownerName)
            let owner = symbols.define(kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public)
            let f = interner.intern("f")
            let function = symbols.define(kind: .function, name: f, fqName: [name, f], declSite: nil, visibility: .public)
            symbols.setParentSymbol(owner, for: function)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [parameter], returnType: result), for: function)
            return (owner, function)
        }
        let (_, parent) = member("Parent", result: types.intType, parameter: types.intType)
        let (owner, child) = member("Child", result: types.stringType, parameter: types.intType)
        let (otherOwner, other) = member("Other", result: types.stringType, parameter: types.stringType)
        let phase = DataFlowSemaPhase()
        #expect(phase.overrideFunctionSignatureMatches(
            childMember: child, parentMember: parent, childOwner: owner, symbols: symbols, types: types
        ))
        #expect(!phase.overrideFunctionSignatureMatches(
            childMember: other, parentMember: parent, childOwner: otherOwner, symbols: symbols, types: types
        ))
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

    @Test func reportsSuspendMismatchAndMissingOverrideForOrdinaryInheritedSignatures() throws {
        let ctx = try semaContext(from: """
        open class P { open fun f(x: Int): Int = x; open suspend fun g(x: Int): Int = x }
        class Bad1 : P() { suspend fun f(x: Int): Int = x }
        class Bad2 : P() { fun g(x: Int): Int = x }
        open class Generic<T> { open fun f(x: T): T = x }
        class Bad4: Generic<Int>() { suspend fun f(x: Int): Int = x }
        open class Ext { open fun String.f(x: Int): Int = x }
        class Bad5: Ext() { suspend fun String.f(x: Int): Int = x }
        """, expecting: [
            .error("KSWIFTK-SEMA-NON-SUSPEND-OVERRIDDEN-BY-SUSPEND", count: 3),
            .error("KSWIFTK-SEMA-SUSPEND-OVERRIDDEN-BY-NON-SUSPEND"),
            .error("KSWIFTK-SEMA-OVERRIDE", count: 4),
        ], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 8)
    }

    @Test func preservesSuspendOverloadsAndMatchingOverrides() throws {
        _ = try semaContext(from: """
        open class P { open fun f(x: Int): Int = x; open suspend fun g(x: Int): Int = x }
        class Good : P() { override fun f(x: Int): Int = x; override suspend fun g(x: Int): Int = x; suspend fun f(x: String): String = x }
        interface I { fun f(x: Int): Int; suspend fun g(x: Int): Int }
        class Good2 : I { override fun f(x: Int): Int = x; override suspend fun g(x: Int): Int = x }
        open class Generic<T> { open fun f(x: T): T = x }
        class Good3: Generic<Int>() { override fun f(x: Int): Int = x }
        open class Ext { open fun String.f(x: Int): Int = x }
        class Good4: Ext() { override fun String.f(x: Int): Int = x; suspend fun Int.f(x: Int): Int = x }
        """, includeStdlib: false)
        _ = try semaContext(from: """
        open class Parent {
            open fun scalar(x: Int): Int = x
            open fun many(vararg x: Int): Int = 1
            private fun privateName(x: Int): Int = x
            open fun String.ext(x: Int): Int = x
        }
        class Good : Parent() {
            suspend fun scalar(vararg x: Int): Int = 1
            suspend fun many(x: Int): Int = x
            suspend fun privateName(x: Int): Int = x
            suspend fun scalar(x: String): String = x
            suspend fun Int.ext(x: Int): Int = x
        }
        """, includeStdlib: false)
        _ = try semaContext(from: """
        @file:Suppress("NON_SUSPEND_OVERRIDDEN_BY_SUSPEND", "SUSPEND_OVERRIDDEN_BY_NON_SUSPEND", "VIRTUAL_MEMBER_HIDDEN")
        open class Parent { open fun f(x: Int): Int = x; open suspend fun g(x: Int): Int = x }
        class Child : Parent() { suspend fun f(x: Int): Int = x; fun g(x: Int): Int = x }
        """, includeStdlib: false)
    }

    private func match(_ lhs: TypeID, _ rhs: TypeID, types: TypeSystem, wildcards: Bool = false) -> Bool {
        methodIdentityParameterTypesMatch(
            candidateParameterTypes: [lhs], interfaceParameterTypes: [rhs], types: types,
            allowTypeParameterWildcards: wildcards
        )
    }
}

#if canImport(Testing)
@Suite
struct VtableOverrideMatchingTests {
    @Test
    func parameterMatchingRequiresEqualArityAndOnlyInheritedTypeParametersAreWildcards() {
        let types = TypeSystem()
        let parameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 1))))

        func matches(_ inherited: [TypeID], _ overriding: [TypeID]) -> Bool {
            isOverrideVtableParameterMatch(
                candidateParameterTypes: inherited,
                overrideParameterTypes: overriding,
                types: types
            )
        }

        #expect(matches([], []))
        #expect(matches([parameter, types.intType], [types.stringType, types.intType]))
        #expect(!matches([parameter, types.intType], [types.stringType, types.stringType]))
        #expect(!matches([types.intType], [parameter]))
        #expect(!matches([parameter], []))
        #expect(!matches([], [parameter]))
        #expect(matches([.invalid], [.invalid]))
        #expect(!matches([.invalid], [types.intType]))
    }

    @Test
    func selectionPrefersASoleCandidateAndRejectsMultipleCompatibleSlots() throws {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let name = StringInterner().intern("pick")
        let methodID = symbols.define(kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public)
        let method = try #require(symbols.symbol(methodID))

        func resolve(_ candidates: [(Int, TypeID)]) -> Int? {
            resolveOverriddenVtableSlot(
                method: method,
                parameterTypes: [types.intType],
                candidates: candidates.map { slot, type in
                    VtableOverrideCandidate(method: methodID, parameterTypes: [type], slot: slot)
                },
                symbols: symbols,
                types: types
            )
        }

        let matching = (0, types.intType)
        let nonmatching = (1, types.stringType)
        let otherMatch = (2, types.intType)
        #expect(resolve([]) == nil)
        #expect(resolve([nonmatching]) == 1)
        #expect(resolve([matching, nonmatching]) == 0)
        #expect(resolve([nonmatching, matching]) == 0)
        #expect(resolve([matching, matching, nonmatching]) == 0)
        #expect(resolve([matching, otherMatch, matching]) == nil)
        #expect(resolve([nonmatching, nonmatching]) == nil)
    }

    @Test
    func namedAndAnonymousOverridesReuseTheMatchingOverloadSlot() throws {
        let ctx = try semaContext(from: """
        open class Base {
            open fun pick(x: Int): Int = x
            open fun pick(x: String): Int = 0
        }
        class Named : Base() {
            override fun pick(x: Int): Int = x + 1
        }
        fun make(): Base = object : Base() {
            override fun pick(x: String): Int = 2
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols

        let methodName = ctx.interner.intern("pick")
        func method(_ owner: SymbolID, parameter: TypeID) throws -> SymbolID {
            let ownerName = try #require(symbols.symbol(owner)).fqName
            return try #require(symbols.children(ofFQName: ownerName).first {
                symbols.symbol($0)?.name == methodName
                    && symbols.functionSignature(for: $0)?.parameterTypes == [parameter]
            })
        }

        let base = try #require(symbols.lookupAll(fqName: [ctx.interner.intern("Base")]).first)
        let named = try #require(symbols.lookupAll(fqName: [ctx.interner.intern("Named")]).first)
        let anonymousDecl = try #require(ast.arena.exprs.compactMap { expr -> DeclID? in
            guard case let .objectLiteral(_, decl, _) = expr else { return nil }
            return decl
        }.first)
        let anonymous = try #require(sema.bindings.declSymbols[anonymousDecl])
        let baseInt = try method(base, parameter: sema.types.intType)
        let baseString = try method(base, parameter: sema.types.stringType)
        let namedInt = try method(named, parameter: sema.types.intType)
        let anonymousString = try method(anonymous, parameter: sema.types.stringType)
        let baseLayout = try #require(symbols.nominalLayout(for: base))
        let intSlot = try #require(baseLayout.vtableSlots[baseInt])
        let stringSlot = try #require(baseLayout.vtableSlots[baseString])

        #expect(intSlot != stringSlot)
        #expect(symbols.nominalLayout(for: named)?.vtableSlots[namedInt] == intSlot)
        #expect(symbols.nominalLayout(for: anonymous)?.vtableSlots[anonymousString] == stringSlot)
    }

    @Test
    func methodUpperBoundsDisambiguateTwoInheritedTypeParameters() throws {
        let ctx = try semaContext(from: """
        interface FirstBound
        interface SecondBound
        open class Base {
            open fun <T : FirstBound> pick(x: T): T = x
            open fun <T : SecondBound> pick(x: T): T = x
        }
        class Named : Base() {
            override fun <U : SecondBound> pick(x: U): U = x
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let baseName = [ctx.interner.intern("Base")]
        let namedName = [ctx.interner.intern("Named")]
        let methodName = ctx.interner.intern("pick")
        let base = try #require(symbols.lookupAll(fqName: baseName).first)
        let named = try #require(symbols.lookupAll(fqName: namedName).first)
        let overriding = try #require(symbols.lookupAll(fqName: namedName + [methodName]).first)
        let target = try #require(symbols.functionSignature(for: overriding))
        let inherited = symbols.lookupAll(fqName: baseName + [methodName])
        let matching = try #require(inherited.first {
            guard let source = symbols.functionSignature(for: $0) else { return false }
            return source.typeParameterUpperBoundsList == target.typeParameterUpperBoundsList
        })
        let baseLayout = try #require(symbols.nominalLayout(for: base))
        let slot = try #require(baseLayout.vtableSlots[matching])

        #expect(inherited.count == 2)
        #expect(symbols.nominalLayout(for: named)?.vtableSlots[overriding] == slot)

        let types = sema.types
        for method in inherited {
            let source = try #require(symbols.functionSignature(for: method))
            #expect(methodUpperBoundsMatch(
                source: source, target: target, sourceOwner: base, targetOwner: named, types: types
            ) == (method == matching))
            #expect(alignedMethodParameterTypes(
                source: source, target: target, sourceOwner: base, instanceOwner: named, types: types
            ) == target.parameterTypes)
            let projectionOwner = SymbolID(rawValue: 100_000)
            let sourceType = try #require(source.parameterTypes.first)
            let targetType = try #require(target.parameterTypes.first)
            func projected(_ type: TypeID) -> TypeID {
                types.make(.classType(ClassType(classSymbol: projectionOwner, args: [.out(type), .star])))
            }
            #expect(alignedMethodParameterTypes(
                source: source, target: target, sourceOwner: base, instanceOwner: named, types: types,
                parameterTypes: [projected(sourceType), types.intType]
            ) == [projected(targetType), types.intType])
            #expect(alignedMethodParameterTypes(
                source: source, target: target, sourceOwner: base, instanceOwner: named, types: types,
                parameterTypes: []
            ).isEmpty)
        }
    }
}
#endif
