import Foundation

extension LeanParser {
    private typealias JSONRPCFramePlanCall = @convention(c) (
        UnsafeRawPointer?, Int, Int64, Int64, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let jsonrpcFramePlanEntry = featureSymbol(
        "kswiftk_lean_parser_jsonrpc_frame_plan", as: JSONRPCFramePlanCall.self
    )

    static func jsonrpcFramePlan(
        bytes: Data, maxBodyBytes: Int, maxHeaderBytes: Int
    ) -> (action: Int, first: Int, second: Int, third: Int)? {
        guard let call = jsonrpcFramePlanEntry else { return nil }
        var output = Array(repeating: UInt64.max, count: 4)
        let written = bytes.withUnsafeBytes { buffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(
                    buffer.baseAddress, buffer.count,
                    Int64(maxBodyBytes), Int64(maxHeaderBytes),
                    outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard written == 4,
              output.allSatisfy({ $0 <= UInt64(Int.max) })
        else { return nil }
        return (Int(output[0]), Int(output[1]), Int(output[2]), Int(output[3]))
    }
}

public enum LeanJSONRPCFrameDecision: Equatable {
    case needMoreHeader
    case terminate(reason: Int)
    case dropHeader(byteCount: Int)
    case discardFrame(headerBytes: Int, bodyBytes: Int)
    case needBody(totalNeeded: Int, bodyStart: Int, contentLength: Int)
    case consumeFrame(bodyStart: Int, contentLength: Int, totalNeeded: Int)
}

/// Public facade: `LeanParser` is internal to CompilerCore.
public enum LeanJSONRPCFrame {
    public static func plan(
        for bytes: Data, maxBodyBytes: Int, maxHeaderBytes: Int
    ) -> LeanJSONRPCFrameDecision? {
        guard let packed = LeanParser.jsonrpcFramePlan(
            bytes: bytes, maxBodyBytes: maxBodyBytes, maxHeaderBytes: maxHeaderBytes
        ) else { return nil }
        switch packed.action {
        case 0:
            return .needMoreHeader
        case 1:
            return .terminate(reason: packed.first)
        case 2:
            return .dropHeader(byteCount: packed.first)
        case 3:
            return .discardFrame(headerBytes: packed.first, bodyBytes: packed.second)
        case 4:
            return .needBody(totalNeeded: packed.first, bodyStart: packed.second, contentLength: packed.third)
        case 5:
            return .consumeFrame(
                bodyStart: packed.first, contentLength: packed.second, totalNeeded: packed.third
            )
        default:
            return nil
        }
    }
}
