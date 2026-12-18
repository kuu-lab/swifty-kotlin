#if canImport(Testing)
import CompilerCore
import Foundation
@testable import LSPServer
import Testing

@Suite("LSP.JSONRPCFrameLeanMigration")
struct JSONRPCFrameLeanMigrationTests {

    private func plan(
        _ data: Data, maxBodyBytes: Int = 100, maxHeaderBytes: Int = 100
    ) -> LeanJSONRPCFrameDecision? {
        LeanJSONRPCFrame.plan(for: data, maxBodyBytes: maxBodyBytes, maxHeaderBytes: maxHeaderBytes)
    }

    @Test
    func everyHeaderAndBodySplitPreservesConsecutiveFrames() {
        let first = LSPTestSupport.frame(["method": "first"])
        let second = LSPTestSupport.frame(["method": "second"])
        var combined = first
        combined.append(second)

        for split in 0 ... combined.count {
            let chunks = [
                Data(combined.prefix(split)),
                Data(combined.suffix(from: split)),
            ].filter { !$0.isEmpty }
            let input = MemoryInputStream(chunks: chunks)
            let connection = JSONRPCConnection(input: input, output: MemoryOutputStream())
            #expect((connection.receive()?["method"] as? String) == "first", "split \(split)")
            #expect((connection.receive()?["method"] as? String) == "second", "split \(split)")
            #expect(connection.receive() == nil, "split \(split)")
        }
    }
}
#endif
