import Foundation

public enum LeanClosureCapturePlanner {
    public struct Decision: Equatable, Sendable {
        public let slotCount: Int64
        public let fieldOffset: Int64
        public let isValid: Bool
    }

    public static func decision(captureCount: Int, captureIndex: Int) -> Decision? {
        guard let count = UInt64(exactly: captureCount), let index = UInt64(exactly: captureIndex) else { return nil }
        guard let result = LeanParser.closureCapturePlanDecision(captureCount: count, captureIndex: index),
              let slotCount = Int64(exactly: result.slotCount),
              let fieldOffset = Int64(exactly: result.fieldOffset) else { return nil }
        return Decision(slotCount: slotCount, fieldOffset: fieldOffset, isValid: result.valid)
    }

    public static func authoritativeDecision(captureCount: Int, captureIndex: Int) -> Decision {
        requireLeanResult(decision(captureCount: captureCount, captureIndex: captureIndex))
    }
}

public enum LeanClosureWritesPreservePlanner {
    public struct WriteEvidenceInput {
        public let deferred: Bool
        public let hasValue: Bool
        public let capturesEmpty: Bool
        public let typeOk: Bool
        public let subtypeOk: Bool

        public init(deferred: Bool, hasValue: Bool, capturesEmpty: Bool, typeOk: Bool, subtypeOk: Bool) {
            self.deferred = deferred
            self.hasValue = hasValue
            self.capturesEmpty = capturesEmpty
            self.typeOk = typeOk
            self.subtypeOk = subtypeOk
        }
    }

    public static func preserve(writes: [WriteEvidenceInput]) -> Bool {
        let flags = writes.map { write -> UInt64 in
            var bits: UInt64 = 0
            if write.deferred { bits += 1 }
            if write.hasValue { bits += 2 }
            if write.capturesEmpty { bits += 4 }
            if write.typeOk { bits += 8 }
            if write.subtypeOk { bits += 16 }
            return bits
        }
        guard let result = LeanParser.runScan(ClosureWritesPreserveInput(words: [UInt64(writes.count)] + flags)),
              result.valid != 0 else {
            preconditionFailure("LeanClosureWritesPreservePlanner did not return a valid result")
        }
        return result.preserve != 0
    }
}

enum LeanComposeMaskPlanner {
    static func plan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)?? {
        LeanParser.composeMaskPlan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount)
    }

    static func authoritativePlan(paramCount: Int, hasDefault: Bool, maskCount: Int) -> (changes: Int, defaults: Int)? {
        requireLeanResult(plan(paramCount: paramCount, hasDefault: hasDefault, maskCount: maskCount))
    }
}

enum LeanDefaultMaskLayoutPlanner {
    static func layout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)])? {
        guard let output = LeanParser.defaultMaskLayout(paramCount: paramCount, layoutCount: indices),
              output.count == 1 + indices * 2
        else { return nil }
        var positions: [(word: Int, bit: Int)] = []
        for index in 0 ..< indices {
            positions.append((word: Int(output[1 + index * 2]), bit: Int(output[2 + index * 2])))
        }
        return (wordCount: Int(output[0]), positions: positions)
    }

    static func authoritativeLayout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)]) {
        requireLeanResult(layout(paramCount: paramCount, indices: indices))
    }

    static func wordCount(paramCount: Int) -> Int {
        authoritativeLayout(paramCount: paramCount, indices: 0).wordCount
    }
}

enum LeanFlowArgumentClosurePlanner {
    /// Returns the dense nodes reachable by walking producer inputs and
    /// container writes backwards from the seeds. The Lean scan owns the
    /// reachability verdict; Swift only validates and serializes the graph.
    static func reachableNodes(nodeCount: Int, seeds: [Int], producerInputs: [[Int]], containerWrites: [[Int]]) -> [Int]? {
        guard nodeCount >= 0,
              producerInputs.count == nodeCount,
              containerWrites.count == nodeCount,
              seeds.allSatisfy({ $0 >= 0 && $0 < nodeCount }),
              producerInputs.allSatisfy({ row in
                  row.allSatisfy { $0 >= 0 && $0 < nodeCount }
              }),
              containerWrites.allSatisfy({ row in
                  row.allSatisfy { $0 >= 0 && $0 < nodeCount }
              })
        else { return nil }

        var words: [UInt64] = [UInt64(nodeCount), UInt64(seeds.count)]
        words.reserveCapacity(2 + seeds.count + producerInputs.reduce(0) { $0 + $1.count + 1 } + containerWrites.reduce(0) { $0 + $1.count + 1 })
        words.append(contentsOf: seeds.map(UInt64.init))
        for rows in [producerInputs, containerWrites] {
            for row in rows {
                words.append(UInt64(row.count))
                words.append(contentsOf: row.map(UInt64.init))
            }
        }

        guard let result = LeanParser.flowArgumentClosure(
            FlowArgumentClosureScanInput(values: words),
            capacityBoost: nodeCount + 1
        ), result.valid != 0 else { return nil }

        var previous = -1
        var nodes: [Int] = []
        nodes.reserveCapacity(result.nodes.count)
        for word in result.nodes {
            guard let node = Int(exactly: word), node >= 0, node < nodeCount, node > previous else {
                return nil
            }
            previous = node
            nodes.append(node)
        }
        return nodes
    }
}

enum LeanFlowHandleConsumePlanner {
    struct Decision: Equatable {
        let retainForConsume: Bool
        let updatedRemainingConsumes: Int?
        let releaseAfterConsume: Bool
    }

    static func decision(
        isSymbolBacked: Bool,
        remainingConsumes: Int?,
        isLiveAfter: Bool
    ) -> Decision? {
        let count = max(0, remainingConsumes ?? 0)
        guard let encodedCount = UInt64(exactly: count),
              let result = LeanParser.runWordBatch([FlowHandleConsumePlanInput(
                isSymbolBacked: isSymbolBacked ? 1 : 0,
                hasRemainingConsumes: remainingConsumes == nil ? 0 : 1,
                remainingConsumes: encodedCount,
                isLiveAfter: isLiveAfter ? 1 : 0
              )])?.first,
              result.valid == 1,
              result.retainForConsume <= 1,
              result.updatesRemainingConsumes <= 1,
              result.releaseAfterConsume <= 1
        else {
            return nil
        }

        let updatedRemainingConsumes = result.updatesRemainingConsumes == 1
            ? Int(exactly: result.remainingConsumes)
            : nil
        guard result.updatesRemainingConsumes == 0 || updatedRemainingConsumes != nil else { return nil }
        return Decision(
            retainForConsume: result.retainForConsume == 1,
            updatedRemainingConsumes: updatedRemainingConsumes,
            releaseAfterConsume: result.releaseAfterConsume == 1
        )
    }

    static func authoritativeDecision(
        isSymbolBacked: Bool,
        remainingConsumes: Int?,
        isLiveAfter: Bool
    ) -> Decision {
        requireLeanResult(decision(
            isSymbolBacked: isSymbolBacked,
            remainingConsumes: remainingConsumes,
            isLiveAfter: isLiveAfter
        ))
    }
}

enum LeanFlowRewritePlanner {
    enum CalleeTag: UInt8, Hashable, Sendable {
        case other = 0
        case flowCreate = 1
        case flowEmit = 2
        case flowCollect = 3
        case flowCollectLatest = 4
        case flowToList = 5
        case flowFirst = 6
        case flowSingle = 7
    }

    struct Input: Sendable {
        let hasSymbol: Bool
        let symbolIsSynthetic: Bool
        let symbolIsSourceBacked: Bool
        let linkNameIsSourceBacked: Bool
        let calleeTag: CalleeTag
        let argumentCount: UInt8
        let hasIntegerRuntimeTag: Bool
        let runtimeTag: UInt8
    }

    struct Decision: Equatable, Sendable {
        let isRewriteCandidate: Bool
        let isTransformEmitCall: Bool
    }

    static func decision(_ input: Input) -> Decision? {
        guard let result = LeanParser.flowRewriteCandidateDecision(
            hasSymbol: input.hasSymbol ? 1 : 0,
            symbolIsSynthetic: input.symbolIsSynthetic ? 1 : 0,
            symbolIsSourceBacked: input.symbolIsSourceBacked ? 1 : 0,
            linkNameIsSourceBacked: input.linkNameIsSourceBacked ? 1 : 0,
            calleeTag: input.calleeTag.rawValue,
            argumentCount: input.argumentCount,
            hasIntegerRuntimeTag: input.hasIntegerRuntimeTag ? 1 : 0,
            runtimeTag: input.runtimeTag
        ) else {
            return nil
        }
        return Decision(
            isRewriteCandidate: result.isRewriteCandidate != 0,
            isTransformEmitCall: result.isTransformEmitCall != 0
        )
    }

    static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}

public enum LeanKTypeEnclosingArgumentOrderPlanner {
    /// Positions into the storage-order enclosing type argument list, in
    /// reflection order. The Lean side reorders owner tiles innermost-first
    /// and emits the unattributed leading remainder last; the result is
    /// always a permutation of `0 ..< enclosingArgumentCount` of exactly that
    /// length, so applying the plan is a plain gather.
    public static func reflectionOrder(
        ownerArities: [Int],
        enclosingArgumentCount: Int
    ) -> [Int]? {
        guard enclosingArgumentCount >= 0, ownerArities.allSatisfy({ $0 >= 0 }) else { return nil }
        let input = KTypeEnclosingArgumentOrderInput(
            ownerArities: ownerArities.map { UInt64($0) },
            enclosingArgumentCount: UInt64(enclosingArgumentCount)
        )
        // The plan length equals the storage element count, which the input
        // word count does not bound in the remainder case (all-skipped
        // owners), so the scan capacity is boosted by the element count.
        guard let result = LeanParser.runScan(input, capacityBoost: enclosingArgumentCount) else {
            return nil
        }
        let plan = result.order
        guard plan.count == enclosingArgumentCount else { return nil }
        return plan.map { Int($0) }
    }

    public static func authoritativeReflectionOrder(
        ownerArities: [Int],
        enclosingArgumentCount: Int
    ) -> [Int] {
        requireLeanResult(reflectionOrder(
            ownerArities: ownerArities,
            enclosingArgumentCount: enclosingArgumentCount
        ))
    }
}
