extension DataFlowSemaPhase {
    func resolveCallbackReceiverDslMarkers(
        ast: ASTModule, bindings: BindingTable, symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        for (declID, symbolID) in bindings.declSymbols {
            guard case let .funDecl(function) = ast.arena.decl(declID),
                  function.valueParams.contains(where: { parameter in
                      guard let ref = parameter.type, case .annotated = ast.arena.typeRef(ref) else { return false }
                      return true
                  }),
                  let signature = symbols.functionSignature(for: symbolID),
                  signature.parameterTypes.count == function.valueParams.count,
                  let owner = symbols.symbol(symbolID),
                  let fileID = symbols.sourceFileID(for: symbolID) ?? owner.declSite?.start.file,
                  let file = ast.file(for: fileID)
            else { continue }
            var parameterTypes = signature.parameterTypes
            for (index, parameter) in function.valueParams.enumerated() {
                guard var ref = parameter.type,
                      case let .functionType(callback) = types.kind(of: parameterTypes[index]),
                      callback.receiver != nil
                else { continue }
                var markers: Set<String> = []
                while case let .annotated(base, annotations) = ast.arena.typeRef(ref) {
                    for annotation in annotations {
                        guard let id = resolveAnnotationSymbol(
                            named: annotation.name, in: file, symbols: symbols, interner: interner, types: types,
                            enclosingSymbol: symbolID, enclosingFQName: owner.fqName,
                            allowGlobalShortNameFallback: false
                        ), let declaration = symbols.symbol(id), declaration.kind == .annotationClass,
                        symbols.annotations(for: id).contains(where: {
                            $0.annotationFQName == KnownCompilerAnnotation.dslMarker.qualifiedName
                        }) else { continue }
                        markers.insert(declaration.fqName.map(interner.resolve).joined(separator: "."))
                    }
                    ref = base
                }
                guard !markers.isEmpty else { continue }
                parameterTypes[index] = types.attachingReceiverDslMarkers(markers.sorted(), to: parameterTypes[index])
            }
            if parameterTypes != signature.parameterTypes {
                symbols.setFunctionSignature(signature.replacingParameterTypes(parameterTypes), for: symbolID)
            }
        }
    }
}

extension TypeSystem {
    func attachingReceiverDslMarkers(_ markers: [String], to type: TypeID) -> TypeID {
        guard !markers.isEmpty, case let .functionType(callback) = kind(of: type), callback.receiver != nil else {
            return type
        }
        return make(.functionType(FunctionType(
            contextReceivers: callback.contextReceivers, receiver: callback.receiver,
            params: callback.params, returnType: callback.returnType, isSuspend: callback.isSuspend,
            isCallableReference: callback.isCallableReference, nullability: callback.nullability,
            throws: callback.throws, receiverDslMarkers: markers
        )))
    }
}
