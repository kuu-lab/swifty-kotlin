#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CompilerPluginPowerAssertLeanParityTests {
    private typealias Node = LeanPowerAssertCapturePlanner.CaptureNode
    private typealias Capture = LeanPowerAssertCapturePlanner.Capture

    private func capture(_ id: Int32, _ column: Int) -> Capture {
        Capture(exprID: ExprID(rawValue: id), columnOffset: column)
    }

    private func leaf(_ kind: Node.Kind, _ id: Int32, _ start: Int, _ finish: Int) -> Node {
        Node(kind: kind, exprID: id, start: start, finish: finish, hasRange: true)
    }

    @Test
    func ordinaryBinaryCapturesLeftOperatorThenRight() {
        let nodes: [Node] = [
            Node(kind: .binary, exprID: 4, start: 8, finish: 18, firstChild: 1, secondChild: 4, hasRange: true),
            Node(kind: .binary, exprID: 2, start: 8, finish: 13, firstChild: 2, secondChild: 3, hasRange: true),
            leaf(.nameRef, 1, 8, 9),
            leaf(.nameRef, 3, 12, 13),
            leaf(.nameRef, 5, 17, 18),
        ]

        let captures = LeanPowerAssertCapturePlanner.captures(
            nodes: nodes,
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(a + b == c)"
        )

        #expect(captures == [
            capture(1, 8),
            capture(2, 10),
            capture(3, 12),
            capture(4, 14),
            capture(5, 17),
        ])
    }

    @Test
    func shortCircuitOperatorsCaptureOnlyTheOverallResult() {
        for (operatorTag, operatorColumn, text) in [(Node.BinaryCaptureOperator.logicalAnd, 13, "require(left && right())"), (.logicalOr, 13, "require(left || right())")] {
            let nodes: [Node] = [
                Node(kind: .binary, exprID: 3, start: 8, finish: 24, firstChild: 1, secondChild: 2, binaryOperator: operatorTag, hasRange: true),
                leaf(.nameRef, 1, 8, 12),
                leaf(.call, 2, 16, 23),
            ]

            let captures = LeanPowerAssertCapturePlanner.captures(
                nodes: nodes,
                rootIndex: 0,
                baseOffset: 0,
                callText: text
            )

            #expect(captures == [capture(3, operatorColumn)])
            #expect(captures?.contains(where: { $0.exprID.rawValue == 1 || $0.exprID.rawValue == 2 }) == false)
        }
    }

    @Test
    func unaryAndMemberCapturesPreserveProductionOrderAndColumns() {
        let unaryNodes: [Node] = [
            Node(kind: .unary, exprID: 2, start: 8, finish: 15, firstChild: 1, hasRange: true),
            leaf(.nameRef, 1, 9, 14),
        ]
        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: unaryNodes,
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(!ready)"
        ) == [capture(2, 8), capture(1, 9)])

        let memberNodes: [Node] = [
            Node(kind: .memberCall, exprID: 2, start: 8, finish: 20, firstChild: 1, hasRange: true),
            leaf(.nameRef, 1, 8, 12),
        ]
        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: memberNodes,
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(user.isValid)"
        ) == [capture(1, 8), capture(2, 13)])
    }

    @Test
    func unicodeMemberCapturePreservesTheMixedByteCharacterContract() {
        let nodes: [Node] = [
            Node(kind: .memberCall, exprID: 2, start: 8, finish: 23, firstChild: 1, hasRange: true),
            Node(kind: .other, exprID: 1, start: 8, finish: 15, hasRange: true),
        ]

        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: nodes,
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(\"éabc\".isEmpty)"
        ) == [capture(2, 8)])
    }

    @Test
    func missingChildRangeFallsBackToParentStartAndSkipsThatSubtree() {
        let nodes: [Node] = [
            Node(kind: .binary, exprID: 3, start: 8, finish: 18, firstChild: 1, secondChild: 2, hasRange: true),
            Node(kind: .other, exprID: 1, hasRange: false),
            leaf(.nameRef, 2, 17, 18),
        ]

        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: nodes,
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(a + b == c)"
        ) == [capture(3, 8), capture(2, 17)])
    }

    @Test
    func cyclicOrMalformedNodeGraphIsRejected() {
        let cycle = Node(kind: .unary, exprID: 1, start: 8, finish: 9, firstChild: 0, hasRange: true)
        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: [cycle],
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(x)"
        ) == nil)

        let outOfRange = Node(kind: .unary, exprID: 1, start: 8, finish: 9, firstChild: 4, hasRange: true)
        #expect(LeanPowerAssertCapturePlanner.captures(
            nodes: [outOfRange],
            rootIndex: 0,
            baseOffset: 0,
            callText: "require(x)"
        ) == nil)
    }
}
#endif
