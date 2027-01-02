@testable import CompilerCore
import Testing

extension UnsafeVarianceSymbolsTests {
    @Test
    func missingResolutionAndNestedCapturesPreserveLocalSymbolCollection() {
        let arena = ASTArena()
        let types = TypeSystem()
        let interner = StringInterner()
        func named(_ name: String) -> TypeRefID {
            arena.appendTypeRef(.named(path: [interner.intern(name)], args: [], nullable: false))
        }
        func annotated(_ ref: TypeRefID) -> TypeRefID {
            arena.appendTypeRef(.annotated(base: ref, annotations: [AnnotationNode(name: "UnsafeVariance")]))
        }

        let missing = named("Missing")
        let element = named("Element")
        let wrapper = arena.appendTypeRef(.named(
            path: [interner.intern("Wrapper")], args: [.star, .out(annotated(element))], nullable: false
        ))
        let root = arena.appendTypeRef(.intersection(parts: [annotated(missing), annotated(wrapper)]))
        let local = SymbolID(rawValue: Int32.min)
        let captured = SymbolID(rawValue: 41)
        let parameter = types.make(.typeParam(TypeParamType(symbol: local)))
        let capture = types.make(.typeParam(TypeParamType(
            symbol: captured, capture: CapturedTypeBounds(identity: 2, lower: types.nothingType, upper: parameter)
        )))
        let function = types.make(.functionType(FunctionType(
            contextReceivers: [capture], receiver: parameter, params: [capture], returnType: parameter
        )))
        var inspected: [TypeRefID] = []
        let result = LeanParser.unsafeVarianceSymbols(
            in: root, arena: arena, types: types, localSymbols: [local, captured]
        ) { ref in
            inspected.append(ref)
            if ref == missing { return nil }
            return ref == wrapper ? function : parameter
        }
        #expect(inspected == [missing, wrapper, element])
        #expect(result == [local])
    }
}
