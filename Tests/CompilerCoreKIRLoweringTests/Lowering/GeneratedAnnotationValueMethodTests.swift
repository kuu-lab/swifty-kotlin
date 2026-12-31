@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct GeneratedAnnotationValueMethodTests {
    @Test
    func earlierSyntheticOverridesDoNotOwnGeneratedBodiesOrEscapeOverlapWarnings() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let interner = fixture.interner
        let types = fixture.types
        let owner = defineSemanticSymbol(in: fixture, kind: .annotationClass, fqName: ["pkg", "Tag"])
        let path = try #require(symbols.symbol(owner)).fqName
        let receiver = types.make(.classType(ClassType(classSymbol: owner)))
        let phase = DataFlowSemaPhase()
        var generated: Set<SymbolID> = []
        var keys: Set<BundledMemberKey> = []
        for (name, parameters, result, collect) in [
            ("equals", [types.nullableAnyType], types.booleanType, phase.collectSyntheticEquals),
            ("hashCode", [], types.intType, phase.collectSyntheticHashCode),
            ("toString", [], types.stringType, phase.collectSyntheticToString),
        ] {
            let member = interner.intern(name)
            let lookalike = defineSemanticSymbol(
                in: fixture, kind: .function, fqName: ["pkg", "Tag", name], flags: [.synthetic, .overrideMember]
            )
            symbols.setParentSymbol(owner, for: lookalike)
            symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiver, parameterTypes: parameters, returnType: result
            ), for: lookalike)
            collect(owner, path, receiver, false, symbols, types, nil, interner)
            let members = symbols.lookupAll(fqName: path + [member])
            try #require(members.count == 2 && members.first == lookalike)
            generated.insert(members[1])
            keys.insert(BundledMemberKey(ownerFQName: path, name: member, arity: parameters.count))
        }

        let diagnostics = DiagnosticEngine()
        BundledDeclarationIndex(keys: keys).warnSyntheticOverlaps(
            symbols: symbols, types: types, diagnostics: diagnostics, interner: interner
        )
        #expect(diagnostics.diagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0102", count: 3))

        let module = KIRModule(files: [], arena: fixture.kirArena)
        _ = module.arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(interner: interner, sema: fixture.sema))
        #expect(Set(module.arena.declarations.compactMap { $0.function?.symbol }) == generated)
    }

    @Test(arguments: ["canonical", "wrong-owner", "wrong-signature", "imported"])
    func onlyLocallyGeneratedMethodsOfTheExactOwnerAreSynthesized(shape: String) throws {
        let ctx = try semaContext(from: """
        annotation class Tag(val id: Int)
        class Outer { annotation class Tag(val id: Int) }
        """)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let types = sema.types
        let path = ["Outer", "Tag"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookup(fqName: path))
        let other = try #require(symbols.lookup(fqName: [ctx.interner.intern("Tag")]))
        var keys: Set<BundledMemberKey> = []
        var expected: Set<SymbolID> = []
        for name in ["equals", "hashCode", "toString"] {
            let member = ctx.interner.intern(name)
            let id = try #require(symbols.lookup(fqName: path + [member]))
            let signature = try #require(symbols.functionSignature(for: id))
            keys.insert(BundledMemberKey(ownerFQName: path, name: member, arity: signature.parameterTypes.count))
            switch shape {
            case "wrong-owner":
                symbols.setParentSymbol(other, for: id)
            case "wrong-signature":
                let receiver = try #require(signature.receiverType)
                let changed: FunctionSignature = switch name {
                case "equals":
                    FunctionSignature(receiverType: receiver, parameterTypes: [types.anyType], returnType: types.booleanType)
                case "hashCode": signature.replacingReturnType(types.stringType)
                default: signature.replacingReceiverType(types.makeNullable(receiver))
                }
                symbols.setFunctionSignature(changed, for: id)
            case "imported":
                symbols.insertFlags(.importedLibrary, for: id)
            default:
                expected.insert(id)
            }
        }

        BundledDeclarationIndex(keys: keys).warnSyntheticOverlaps(
            symbols: symbols, types: types, diagnostics: ctx.diagnostics, interner: ctx.interner
        )
        let collisions = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102", severity: .warning)
        #expect(collisions.count == (shape == "wrong-owner" || shape == "wrong-signature" ? 3 : 0))

        let module = KIRModule(files: [], arena: KIRArena())
        _ = module.arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
        try DataEnumSealedSynthesisPass().run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(Set(module.arena.declarations.compactMap { $0.function?.symbol }) == expected)
    }

    @Test
    func explicitOverridesInAnnotationsRetainDiagnostics() throws {
        _ = try semaContext(from: """
        annotation class BadEquals { override fun equals(other: Any?): Boolean = true }
        annotation class BadHash { override fun hashCode(): Int = 7 }
        annotation class BadText { override fun toString(): String = "bad" }
        """, expecting: [
            .error("KSWIFTK-SEMA-0401", containing: "override", count: 3),
            .error("KSWIFTK-SEMA-0419", containing: "members", count: 3),
        ])
    }
}
