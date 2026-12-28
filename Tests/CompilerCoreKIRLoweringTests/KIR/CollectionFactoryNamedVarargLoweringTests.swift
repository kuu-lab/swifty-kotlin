@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SetFactoryPackingABIContractTests {
    @Test(arguments: [false, true], [0, 1, 2])
    func selectedSetOverloadKeepsItsPackedTail(vararg: Bool, count: Int) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let sema = fixture.sema
        let arena = fixture.kirArena
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let names = ["setOf", "setOfNotNull"]
        let symbols = names.map { name in
            defineSemanticSymbol(in: fixture, kind: .function,
                fqName: ["kotlin", "collections", name], flags: [.synthetic])
        }
        sema.wellKnownSymbols = WellKnownSymbols(
            symbols: fixture.symbols, interner: fixture.interner, sourceManager: SourceManager()
        )
        for (name, symbol) in zip(names, symbols) {
            fixture.symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [fixture.types.anyType], returnType: fixture.types.anyType,
                valueParameterIsVararg: [vararg]), for: symbol)
            for named in count == 1 ? [false, true] : [false] {
                let args = (0..<count).map { index in
                    CallArgument(label: named ? fixture.interner.intern("elements") : nil,
                        expr: appendTypedExpr(.nameRef(fixture.interner.intern("arg\(index)"), makeRange()),
                            type: fixture.types.anyType, fixture: fixture))
                }
                let lowered = args.map { _ in arena.appendTemporary(type: fixture.types.anyType) }
                var instructions: [KIRInstruction] = []
                let result = try #require(fixture.driver.callLowerer.tryLowerCollectionFactoryCall(
                    args: args, loweredArgIDs: lowered, chosenCallee: symbol, boundType: nil,
                    sema: sema, arena: arena, interner: fixture.interner, instructions: &instructions
                ))
                let calls = kirCalls(in: instructions)
                let call = try #require(calls.last)
                #expect(call.result == result && !call.canThrow && call.thrownResult == nil)
                if count == 0 {
                    #expect(call.callee == lookup.kkEmptySetName && call.arguments.isEmpty)
                    #expect(instructions.count == 1)
                    continue
                }
                let expected = name == "setOfNotNull"
                    ? (count == 1 && !vararg ? lookup.kkSetOfNotNullSingleName : lookup.kkSetOfNotNullName)
                    : lookup.kkSetOfName
                #expect(call.callee == expected)
                try #require(call.arguments.count == 2)
                let array = call.arguments[0], countExpr = call.arguments[1]
                if named && vararg {
                    try #require(calls.count == 2)
                    #expect(array == lowered[0])
                    #expect(calls[0].callee == lookup.kkArraySizeName && calls[0].arguments == [array])
                    #expect(calls[0].result == countExpr)
                } else {
                    try #require(calls.count == count + 2)
                    #expect(calls[0].callee == lookup.kkArrayNewName && calls[0].result == array)
                    #expect(arena.expr(countExpr) == .intLiteral(Int64(count)))
                    #expect(instructions[call.index - 1] == .constValue(result: countExpr, value: .intLiteral(Int64(count))))
                    for (index, value) in lowered.enumerated() {
                        let setter = calls[index + 1]
                        try #require(setter.arguments.count == 3)
                        #expect(setter.callee == lookup.kkArraySetName && setter.arguments[0] == array && setter.arguments[2] == value)
                    }
                }
            }
        }
    }
}

@Suite
struct CollectionFactoryNamedVarargLoweringTests {
    @Test func namedArrayUsesTheSamePackingAsExplicitSpread() throws {
        let fixtures: [(String, String, String, String)] = [
            ("setOf", "elements", "Int", "Set<Int>"),
            ("mutableSetOf", "elements", "Int", "MutableSet<Int>"),
            ("listOfNotNull", "elements", "String?", "List<String>"),
            ("mutableListOf", "elements", "Int", "MutableList<Int>"),
            ("hashMapOf", "pairs", "Pair<String, Int>", "HashMap<String, Int>"),
            ("linkedMapOf", "pairs", "Pair<String, Int>", "LinkedHashMap<String, Int>"),
            ("arrayListOf", "elements", "Int", "ArrayList<Int>"),
            ("setOfNotNull", "elements", "String?", "Set<String>"),
            ("hashSetOf", "elements", "Int", "HashSet<Int>"),
            ("linkedSetOf", "elements", "Int", "LinkedHashSet<Int>"),
            ("mutableMapOf", "pairs", "Pair<String, Int>", "MutableMap<String, Int>"),
            ("mapOf", "pairs", "Pair<String, Int>", "Map<String, Int>"),
            ("listOf", "elements", "Int", "List<Int>"),
        ]
        let cases = fixtures.enumerated().map { index, fixture in
            let (factory, label, element, result) = fixture
            return """
            fun named\(index)(xs: Array<\(element)>): \(result) = \(factory)(\(label) = xs)
            fun spread\(index)(xs: Array<\(element)>): \(result) = \(factory)(*xs)
            """
        }.joined(separator: "\n")
        let ctx = try kirContext(from: cases, includeStdlib: true)
        let module = try #require(ctx.kir)
        // Compare the actual emitted call structure, without pinning any
        // internal runtime name. Equivalent argument forms must pack alike.
        func calls(_ name: String) throws -> [String] {
            try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
                .compactMap { instruction in
                    guard case let .call(_, callee, args, _, _, _, _, _) = instruction else { return nil }
                    return "\(ctx.interner.resolve(callee))/\(args.count)"
                }
        }
        for index in fixtures.indices {
            let named = try calls("named\(index)")
            let spread = try calls("spread\(index)")
            #expect(!named.isEmpty)
            #expect(named == spread, "Factory \(fixtures[index].0)")
        }
    }
}

@Suite
struct LegacySetFactoryEmissionTests {
    @Test(arguments: [false, true])
    func setFactoriesKeepEmptyAndPackedABI(hasResult: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let context = KIRContext(
            diagnostics: DiagnosticEngine(), options: makeCompilationContext(inputs: [], includeStdlib: false).options,
            interner: fixture.interner, sema: fixture.sema
        )
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let cases: [(InternedString, InternedString, Bool)] = [
            (fixture.interner.intern("emptySet"), lookup.kkSetOfName, false),
            (fixture.interner.intern("setOf"), lookup.kkSetOfName, false),
            (lookup.setOfNotNullName, lookup.kkSetOfNotNullName, false),
            (lookup.hashSetOfName, lookup.kkHashSetOfName, true),
            (lookup.mutableSetOfName, lookup.kkLinkedHashSetOfName, true),
            (lookup.linkedSetOfName, lookup.kkLinkedHashSetOfName, true),
        ]
        for (name, packedCallee, mutable) in cases {
            let factory = defineSemanticSymbol(in: fixture, kind: .function,
                fqName: ["kotlin", "collections", fixture.interner.resolve(name)])
            for vararg in [nil, false, true] as [Bool?] {
                if let vararg {
                    fixture.symbols.setFunctionSignature(FunctionSignature(
                        parameterTypes: [fixture.types.anyType], returnType: fixture.types.anyType,
                        valueParameterIsVararg: [vararg]), for: factory)
                }
                for count in 0...2 {
                    let arguments = (0..<count).map { _ in arena.appendTemporary(type: nil) }
                    let result = hasResult ? arena.appendTemporary(type: nil) : nil
                    var body = KIRLoweringEmitContext()
                    var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                    #expect(pass.rewriteFactoryAndBuilderCall(
                        symbol: factory, callee: name, arguments: arguments, result: result, thrownResult: nil,
                        module: module, ctx: context, lookup: lookup, state: &state, loweredBody: &body
                    ))
                    let calls = kirCalls(in: body.instructions)
                    let call = try #require(calls.last)
                    #expect(call.result == result && !call.canThrow && call.thrownResult == nil)
                    if let result { #expect(state.contains(.set, result)) }
                    if count == 0 && !mutable {
                        #expect(call.callee == lookup.kkEmptySetName && call.arguments.isEmpty)
                        #expect(body.instructions.count == 1)
                    } else {
                        let expected = name == lookup.setOfNotNullName && count == 1 && vararg != true
                            ? lookup.kkSetOfNotNullSingleName : packedCallee
                        #expect(call.callee == expected)
                        try #require(call.arguments.count == 2)
                        let array = call.arguments[0], countExpr = call.arguments[1]
                        #expect(body.instructions.first == .constValue(result: countExpr, value: .intLiteral(Int64(count))))
                        if count == 0 {
                            #expect(body.instructions.count == 3)
                            #expect(body.instructions[1] == .constValue(result: array, value: .intLiteral(0)))
                        } else {
                            try #require(calls.count == count + 2)
                            #expect(calls[0].callee == lookup.kkArrayNewName && calls[0].arguments == [countExpr] && calls[0].result == array)
                            #expect(body.instructions.count == 3 + 2 * count)
                            for (index, stored) in arguments.enumerated() {
                                let setter = calls[index + 1]
                                #expect(setter.callee == lookup.kkArraySetName)
                                try #require(setter.arguments.count == 3)
                                #expect(setter.arguments[0] == array && setter.arguments[2] == stored)
                                #expect(body.instructions[2 + index * 2] == .constValue(result: setter.arguments[1], value: .intLiteral(Int64(index))))
                            }
                        }
                    }
                }
            }
        }
    }
}
