
extension DataFlowSemaPhase {
    func validateConstructorDelegation(
        ast: ASTModule,
        symbols: SymbolTable,
        diagnostics: DiagnosticEngine
    ) {
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl,
                      !classDecl.secondaryConstructors.isEmpty,
                      let classSymbol = symbols.symbols(atDeclSite: classDecl.range).first(where: { id in
                          guard let sym = symbols.symbol(id) else { return false }
                          return sym.kind == .class || sym.kind == .enumClass || sym.kind == .annotationClass
                      })
                else {
                    continue
                }
                let constructors = classDecl.secondaryConstructors
                let hasSuperclass = symbols.directSupertypes(for: classSymbol).contains {
                    let kind = symbols.symbol($0)?.kind
                    return kind == .class || kind == .enumClass
                }
                guard let plan = LeanParser.constructorDelegationDiagnostics(
                    hasPrimarySyntax: classDecl.hasPrimaryConstructorSyntax,
                    hasSuperclass: hasSuperclass,
                    kinds: constructors.map { $0.delegationCall?.kind }
                ) else {
                    LeanParser.reportUnavailable(diagnostics, at: classDecl.range)
                    return
                }

                for (constructor, diagnostic) in zip(constructors, plan) {
                    switch diagnostic {
                    case .none:
                        continue
                    case .missingSuperclass:
                        diagnostics.error(
                            "KSWIFTK-SEMA-0021",
                            "Cannot delegate to super: class has no superclass.",
                            range: constructor.delegationCall?.range
                        )
                    case .delegationCycle:
                        diagnostics.error(
                            "KSWIFTK-SEMA-0412",
                            "there's a cycle in the delegation calls chain.",
                            range: constructor.delegationCall?.range ?? constructor.range
                        )
                    }
                }
            }
        }
    }
}
