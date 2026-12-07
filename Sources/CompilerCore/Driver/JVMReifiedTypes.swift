import Foundation

extension JVMProgramBuilder {
    func specialized(_ id: TypeID, visiting: Set<SymbolID> = []) -> TypeID {
        specialized(id, mapping: inlineTypeArguments, visiting: visiting)
    }
    func specialized(_ id: TypeID, mapping: [SymbolID: TypeID], visiting: Set<SymbolID> = []) -> TypeID {
        guard !mapping.isEmpty else { return id }
        switch sema.types.kind(of: id) {
        case let .typeParam(t):
            guard !visiting.contains(t.symbol), let replacement = mapping[t.symbol], replacement != id else { return id }
            let actual = specialized(replacement, mapping: mapping, visiting: visiting.union([t.symbol]))
            return t.nullability == .nullable ? sema.types.makeNullable(actual) : actual
        case let .intersection(parts): return sema.types.make(.intersection(parts.map { specialized($0, mapping: mapping, visiting: visiting) }))
        case let .classType(t):
            return sema.types.make(.classType(ClassType(classSymbol: t.classSymbol, args: t.args.map { arg in arg.mapTypes { specialized($0, mapping: mapping, visiting: visiting) } }, nullability: t.nullability)))
        case let .functionType(f):
            return sema.types.make(.functionType(FunctionType(contextReceivers: f.contextReceivers.map { specialized($0, mapping: mapping, visiting: visiting) }, receiver: f.receiver.map { specialized($0, mapping: mapping, visiting: visiting) }, params: f.params.map { specialized($0, mapping: mapping, visiting: visiting) }, returnType: specialized(f.returnType, mapping: mapping, visiting: visiting), isSuspend: f.isSuspend, isCallableReference: f.isCallableReference, nullability: f.nullability, throws: f.throws.map { specialized($0, mapping: mapping, visiting: visiting) })))
        default: return id
        }
    }
    func validReifiedArgument(_ id: TypeID) -> Bool {
        let result = reifiedTypeLeaf(specialized(id), specializeElement: { specialized($0) })
        return result.step != .reject
    }

    func isReifiedParameter(_ id: TypeID) -> Bool {
        if case let .typeParam(t) = sema.types.kind(of: id) { return sema.symbols.symbol(t.symbol)?.flags.contains(.reifiedTypeParameter) == true }
        return false
    }

    func reifiedUse(_ id: TypeID) -> String? {
        let actual = specialized(id)
        let result = reifiedTypeLeaf(actual, specializeElement: { $0 })
        guard result.step == .useParameter,
              case let .typeParam(parameter) = sema.types.kind(of: result.type),
              let symbol = sema.symbols.symbol(parameter.symbol)
        else { return nil }
        let name = context.interner.resolve(symbol.name)
        let suffix = sema.types.nullability(of: actual) == .nullable ? "?" : ""
        return String(repeating: "[", count: result.arrayDepth) + name + suffix
    }

    private func reifiedTypeLeaf(
        _ root: TypeID,
        specializeElement: (TypeID) -> TypeID
    ) -> (step: LeanParser.JVMReifiedTypeStep, type: TypeID, arrayDepth: Int) {
        var type = root
        var arrayDepth = 0
        while true {
            let (shape, element) = reifiedTypeShape(type)
            let step = LeanParser.jvmReifiedTypeStep(for: shape)
            guard step == .visitElement else { return (step, type, arrayDepth) }
            guard let element else {
                preconditionFailure("A reified array traversal requires an element type.")
            }
            type = specializeElement(element)
            arrayDepth += 1
        }
    }

    private func reifiedTypeShape(_ type: TypeID) -> (LeanParser.JVMReifiedTypeShape, TypeID?) {
        switch sema.types.kind(of: type) {
        case .typeParam:
            return (isReifiedParameter(type) ? .reifiedParameter : .plainParameter, nil)
        case let .classType(classType) where (try? className(classType.classSymbol)) == "kotlin/Array":
            switch classType.args.first {
            case nil: return (.arrayWithoutArgument, nil)
            case let .invariant(element)?: return (.invariantArray, element)
            case let .out(element)?: return (.outArray, element)
            case let .in(element)?: return (.inArray, element)
            case .star?: return (.starArray, nil)
            }
        default:
            return (.concrete, nil)
        }
    }
}
