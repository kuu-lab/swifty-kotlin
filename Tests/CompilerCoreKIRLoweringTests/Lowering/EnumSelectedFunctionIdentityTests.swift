@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumSelectedFunctionIdentityTests {
    @Test
    func synthesisPreservesExistingHelperAndNominalDeclarationOrder() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        func nominal(_ name: String, flags: SymbolFlags) -> SymbolID {
            let id = interner.intern(name)
            return symbols.define(kind: .class, name: id, fqName: [id], declSite: nil,
                                  visibility: .public, flags: flags)
        }
        let zulu = nominal("Zulu", flags: [.sealedType])
        let alpha = nominal("Alpha", flags: [.sealedType])
        let meter = nominal("Meter", flags: [.valueType])
        symbols.setValueClassUnderlyingType(types.intType, for: meter)
        let name = interner.intern("toString")
        let meterName = interner.intern("Meter")
        let helper = symbols.define(kind: .function, name: name, fqName: [meterName, name],
                                    declSite: nil, visibility: .public, flags: [.synthetic])
        symbols.setParentSymbol(meter, for: helper)
        let valueType = types.make(.classType(ClassType(classSymbol: meter)))
        let value = arena.appendExpr(.stringLiteral(interner.intern("existing")), type: types.stringType)
        let existingBody: [KIRInstruction] = [
            .constValue(result: value, value: .stringLiteral(interner.intern("existing"))),
            .returnValue(value),
        ]
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: zulu)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: meter)))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: helper, name: name, params: [KIRParameter(symbol: SymbolID(rawValue: 700), type: valueType)],
            returnType: types.stringType, body: existingBody, isSuspend: false, isInline: false
        )))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: meter)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: alpha)))
        let module = KIRModule(files: [], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        let functions = arena.declarations.compactMap(\.function)
        #expect(functions.filter { $0.symbol == helper }.count == 1)
        #expect(functions.first?.body == existingBody)
        #expect(functions.map { interner.resolve($0.name) } == [
            "toString", "Zulu$sealedSubtypeCount", "Alpha$sealedSubtypeCount",
        ])
    }

    @Test
    func selectedFunctionsNamedLikeEnumPropertiesSurviveBothLowerings() throws {
        let ctx = try kirContext(from: """
        package sample
        enum class E { A, B }
        class Holder {
            enum class Nested { A, B }
        }
        fun nestedEntry(): Holder.Nested = Holder.Nested.B
        fun E.name(): String = "user-name"
        fun E.ordinal(): Int = 123
        fun directName(): String = E.A.name()
        fun directOrdinal(): Int = E.B.ordinal()
        fun dynamicName(e: E): String = e.name()
        fun dynamicOrdinal(e: E): Int = e.ordinal()
        fun controlName(): String = E.B.name
        fun controlOrdinal(): Int = E.B.ordinal
        fun dynamicPropertyName(e: E): String = e.name
        fun dynamicPropertyOrdinal(e: E): Int = e.ordinal
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let name = try #require(sema.symbols.lookup(fqName: ["sample", "name"].map(ctx.interner.intern)))
        let ordinal = try #require(sema.symbols.lookup(fqName: ["sample", "ordinal"].map(ctx.interner.intern)))

        func checkSelectedCalls() throws {
            for (functionName, selected) in [
                ("directName", name), ("dynamicName", name),
                ("directOrdinal", ordinal), ("dynamicOrdinal", ordinal),
            ] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected && args.count == 1
                })
            }
            for functionName in ["controlName", "controlOrdinal", "dynamicPropertyName", "dynamicPropertyOrdinal"] {
                let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
                #expect(!function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == name || symbol == ordinal
                })
            }
        }

        try checkSelectedCalls()
        let nestedEntry = try #require(sema.symbols.lookup(fqName: ["sample", "Holder", "Nested", "B"].map(ctx.interner.intern)))
        let nestedFunction = try findKIRFunction(named: "nestedEntry", in: module, interner: ctx.interner)
        let reference = try #require(nestedFunction.body.compactMap { instruction -> KIRExprID? in
            guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                  symbol == nestedEntry else { return nil }
            return result
        }.first)
        #expect(module.arena.expr(reference) == .symbolRef(nestedEntry))
        #expect(nestedFunction.body.contains {
            if case let .returnValue(value) = $0 { return value == reference }
            return false
        })
        let passContext = KIRContext(
            diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema
        )
        try DataEnumSealedSynthesisPass().run(module: module, ctx: passContext)
        try EnumNameAccessLoweringPass().run(module: module, ctx: passContext)
        try checkSelectedCalls()
    }
}
