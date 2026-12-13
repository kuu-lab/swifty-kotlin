extension LeanParser {
    private typealias InspectAccessorExpr = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt8
    private typealias BindAccessorExpr = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt8
    private typealias ReadAccessorChild = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int) -> UInt64
    private typealias ScanAccessor = @convention(c) (
        UnsafeMutableRawPointer, InspectAccessorExpr, BindAccessorExpr, ReadAccessorChild
    ) -> UInt64

    private static let scanAccessorEntry = featureSymbol(
        "kswiftk_lean_parser_scan_accessor_backing_field", as: ScanAccessor.self
    )

    private final class AccessorScan {
        // Shape and slot codes mirror ParserProofs.Runtime.AccessorBackingField.
        enum Shape: UInt8 {
            case leaf, read, write, compoundWrite, unary, binary, ternary
            case sequence, leadingSequence, leadingSequenceTrailing, sequenceTrailing
            case whenExpr, localFunction, lambda, nominalDeclaration, objectLiteral, doWhile
        }

        enum Slot: UInt8 {
            case root, first, second, third, sequence, branchCondition, branchGuard, branchBody
        }

        struct Node {
            let shape: Shape
            var name: InternedString?
            var first: ExprID?
            var second: ExprID?
            var third: ExprID?
            var sequence: [ExprID] = []
            var branches: [WhenBranch] = []
        }

        let arena: ASTArena
        let fieldName: InternedString
        let roots: [ExprID]
        let binds: (ExprID) -> Bool
        var current = Node(shape: .leaf)

        init(arena: ASTArena, fieldName: InternedString, roots: [ExprID], binds: @escaping (ExprID) -> Bool) {
            self.arena = arena
            self.fieldName = fieldName
            self.roots = roots
            self.binds = binds
        }

        static func expressions(in body: FunctionBody) -> [ExprID] {
            switch body {
            case .unit: []
            case .expr(let id, _): [id]
            case .block(let ids, _): ids
            }
        }

        func project(_ id: ExprID) -> Node {
            guard let expr = arena.expr(id) else { return Node(shape: .leaf) }
            switch expr {
            case .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
                 .floatLiteral, .doubleLiteral, .charLiteral, .nullLiteral,
                 .boolLiteral, .stringLiteral, .breakExpr, .continueExpr, .superRef, .thisRef:
                return Node(shape: .leaf)
            case .nameRef(let name, _):
                return Node(shape: .read, name: name)
            case .localAssign(let name, let value, _):
                return Node(shape: .write, name: name, first: value)
            case .compoundAssign(_, let name, let value, _):
                return Node(shape: .compoundWrite, name: name, first: value)
            case .localNominalDecl:
                return Node(shape: .nominalDeclaration)
            case .objectLiteral:
                return Node(shape: .objectLiteral)
            case .stringTemplate(let parts, _):
                return Node(shape: .sequence, sequence: parts.compactMap { part in
                    if case .expression(let id) = part { return id }
                    return nil
                })
            case .forExpr(_, let iterable, let body, _, _),
                 .forDestructuringExpr(_, let iterable, let body, _, _):
                return Node(shape: .binary, first: iterable, second: body)
            case .whileExpr(let condition, let body, _, _):
                return Node(shape: .binary, first: condition, second: body)
            case .doWhileExpr(let body, let condition, _, _):
                return Node(shape: .doWhile, first: condition, second: body)
            case .localDecl(_, _, _, let initializer, _, _, _),
                 .returnExpr(let initializer, _, _), .callableRef(let initializer, _, _):
                return Node(shape: .unary, first: initializer)
            case .throwExpr(let value, _), .destructuringDecl(_, _, let value, _),
                 .unaryExpr(_, let value, _), .isCheck(let value, _, _, _),
                 .asCast(let value, _, _, _), .nullAssert(let value, _):
                return Node(shape: .unary, first: value)
            case .memberAssign(let receiver, _, let value, _),
                 .safeMemberAssign(let receiver, _, let value, _),
                 .memberCompoundAssign(_, let receiver, _, let value, _):
                return Node(shape: .binary, first: receiver, second: value)
            case .indexedAssign(let receiver, let indices, let value, _),
                 .indexedCompoundAssign(_, let receiver, let indices, let value, _):
                return Node(shape: .leadingSequenceTrailing, first: receiver, third: value, sequence: indices)
            case .call(let callee, _, let args, _),
                 .memberCall(let callee, _, _, let args, _),
                 .safeMemberCall(let callee, _, _, let args, _):
                return Node(shape: .leadingSequence, first: callee, sequence: args.map(\.expr))
            case .indexedAccess(let receiver, let indices, _):
                return Node(shape: .leadingSequence, first: receiver, sequence: indices)
            case .binary(_, let lhs, let rhs, _),
                 .inExpr(let lhs, let rhs, _), .notInExpr(let lhs, let rhs, _):
                return Node(shape: .binary, first: lhs, second: rhs)
            case .whenExpr(let subject, let branches, let elseExpr, _):
                return Node(shape: .whenExpr, first: subject, third: elseExpr, branches: branches)
            case .ifExpr(let condition, let thenExpr, let elseExpr, _):
                return Node(shape: .ternary, first: condition, second: thenExpr, third: elseExpr)
            case .tryExpr(let body, let catchClauses, let finallyExpr, _):
                return Node(shape: .leadingSequenceTrailing, first: body, third: finallyExpr, sequence: catchClauses.map(\.body))
            case .lambdaLiteral(_, let body, _, _):
                return Node(shape: .lambda, first: body)
            case .localFunDecl(_, _, _, _, let body, _, _, _, _):
                return Node(shape: .localFunction, sequence: Self.expressions(in: body))
            case .blockExpr(let statements, let trailingExpr, _):
                return Node(shape: .sequenceTrailing, third: trailingExpr, sequence: statements)
            }
        }

        func child(in slot: Slot, branch: Int, index: Int) -> ExprID? {
            switch slot {
            case .root: roots.indices.contains(index) ? roots[index] : nil
            case .first: current.first
            case .second: current.second
            case .third: current.third
            case .sequence: current.sequence.indices.contains(index) ? current.sequence[index] : nil
            case .branchCondition:
                if current.branches.indices.contains(branch),
                   current.branches[branch].conditions.indices.contains(index) {
                    current.branches[branch].conditions[index]
                } else {
                    nil
                }
            case .branchGuard: current.branches.indices.contains(branch) ? current.branches[branch].guard_ : nil
            case .branchBody: current.branches.indices.contains(branch) ? current.branches[branch].body : nil
            }
        }
    }

    private static let inspectAccessorExpr: InspectAccessorExpr = { pointer, rawID in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        let node = scan.project(ExprID(rawValue: Int32(bitPattern: rawID)))
        scan.current = node
        return node.shape.rawValue | (node.name == scan.fieldName ? 0x80 : 0)
    }

    private static let bindAccessorExpr: BindAccessorExpr = { pointer, rawID in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        return scan.binds(ExprID(rawValue: Int32(bitPattern: rawID))) ? 1 : 0
    }

    private static let readAccessorChild: ReadAccessorChild = { pointer, code, branch, index in
        let scan = Unmanaged<AccessorScan>.fromOpaque(pointer).takeUnretainedValue()
        guard let slot = AccessorScan.Slot(rawValue: code),
              let id = scan.child(in: slot, branch: branch, index: index)
        else { return .max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    static func accessorUsesBackingField(
        _ accessor: PropertyAccessorDecl,
        arena: ASTArena,
        fieldName: InternedString,
        diagnostics: DiagnosticEngine?,
        isBackingFieldReference: (ExprID) -> Bool
    ) -> Bool {
        let roots = AccessorScan.expressions(in: accessor.body)
        guard !roots.isEmpty else { return false }
        guard let scanAccessorEntry else {
            reportUnavailable(diagnostics, at: accessor.range)
            return false
        }
        let result = withoutActuallyEscaping(isBackingFieldReference) { binds in
            let scan = AccessorScan(arena: arena, fieldName: fieldName, roots: roots, binds: binds)
            return withExtendedLifetime(scan) {
                scanAccessorEntry(
                    Unmanaged.passUnretained(scan).toOpaque(), inspectAccessorExpr, bindAccessorExpr, readAccessorChild
                )
            }
        }
        if result == UInt64.max {
            reportUnavailable(diagnostics, at: accessor.range)
        }
        return result == 1
    }
}
