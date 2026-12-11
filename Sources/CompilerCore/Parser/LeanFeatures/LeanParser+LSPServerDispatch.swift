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
