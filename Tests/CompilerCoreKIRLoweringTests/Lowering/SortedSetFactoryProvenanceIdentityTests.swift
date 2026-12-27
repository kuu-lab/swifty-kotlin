@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionConstructorRecognitionTests {
    @Test
    func constructorRecognitionRetainsOwnerFallbackAndDelegatedExclusion() {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let module = KIRModule(files: [], arena: arena)
        let options = makeCompilationContext(inputs: [], includeStdlib: false).options
        let context = KIRContext(diagnostics: DiagnosticEngine(), options: options, interner: fixture.interner, sema: fixture.sema)
        let untypedContext = KIRContext(diagnostics: DiagnosticEngine(), options: options, interner: fixture.interner)
        let lookup = CollectionLiteralLookupTables(interner: fixture.interner)
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        let alias = fixture.interner.intern("renamedConstructor")
        let initName = fixture.interner.intern("<init>")
        let value = arena.appendTemporary(type: fixture.types.intType)
        for name in ["HashSet", "TreeSet", "TreeMap"] {
            let fqName = (name == "HashSet" ? ["kotlin", "collections"] : ["java", "util"]) + [name]
            let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: fqName)
            let user = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["user", name])
            let ownerType = fixture.types.make(.classType(ClassType(classSymbol: owner)))
            let userType = fixture.types.make(.classType(ClassType(classSymbol: user)))
            let result = arena.appendTemporary(type: ownerType)
            let userResult = arena.appendTemporary(type: userType)
            func ctor(_ parent: SymbolID, _ components: [String]) -> SymbolID {
                let symbol = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: components + ["<init>"])
                fixture.symbols.setParentSymbol(parent, for: symbol)
                fixture.symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: [fixture.types.intType], returnType: fixture.types.unitType), for: symbol
                )
                return symbol
            }
            let actual = ctor(owner, fqName)
            let wrong = ctor(user, ["user", name])
            let bare = fixture.interner.intern(name)
            func recognizes(
                _ callee: InternedString, _ symbol: SymbolID?, _ arguments: [KIRExprID],
                _ result: KIRExprID?, _ ctx: KIRContext
            ) -> Bool {
                switch name {
                case "HashSet":
                    return pass.isHashSetConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                case "TreeSet":
                    return pass.isTreeSetConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                default:
                    return pass.isTreeMapConstructor(
                        callee: callee, symbol: symbol, arguments: arguments, result: result, module: module, lookup: lookup, ctx: ctx
                    )
                }
            }
            #expect(recognizes(bare, actual, [value], nil, context))
            #expect(recognizes(alias, actual, [value], nil, context))
            #expect(!recognizes(bare, wrong, [value], result, context))
            #expect(!recognizes(alias, wrong, [value], result, context))
            #expect(!recognizes(initName, actual, [result, value], result, context))
            #expect(recognizes(initName, nil, [], result, context))
            #expect(!recognizes(initName, nil, [], userResult, context))
            #expect(!recognizes(alias, nil, [], result, context))
            #expect(recognizes(bare, nil, [], nil, context) == (name == "HashSet"))
            #expect(recognizes(bare, nil, [], nil, untypedContext) == (name == "HashSet"))
            #expect(!recognizes(initName, nil, [], result, untypedContext))
        }
    }
}

@Suite
struct SortedSetFactoryProvenanceIdentityTests {
    @Test
    func ordinarySortedSetFactoryNamesDoNotTagUserObjectsAsRuntimeCollections() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary-fake"
        }
        fun sortedSetOf(marker: Int): Fake = Fake()
        fun TreeSet(marker: Int): Fake = Fake()
        fun renamed(marker: Int): Fake = Fake()
        fun userSorted(): String = sortedSetOf(1).iterator()
        fun userTree(): String = TreeSet(2).iterator()
        fun control(): String = renamed(3).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userSorted", "sortedSetOf"), ("userTree", "TreeSet"),
            ("control", "renamed"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}
