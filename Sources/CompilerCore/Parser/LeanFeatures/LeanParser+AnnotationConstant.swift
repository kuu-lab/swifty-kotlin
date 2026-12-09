extension LeanParser {
    private typealias ReadAnnotationNode = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64
    private typealias ReadAnnotationArgument = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt32
    private typealias CheckAnnotationConstant = @convention(c) (
        UInt32, UnsafeRawPointer, ReadAnnotationNode, ReadAnnotationArgument
    ) -> UInt64

    private static let annotationConstantEntry = featureSymbol(
        "kswiftk_lean_parser_annotation_constant", as: CheckAnnotationConstant.self
    )

    private struct AnnotationConstantInput {
        let ctx: TypeInferenceContext
        let names: KnownCompilerNames
        let folds: (ExprID) -> Bool

        func symbol(for expression: ExprID) -> SemanticSymbol? {
            ctx.sema.bindings.identifierSymbol(for: expression).flatMap { ctx.sema.symbols.symbol($0) }
        }

        func ownerKind(of symbol: SemanticSymbol?) -> SymbolKind? {
            guard let symbol,
                  let owner = ctx.sema.symbols.lookup(fqName: Array(symbol.fqName.dropLast())) else { return nil }
            return ctx.sema.symbols.symbol(owner)?.kind
        }
    }

    private enum AnnotationNodeShape: UInt64 {
        case invalid = 0, folded, nameRef, callableRef, call
    }

    private static func annotationSymbolKindCode(_ kind: SymbolKind?) -> UInt64 {
        switch kind {
        case .field: 1
        case .constructor: 2
        case .class: 3
        case .interface: 4
        case .object: 5
        case .enumClass: 6
        case .annotationClass: 7
        case .typeAlias: 8
        default: 0
        }
    }

    private static let readAnnotationNode: ReadAnnotationNode = { state, rawID in
        let input = state.assumingMemoryBound(to: AnnotationConstantInput.self).pointee
        let id = ExprID(rawValue: Int32(bitPattern: rawID))
        guard let expression = input.ctx.ast.arena.expr(id) else { return AnnotationNodeShape.invalid.rawValue }
        if input.folds(id) { return AnnotationNodeShape.folded.rawValue }

        // The low byte is the shape. Four symbol-kind nibbles and two flags follow it.
        // The high word stores the argument count.
        switch expression {
        case .nameRef:
            let symbol = input.symbol(for: id)
            return AnnotationNodeShape.nameRef.rawValue
                | (annotationSymbolKindCode(symbol?.kind) << 8)
                | (annotationSymbolKindCode(input.ownerKind(of: symbol)) << 12)
        case let .callableRef(receiver, member, _):
            guard member == input.names.className else { return AnnotationNodeShape.callableRef.rawValue }
            let receiverKind = receiver.flatMap { input.symbol(for: $0)?.kind }
            return AnnotationNodeShape.callableRef.rawValue
                | (annotationSymbolKindCode(receiverKind) << 8) | (1 << 24)
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            let symbol = arguments.isEmpty ? input.symbol(for: id) : nil
            let callee = input.ctx.sema.bindings.callBinding(for: id).flatMap {
                input.ctx.sema.symbols.symbol($0.chosenCallee)
            }
            var word = AnnotationNodeShape.call.rawValue
                | (annotationSymbolKindCode(symbol?.kind) << 8)
                | (annotationSymbolKindCode(input.ownerKind(of: symbol)) << 12)
                | (annotationSymbolKindCode(callee?.kind) << 16)
                | (UInt64(arguments.count) << 32)
            if let callee {
                if callee.kind == .constructor {
                    word |= annotationSymbolKindCode(input.ownerKind(of: callee)) << 20
                }
                if callee.fqName.count == 2, callee.fqName.first == input.names.kotlin {
                    word |= 1 << 24
                }
                if input.names.arrayFactoryFunctionNames.contains(callee.name) {
                    word |= 1 << 25
                }
            }
            return word
        default:
            return AnnotationNodeShape.invalid.rawValue
        }
    }

    private static let readAnnotationArgument: ReadAnnotationArgument = { state, rawID, index in
        let input = state.assumingMemoryBound(to: AnnotationConstantInput.self).pointee
        let id = ExprID(rawValue: Int32(bitPattern: rawID))
        switch input.ctx.ast.arena.expr(id) {
        case let .call(_, _, arguments, _), let .memberCall(_, _, _, arguments, _):
            if arguments.indices.contains(index) {
                return UInt32(bitPattern: arguments[index].expr.rawValue)
            }
        default:
            break
        }
        return UInt32(bitPattern: ExprID.invalid.rawValue)
    }

    static func annotationConstant(
        _ root: ExprID, ctx: TypeInferenceContext, folds: @escaping (ExprID) -> Bool
    ) -> Bool? {
        guard let check = annotationConstantEntry else { return nil }
        let input = AnnotationConstantInput(ctx: ctx, names: KnownCompilerNames(interner: ctx.interner), folds: folds)
        let result = withUnsafePointer(to: input) {
            check(UInt32(bitPattern: root.rawValue), UnsafeRawPointer($0), readAnnotationNode, readAnnotationArgument)
        }
        switch result {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}
