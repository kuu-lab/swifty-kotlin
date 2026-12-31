@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitMutableIteratorNominalAuthorityTests {
    @Test(arguments: [false, true], [false, true])
    func implicitMutableIteratorResultNeverUsesTheFactory(factoryFirst: Bool, imported: Bool) throws {
        let phase = DataFlowSemaPhase()
        let fixture = makeTypeCheckFixture()
        let symbols = fixture.symbols
        let types = fixture.types
        let interner = fixture.interner
        let pkg = ["kotlin", "collections"].map(interner.intern)
        let mutableIteratorName = interner.intern("MutableIterator")
        let fqName = pkg + [mutableIteratorName]
        let range = makeRange()
        let flags: SymbolFlags = imported ? [.importedLibrary] : []
        func defineFactory() -> SymbolID {
            let factory = symbols.define(kind: .function, name: mutableIteratorName, fqName: fqName,
                declSite: imported ? nil : range, visibility: .public, flags: flags)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [types.stringType], returnType: types.stringType
            ), for: factory)
            return factory
        }
        let earlyFactory = factoryFirst ? defineFactory() : nil
        phase.registerSyntheticCollectionStubs(symbols: symbols, types: types, interner: interner)
        let factory = earlyFactory ?? defineFactory()
        let nominal = try #require(lookupCollectionIteratorInterface(fqName: fqName, symbols: symbols))
        #expect(nominal != factory)
        #expect(symbols.lookup(fqName: fqName) == (factoryFirst ? factory : nominal))
        let expected = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.out(types.intType)], nullability: .nonNull
        )))
        let iteratorName = interner.intern("iterator")
        // Only List and Collection have bootstrap nominal registrations.
        // MutableSet is source-owned and requires an authored declaration.
        for receiverName in ["MutableList", "MutableCollection"] {
            let receiverOwner = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern(receiverName)]))
            let receiver = types.make(.classType(ClassType(
                classSymbol: receiverOwner, args: [.invariant(types.intType)], nullability: .nonNull
            )))
            let ctx = fixture.makeInferenceContext().with(implicitReceiverType: receiver)
            let callee = fixture.astArena.appendExpr(.nameRef(iteratorName, range))
            let call = fixture.astArena.appendExpr(.call(callee: callee, typeArgs: [], args: [], range: range))
            var locals: LocalBindings = [:]
            let returned = try #require(fixture.driver.callChecker.tryBindImplicitReceiverCollectionMemberCall(
                call, calleeName: iteratorName, args: [], range: range, ctx: ctx,
                locals: &locals, expectedType: nil, explicitTypeArgs: []
            ), "implicit iterator should bind for \(receiverName)")
            #expect(returned == expected)
            #expect(fixture.bindings.exprType(for: call) == expected)
            let binding = try #require(fixture.bindings.callBinding(for: call))
            let chosen = binding.chosenCallee
            #expect(chosen != factory)
            #expect(symbols.symbol(chosen)?.name == iteratorName)
            #expect(symbols.functionSignature(for: chosen)?.parameterTypes.isEmpty == true)
            #expect(binding.parameterMapping.isEmpty)
            #expect(fixture.bindings.callableTarget(for: call) == .symbol(chosen))
            #expect(fixture.bindings.implicitReceiverMemberNames[call] == iteratorName)
            if receiverName == "MutableList" {
                #expect(symbols.externalLinkName(for: chosen) == "kk_list_iterator")
            }
        }
        #expect(symbols.functionSignature(for: factory)?.returnType == types.stringType)
        #expect(!fixture.diagnostics.hasError)
    }
}
