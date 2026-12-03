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
    static let fileSuffix = ".kt.tmpl"
    private static let placeholder = "{{T}}"

    private struct Condition {
        let types: Set<String>
        var keepsListed: Bool
        var hasElse = false
    }

    /// Lean-driven expansion: the host pre-parses each line into a fixed
    /// record (directive class, interned type bit positions, validation
    /// flags) and the verified scan validates the structure, returning
    /// per-line roles and condition snapshots. Stamping uses the plan.
    private static func leanExpand(
        sourceLines: [String],
        path: String
    ) throws -> [(relativePath: String, contents: Data)]? {
        // Intern type names to bit positions as they first appear.
        var typePositions: [String: Int] = [:]
        func positions(for names: [String]) -> [Int]? {
            guard names.count <= 16 else { return nil }
            var result: [Int] = []
            for name in names {
                if let existing = typePositions[name] {
                    result.append(existing)
                } else {
                    guard typePositions.count < 64 else { return nil }
                    let assigned = typePositions.count
                    typePositions[name] = assigned
                    result.append(assigned)
                }
            }
            return result
        }
        struct ParsedLine {
            var cls: UInt64
            var types: [Int]
            var flags: UInt64
            var fileName: String?
            var fileTypes: [String]
        }
        var parsed: [ParsedLine] = []
        var fileNamesSeen: Set<String> = []
        for line in sourceLines {
            guard line.hasPrefix("//@") else {
                var flags: UInt64 = 0
                if line.replacingOccurrences(of: placeholder, with: "").contains("{{") { flags |= 1 }
                if line.isEmpty || line.hasPrefix("//") { flags |= 2 }
                parsed.append(ParsedLine(cls: 0, types: [], flags: flags, fileName: nil, fileTypes: []))
                continue
            }
            let words = line.dropFirst(3).split(separator: " ").map(String.init)
            guard let directive = words.first else {
                parsed.append(ParsedLine(cls: 9, types: [], flags: 0, fileName: nil, fileTypes: []))
                continue
            }
            let arguments = Array(words.dropFirst())
            switch directive {
            case "file":
                var flags: UInt64 = 0
                let name = arguments.first ?? ""
                if fileNamesSeen.contains(name) { flags |= 8 }
                if name.isEmpty || name.contains("/") || arguments.count <= 1 { flags |= 4 }
                if !name.isEmpty { fileNamesSeen.insert(name) }
                let typeNames = Array(arguments.dropFirst())
                guard let pos = positions(for: typeNames) else { return nil }
                parsed.append(ParsedLine(cls: 1, types: pos, flags: flags, fileName: name, fileTypes: typeNames))
            case "header": parsed.append(ParsedLine(cls: 2, types: [], flags: 0, fileName: nil, fileTypes: []))
            case "body": parsed.append(ParsedLine(cls: 3, types: [], flags: 0, fileName: nil, fileTypes: []))
            case "only":
                guard let pos = positions(for: arguments) else { return nil }
                parsed.append(ParsedLine(cls: 4, types: pos, flags: 0, fileName: nil, fileTypes: []))
            case "except":
                guard let pos = positions(for: arguments) else { return nil }
                parsed.append(ParsedLine(cls: 5, types: pos, flags: 0, fileName: nil, fileTypes: []))
            case "else": parsed.append(ParsedLine(cls: 6, types: [], flags: 0, fileName: nil, fileTypes: []))
            case "end": parsed.append(ParsedLine(cls: 7, types: [], flags: 0, fileName: nil, fileTypes: []))
            case "note": parsed.append(ParsedLine(cls: 8, types: [], flags: 0, fileName: nil, fileTypes: []))
            default: parsed.append(ParsedLine(cls: 10, types: [], flags: 0, fileName: nil, fileTypes: []))
            }
        }
        guard sourceLines.count <= 4096 else { return nil }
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
        guard let scanResult = LeanParser.stdlibTemplateScan(input), let outcome = scanResult else { return nil }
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
            let directiveName: String
            switch errorCls {
            case 1: directiveName = "file"
            case 2: directiveName = "header"
            case 3: directiveName = "body"
            case 4: directiveName = "only"
            case 5: directiveName = "except"
            case 6: directiveName = "else"
            case 7: directiveName = "end"
            default: directiveName = ""
            }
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
                let name = outcome.errorLine >= 1 && outcome.errorLine <= parsed.count ? (parsed[outcome.errorLine - 1].fileName ?? "") : ""
                reason = "duplicate output \(name)"
            default:
                if errorCls == 10, outcome.errorLine >= 1, outcome.errorLine <= sourceLines.count {
                    let words = sourceLines[outcome.errorLine - 1].dropFirst(3).split(separator: " ").map(String.init)
                    reason = "unexpected directive //@ \(words.first ?? "")"
                } else {
                    reason = "unexpected directive //@ \(directiveName)"
                }
            }
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "line \(outcome.errorLine): \(reason)")
        }
        // Stamp the outputs using the plan roles/conditions.
        var outputs: [(name: String, types: [String])] = []
        var header: [String] = []
        var bodyLines: [(text: String, mask: UInt64, keeps: Bool)] = []
        for (index, line) in sourceLines.enumerated() {
            let planLine = outcome.lines[index]
            if parsed[index].cls == 1, let name = parsed[index].fileName {
                outputs.append((name, parsed[index].fileTypes))
            } else if planLine.role == 1 {
                header.append(line)
            } else if planLine.role == 2 {
                bodyLines.append((line, planLine.conditionMask, planLine.keepsListed))
            }
        }
        let directory = (path as NSString).deletingLastPathComponent
        let headerText = header.map { $0 + "\n" }.joined()
        let result = outputs.map { output -> (relativePath: String, contents: Data) in
            let bodies = output.types.map { type -> String in
                guard let typePos = typePositions[type] else { return "" }
                var lines = bodyLines.compactMap { entry -> String? in
                    if entry.mask != 0 {
                        let inSet = entry.mask & (1 << UInt64(typePos)) != 0
                        if inSet != entry.keeps { return nil }
                    }
                    return entry.text.replacingOccurrences(of: placeholder, with: type)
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
        at path: String
    ) throws -> [(relativePath: String, contents: Data)] {
        func failure(_ line: Int, _ reason: String) -> BundledStdlib.LoadError {
            .templateExpansionFailed(path: path, reason: "line \(line): \(reason)")
        }
        guard let text = String(data: template, encoding: .utf8) else {
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "not valid UTF-8")
        }
        var sourceLines = text.components(separatedBy: "\n")
        if sourceLines.last == "" { sourceLines.removeLast() }

        if let leanResult = try leanExpand(sourceLines: sourceLines, path: path) {
            return leanResult
        }

        enum Section { case prologue, header, body }
        var section = Section.prologue
        var outputs: [(name: String, types: [String])] = []
        var knownTypes: Set<String> = []
        var header: [String] = []
        var body: [(text: String, condition: Condition?)] = []
        var open: Condition?

        for (index, line) in sourceLines.enumerated() {
            let number = index + 1
            guard line.hasPrefix("//@") else {
                switch section {
                case .header:
                    header.append(line)
                case .body:
                    if line.replacingOccurrences(of: placeholder, with: "").contains("{{") {
                        throw failure(number, "unknown placeholder (only \(placeholder) is supported)")
                    }
                    body.append((line, open))
                case .prologue:
                    guard line.isEmpty || line.hasPrefix("//") else {
                        throw failure(number, "expected a //@ directive before //@ header")
                    }
                }
                continue
            }
            let words = line.dropFirst(3).split(separator: " ").map(String.init)
            guard let directive = words.first else { throw failure(number, "empty directive") }
            let arguments = Array(words.dropFirst())
            switch (directive, section) {
            case ("file", .prologue):
                guard let name = arguments.first, !name.contains("/"), arguments.count > 1 else {
                    throw failure(number, "usage: //@ file <Name> <Type>...")
                }
                guard !outputs.contains(where: { $0.name == name }) else {
                    throw failure(number, "duplicate output \(name)")
                }
                outputs.append((name, Array(arguments.dropFirst())))
                knownTypes.formUnion(arguments.dropFirst())
            case ("header", .prologue), ("body", .prologue), ("body", .header):
                guard !outputs.isEmpty else { throw failure(number, "//@ \(directive) before any //@ file") }
                section = directive == "header" ? .header : .body
            case ("only", .body), ("except", .body):
                guard open == nil else { throw failure(number, "conditionals do not nest") }
                guard !arguments.isEmpty, knownTypes.isSuperset(of: arguments) else {
                    throw failure(number, "//@ \(directive) needs Types declared by //@ file")
                }
                open = Condition(types: Set(arguments), keepsListed: directive == "only")
            case ("else", .body):
                guard var condition = open, !condition.hasElse else { throw failure(number, "unexpected //@ else") }
                condition.keepsListed.toggle()
                condition.hasElse = true
                open = condition
            case ("end", .body):
                guard open != nil else { throw failure(number, "unexpected //@ end") }
                open = nil
            case ("note", _):
                break
            default:
                throw failure(number, "unexpected directive //@ \(directive)")
            }
        }
        guard section == .body else {
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "missing //@ file, //@ header or //@ body")
        }
        guard open == nil else {
            throw BundledStdlib.LoadError.templateExpansionFailed(path: path, reason: "unterminated //@ only / //@ except")
        }

        let directory = (path as NSString).deletingLastPathComponent
        let headerText = header.map { $0 + "\n" }.joined()
        return outputs.map { output -> (relativePath: String, contents: Data) in
            let bodies = output.types.map { type -> String in
                var lines = body.compactMap { line -> String? in
                    if let condition = line.condition, condition.types.contains(type) != condition.keepsListed {
                        return nil
                    }
                    return line.text.replacingOccurrences(of: placeholder, with: type)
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
    }
}
