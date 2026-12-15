enum CallableReferenceBranchPathNode {
    case block(ExprID)
    case blockWithoutTrailingExpression(ExprID)
    case functionReference(ExprID)
    case propertyReference(ExprID)
    case other(ExprID)
}

struct CallableReferenceBranchFacts {
    let sameTypeAsResult: Bool
    let isFunctionType: Bool
    let isSubtypeOfResult: Bool
    let path: [CallableReferenceBranchPathNode]
}

struct CallableReferenceBranchAdaptationPlan {
    let branchIndex: Int
    let reference: ExprID
    let wrappers: [ExprID]
}

extension LeanParser {
    static func callableReferenceBranchAdaptationPlans(
        resultIsFunctionType: Bool,
        expressionCount: Int,
        branchTypeCount: Int,
        branches: [CallableReferenceBranchFacts]
    ) -> [CallableReferenceBranchAdaptationPlan] {
        var bytes: [UInt8] = []
        appendBranchWord(&bytes, resultIsFunctionType ? 1 : 0)
        appendBranchWord(&bytes, UInt64(max(0, expressionCount)))
        appendBranchWord(&bytes, UInt64(max(0, branchTypeCount)))
        appendBranchWord(&bytes, UInt64(branches.count))
        for branch in branches {
            appendBranchWord(&bytes, branch.sameTypeAsResult ? 1 : 0)
            appendBranchWord(&bytes, branch.isFunctionType ? 1 : 0)
            appendBranchWord(&bytes, branch.isSubtypeOfResult ? 1 : 0)
            appendBranchWord(&bytes, UInt64(branch.path.count))
            for node in branch.path {
                let tag: UInt64
                let expression: ExprID
                switch node {
                case let .block(id):
                    tag = 0
                    expression = id
                case let .blockWithoutTrailingExpression(id):
                    tag = 1
                    expression = id
                case let .functionReference(id):
                    tag = 2
                    expression = id
                case let .propertyReference(id):
                    tag = 3
                    expression = id
                case let .other(id):
                    tag = 4
                    expression = id
                }
                appendBranchWord(&bytes, tag)
                appendBranchWord(&bytes, UInt64(UInt32(bitPattern: expression.rawValue)))
            }
        }
        let result = requireLeanResult(runScan(
            CallableReferenceBranchAdaptationInput(bytes: bytes),
            capacityBoost: branches.reduce(0) { $0 + $1.path.count + 3 }
        ))
        let words = result.words
        guard words.count >= 2, words[0] == 1,
              let planCount = Int(exactly: words[1])
        else {
            preconditionFailure("The bundled Lean library returned an invalid callable reference branch plan.")
        }
        var offset = 2
        var plans: [CallableReferenceBranchAdaptationPlan] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 3 <= words.count,
                  let branchIndex = Int(exactly: words[offset]),
                  let reference = expressionID(words[offset + 1]),
                  let wrapperCount = Int(exactly: words[offset + 2]),
                  wrapperCount <= words.count - offset - 3
            else {
                preconditionFailure("The bundled Lean library returned a malformed callable reference branch plan.")
            }
            let wrappers = words[(offset + 3) ..< (offset + 3 + wrapperCount)].compactMap(expressionID)
            guard wrappers.count == wrapperCount else {
                preconditionFailure("The bundled Lean library returned an invalid callable reference wrapper ID.")
            }
            plans.append(CallableReferenceBranchAdaptationPlan(
                branchIndex: branchIndex,
                reference: reference,
                wrappers: wrappers
            ))
            offset += 3 + wrapperCount
        }
        guard offset == words.count else {
            preconditionFailure("The bundled Lean library returned trailing callable reference branch plan data.")
        }
        return plans
    }

    private static func appendBranchWord(_ bytes: inout [UInt8], _ word: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64(shift)))
        }
    }

    private static func expressionID(_ word: UInt64) -> ExprID? {
        guard let raw = UInt32(exactly: word) else { return nil }
        return ExprID(rawValue: Int32(bitPattern: raw))
    }
}
