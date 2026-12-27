#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
@testable import GoldenHarnessSupport
import Testing

extension GoldenHarnessFixtureOwnedRenderingTests {
    @Test
    func requiredSymbolExpansionVisitsEachDiscoveredDependencyInFIFOOrder() {
        let (sema, symbols, types, interner) = makeSemaModule()
        func define(_ name: String, kind: SymbolKind) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: kind, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public)
        }

        let root = define("root", kind: .function)
        let a = define("A", kind: .class)
        let b = define("B", kind: .class)
        let c = define("C", kind: .class)
        let typeParameter = define("T", kind: .typeParameter)
        let valueParameter = define("param", kind: .valueParameter)
        let aType = types.make(.classType(ClassType(classSymbol: a)))
        let bType = types.make(.classType(ClassType(classSymbol: b)))
        let cType = types.make(.classType(ClassType(classSymbol: c)))
        let callback = types.make(.functionType(FunctionType(params: [bType, aType], returnType: bType)))
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: aType, parameterTypes: [callback], returnType: aType,
            valueParameterSymbols: [valueParameter], typeParameterSymbols: [typeParameter],
            typeParameterUpperBoundsList: [[cType, aType]]
        ), for: root)
        symbols.setPropertyType(callback, for: valueParameter)

        let extra = define("extra", kind: .property)
        let d = define("D", kind: .class)
        symbols.setPropertyType(types.make(.classType(ClassType(classSymbol: d))), for: extra)

        let ctx = StableRenderContext(
            sema: sema, interner: interner,
            ast: ASTModule(declarationCount: 0, tokenCount: 0),
            sourceManager: SourceManager()
        )
        // Install the marker after the render context's initial key calculation.
        // The deferred-signature callback observes first queries without changing
        // the stored metadata, including queries of non-function dependencies.
        let order = [root, a, b, c, typeParameter, valueParameter]
        var queried: [SymbolID] = []
        symbols.deferFunctionSignatures(Set(order)) { queried.append($0) }
        ctx.requireSymbol(root)
        ctx.requireSymbol(root)
        ctx.expandRequiredSymbols()
        #expect(queried == order)
        #expect(ctx.requiredSymbols == Set(order.map(\.rawValue)))
        ctx.expandRequiredSymbols()
        #expect(ctx.requiredSymbols == Set(order.map(\.rawValue)))
        ctx.requireSymbol(extra)
        ctx.expandRequiredSymbols()
        #expect(ctx.requiredSymbols == Set((order + [extra, d]).map(\.rawValue)))
    }
}
#endif
