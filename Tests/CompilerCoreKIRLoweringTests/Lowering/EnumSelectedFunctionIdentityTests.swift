@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledEnumProbePolicyTests {
    @Test(arguments: [false, true])
    func bundledEnumProbesPreserveSourceAndMemberPolicy(sourceBacked: Bool) throws {
        let paths = [
            ["kotlinx", "serialization", "EncodeDefault", "Mode"],
            ["kotlin", "coroutines", "intrinsics", "CoroutineSingletons"],
            ["kotlin", "native", "MemoryModel"],
            ["kotlin", "native", "OsFamily"],
            ["kotlin", "reflect", "KVariance"],
            ["kotlin", "reflect", "KParameter", "Kind"],
            ["kotlin", "text", "CharCategory"],
            ["kotlin", "text", "CharDirectionality"],
            ["kotlin", "native", "CpuArchitecture"],
        ]
        for route in ["values", "entries", "valueOf", "companionEntries", "companionValueOf", "type"] {
            let fixture = makeKIRDirectLoweringFixture()
            let arena = fixture.kirArena
            var expected: [SymbolID] = []
            // Define in reverse order to ensure probe ordering follows declaration policy, not symbol IDs.
            for (index, path) in paths.enumerated().reversed() {
                let fqName = path.map(fixture.interner.intern)
                let owner = fixture.symbols.define(
                    kind: .enumClass, name: fqName.last!, fqName: fqName,
                    declSite: sourceBacked ? makeRange() : nil, visibility: .public,
                    flags: [.expectDeclaration]
                )
                let companionPath = path + ["Companion"]
                let companion = defineSemanticSymbol(in: fixture, kind: .object, fqName: companionPath)
                fixture.symbols.setCompanionObjectSymbol(companion, for: owner)
                let ownValues = defineSemanticSymbol(in: fixture, kind: .function, fqName: path + ["values"])
                let ownEntries = defineSemanticSymbol(in: fixture, kind: .property, fqName: path + ["entries"])
                let ownValueOf = defineSemanticSymbol(in: fixture, kind: .function, fqName: path + ["valueOf"])
                let companionEntries = defineSemanticSymbol(in: fixture, kind: .property, fqName: companionPath + ["entries"])
                let companionValueOf = defineSemanticSymbol(in: fixture, kind: .function, fqName: companionPath + ["valueOf"])
                let expr = ExprID(rawValue: Int32(index))
                switch route {
                case "values":
                    fixture.bindings.bindIdentifier(expr, symbol: ownValues)
                case "entries":
                    fixture.bindings.bindIdentifier(expr, symbol: ownEntries)
                case "valueOf":
                    fixture.bindings.bindCall(expr, binding: .init(
                        chosenCallee: ownValueOf, substitutedTypeArguments: [], parameterMapping: [:]
                    ))
                case "companionEntries":
                    fixture.bindings.bindIdentifier(expr, symbol: companionEntries)
                case "companionValueOf":
                    fixture.bindings.bindCall(expr, binding: .init(
                        chosenCallee: companionValueOf, substitutedTypeArguments: [], parameterMapping: [:]
                    ))
                default:
                    fixture.bindings.bindExprType(expr, type: fixture.types.make(.classType(ClassType(classSymbol: owner))))
                }
                let memoryModel = path == ["kotlin", "native", "MemoryModel"]
                if memoryModel ? ["values", "entries", "valueOf"].contains(route)
                    : sourceBacked && ["values", "companionEntries", "companionValueOf", "type"].contains(route)
                {
                    expected.append(owner)
                }
            }
            let module = KIRModule(files: [], arena: arena)
            try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(
                moduleName: "BundledEnumProbe", interner: fixture.interner, sema: fixture.sema
            ))
            let actual = arena.declarations.compactMap { declaration -> SymbolID? in
                guard case let .nominalType(nominal) = declaration else { return nil }
                return nominal.symbol
            }
            #expect(actual == Array(expected.reversed()), "Unexpected probe policy for \(route)")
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
