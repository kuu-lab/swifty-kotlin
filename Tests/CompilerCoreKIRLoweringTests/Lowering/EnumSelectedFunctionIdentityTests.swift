@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct EnumSelectedFunctionIdentityTests {
    @Test
    func selectedFunctionsNamedLikeEnumPropertiesSurviveBothLowerings() throws {
        let ctx = try kirContext(from: """
        package sample
        enum class E { A, B }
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
        let passContext = KIRContext(
            diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema
        )
        try DataEnumSealedSynthesisPass().run(module: module, ctx: passContext)
        try EnumNameAccessLoweringPass().run(module: module, ctx: passContext)
        try checkSelectedCalls()
    }

    @Test
    func enumGlobalsKeepExistingSlotsAndAppendInNominalEntryOrder() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        func enumWithEntries(_ name: String, names: [String]) -> (SymbolID, [SymbolID]) {
            let enumName = interner.intern(name)
            let owner = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName],
                                       declSite: nil, visibility: .public, flags: [])
            let enumType = types.make(.classType(ClassType(classSymbol: owner)))
            let entries = names.map { name in
                let nameID = interner.intern(name)
                let field = symbols.define(kind: .field, name: nameID, fqName: [enumName, nameID],
                                           declSite: nil, visibility: .public, flags: [.static])
                symbols.setParentSymbol(owner, for: field)
                symbols.setPropertyType(enumType, for: field)
                return field
            }
            return (owner, entries)
        }
        let (zulu, zuluEntries) = enumWithEntries("Zulu", names: ["One", "Two"])
        let (alpha, alphaEntries) = enumWithEntries("Alpha", names: ["One", "Two"])
        let otherName = interner.intern("SealedBetween")
        let other = symbols.define(kind: .class, name: otherName, fqName: [otherName],
                                   declSite: nil, visibility: .public, flags: [.sealedType])
        let globalName = interner.intern("unrelatedGlobal")
        let unrelated = symbols.define(kind: .field, name: globalName, fqName: [globalName],
                                       declSite: nil, visibility: .private, flags: [.static])
        let existingEntry = zuluEntries[0]
        _ = arena.appendDecl(.global(KIRGlobal(symbol: unrelated, type: types.stringType, isThreadLocal: true)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: zulu)))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: existingEntry, type: types.intType)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: other)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: alpha)))
        let module = KIRModule(files: [], arena: arena)
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))

        let globals = arena.declarations.compactMap { declaration -> KIRGlobal? in
            guard case let .global(global) = declaration else { return nil }
            return global
        }
        #expect(globals.map(\.symbol) == [unrelated] + zuluEntries + alphaEntries)
        #expect(globals.first?.type == types.stringType)
        #expect(globals.first?.isThreadLocal == true)
        #expect(globals.dropFirst().allSatisfy { $0.type == types.intType && !$0.isThreadLocal })
    }

}
