import Foundation

// MARK: - LeanDocumentSymbolPlan

package enum LeanDocumentSymbolPlan {
    package enum Shape: UInt64 {
        case classDecl = 0
        case enumClass = 1
        case interfaceDecl = 2
        case objectDecl = 3
        case functionDecl = 4
        case immutableProperty = 5
        case mutableProperty = 6
        case typeAlias = 7
        case enumEntry = 8
    }

    package enum Role: UInt64 {
        case topLevel = 0
        case enumEntry = 1
        case memberProperty = 2
        case memberFunction = 3
        case nestedClass = 4
        case nestedObject = 5
        case companion = 6
    }

    package struct Candidate {
        let shape: Shape
        let role: Role
        let line: Int
        let character: Int

        package init(shape: Shape, role: Role, line: Int, character: Int) {
            self.shape = shape
            self.role = role
            self.line = line
            self.character = character
        }
    }

    package struct Entry {
        package let index: Int
        package let kind: Int
    }

    package static func plan(
        count: Int,
        isChildren: Bool,
        candidateAt: (Int) -> Candidate
    ) -> [Entry] {
        guard count > 0 else { return [] }
        var words: [UInt64] = []
        words.reserveCapacity(count * 4)
        for index in 0 ..< count {
            let candidate = candidateAt(index)
            words.append(candidate.shape.rawValue)
            words.append(candidate.role.rawValue)
            words.append(UInt64(candidate.line))
            words.append(UInt64(candidate.character))
        }
        guard let result = LeanParser.runScan(
            DocumentSymbolPlanInput(words: words, children: isChildren ? 1 : 0)
        ), result.words.count == count * 2 else {
            preconditionFailure("Lean failed to plan the document symbol group")
        }
        return stride(from: 0, to: result.words.count, by: 2).map {
            Entry(index: Int(result.words[$0]), kind: Int(result.words[$0 + 1]))
        }
    }
}

// MARK: - LSPCodeActionFilter

package enum LeanLSPCodeActionFilter {
    package typealias Position = (line: Int, character: Int)
    package typealias Range = (start: Position, end: Position)
    package typealias Diagnostic = (range: Range, code: String?)

    package static func acceptsRequestRange(_ range: Range, documentEnd: Position) -> Bool {
        requireLeanResult(LeanParser.bindings?.scalars.lSPCodeActionRequestRange.call(LSPCodeActionRequestRangeInput(
            startLine: positionWord(range.start.line),
            startCharacter: positionWord(range.start.character),
            endLine: positionWord(range.end.line),
            endCharacter: positionWord(range.end.character),
            documentEndLine: positionWord(documentEnd.line),
            documentEndCharacter: positionWord(documentEnd.character)
        ))).accepted
    }

    package static func matchingDiagnostics(
        request: Range,
        candidates: [Diagnostic],
        context: [Diagnostic]
    ) -> [Int] {
        guard !candidates.isEmpty else { return [] }
        var codes: [String: UInt64] = [:]
        var words: [UInt64] = []
        words.reserveCapacity(5 * (candidates.count + context.count))
        for diagnostics in [candidates, context] {
            for (range, code) in diagnostics {
                words.append(positionWord(range.start.line))
                words.append(positionWord(range.start.character))
                words.append(positionWord(range.end.line))
                words.append(positionWord(range.end.character))
                let codeID = code.map { codes[$0, default: UInt64(codes.count) + 1] } ?? 0
                if let code {
                    codes[code] = codeID
                }
                words.append(codeID)
            }
        }

        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionDiagnosticsInput(
            words: words,
            candidateCount: UInt64(candidates.count),
            startLine: positionWord(request.start.line),
            startCharacter: positionWord(request.start.character),
            endLine: positionWord(request.end.line),
            endCharacter: positionWord(request.end.character)
        )))
        precondition(result.valid)
        return result.indices.map(Int.init)
    }

    package static func matchingKinds(_ kinds: [String], only: [String]?) -> [Int] {
        guard !kinds.isEmpty else { return [] }
        var characters: [Character: UInt64] = [:]
        var words: [UInt64] = []
        func append(_ spelling: String) {
            let lengthIndex = words.count
            words.append(0)
            for character in spelling {
                let id = characters[character, default: UInt64(characters.count)]
                characters[character] = id
                words.append(id)
            }
            words[lengthIndex] = UInt64(words.count - lengthIndex - 1)
        }

        for kind in kinds {
            append(kind)
        }
        for requested in only ?? [] {
            append(requested)
            // Form the dotted spelling before encoding to preserve Swift's grapheme boundaries.
            append(requested + ".")
        }

        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionKindsInput(
            words: words,
            candidateCount: UInt64(kinds.count)
        )))
        precondition(result.valid)
        return result.indices.map(Int.init)
    }

    private static func positionWord(_ value: Int) -> UInt64 {
        UInt64(bitPattern: Int64(value)) ^ (1 << 63)
    }
}

// MARK: - LSPCodeActionSourceRoute

package enum LeanLSPCodeActionSourceRoute {
    package enum Selection: Equatable {
        case none, explicitEdits, insertOverride, removeConst
    }

    package static func select(code: String, hasExplicitEdits: Bool) -> Selection {
        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionSourceRouteInput(
            code: Array(code.precomposedStringWithCanonicalMapping.utf8),
            hasExplicitEdits: hasExplicitEdits
        )))
        switch result.route {
        case .none: return .none
        case .explicitEdits: return .explicitEdits
        case .insertOverride: return .insertOverride
        case .removeConst: return .removeConst
        }
    }
}

// MARK: - LSPHoverMarkdown

package enum LeanLSPHoverMarkdown {
    package static func render(symbolName: String?, kindLabel: String?, typeName: String?) -> String? {
        let name = symbolName.map { Array($0.utf8) }
        let kind = kindLabel.map { Array($0.utf8) }
        let type = typeName.map { Array($0.utf8) }
        let bytes = (name ?? []) + (kind ?? []) + (type ?? [])
        let input = LSPHoverMarkdownInput(
            bytes: bytes,
            nameLength: name.map { UInt64($0.count) },
            kindLength: kind.map { UInt64($0.count) },
            typeLength: type.map { UInt64($0.count) }
        )
        let result = requireLeanResult(LeanParser.runScan(input, capacityBoost: bytes.count))
        guard result.present else { return nil }
        return String(decoding: result.markdown.map(UInt8.init), as: UTF8.self)
    }
}

// MARK: - LSPProtocolSupport

package enum LeanLSPReferenceSymbol {
    private static let entry = LSPReferenceSymbolScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func select(
        identifier: SymbolID?,
        call: SymbolID?,
        callableTarget: SymbolID?,
        callableValue: SymbolID?
    ) -> SymbolID? {
        guard let entry else { preconditionFailure("Lean LSP reference selection is unavailable") }

        guard let result = entry.call(LSPReferenceSymbolInput(
            identifier: identifier == nil ? 0 : 1,
            call: call == nil ? 0 : 1,
            callableTarget: callableTarget == nil ? 0 : 1,
            callableValue: callableValue == nil ? 0 : 1
        )) else { preconditionFailure("Lean LSP reference selection returned an invalid result") }

        switch result.source {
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
    static func quoteDiagnosticJSON(_ value: String) -> String? {
        let bytes = Array(value.utf8)
        // Every input byte contributes at most six bytes of JSON escaping.
        // Packed output therefore fits in input word count plus one extra
        // word per input byte and the existing fixed framing slack.
        guard let result = runScan(DiagnosticJSONQuoteInput(bytes: bytes), capacityBoost: bytes.count),
              result.valid,
              let count = Int(exactly: result.byteCount),
              result.packedBytes.count == count / 8 + (count % 8 == 0 ? 0 : 1)
        else { return nil }
        let output = (0 ..< count).map { index in
            UInt8(truncatingIfNeeded: result.packedBytes[index / 8] >> (8 * (index % 8)))
        }
        return String(decoding: output, as: UTF8.self)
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
