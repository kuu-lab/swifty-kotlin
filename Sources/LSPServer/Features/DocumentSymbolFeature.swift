import CompilerCore

public enum DocumentSymbolFeature {
    public static func documentSymbols(for analysis: Analyzer.Analysis) -> [DocumentSymbol] {
        guard
            let fileID = analysis.fileID,
            let ast = analysis.context.ast,
            let file = ast.file(for: fileID)
        else {
            return []
        }
        let outline = Outline(
            arena: ast.arena,
            interner: analysis.context.interner,
            sourceManager: analysis.context.sourceManager
        )
        return outline.documentSymbols(for: file.topLevelDecls)
    }

    private struct Outline {
        struct Candidate {
            let declaration: Decl
            let role: LeanDocumentSymbolPlan.Role
            let range: LSPRange

            var planInput: LeanDocumentSymbolPlan.Candidate {
                let shape: LeanDocumentSymbolPlan.Shape = switch declaration {
                case let .classDecl(decl): decl.modifiers.contains(.enumModifier) ? .enumClass : .classDecl
                case .interfaceDecl: .interfaceDecl
                case .objectDecl: .objectDecl
                case .funDecl: .functionDecl
                case let .propertyDecl(decl): decl.isVar ? .mutableProperty : .immutableProperty
                case .typeAliasDecl: .typeAlias
                case .enumEntryDecl: .enumEntry
                }
                return .init(shape: shape, role: role, line: range.start.line, character: range.start.character)
            }
        }

        let arena: ASTArena
        let interner: StringInterner
        let sourceManager: SourceManager

        func documentSymbols(for ids: [DeclID]) -> [DocumentSymbol] {
            symbols(for: ids.compactMap { candidate(for: $0, role: .topLevel) }, isChildren: false)
        }

        private func candidate(for id: DeclID, role: LeanDocumentSymbolPlan.Role) -> Candidate? {
            arena.decl(id).map { candidate(for: $0, role: role) }
        }

        private func candidate(for declaration: Decl, role: LeanDocumentSymbolPlan.Role) -> Candidate {
            Candidate(declaration: declaration, role: role, range: LSPConvert.range(declaration.range, sourceManager))
        }

        private func symbols(for candidates: [Candidate], isChildren: Bool) -> [DocumentSymbol] {
            let plan = LeanDocumentSymbolPlan.plan(count: candidates.count, isChildren: isChildren) {
                candidates[$0].planInput
            }
            return plan.map { symbol(for: candidates[$0.index], kind: $0.kind) }
        }

        private func symbol(for candidate: Candidate, kind: Int) -> DocumentSymbol {
            let name: InternedString
            let children: [DocumentSymbol]
            switch candidate.declaration {
            case let .classDecl(decl):
                name = decl.name
                children = childSymbols(
                    enumEntries: decl.enumEntries,
                    properties: decl.memberProperties,
                    functions: decl.memberFunctions,
                    nestedClasses: decl.nestedClasses,
                    nestedObjects: decl.nestedObjects,
                    companion: decl.companionObject
                )
            case let .interfaceDecl(decl):
                name = decl.name
                children = childSymbols(
                    properties: decl.memberProperties,
                    functions: decl.memberFunctions,
                    nestedClasses: decl.nestedClasses,
                    nestedObjects: decl.nestedObjects,
                    companion: decl.companionObject
                )
            case let .objectDecl(decl):
                name = decl.name
                children = childSymbols(
                    properties: decl.memberProperties,
                    functions: decl.memberFunctions,
                    nestedClasses: decl.nestedClasses,
                    nestedObjects: decl.nestedObjects
                )
            case let .funDecl(decl):
                (name, children) = (decl.name, [])
            case let .propertyDecl(decl):
                (name, children) = (decl.name, [])
            case let .typeAliasDecl(decl):
                (name, children) = (decl.name, [])
            case let .enumEntryDecl(decl):
                (name, children) = (decl.name, [])
            }
            let resolvedName = interner.resolve(name)
            return DocumentSymbol(
                name: resolvedName.isEmpty ? "<anonymous>" : resolvedName,
                detail: nil,
                kind: kind,
                range: candidate.range,
                selectionRange: candidate.range,
                children: children.isEmpty ? nil : children
            )
        }

        private func childSymbols(
            enumEntries: [EnumEntryDecl] = [],
            properties: [DeclID],
            functions: [DeclID],
            nestedClasses: [DeclID],
            nestedObjects: [DeclID],
            companion: DeclID? = nil
        ) -> [DocumentSymbol] {
            var candidates = enumEntries.map { candidate(for: .enumEntryDecl($0), role: .enumEntry) }
            func append(_ ids: [DeclID], role: LeanDocumentSymbolPlan.Role) {
                for id in ids {
                    if let candidate = candidate(for: id, role: role) {
                        candidates.append(candidate)
                    }
                }
            }
            append(properties, role: .memberProperty)
            append(functions, role: .memberFunction)
            append(nestedClasses, role: .nestedClass)
            append(nestedObjects, role: .nestedObject)
            if let companion, let candidate = candidate(for: companion, role: .companion) {
                candidates.append(candidate)
            }
            return symbols(for: candidates, isChildren: true)
        }
    }
}
