#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct VtableOverrideMatchingLeanMigrationTests {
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
    }
}
#endif
