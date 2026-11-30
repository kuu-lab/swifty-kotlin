@testable import CompilerCore
import Testing

struct JVMStackMapFramePlannerTests {
    @Test
    func leanPlannerSortsFramesAndComputesInverseDeltas() throws {
        let frames = try #require(LeanStackMapFramePlanner.frames([20, 3, 9, 128]))
        #expect(frames.map(\.pc) == [3, 9, 20, 128])
        #expect(frames.map(\.delta) == [3, 5, 10, 107])

        var previous = -1
        for frame in frames {
            #expect(frame.delta >= 0)
            #expect(previous + frame.delta + 1 == frame.pc)
            previous = frame.pc
        }
    }

    @Test
    func leanPlannerTreatsPCsAsASet() throws {
        let frames = try #require(LeanStackMapFramePlanner.frames([3, 3, 9, 3, 9]))
        #expect(frames.map(\.pc) == [3, 9])
        #expect(frames.map(\.delta) == [3, 5])
    }

    @Test
    func leanPlannerPreservesSeededFrameSets() throws {
        var state = UInt64(0x9E3779B97F4A7C15)
        func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        for _ in 0..<128 {
            let pcs = Set((0..<16).map { _ in Int(next() % 4096) })
            let frames = try #require(LeanStackMapFramePlanner.frames(pcs.map(UInt64.init)))
            let offsets = pcs.sorted()
            #expect(frames.map(\.pc) == offsets)
            var previous = -1
            #expect(frames.map(\.delta) == offsets.map { offset in
                let delta = offset - previous - 1
                previous = offset
                return delta
            })
        }
    }

    @Test
    func leanPlannerHandlesMaximumDenseFrameInput() throws {
        let pcs = (0..<65_535).map(UInt64.init)
        let frames = try #require(LeanStackMapFramePlanner.frames(pcs))
        #expect(frames.count == pcs.count)
        #expect(frames.first?.pc == 0)
        #expect(frames.last?.pc == 65_534)
        var previous = -1
        for frame in frames {
            #expect(previous + frame.delta + 1 == frame.pc)
            previous = frame.pc
        }
    }
}
