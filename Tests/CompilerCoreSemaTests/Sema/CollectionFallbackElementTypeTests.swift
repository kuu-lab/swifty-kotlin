@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFallbackElementTypeTests {
    @Test
    func nullableAliasAndDeclaredUpperBoundPreserveTheElementType() throws {
        let context = try semaContext(from: """
        package fallback

        typealias NullableStrings = List<String?>
        fun alias(values: NullableStrings?) {}
        fun <T : List<String?>> bounded(values: T?) {}
        fun star(values: List<*>?) {}
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let fixture = Fixture(sema: sema, ast: ast, interner: context.interner)

        func parameter(_ name: String) throws -> TypeID {
            let function = try #require(sema.symbols.lookup(fqName: ["fallback", name].map(context.interner.intern)))
            return try #require(sema.symbols.functionSignature(for: function)?.parameterTypes.first)
        }

        let nullableString = sema.types.makeNullable(sema.types.stringType)
        #expect(fixture.element(try parameter("alias")) == nullableString)
        #expect(fixture.element(try parameter("bounded")) == nullableString)
        #expect(fixture.element(try parameter("star")) == sema.types.anyType)
    }

    @Test
    func searchesBoundsAndIntersectionsInOrderThroughACycle() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let symbols = fixture.sema.symbols
        let outer = fixture.symbol(["T"], kind: .typeParameter)
        let inner = fixture.symbol(["U"], kind: .typeParameter)
        let t = types.make(.typeParam(TypeParamType(symbol: outer)))
        let u = types.make(.typeParam(TypeParamType(symbol: inner)))
        let stringList = fixture.nominal(["kotlin", "collections", "List"], args: [.out(types.stringType)])
        let intSet = fixture.nominal(["kotlin", "collections", "Set"], args: [.invariant(types.intType)])
        let star = fixture.nominal(["kotlin", "collections", "List"], args: [.star])
        let missingClass = types.make(.classType(ClassType(classSymbol: .invalid, args: [.out(types.booleanType)])))

        symbols.setTypeParameterUpperBounds([types.anyType, u, intSet], for: outer)
        symbols.setTypeParameterUpperBounds([types.make(.intersection([types.makeNullable(t), missingClass, stringList]))], for: inner)
        #expect(fixture.element(t) == types.stringType)

        symbols.setTypeParameterUpperBounds([intSet, u], for: outer)
        #expect(fixture.element(t) == types.intType)

        let recursiveIntersection = types.make(.intersection([t, stringList]))
        symbols.setTypeParameterUpperBounds([recursiveIntersection, intSet], for: outer)
        #expect(fixture.element(recursiveIntersection) == types.stringType)

        symbols.setTypeParameterUpperBounds([star, intSet], for: outer)
        #expect(fixture.element(t) == types.anyType)

        symbols.setTypeParameterUpperBounds([u], for: outer)
        symbols.setTypeParameterUpperBounds([t], for: inner)
        #expect(fixture.element(t) == types.anyType)
    }

    @Test
    func mapEntryUsesBothProjectionsAndRequiresItsNominalSymbol() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let map = fixture.nominal(["kotlin", "collections", "Map"], args: [.star, .in(types.stringType)])

        #expect(fixture.element(map) == types.anyType)
        let entry = fixture.symbol(["kotlin", "collections", "Map", "Entry"])
        #expect(fixture.element(map) == types.make(.classType(ClassType(
            classSymbol: entry, args: [.out(types.anyType), .out(types.stringType)]
        ))))
        let malformed = fixture.nominal(["kotlin", "collections", "Map"], args: [.invariant(types.intType)])
        #expect(fixture.element(malformed) == types.intType)
    }

    @Test
    func primitiveArrayFallbackUsesKotlinAndUnqualifiedNames() {
        let fixture = Fixture()
        let types = fixture.sema.types
        #expect(fixture.element(fixture.nominal(["kotlin", "IntArray"])) == types.intType)
        #expect(fixture.element(fixture.nominal(["CharArray"], fqName: [])) == types.charType)
        #expect(fixture.element(fixture.nominal(["shadow", "IntArray"])) == types.anyType)
    }

    @Test
    func sourceRangeElementPrecedesNominalProjections() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let range = fixture.nominal(["kotlin", "ranges", "IntRange"], args: [.out(types.stringType)])
        let progression = fixture.nominal(["kotlin", "ranges", "IntProgression"], args: [.star])

        #expect(fixture.element(range) == types.intType)
        #expect(fixture.element(progression) == types.intType)
    }

    private struct Fixture {
        let sema: SemaModule
        let interner: StringInterner
        let driver: TypeCheckDriver

        init(
            sema: SemaModule = makeSemaModule().ctx,
            ast: ASTModule = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0),
            interner: StringInterner = StringInterner()
        ) {
            self.sema = sema
            self.interner = interner
            driver = TypeCheckDriver(
                ast: ast,
                sema: sema,
                solver: ConstraintSolver(),
                resolver: OverloadResolver(),
                dataFlow: DataFlowAnalyzer(),
                interner: interner,
                diagnostics: sema.diagnostics
            )
        }

        func element(_ type: TypeID) -> TypeID {
            let receiver = ExprID(rawValue: .max)
            sema.bindings.bindExprType(receiver, type: type)
            return driver.callChecker.collectionFallbackElementType(receiverID: receiver, sema: sema, interner: interner)
        }

        func symbol(_ components: [String], kind: SymbolKind = .interface, fqName: [String]? = nil) -> SymbolID {
            sema.symbols.define(
                kind: kind,
                name: interner.intern(components.last!),
                fqName: (fqName ?? components).map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
        }

        func nominal(_ components: [String], args: [TypeArg] = [], fqName: [String]? = nil) -> TypeID {
            let nominal = symbol(components, fqName: fqName)
            return sema.types.make(.classType(ClassType(classSymbol: nominal, args: args)))
        }
    }
}
