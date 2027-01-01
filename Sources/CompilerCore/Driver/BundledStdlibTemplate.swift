import Foundation

/// Expands a `*.kt.tmpl` bundled-stdlib template into several virtual `.kt`
/// sources. Primitive-array APIs repeat one skeleton per element type; the
/// template holds the skeleton once and `collectBundledStdlibSources` injects
/// each expansion exactly like a hand-written file of the same path.
///
/// Every directive is a whole line starting with `//@`:
///
///     //@ file <Name> <Type>...   output `<template dir>/<Name>.kt`; the body is stamped once per Type, in order
///     //@ header                  following lines are copied verbatim once to the top of every output
///     //@ body                    following lines are the per-type skeleton; `{{T}}` becomes the current Type
///     //@ only <Type>...          body lines up to `//@ end` are kept only for the listed Types
///     //@ except <Type>...        ... or for every Type but the listed ones
///     //@ else                    flips the open `only` / `except`
///     //@ end                     closes it (conditionals do not nest)
///     //@ note <text>             template-only comment, never copied to an output
///
/// Layout: header, then each Type's body with its trailing blank lines dropped
/// and one blank line between bodies, then a single final newline. Expansion is
/// a pure function of the template bytes, so identical input gives identical
/// output (the stdlib manifest hash and declaration order depend on that).
internal enum BundledStdlibTemplate {
    enum Platform {
        case native, wasm, jvm
    }

    static let fileSuffix = ".kt.tmpl"
    private static let placeholder = "{{T}}"
    private static let directiveNames = ["file", "header", "body", "only", "except", "else", "end", "note"]
    private static let directiveClasses = Dictionary(uniqueKeysWithValues: directiveNames.enumerated().map {
        ($0.element, UInt64($0.offset + 1))
    })

    private static func directiveWords(_ line: String) -> [String] {
        line.dropFirst(3).split(separator: " ").map(String.init)
    }

    /// Lean-driven expansion: the host pre-parses each line into a fixed
    /// record (directive class, interned type bit positions, validation
    /// flags) and the verified scan validates the structure, returning
    /// per-line roles and condition snapshots. Stamping uses the plan.
    private static func leanExpand(
        sourceLines: [String],
        path: String,
        platform: Platform
    ) throws -> [(relativePath: String, contents: Data)] {
        // Intern type names to bit positions as they first appear.
        var typePositions: [String: Int] = [:]
        func positions(for names: [String]) -> [Int] {
            precondition(names.count <= 16, "Lean stdlib template scan supports at most 16 types per directive")
            var result: [Int] = []
            for name in names {
                if let existing = typePositions[name] {
                    result.append(existing)
                } else {
                    precondition(typePositions.count < 64, "Lean stdlib template scan supports at most 64 types")
                    let assigned = typePositions.count
                    typePositions[name] = assigned
                    result.append(assigned)
                }
            }
            return result
        }
        struct ParsedLine {
            var cls: UInt64
            var types: [Int] = []
            var flags: UInt64 = 0
            var unknownDirectiveName: String? = nil
        }
        var parsed: [ParsedLine] = []
        var outputs: [(name: String, types: [(name: String, position: Int)])] = []
        var fileNamesSeen: Set<String> = []
        for line in sourceLines {
            guard line.hasPrefix("//@") else {
                var flags: UInt64 = 0
                // Without an ASCII opening brace there can be no placeholder.
                if line.utf8.contains(0x7b),
                   line.replacingOccurrences(of: placeholder, with: "").contains("{{") { flags |= 1 }
                if line.isEmpty || line.hasPrefix("//") { flags |= 2 }
                parsed.append(ParsedLine(cls: 0, flags: flags))
                continue
            }
            let words = directiveWords(line)
            guard let directive = words.first else {
                parsed.append(ParsedLine(cls: 9))
                continue
            }
            let arguments = Array(words.dropFirst())
            var record = ParsedLine(cls: directiveClasses[directive] ?? 10)
            switch record.cls {
            case 1:
                var flags: UInt64 = 0
                let name = arguments.first ?? ""
                if fileNamesSeen.contains(name) { flags |= 8 }
                if name.isEmpty || name.contains("/") || arguments.count <= 1 { flags |= 4 }
                if !name.isEmpty { fileNamesSeen.insert(name) }
                let typeNames = Array(arguments.dropFirst())
                let pos = positions(for: typeNames)
                record.types = pos
                record.flags = flags
                outputs.append((name, zip(typeNames, pos).map { (name: $0.0, position: $0.1) }))
            case 4, 5:
                record.types = positions(for: arguments)
            case 10:
                record.unknownDirectiveName = directive
            default:
                break
            }
            parsed.append(record)
        }
        var input: [UInt64] = [UInt64(sourceLines.count)]
        input.reserveCapacity(1 + 19 * sourceLines.count)
        for line in parsed {
            input.append(line.cls)
            input.append(UInt64(line.types.count))
            for slot in 0 ..< 16 {
                input.append(UInt64(slot < line.types.count ? line.types[slot] : 0))
            }
            input.append(line.flags)
        }
        let scanResult = requireLeanResult(LeanParser.stdlibTemplateScan(input))
        guard let outcome = scanResult else {
            preconditionFailure("Lean stdlib template scan returned no outcome")
        }
        if outcome.errorLine >= 0 {
            // Validation failure: reproduce the original error format.
            if outcome.reason == 11 {
                throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "missing //@ file, //@ header or //@ body")
            }
            if outcome.reason == 12 {
                throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "unterminated //@ only / //@ except")
            }
            // Directive-specific wording is recovered from the error line's class.
            let errorCls = outcome.errorLine >= 1 && outcome.errorLine <= parsed.count ? parsed[outcome.errorLine - 1].cls : 0
            let directiveName = (1 ... 7).contains(errorCls) ? directiveNames[Int(errorCls) - 1] : ""
            let reason: String
            switch outcome.reason {
            case 1: reason = "unknown placeholder (only \(placeholder) is supported)"
            case 2: reason = "expected a //@ directive before //@ header"
            case 3: reason = "empty directive"
            case 4: reason = "usage: //@ file <Name> <Type>..."
            case 5: reason = "//@ \(directiveName) before any //@ file"
            case 6: reason = "conditionals do not nest"
            case 7: reason = "//@ \(directiveName) needs Types declared by //@ file"
            case 8: reason = "unexpected //@ else"
            case 9: reason = "unexpected //@ end"
            case 13:
                let name = errorCls == 1 ? (directiveWords(sourceLines[outcome.errorLine - 1]).dropFirst().first ?? "") : ""
                reason = "duplicate output \(name)"
            default:
                if errorCls == 10, outcome.errorLine >= 1, outcome.errorLine <= sourceLines.count {
                    reason = "unexpected directive //@ \(parsed[outcome.errorLine - 1].unknownDirectiveName ?? "")"
                } else {
                    reason = "unexpected directive //@ \(directiveName)"
                }
            }
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "line \(outcome.errorLine): \(reason)")
        }
        // Stamp the outputs using the plan roles/conditions.
        var header: [String] = []
        var bodyLines: [(text: String, mask: UInt64, keeps: Bool)] = []
        for (index, line) in sourceLines.enumerated() {
            let planLine = outcome.lines[index]
            if planLine.role == 1 {
                header.append(line)
            } else if planLine.role == 2 {
                bodyLines.append((line, planLine.conditionMask, planLine.keepsListed))
            }
        }
        let directory = (path as NSString).deletingLastPathComponent
        let headerText = header.map { $0 + "\n" }.joined()
        let result = try outputs.map { output -> (relativePath: String, contents: Data) in
            var selected = output.types
            if output.types.contains(where: { $0.name.hasPrefix("@") }) {
                let selectors = Set(output.types.map(\.name))
                let target: String
                if output.types.count == 2, selectors == ["@native", "@wasm"], platform != .jvm {
                    target = platform == .wasm ? "@wasm" : "@native"
                } else if output.types.count == 2, selectors == ["@bundled", "@jvm"] {
                    target = platform == .jvm ? "@jvm" : "@bundled"
                } else {
                    throw BundledStdlib.LoadError.templateExpansionFailed(
                        path: path, reason: "expected a matching @native / @wasm or @bundled / @jvm selector pair"
                    )
                }
                selected = output.types.filter { $0.name == target }
            }
            let bodies = selected.map { type -> String in
                let typePos = type.position
                var lines = bodyLines.compactMap { entry -> String? in
                    if entry.mask != 0 {
                        let inSet = entry.mask & (1 << UInt64(typePos)) != 0
                        if inSet != entry.keeps { return nil }
                    }
                    guard entry.text.utf8.contains(0x7b) else { return entry.text }
                    return entry.text.replacingOccurrences(of: placeholder, with: type.name)
                }
                while lines.last == "" { lines.removeLast() }
                return lines.joined(separator: "\n")
            }
            let contents = headerText + bodies.joined(separator: "\n\n") + "\n"
            return (
                relativePath: (directory as NSString).appendingPathComponent(output.name),
                contents: Data(contents.utf8)
            )
        }
        return result
    }

    static func expand(
        _ template: Data,
        at path: String,
        forWasmTarget: Bool = false
    ) throws -> [(relativePath: String, contents: Data)] {
        try expand(template, at: path, platform: forWasmTarget ? .wasm : .native)
    }

    static func expand(
        _ template: Data,
        at path: String,
        platform: Platform
    ) throws -> [(relativePath: String, contents: Data)] {
        guard let text = String(data: template, encoding: .utf8) else {
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "not valid UTF-8")
        }
        var sourceLines = text.components(separatedBy: "\n")
        if sourceLines.last == "" { sourceLines.removeLast() }
        return try leanExpand(sourceLines: sourceLines, path: path, platform: platform)
    }
}
