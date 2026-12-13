extension BuildASTPhase.ExpressionParser {
    func parseAnnotatedExpression(_ parseOperand: () -> ExprID?) -> ExprID? {
        let remaining = Array(tokens[index...])
        var next = 0
        var annotations: [AnnotationNode] = []
        while next < remaining.count, remaining[next].kind == .symbol(.at) {
            guard let parsed = AnnotationParsingSupport.parseAnnotation(
                from: remaining, start: next, interner: interner, allowUseSiteTarget: false
            ), parsed.nextIndex > next else {
                diagnostics?.error(
                    "KSWIFTK-PARSE-0001",
                    "Expected annotation name after '@'.",
                    range: remaining[next].range
                )
                return nil
            }
            if let range = parsed.invalidUseSiteTargetRange {
                diagnostics?.error(
                    "KSWIFTK-PARSE-ANNOTATION-TARGET",
                    "Use-site targets are not allowed on expression annotations.",
                    range: range
                )
            }
            annotations.append(parsed.annotation)
            next = parsed.nextIndex
        }
        guard !annotations.isEmpty else { return nil }
        index += next
        guard let operand = parseOperand() else { return nil }
        astArena.prependExpressionAnnotations(annotations, for: operand)
        return operand
    }
}

struct JVMInlineBodySyntax {
    let arena: SyntaxArena
    let block: NodeID
}

extension BuildASTPhase {
    func deferredJVMInlineBody(
        for function: FunDecl, from node: NodeID, in cst: SyntaxArena, interner: StringInterner
    ) -> JVMInlineBodySyntax? {
        guard function.isInline, function.annotations.isEmpty, function.contextReceivers.isEmpty,
              function.valueParams.allSatisfy({ $0.defaultValue == nil })
        else { return nil }

        let tokens = collectDirectTokens(from: node, in: cst)
        guard !tokens.contains(where: { $0.kind == .symbol(.assign) }),
              let block = cst.children(of: node).compactMap({ child -> NodeID? in
                  guard case let .node(id) = child, cst.node(id).kind == .block else { return nil }
                  return id
              }).first
        else { return nil }

        let statements = collectBlockStatementGroups(from: block, in: cst)
        guard statements.count > 1,
              statements.allSatisfy({ group in
                  !group.raw.contains { token in
                      switch token.kind {
                      case .keyword(.class), .keyword(.interface), .keyword(.object),
                           .keyword(.typealias), .keyword(.super):
                          true
                      case let .identifier(name), let .backtickedIdentifier(name):
                          interner.resolve(name) == "contract"
                      default:
                          false
                      }
                  }
              })
        else { return nil }
        return JVMInlineBodySyntax(arena: cst, block: block)
    }
}

extension FunDecl {
    func replacingBody(_ body: FunctionBody) -> FunDecl {
        FunDecl(
            range: range, name: name, modifiers: modifiers, annotations: annotations,
            typeParams: typeParams, whereClauseRange: whereClauseRange, receiverType: receiverType,
            contextReceivers: contextReceivers, valueParams: valueParams, returnType: returnType,
            body: body, isSuspend: isSuspend, isInline: isInline, isTailrec: isTailrec,
            isScriptEntryPoint: isScriptEntryPoint, overrideKeywordRange: overrideKeywordRange,
            declarationKeywordRange: declarationKeywordRange
        )
    }
}

enum LeanDeclarationVisibility {
    struct ModifierPlan: Sendable {
        let effectiveVisibility: Visibility
        let emissions: [(String, String)]
        let covered: Modifiers
    }

    static let modifierMask: Modifiers = [.public, .internal, .private, .protected]

    // Only the four low modifier bits reach Lean. Cache all their possible plans.
    private static let plans = (0...UInt8(modifierMask.rawValue)).map { mask -> ModifierPlan in
        let packed = LeanParser.declarationVisibilityPlan(mask)
        let effectiveVisibility = decode(UInt8(truncatingIfNeeded: packed))
        var conflicts = packed >> 8
        var emissions: [(String, String)] = []
        var covered: Modifiers = []
        while conflicts != 0 {
            let name = decode(UInt8(conflicts & 0xF)).spelling
            let partner = decode(UInt8((conflicts >> 4) & 0xF)).spelling
            emissions.append((name.keyword, partner.keyword))
            covered.insert(name.modifier)
            conflicts >>= 8
        }
        return ModifierPlan(effectiveVisibility: effectiveVisibility, emissions: emissions, covered: covered)
    }

    static func modifierPlan(_ modifiers: Modifiers) -> ModifierPlan {
        plans[Int(modifiers.intersection(modifierMask).rawValue)]
    }

    static func accessorViolations(
        property: Visibility?, getter: Visibility?, setter: Visibility?
    ) -> (getter: Bool, setter: Bool) {
        let flags = LeanParser.accessorVisibilityViolations(encode(property), encode(getter), encode(setter))
        return (getter: flags & 1 != 0, setter: flags & 2 != 0)
    }

    private static func encode(_ visibility: Visibility?) -> UInt8 {
        visibility.map { UInt8($0.rawValue + 1) } ?? 0
    }

    private static func decode(_ code: UInt8) -> Visibility {
        guard let visibility = Visibility(rawValue: Int(code) - 1) else {
            preconditionFailure("Invalid visibility code returned by Lean")
        }
        return visibility
    }
}

private extension Visibility {
    var spelling: (modifier: Modifiers, keyword: String) {
        switch self {
        case .public: (.public, "public")
        case .private: (.private, "private")
        case .internal: (.internal, "internal")
        case .protected: (.protected, "protected")
        }
    }
}

public protocol RawInt32ID: Hashable, Sendable, Codable {
    var rawValue: Int32 { get }
    init(rawValue: Int32)
}

private enum RawInt32IDCodingKeys: String, CodingKey {
    case rawValue
}

extension RawInt32ID {
    public init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode(Int32.self) {
            self.init(rawValue: value)
        } else {
            // Legacy cache format: {"rawValue": N}.
            let container = try decoder.container(keyedBy: RawInt32IDCodingKeys.self)
            self.init(rawValue: try container.decode(Int32.self, forKey: .rawValue))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
