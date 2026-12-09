import Foundation

extension LeanParser {
    static func jsonrpcFramePlan(
        bytes: Data, maxBodyBytes: Int, maxHeaderBytes: Int
    ) -> (action: Int, first: Int, second: Int, third: Int)? {
        guard let result = runScan(JSONRPCFrameInput(
            bytes: Array(bytes),
            maxBody: UInt64(bitPattern: Int64(maxBodyBytes)),
            maxHeader: UInt64(bitPattern: Int64(maxHeaderBytes))
        )) else { return nil }
        guard result.action <= UInt64(Int.max), result.first <= UInt64(Int.max),
              result.second <= UInt64(Int.max), result.third <= UInt64(Int.max)
        else { return nil }
        return (Int(result.action), Int(result.first), Int(result.second), Int(result.third))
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
