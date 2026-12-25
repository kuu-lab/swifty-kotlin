#if canImport(Testing)
@testable import CompilerCore
import Testing
import Foundation
@testable import CompilerTestSupport

@Suite
struct SyntaxArenaTests {
    @Test
    func testAppendTokenAndMakeNodeRoundTrip() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let tokenA = makeToken(kind: .identifier(interner.intern("a")), start: 0, end: 1)
        let tokenB = makeToken(kind: .identifier(interner.intern("b")), start: 2, end: 3)
        let tokenIDA = arena.appendToken(tokenA)
        let tokenIDB = arena.appendToken(tokenB)

        #expect(tokenIDA == TokenID(rawValue: 0))
        #expect(tokenIDB == TokenID(rawValue: 1))

        let range = makeRange(start: 0, end: 3)
        let nodeID = arena.appendNode(kind: .callExpr, range: range, [.token(tokenIDA), .token(tokenIDB)])
        let node = arena.node(nodeID)

        #expect(node.kind == .callExpr)
        #expect(node.range == range)
        #expect(node.firstChildIndex == 0)
        #expect(node.childCount == 2)

        #expect(Array(arena.children(of: nodeID)) == [.token(tokenIDA), .token(tokenIDB)])
    }

    @Test
    func testNodeReturnsSentinelForInvalidIDs() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let token = makeToken(kind: .identifier(interner.intern("real")), start: 0, end: 4)
        let tokenID = arena.appendToken(token)
        let nodeID = arena.appendNode(kind: .callExpr, range: makeRange(start: 0, end: 4), [.token(tokenID)])

        let negative = arena.node(NodeID(rawValue: -1))
        #expect(negative.kind == .statement)
        #expect(negative.range.start.file == .invalid)
        #expect(negative.childCount == 0)

        let tooLarge = arena.node(NodeID(rawValue: 999))
        #expect(tooLarge.kind == .statement)
        #expect(tooLarge.range.end.file == .invalid)

        _ = arena.node(NodeID(rawValue: Int32.max))
        _ = arena.children(of: NodeID(rawValue: -50))
        _ = arena.children(of: NodeID(rawValue: Int32.max))

        let node = arena.node(nodeID)
        #expect(node.kind == .callExpr)
        #expect(Array(arena.children(of: nodeID)) == [.token(tokenID)])
        #expect(arena.tokens.count == 1)
        #expect(arena.nodes.count == 1)
    }

    @Test
    func testChildrenReturnsEmptyForNodesWithoutAddressableChildren() {
        let arena = SyntaxArena()
        let emptyNode = arena.appendNode(kind: .block, range: makeRange(), [])

        #expect(Array(arena.children(of: emptyNode)) == [])
        #expect(Array(arena.children(of: NodeID(rawValue: 1234))) == [])
    }

    @Test
    func testDeeplyNestedNodeStructure() {
        let arena = SyntaxArena()
        let interner = StringInterner()
        let depth = 10

        let leafTokenID = arena.appendToken(
            makeToken(kind: .identifier(interner.intern("leaf")), start: 0, end: 4)
        )

        var currentChild: SyntaxChild = .token(leafTokenID)
        var allNodeIDs: [NodeID] = []
        for level in 0 ..< depth {
            let range = makeRange(start: level, end: level + 1)
            let nodeID = arena.appendNode(kind: .block, range: range, [currentChild])
            allNodeIDs.append(nodeID)
            currentChild = .node(nodeID)
        }

        for level in stride(from: depth - 1, through: 0, by: -1) {
            let nodeID = allNodeIDs[level]
            let node = arena.node(nodeID)
            #expect(node.kind == .block)
            #expect(node.range.start.offset == level)

            let expectedChild: SyntaxChild = level > 0 ? .node(allNodeIDs[level - 1]) : .token(leafTokenID)
            #expect(Array(arena.children(of: nodeID)) == [expectedChild])
        }
    }

    @Test
    func testTokensArrayDirectAccess() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let tokenA = makeToken(kind: .identifier(interner.intern("x")), start: 0, end: 1)
        let tokenB = makeToken(kind: .identifier(interner.intern("y")), start: 2, end: 3)
        let tokenC = makeToken(kind: .identifier(interner.intern("z")), start: 4, end: 5)

        let idA = arena.appendToken(tokenA)
        let idB = arena.appendToken(tokenB)
        let idC = arena.appendToken(tokenC)

        #expect(arena.tokens.count == 3)
        #expect(arena.tokens[Int(idA.rawValue)] == tokenA)
        #expect(arena.tokens[Int(idB.rawValue)] == tokenB)
        #expect(arena.tokens[Int(idC.rawValue)] == tokenC)

        #expect(arena.tokens[0].range.start.offset == 0)
        #expect(arena.tokens[1].range.start.offset == 2)
        #expect(arena.tokens[2].range.start.offset == 4)

        #expect(arena.token(idB) == tokenB)
        #expect(arena.token(TokenID(rawValue: 3)) == nil)
        #expect(arena.token(TokenID(rawValue: -1)) == nil)
    }

    @Test
    func testChildrenArrayDirectAccess() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let tokenA = makeToken(kind: .identifier(interner.intern("a")), start: 0, end: 1)
        let tokenB = makeToken(kind: .identifier(interner.intern("b")), start: 2, end: 3)
        let idA = arena.appendToken(tokenA)
        let idB = arena.appendToken(tokenB)

        let node1 = arena.appendNode(kind: .callExpr, range: makeRange(start: 0, end: 3), [.token(idA), .token(idB)])
        let node2 = arena.appendNode(kind: .block, range: makeRange(start: 0, end: 5), [.node(node1)])

        #expect(arena.children.count == 3)
        #expect(arena.children[0] == .token(idA))
        #expect(arena.children[1] == .token(idB))
        #expect(arena.children[2] == .node(node1))

        #expect(Array(arena.children(of: node1)) == [.token(idA), .token(idB)])
        #expect(Array(arena.children(of: node2)) == [.node(node1)])
    }

    @Test
    func testChildrenSafetyWhenFirstChildIndexExceedsBounds() {
        let arena = SyntaxArena()
        let nodeID = arena.appendNode(kind: .statement, range: makeRange(), [])

        let sentinel = arena.node(NodeID(rawValue: 9999))
        #expect(sentinel.firstChildIndex == 0)
        #expect(sentinel.childCount == 0)
        #expect(Array(arena.children(of: NodeID(rawValue: 9999))) == [])

        #expect(Array(arena.children(of: nodeID)) == [])
    }

    @Test
    func testChildrenSafetyClampingEndBeyondArray() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let token = makeToken(kind: .identifier(interner.intern("x")), start: 0, end: 1)
        let tokenID = arena.appendToken(token)
        let nodeID = arena.appendNode(kind: .callExpr, range: makeRange(), [.token(tokenID)])

        #expect(Array(arena.children(of: nodeID)) == [.token(tokenID)])

        let node = arena.node(nodeID)
        #expect(node.firstChildIndex == 0)
        #expect(node.childCount == 1)
        #expect(arena.children.count == 1)
    }

    @Test
    func testMultipleNodesShareChildrenArray() {
        let arena = SyntaxArena()
        let interner = StringInterner()

        let t1 = arena.appendToken(makeToken(kind: .identifier(interner.intern("a")), start: 0, end: 1))
        let t2 = arena.appendToken(makeToken(kind: .identifier(interner.intern("b")), start: 2, end: 3))
        let t3 = arena.appendToken(makeToken(kind: .identifier(interner.intern("c")), start: 4, end: 5))

        let n1 = arena.appendNode(kind: .callExpr, range: makeRange(start: 0, end: 3), [.token(t1), .token(t2)])
        let n2 = arena.appendNode(kind: .statement, range: makeRange(start: 4, end: 5), [.token(t3)])

        #expect(arena.children.count == 3)
        #expect(Array(arena.children(of: n1)) == [.token(t1), .token(t2)])
        #expect(Array(arena.children(of: n2)) == [.token(t3)])

        let node1 = arena.node(n1)
        let node2 = arena.node(n2)
        #expect(node1.firstChildIndex == 0)
        #expect(node1.childCount == 2)
        #expect(node2.firstChildIndex == 2)
        #expect(node2.childCount == 1)
    }

    @Test
    func testNodeWithManyChildren() {
        let arena = SyntaxArena()
        let interner = StringInterner()
        let childCount = 20
        let name = interner.intern("child")

        var childEntries: [SyntaxChild] = []
        for i in 0 ..< childCount {
            let tokenID = arena.appendToken(makeToken(kind: .identifier(name), start: i, end: i + 1))
            childEntries.append(.token(tokenID))
        }

        let nodeID = arena.appendNode(kind: .block, range: makeRange(start: 0, end: childCount), childEntries)
        let node = arena.node(nodeID)

        #expect(node.childCount == childCount)
        #expect(node.firstChildIndex == 0)

        let retrievedChildren = arena.children(of: nodeID)
        #expect(retrievedChildren.count == childCount)
        #expect(retrievedChildren.first == childEntries.first)
        #expect(retrievedChildren.last == childEntries.last)
    }
}

@Suite
struct RawInt32IDCodableTests {
    @Test
    func testEncodesAsBareJSONNumber() throws {
        try assertBareNumberRoundTrip(ASTNodeID(rawValue: 7))
        try assertBareNumberRoundTrip(ExprID(rawValue: 7))
        try assertBareNumberRoundTrip(TypeRefID(rawValue: 7))
        try assertBareNumberRoundTrip(TokenID(rawValue: 7))
        try assertBareNumberRoundTrip(NodeID(rawValue: 7))
        try assertBareNumberRoundTrip(DeclID(rawValue: 7))
        try assertBareNumberRoundTrip(FileID(rawValue: 7))
        try assertBareNumberRoundTrip(InternedString(rawValue: 7))
    }

    @Test
    func testDecodesBareJSONNumber() throws {
        #expect(try decode(ExprID.self, from: "7") == ExprID(rawValue: 7))
        #expect(try decode(TypeRefID.self, from: "-1") == TypeRefID(rawValue: -1))
    }

    @Test
    func testRejectsLegacyObjectForm() {
        #expect(throws: DecodingError.self) {
            try decode(ExprID.self, from: #"{"rawValue": 42}"#)
        }
        #expect(throws: DecodingError.self) {
            try decode(FileID.self, from: #"{"rawValue": -1}"#)
        }
        #expect(throws: DecodingError.self) {
            try decode(InternedString.self, from: #"{"rawValue": 0}"#)
        }
    }

    @Test
    func testInt32BoundariesAndInvalidRoundTrip() throws {
        try assertBareNumberRoundTrip(ExprID(rawValue: Int32.max))
        try assertBareNumberRoundTrip(ExprID(rawValue: Int32.min))
        try assertBareNumberRoundTrip(ExprID.invalid)
        try assertBareNumberRoundTrip(InternedString.invalid)
        #expect(try decode(ExprID.self, from: "\(Int32.max)") == ExprID(rawValue: Int32.max))
        #expect(try decode(ExprID.self, from: "\(Int32.min)") == ExprID(rawValue: Int32.min))
    }

    @Test
    func testExprIDKeyedDictionariesRoundTrip() throws {
        let labels: [ExprID: InternedString] = [
            ExprID(rawValue: 1): InternedString(rawValue: 10),
            ExprID(rawValue: 2): InternedString(rawValue: 20),
            ExprID(rawValue: 3): InternedString.invalid,
        ]
        try assertRoundTrip(labels)

        let typeRefs: [ExprID: TypeRefID] = [
            ExprID(rawValue: 5): TypeRefID(rawValue: 50),
            ExprID(rawValue: 6): TypeRefID(rawValue: 60),
        ]
        try assertRoundTrip(typeRefs)

        let exprMap: [ExprID: ExprID] = [
            ExprID(rawValue: 7): ExprID(rawValue: 70),
        ]
        try assertRoundTrip(exprMap)
    }

    @Test
    func testFileIDKeyedDictionaryRoundTrip() throws {
        let byFile: [FileID: [ExprID]] = [
            FileID(rawValue: 1): [ExprID(rawValue: 1), ExprID(rawValue: 2)],
            FileID(rawValue: 2): [],
        ]
        try assertRoundTrip(byFile)
    }

    @Test
    func testArraysRequireBareNumbers() throws {
        let current = #"[1, 2, 3]"#
        #expect(try decode([ExprID].self, from: current) == [ExprID(rawValue: 1), .init(rawValue: 2), .init(rawValue: 3)])
        #expect(throws: DecodingError.self) {
            try decode([ExprID].self, from: #"[{"rawValue": 1}, {"rawValue": 2}]"#)
        }
        #expect(throws: DecodingError.self) {
            try decode([ExprID].self, from: #"[1, {"rawValue": 2}]"#)
        }
    }

    private func assertBareNumberRoundTrip<ID: RawInt32ID>(_ id: ID) throws {
        let data = try JSONEncoder().encode(id)
        let json = try #require(String(data: data, encoding: .utf8), "UTF-8")
        #expect(json == "\(id.rawValue)", "encoded \(ID.self) as \(json)")
        #expect(!json.contains("rawValue"))

        let decoded = try JSONDecoder().decode(ID.self, from: data)
        #expect(decoded == id)
    }

    private func assertRoundTrip<Value: Codable & Equatable>(_ value: Value) throws {
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(Value.self, from: data)
        #expect(decoded == value)
    }

    private func decode<ID: RawInt32ID>(_ type: ID.Type, from json: String) throws -> ID {
        try JSONDecoder().decode(ID.self, from: Data(json.utf8))
    }

    private func decode<Value: Codable>(_ type: Value.Type, from json: String) throws -> Value {
        try JSONDecoder().decode(Value.self, from: Data(json.utf8))
    }
}
#endif
