import Foundation

struct TestInheritanceOutcome {
    let kept: Bool
    let removeIDs: [Int]
    let annotations: UInt64
}

extension LeanParser {
    static func testInheritance(_ input: [UInt64]) -> TestInheritanceOutcome?? {
        guard input.count >= 10 else { return nil }
        let n = Int(input[0])
        guard input.count >= 10 + 4 * n else { return nil }
        let tail = 1 + 4 * n
        guard let result = runScan(TestInheritanceInput(
            methods: Array(input[1 ..< tail]),
            declNameId: input[tail],
            declOverride: input[tail + 1],
            declParamsEmpty: input[tail + 2],
            declReceiverNil: input[tail + 3],
            declContextEmpty: input[tail + 4],
            declTags: input[tail + 5],
            testBit: input[tail + 6],
            ignoreBit: input[tail + 7],
            lifecycleMask: input[tail + 8]
        )) else { return nil }
        guard result.kept <= 1 else { return nil }
        var removeIDs: [Int] = []
        removeIDs.reserveCapacity(result.removeIds.count)
        for id in result.removeIds {
            guard id <= UInt64(Int.max) else { return nil }
            removeIDs.append(Int(id))
        }
        return .some(TestInheritanceOutcome(kept: result.kept == 1, removeIDs: removeIDs, annotations: result.annotations))
    }
}
