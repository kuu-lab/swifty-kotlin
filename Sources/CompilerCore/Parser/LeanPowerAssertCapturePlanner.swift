import Foundation

enum LeanPowerAssertCapturePlanner {
    struct Capture: Equatable, Sendable {
        let exprID: ExprID
        let columnOffset: Int
    }

    struct CaptureNode: Equatable, Sendable {
        enum Kind: UInt64, Sendable {
            case other = 0
            case binary = 1
            case unary = 2
            case nameRef = 3
            case call = 4
            case memberCall = 5
        }

        enum BinaryCaptureOperator: UInt64, Sendable {
            case ordinary = 0
            case logicalAnd = 1
            case logicalOr = 2
        }

        var kind: Kind = .other
        var exprID: Int32
        var start: Int = 0
        var finish: Int = 0
        var firstChild: Int? = nil
        var secondChild: Int? = nil
        var binaryOperator: BinaryCaptureOperator = .ordinary
        var hasRange: Bool = false
    }

    private static let nodeWidth = 8

    static func captures(
        rootExprID: ExprID,
        baseOffset: Int,
        callText: String,
        expression: (ExprID) -> Expr?,
        range: (ExprID) -> SourceRange?
    ) -> [Capture]? {
        var nodes: [CaptureNode] = []

        func appendNode(_ exprID: ExprID) -> Int {
            let index = nodes.count
            var node = CaptureNode(exprID: exprID.rawValue)
            nodes.append(node)

            guard let expr = expression(exprID), let exprRange = range(exprID) else {
                return index
            }
            node.start = exprRange.start.offset
            node.finish = exprRange.end.offset
            node.hasRange = true

            switch expr {
            case let .binary(op, lhs, rhs, _):
                node.kind = .binary
                switch op {
                case .logicalAnd:
                    node.binaryOperator = .logicalAnd
                case .logicalOr:
                    node.binaryOperator = .logicalOr
                default:
                    break
                }
                node.firstChild = appendNode(lhs)
                node.secondChild = appendNode(rhs)
            case let .unaryExpr(_, operand, _):
                node.kind = .unary
                node.firstChild = appendNode(operand)
            case .nameRef:
                node.kind = .nameRef
            case .call:
                node.kind = .call
            case let .memberCall(receiver, _, _, _, _):
                node.kind = .memberCall
                node.firstChild = appendNode(receiver)
            default:
                break
            }

            nodes[index] = node
            return index
        }

        let rootIndex = appendNode(rootExprID)
        return captures(nodes: nodes, rootIndex: rootIndex, baseOffset: baseOffset, callText: callText)
    }

    static func captures(
        nodes: [CaptureNode],
        rootIndex: Int,
        baseOffset: Int,
        callText: String
    ) -> [Capture]? {
        guard let words = encodeWords(nodes: nodes, baseOffset: baseOffset, callText: callText),
              rootIndex >= 0, rootIndex < nodes.count
        else { return nil }
        guard let result = LeanParser.runScan(PowerAssertCapturesInput(
            words: words,
            rootIndex: UInt64(rootIndex),
            baseOffset: UInt64(baseOffset)
        )), result.valid == 1, result.captures.count % 2 == 0 else { return nil }

        var captures: [Capture] = []
        captures.reserveCapacity(result.captures.count / 2)
        var index = 0
        while index < result.captures.count {
            let rawExprID = result.captures[index]
            let rawColumn = result.captures[index + 1]
            guard rawExprID <= UInt64(Int32.max), rawColumn <= UInt64(Int.max) else { return nil }
            captures.append(Capture(
                exprID: ExprID(rawValue: Int32(rawExprID)),
                columnOffset: Int(rawColumn)
            ))
            index += 2
        }
        return captures
    }

    static func authoritativeCaptures(
        rootExprID: ExprID,
        baseOffset: Int,
        callText: String,
        expression: (ExprID) -> Expr?,
        range: (ExprID) -> SourceRange?
    ) -> [Capture] {
        requireLeanResult(captures(
            rootExprID: rootExprID,
            baseOffset: baseOffset,
            callText: callText,
            expression: expression,
            range: range
        ))
    }

    private static func encodeWords(nodes: [CaptureNode], baseOffset: Int, callText: String) -> [UInt64]? {
        guard baseOffset >= 0 else { return nil }
        for node in nodes {
            guard node.exprID >= 0, node.start >= 0, node.finish >= 0 else { return nil }
            if let firstChild = node.firstChild, firstChild < 0 || firstChild >= nodes.count { return nil }
            if let secondChild = node.secondChild, secondChild < 0 || secondChild >= nodes.count { return nil }
        }

        let characterWidths = callText.map { UInt64(String($0).utf8.count) }
        let bytes = Array(callText.utf8)
        guard characterWidths.reduce(0, +) == UInt64(bytes.count) else { return nil }

        var words: [UInt64] = [UInt64(nodes.count)]
        words.reserveCapacity(1 + nodes.count * nodeWidth + 3 + characterWidths.count + bytes.count)
        for node in nodes {
            words.append(node.kind.rawValue)
            words.append(UInt64(bitPattern: Int64(node.exprID)))
            words.append(UInt64(node.start))
            words.append(UInt64(node.finish))
            words.append(node.firstChild.map { UInt64($0 + 1) } ?? 0)
            words.append(node.secondChild.map { UInt64($0 + 1) } ?? 0)
            words.append(node.binaryOperator.rawValue)
            words.append(node.hasRange ? 1 : 0)
        }
        words.append(UInt64(characterWidths.count))
        words.append(UInt64(characterWidths.count))
        words.append(contentsOf: characterWidths)
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.map(UInt64.init))
        return words
    }
}
