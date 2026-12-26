import Foundation

extension TypeCheckDriver {
    func validateJsFileNameAnnotationArguments(in files: [ASTFile]) {
        let knownNames = KnownCompilerNames(interner: interner)
        for file in files {
            for annotation in file.annotations {
                guard let annotationSymbol = resolveAnnotationSymbol(
                    named: annotation.name,
                    in: file,
                    symbols: sema.symbols,
                    interner: interner
                ), let fqName = sema.symbols.symbol(annotationSymbol)?.fqName
                else {
                    continue
                }

                let kind: LeanParser.JsFileNameAnnotationKind
                switch fqName {
                case knownNames.kotlinJsJsFileNameFQName: kind = .fileName
                case knownNames.kotlinJsExperimentalJsFileNameFQName: kind = .experimentalMarker
                default: continue
                }

                let argumentCount = annotation.arguments.count
                var decision = LeanParser.jsFileNameArgumentDecision(
                    kind: kind, argumentCount: argumentCount, evidence: .uninspected
                )
                var constantType: String?
                if decision == .inspectArgument {
                    let rawArgument = SemaAnnotationArgument.value(annotation.arguments[0], parameterName: "name")
                    let evidence: LeanParser.JsFileNameArgumentEvidence
                    if extractKotlinStringLiteralContent(rawArgument) != nil {
                        evidence = .string
                    } else if let valueType = constArgumentType(rawArgument, in: file) {
                        constantType = valueType
                        evidence = valueType == "String" ? .string : .nonStringConstant
                    } else {
                        evidence = isNonStringLiteral(rawArgument) ? .nonStringLiteral : .unresolved
                    }
                    decision = LeanParser.jsFileNameArgumentDecision(
                        kind: kind, argumentCount: argumentCount, evidence: evidence
                    )
                }

                let diagnostic: (code: String, message: String)
                switch decision {
                case .accepted:
                    continue
                case .inspectArgument:
                    preconditionFailure("Lean requested inspection for an already inspected annotation argument.")
                case .markerArity:
                    diagnostic = (
                        "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY",
                        "Annotation 'ExperimentalJsFileName' does not accept arguments."
                    )
                case .fileNameArity:
                    diagnostic = (
                        "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY",
                        "Annotation 'JsFileName' requires exactly one String argument."
                    )
                case .typeMismatch:
                    let actualType = constantType.map { ", got \($0)" } ?? ""
                    diagnostic = (
                        "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE",
                        "Argument type mismatch for 'JsFileName.name': expected String\(actualType)."
                    )
                case .notConstant:
                    diagnostic = (
                        "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST",
                        "Annotation argument for 'JsFileName.name' must be a compile-time constant."
                    )
                }
                diagnostics.error(diagnostic.code, diagnostic.message, range: file.range)
            }
        }
    }

    private func constArgumentType(_ raw: String, in file: ASTFile) -> String? {
        let components = raw.split(separator: ".").map(String.init)
        guard !components.isEmpty,
              components.joined(separator: ".") == raw,
              components.allSatisfy(isSimpleIdentifier)
        else {
            return nil
        }

        var candidates: [[InternedString]] = []
        if components.count == 1 {
            let shortName = interner.intern(components[0])
            for importDecl in file.imports where !importDecl.isWildcard {
                if importDecl.alias == shortName || (importDecl.alias == nil && importDecl.path.last == shortName) {
                    candidates.append(importDecl.path)
                }
            }
            candidates.append(file.packageFQName + [shortName])
        } else {
            let path = components.map(interner.intern)
            candidates.append(path)
            candidates.append(file.packageFQName + path)
            let firstName = path[0]
            for importDecl in file.imports where importDecl.alias == firstName {
                candidates.append(importDecl.path + path.dropFirst())
            }
        }

        for fqName in candidates {
            for symbolID in sema.symbols.lookupAll(fqName: fqName) {
                guard let symbol = sema.symbols.symbol(symbolID),
                      symbol.kind == .property,
                      symbol.flags.contains(.constValue)
                else {
                    continue
                }
                if symbol.visibility == .private,
                   sema.symbols.sourceFileID(for: symbolID) != file.fileID
                {
                    continue
                }

                switch sema.symbols.constValueExprKind(for: symbolID) {
                case .stringLiteral?: return "String"
                case .intLiteral?: return "Int"
                case .longLiteral?: return "Long"
                case .boolLiteral?: return "Boolean"
                case .charLiteral?: return "Char"
                case .floatLiteral?: return "Float"
                case .doubleLiteral?: return "Double"
                default: continue
                }
            }
        }
        return nil
    }

    private func isNonStringLiteral(_ raw: String) -> Bool {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let numericValue = value.replacingOccurrences(of: "_", with: "")
        if Int64(numericValue) != nil || Double(numericValue) != nil
            || value == "true" || value == "false" || value == "null"
            || (value.count >= 3 && value.first == Character("'") && value.last == Character("'"))
        {
            return true
        }
        return false
    }

    private func isSimpleIdentifier(_ value: String) -> Bool {
        guard let first = value.first, first.isLetter || first == "_" else {
            return false
        }
        return value.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}
