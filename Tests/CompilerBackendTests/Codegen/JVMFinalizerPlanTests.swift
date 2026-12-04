@testable import CompilerCore
import Testing

struct JVMFinalizerPlanTests {
    @Test func exitedFinalizersMatchSwiftStackWalk() {
        let cutoffs: [Int?] = [nil, 0, 1, 2, 3, 4, Int.max]
        for loopDepths in [[], [0], [0, 1, 1, 2], [2, 0, 2], [0, 0, 1]] {
            for leavingLoop in cutoffs {
                for leavingInline in cutoffs {
                    var expected: [Int] = []
                    for index in loopDepths.indices.reversed() {
                        guard leavingLoop.map({ loopDepths[index] >= $0 }) ?? true,
                              leavingInline.map({ index + 1 > $0 }) ?? true
                        else { break }
                        expected.append(index)
                    }
                    let actual = LeanParser.jvmExitedFinalizerIndices(
                        loopDepths: loopDepths, leavingLoop: leavingLoop, leavingInline: leavingInline
                    )
                    #expect(actual == expected, "\(loopDepths), loop \(String(describing: leavingLoop)), inline \(String(describing: leavingInline))")
                }
            }
        }
    }

    @Test func liveRegionsMatchSwiftSuffixFilter() {
        for count in 0...6 {
            for mask in 0..<(1 << count) {
                let activeStarts = (0..<count).map { mask & (1 << $0) != 0 }
                for regionDepth in 0...count {
                    let expected = (regionDepth..<count).filter { activeStarts[$0] }
                    let actual = LeanParser.jvmLiveFinalizerRegions(regionDepth: regionDepth, activeStarts: activeStarts)
                    #expect(actual == expected, "\(activeStarts), depth \(regionDepth)")
                }
            }
        }
    }
}
