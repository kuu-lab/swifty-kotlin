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
}

extension EnumSelectedFunctionIdentityTests {
    @Test
    func nearestEnumAncestorWorksForEntriesAndProducerWithoutOverridingDeclaredReturnType() throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        func define(_ name: String, kind: SymbolKind, parent: SymbolID? = nil, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            let path = parent.flatMap { symbols.symbol($0)?.fqName } ?? []
            let symbol = symbols.define(kind: kind, name: id, fqName: path + [id], declSite: nil, visibility: .public, flags: flags)
            if let parent { symbols.setParentSymbol(parent, for: symbol) }
            return symbol
        }
        let outer = define("Outer", kind: .enumClass)
        let inner = define("Inner", kind: .enumClass, parent: outer)
        let companion = define("Companion", kind: .object, parent: inner)
        let other = define("Other", kind: .class)
        let outerGetter = define("entries$get", kind: .function, parent: outer)
        let innerGetter = define("entries$get", kind: .function, parent: inner)
        let toString = define("toString", kind: .function, parent: inner)
        let outerString = define("toString", kind: .function, parent: outer)
        let direct = define("entries", kind: .property, parent: outer, flags: [.synthetic])
        let nested = define("entries", kind: .property, parent: companion, flags: [.synthetic])
        let foreign = define("entries", kind: .property, parent: other, flags: [.synthetic])
        let producer = define("produce", kind: .function, parent: companion)
        let nonenumReturn = define("number", kind: .function, parent: companion)
        let enumReturn = define("otherEnum", kind: .function, parent: other)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: nonenumReturn)
        let outerType = types.make(.classType(ClassType(classSymbol: outer)))
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: outerType), for: enumReturn)
        let missing = SymbolID(rawValue: Int32.max)
        let arena = KIRArena()
        let entriesName = interner.intern("entries")
        let conversion = LoweringTestRuntime.callee("any_member_to_string", interner: interner)
        var body: [KIRInstruction] = []
        var expected: [(KIRExprID, SymbolID?)] = []
        for (property, getter) in [(direct, outerGetter), (nested, innerGetter), (foreign, foreign)] {
            let result = arena.appendTemporary(type: types.anyType)
            body.append(.call(symbol: property, callee: entriesName, arguments: [], result: result, canThrow: false))
            expected.append((result, getter))
        }
        let producers: [(SymbolID, SymbolID?)] = [(producer, toString), (inner, toString), (other, nil),
                                                   (missing, nil), (nonenumReturn, nil), (enumReturn, outerString)]
        for (selected, target) in producers {
            let value = arena.appendTemporary()
            let result = arena.appendTemporary(type: types.stringType)
            body.append(.call(symbol: selected, callee: interner.intern("produce"), arguments: [], result: value, canThrow: false))
            body.append(.call(callee: conversion, arguments: [value], result: result, canThrow: false))
            expected.append((result, target))
        }
        let decl = arena.appendDecl(.function(KIRFunction(symbol: SymbolID(rawValue: 9000), name: interner.intern("caller"),
            params: [], returnType: types.unitType, body: body + [.returnUnit], isSuspend: false, isInline: false)))
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(interner: interner, sema: sema)
        try EnumEntriesLoweringPass().run(module: module, ctx: context)
        try EnumNameAccessLoweringPass().run(module: module, ctx: context)
        let lowered = try #require(arena.decl(decl)?.function)
        let calls = loweringCalls(in: lowered.body)
        for (result, target) in expected {
            let call = try #require(calls.first { $0.result == result })
            #expect(call.symbol == target)
        }
    }
}
