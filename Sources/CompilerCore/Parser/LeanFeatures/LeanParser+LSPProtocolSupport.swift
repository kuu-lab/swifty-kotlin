import Foundation

package enum LeanLSPReferenceSymbol {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt8

    private static let entry = LeanParser.featureSymbol(
        "kswiftk_lean_lsp_reference_symbol", as: Entry.self
    )

    package static func select(
        identifier: SymbolID?,
        call: SymbolID?,
        callableTarget: SymbolID?,
        callableValue: SymbolID?
    ) -> SymbolID? {
        guard let entry else { preconditionFailure("Lean LSP reference selection is unavailable") }

        switch entry(
            identifier == nil ? 0 : 1,
            call == nil ? 0 : 1,
            callableTarget == nil ? 0 : 1,
            callableValue == nil ? 0 : 1
        ) {
        case 0: return nil
        case 1: return identifier
        case 2: return call
        case 3: return callableTarget
        case 4: return callableValue
        default: preconditionFailure("Lean LSP reference selection returned an invalid result")
        }
    }
}

extension LeanParser {
    private typealias QuoteDiagnosticJSON = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let quoteDiagnosticJSONEntry = featureSymbol(
        "kswiftk_lean_parser_quote_diagnostic_json", as: QuoteDiagnosticJSON.self
    )

    static func quoteDiagnosticJSON(_ value: String) -> String? {
        guard let quote = quoteDiagnosticJSONEntry else { return nil }
        var value = value
        return value.withUTF8 { bytes in
            var count = 0
            guard let output = quote(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(output) }
            return String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
        }
    }
}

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

extension LeanParser {
    static func lspOverrideInsertion(_ input: [UInt64]) -> UInt64?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(LSPEditRangeOverrideInput(words: Array(input.dropFirst()))) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(result.pos)
    }

    static func lspConstRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(LSPEditRangeConstInput(words: Array(input.dropFirst()))) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some((result.first, result.second))
    }
}

public enum LeanLSPEditRange {
    public static func overrideInsertion(_ input: [UInt64]) -> UInt64?? {
        LeanParser.lspOverrideInsertion(input)
    }

    public static func constRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        LeanParser.lspConstRemoval(input)
    }
}

package enum LeanLSPServerAction {
    case ignore
    case initialize
    case shutdown(reply: Bool)
    case exit(code: Int)
    case didOpen
    case didChange
    case didSave
    case didClose
    case hover
    case definition
    case documentSymbol
    case codeAction
    case methodNotFound(code: Int)

    package static func plan(
        method: String?, hasID: Bool, shuttingDown: Bool
    ) -> Self? {
        guard let result = LeanParser.runScan(LSPServerDispatchInput(
            methodBytes: method.map { Array($0.utf8) } ?? [],
            hasMethod: method != nil,
            hasID: hasID,
            shuttingDown: shuttingDown
        )) else { return nil }

        switch result.action {
        case 0: return .ignore
        case 1: return .initialize
        case 2: return .shutdown(reply: result.shutdownReply)
        case 3: return .exit(code: Int(result.exitCode))
        case 4: return .didOpen
        case 5: return .didChange
        case 6: return .didSave
        case 7: return .didClose
        case 8: return .hover
        case 9: return .definition
        case 10: return .documentSymbol
        case 11: return .codeAction
        case 12: return .methodNotFound(code: Int(Int32(bitPattern: result.errorCodeBits)))
        default: return nil
        }
    }
}
