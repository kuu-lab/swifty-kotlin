@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension EnumSelectedFunctionIdentityTests {

    @Test
    func selectedEnumPropertyOwnerFallbackPreservesDirectAndVirtualAccessContracts() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let enumName = interner.intern("E")
        let owner = symbols.define(kind: .enumClass, name: enumName, fqName: [enumName], declSite: nil, visibility: .public)
        let decoyName = interner.intern("Other")
        let decoy = symbols.define(kind: .class, name: decoyName, fqName: [decoyName], declSite: nil, visibility: .public)
        let helperName = NameMangler.enumOrdinalToNameHelperName(for: try #require(symbols.symbol(owner)), interner: interner)
        let helper = symbols.define(kind: .function, name: helperName, fqName: [enumName, helperName], declSite: nil, visibility: .public)
        func member(_ name: String, kind: SymbolKind, parent: SymbolID) -> SymbolID {
            let id = interner.intern(name)
            let symbol = symbols.define(kind: kind, name: id, fqName: [parent == owner ? enumName : decoyName, id], declSite: nil, visibility: .public)
            symbols.setParentSymbol(parent, for: symbol)
            return symbol
        }
        let name = interner.intern("name")
        let ordinal = interner.intern("ordinal")
        let nameProperty = member("name", kind: .property, parent: owner)
        let ordinalField = member("ordinal", kind: .field, parent: owner)
        let foreign = member("name", kind: .property, parent: decoy)
        let wrongName = member("other", kind: .property, parent: owner)
        let arena = KIRArena()
        let receiver = arena.appendExpr(.intLiteral(1), type: types.intType)
        let existing = arena.appendTemporary(type: types.stringType)
        let preserved: [(SymbolID?, InternedString)] = [(nil, name), (foreign, name), (wrongName, name)]
        var input: [KIRInstruction] = []
        for (symbol, callee) in preserved {
            input.append(.call(symbol: symbol, callee: callee, arguments: [receiver], result: existing, canThrow: false))
            input.append(.virtualCall(symbol: symbol, callee: callee, receiver: receiver, arguments: [], result: existing, canThrow: false, dispatch: .vtable(slot: 0)))
        }
        input.append(.call(symbol: nameProperty, callee: name, arguments: [receiver, receiver], result: existing, canThrow: false))
        let prefixCount = input.count
        input += [
            .call(symbol: nameProperty, callee: name, arguments: [receiver], result: existing, canThrow: false),
            .virtualCall(symbol: nameProperty, callee: name, receiver: receiver, arguments: [receiver], result: nil, canThrow: true, dispatch: .vtable(slot: 0)),
            .call(symbol: ordinalField, callee: ordinal, arguments: [receiver], result: nil, canThrow: false),
            .virtualCall(symbol: ordinalField, callee: ordinal, receiver: receiver, arguments: [], result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
        ]
        let caller = KIRFunction(symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"),
                                 params: [], returnType: types.unitType, body: input + [.returnUnit], isSuspend: false, isInline: false)
        let decl = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        try EnumNameAccessLoweringPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: sema))
        guard case let .function(lowered)? = arena.decl(decl) else { Issue.record("missing lowered caller"); return }
        #expect(Array(lowered.body.prefix(prefixCount)) == Array(input.prefix(prefixCount)))
        #expect(lowered.body.count == input.count + 1)
        let rewritten = Array(lowered.body.dropFirst(prefixCount).dropLast())
        #expect(rewritten.count == 4)
        for (index, instruction) in rewritten.enumerated() {
            guard case let .call(symbol, callee, arguments, result, canThrow, _, _, _) = instruction else {
                Issue.record("expected rewritten call"); continue
            }
            #expect(arguments == [receiver] && !canThrow)
            let output = try #require(result)
            #expect(arena.exprType(output) == (index < 2 ? types.stringType : types.intType))
            if index < 2 {
                #expect(symbol == helper && callee == helperName)
                if index == 0 { #expect(output == existing) }
            } else {
                #expect(symbol == nil && callee != ordinal)
            }
        }
    }
}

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
}
