import Foundation

enum GoldenHarnessGoldenIOError: Error, CustomStringConvertible {
    case missingGolden(String)

    var description: String {
        switch self {
        case let .missingGolden(path):
            "Missing golden file: \(path). Run with UPDATE_GOLDEN=1."
        }
    }
}

enum GoldenHarnessGoldenFileIO {
    static var isUpdateMode: Bool {
        ProcessInfo.processInfo.environment["UPDATE_GOLDEN"] == "1"
    }

    @discardableResult
    static func persistIfUpdating(
        caseFile: GoldenHarnessCaseFile,
        actual: String,
        updateMode: Bool
    ) throws -> Bool {
        guard updateMode else {
            return false
        }
        try actual.write(to: caseFile.goldenURL, atomically: true, encoding: .utf8)
        return true
    }

    static func loadExpectedGolden(caseFile: GoldenHarnessCaseFile) throws -> String {
        guard FileManager.default.fileExists(atPath: caseFile.goldenURL.path) else {
            throw GoldenHarnessGoldenIOError.missingGolden(caseFile.goldenURL.path)
        }
        return try String(contentsOf: caseFile.goldenURL, encoding: .utf8)
    }
}

enum GoldenHarnessGoldenSuite: String, CaseIterable, Sendable {
    case lexer = "Lexer"
    case parser = "Parser"
    case sema = "Sema"
    case diagnostics = "Diagnostics"
}

enum GoldenHarnessPaths {
    static var goldenCasesDirectory: URL {
        let fileManager = FileManager.default
        let cwdCandidate = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Tests/CompilerCoreTests/GoldenCases", isDirectory: true)
        if fileManager.fileExists(atPath: cwdCandidate.path) {
            return cwdCandidate
        }

        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tests/CompilerCoreTests/GoldenCases", isDirectory: true)
    }
}

@testable import CompilerCore

func makeCompilationContext(
    inputs: [String],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    outputPath: String? = nil,
    searchPaths: [String] = [],
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = true,
    stdlibLibraryPath: String? = nil
) -> CompilationContext {
    let destination = outputPath ?? FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .path
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: inputs,
        outputPath: destination,
        emit: emit,
        searchPaths: searchPaths,
        target: TargetTriple.hostDefault(),
        frontendFlags: frontendFlags,
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        // The case profile chooses the artifact explicitly. In particular,
        // a source profile must not inherit the process default artifact.
        allowDefaultStdlibLibrary: false
    )
    return CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
}

func runFrontend(_ ctx: CompilationContext) throws {
    try runFrontendSyntaxPhases(ctx)
}

@testable import CompilerCore

enum GoldenHarnessSyntaxFormat {
    static func renderRange(_ range: SourceRange) -> String {
        "f\(range.start.file.rawValue):\(range.start.offset)..\(range.end.offset)"
    }

    static func renderTokenKind(_ kind: TokenKind, interner: StringInterner) -> String {
        switch kind {
        case let .identifier(id):
            "identifier(\(interner.resolve(id)))"
        case let .backtickedIdentifier(id):
            "backtickedIdentifier(\(interner.resolve(id)))"
        case let .keyword(keyword):
            "keyword(\(keyword.rawValue))"
        case let .softKeyword(keyword):
            "softKeyword(\(keyword.rawValue))"
        case let .intLiteral(text):
            "intLiteral(\(text))"
        case let .longLiteral(text):
            "longLiteral(\(text))"
        case let .uintLiteral(text):
            "uintLiteral(\(text))"
        case let .ulongLiteral(text):
            "ulongLiteral(\(text))"
        case let .floatLiteral(text):
            "floatLiteral(\(text))"
        case let .doubleLiteral(text):
            "doubleLiteral(\(text))"
        case let .charLiteral(value):
            "charLiteral(\(value))"
        case let .stringSegment(id):
            "stringSegment(\(interner.resolve(id)))"
        case .stringQuote:
            "stringQuote"
        case .rawStringQuote:
            "rawStringQuote"
        case let .multiDollarStringQuote(dollarCount):
            "multiDollarStringQuote(\(dollarCount))"
        case let .multiDollarRawStringQuote(dollarCount):
            "multiDollarRawStringQuote(\(dollarCount))"
        case .templateExprStart:
            "templateExprStart"
        case .templateExprEnd:
            "templateExprEnd"
        case .templateSimpleNameStart:
            "templateSimpleNameStart"
        case let .symbol(symbol):
            "symbol(\(symbol.rawValue))"
        case .eof:
            "eof"
        case let .missing(expected):
            "missing(\(renderTokenKind(expected, interner: interner)))"
        }
    }

    static func dumpSyntaxNode(
        id: NodeID,
        syntax: SyntaxArena,
        interner: StringInterner,
        indent: String,
        lines: inout [String]
    ) {
        let node = syntax.node(id)
        lines.append("\(indent)node \(node.kind) \(renderRange(node.range))")
        for child in syntax.children(of: id) {
            switch child {
            case let .node(childID):
                dumpSyntaxNode(
                    id: childID,
                    syntax: syntax,
                    interner: interner,
                    indent: indent + "  ",
                    lines: &lines
                )
            case let .token(tokenID):
                let tokenIndex = Int(tokenID.rawValue)
                guard tokenIndex >= 0, tokenIndex < syntax.tokens.count else {
                    lines.append("\(indent)  tok <invalid>")
                    continue
                }
                let token = syntax.tokens[tokenIndex]
                lines.append("\(indent)  tok \(renderTokenKind(token.kind, interner: interner)) \(renderRange(token.range))")
            }
        }
    }
}
