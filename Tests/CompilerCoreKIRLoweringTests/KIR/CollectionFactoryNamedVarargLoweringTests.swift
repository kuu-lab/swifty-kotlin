@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
