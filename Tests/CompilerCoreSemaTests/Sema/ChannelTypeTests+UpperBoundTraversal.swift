@testable import CompilerCore
import Testing

extension ChannelUpperBoundMemberTests {
    @Test
    func channelQueryDistinguishesEmptyRowsCyclesAndMaximumTypeID() throws {
        let find = try #require(ChannelUpperBoundBorrowedMultiQueryScan(resolve: LeanParser.resolveFeatureSymbol))
        struct Trace {
            var operations: [UInt8] = []
            var inputs: [UInt32] = []
        }
        let query: ChannelUpperBoundBorrowedMultiQueryScan.Query0 = { state, op, id, output, emit in
            let trace = state.assumingMemoryBound(to: Trace.self)
            trace.pointee.operations.append(op)
            trace.pointee.inputs.append(id)
            if op == 0 || op == 3 {
                #expect(output == nil)
                #expect(emit == nil)
                return op == 0 ? id : (id == UInt32.max ? 1 : 0)
            }
            guard let output, let emit else {
                Issue.record("A row query needs a synchronous emitter")
                return 0
            }
            let words: [UInt32]
            switch (op, id) {
            case (1, 0), (1, 1): words = [3, 17]
            case (2, 17): words = [1, 2, 3, 4]
            case (1, 2): words = []
            case (1, 3): words = [1, .max, .max]
            default:
                Issue.record("Unexpected query \(op) for \(id)")
                return 0
            }
            for word in words { emit(output, word) }
            return 0
        }

        var trace = Trace()
        let found = withUnsafeMutablePointer(to: &trace) { find.call($0, query, 0) }
        #expect(found == UInt64(UInt32.max))
        #expect(trace.operations == [0, 1, 2, 0, 1, 0, 1, 0, 1, 3])
        #expect(trace.inputs == [0, 0, 17, 1, 1, 2, 2, 3, 3, .max])

        trace = Trace()
        let absent = withUnsafeMutablePointer(to: &trace) { find.call($0, query, 2) }
        #expect(absent == UInt64(UInt32.max) + 1)
        #expect(trace.operations == [0, 1])
        #expect(trace.inputs == [2, 2])
    }
}
