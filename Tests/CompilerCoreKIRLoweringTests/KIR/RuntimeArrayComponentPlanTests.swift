@testable import CompilerCore
import Testing

@Suite
struct RuntimeArrayComponentPlanTests {
    @Test(arguments: [0, 1, 2, 3])
    func projectionDeterminesTheInnermostClassifier(projection: Int) {
        let fixture = Fixture()
        let string = fixture.sema.types.stringType
        let nullableString = fixture.sema.types.makeNullable(string)
        let candidates: [TypeArg] = [.invariant(nullableString), .out(nullableString), .in(nullableString), .star]
        let array = fixture.array(candidates[projection])
        let plan = fixture.plan(array)
        let innermost = projection < 2 ? string : fixture.sema.types.anyType
        #expect(plan.reifiedParameter == nil)
        #expect(plan.classifiers == [innermost, array])
        #expect(referenceArrayElementType(array, sema: fixture.sema, interner: fixture.interner)
            == (projection < 2 ? nullableString : innermost))
    }

    @Test
    func firstBoundAndNestedReifiedDescriptorUseTheSameWalk() throws {
        let fixture = Fixture()
        let (unboundedSymbol, unbounded) = fixture.parameter("Unbounded")
        let (symbol, type) = fixture.parameter("Element", reified: true)
        let array = fixture.array(.out(type))
        let string = fixture.sema.types.stringType
        let nullableString = fixture.sema.types.makeNullable(string)
        fixture.sema.symbols.setTypeParameterUpperBounds([nullableString, array], for: symbol)

        #expect(fixture.sema.symbols.typeParameterUpperBounds(for: unboundedSymbol).isEmpty)
        #expect(fixture.plan(unbounded).classifiers == [fixture.sema.types.anyType])
        let erased = fixture.plan(array)
        #expect(erased.reifiedParameter == nil)
        #expect(erased.classifiers == [string, array])

        let plan = fixture.plan(array, useReifiedToken: true)
        #expect(plan.reifiedParameter == symbol)
        #expect(plan.classifiers == [array])

        let parent = fixture.sema.symbols.define(
            kind: .interface, name: fixture.interner.intern("Cloneable"),
            fqName: [fixture.interner.intern("kotlin"), fixture.interner.intern("Cloneable")],
            declSite: nil, visibility: .public
        )
        fixture.sema.symbols.setDirectSupertypes([parent], for: fixture.arraySymbol)
        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: array, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        let calls = instructions.compactMap { instruction -> (String, [KIRExprID], KIRExprID?)? in
            guard case let .call(_, callee, arguments, result, _, _, _, _) = instruction else { return nil }
            return (fixture.interner.resolve(callee), arguments, result)
        }
        #expect(calls.map { $0.0 } == [
            "__kk_ktype_component_descriptor", "kk_type_register_iface", "__kk_array_component_type",
        ])
        try #require(calls.count == 3)
        let captured = try #require(calls[0].1.first)
        #expect(arena.expr(captured) == .symbolRef(SyntheticSymbolScheme.reifiedKTypeSymbol(for: symbol)))
        #expect(calls[2].1.last == calls[0].2)
        #expect(calls[2].2 == result)
    }

    @Test
    func repeatedParameterDiscardsPendingClassifiersAcrossDistinctTypeIDs() {
        let fixture = Fixture()
        let (symbol, parameter) = fixture.parameter("Element")
        let types = fixture.sema.types
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.anyType)
        )))
        #expect(captured != parameter)

        let array = fixture.array(.out(captured))
        fixture.sema.symbols.setTypeParameterUpperBounds([array], for: symbol)

        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: parameter, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        #expect(arena.expr(result) == .intLiteral(0))
        #expect(instructions == [.constValue(result: result, value: .intLiteral(0))])
    }

    @Test(arguments: [63, 64])
    func anUpperBoundAndItsNestedArraysShareTheDepthLimit(arrayCount: Int) {
        let fixture = Fixture()
        var nested = fixture.sema.types.stringType
        for _ in 0..<arrayCount {
            nested = fixture.array(.out(nested))
        }

        let plan = fixture.plan(nested)
        #expect(plan.classifiers.count == (arrayCount == 63 ? 64 : 0))

        let (symbol, parameter) = fixture.parameter("Bounded")
        fixture.sema.symbols.setTypeParameterUpperBounds([nested], for: symbol)
        let arena = KIRArena()
        var instructions: [KIRInstruction] = []
        let result = runtimeArrayComponentTypeExpr(
            for: parameter, sema: fixture.sema, arena: arena, interner: fixture.interner, instructions: &instructions
        )
        #expect(arena.expr(result) == .intLiteral(0))
        #expect(instructions == [.constValue(result: result, value: .intLiteral(0))])
    }

    private struct Fixture {
        let interner: StringInterner
        let sema: SemaModule
        let arraySymbol: SymbolID

        init() {
            let interner = StringInterner()
            let symbols = SymbolTable()
            self.interner = interner
            sema = SemaModule(
                symbols: symbols, types: TypeSystem(), bindings: BindingTable(),
                diagnostics: DiagnosticEngine(), interner: interner
            )
            arraySymbol = symbols.define(
                kind: .class, name: interner.intern("Array"),
                fqName: [interner.intern("kotlin"), interner.intern("Array")],
                declSite: nil, visibility: .public
            )
        }

        func array(_ projection: TypeArg) -> TypeID {
            sema.types.make(.classType(ClassType(classSymbol: arraySymbol, args: [projection], nullability: .nonNull)))
        }

        func parameter(_ name: String, reified: Bool = false) -> (SymbolID, TypeID) {
            let symbol = sema.symbols.define(
                kind: .typeParameter, name: interner.intern(name), fqName: [interner.intern(name)],
                declSite: nil, visibility: .public, flags: reified ? .reifiedTypeParameter : []
            )
            return (symbol, sema.types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nonNull))))
        }

        func plan(_ type: TypeID, useReifiedToken: Bool = false) -> LeanParser.RuntimeArrayComponentPlan {
            LeanParser.runtimeArrayComponentPlan(
                for: type, useReifiedToken: useReifiedToken, sema: sema, interner: interner
            )
        }
    }
}
