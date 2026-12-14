import Foundation
import PackagePlugin

@main
struct VerifyLeanParser: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let root = context.package.directoryURL
        let resources = root.appendingPathComponent("Sources/CompilerCore/LeanParserResources")
        let source = root.appendingPathComponent("Sources/LeanParser")
        let runtimeDir = source.appendingPathComponent("ParserProofs/Runtime")
        let bridges = source.appendingPathComponent("Bridge")
        let bindingTools = root.appendingPathComponent("Scripts/lean_bindings")
        let generators = try FileManager.default.contentsOfDirectory(at: bindingTools, includingPropertiesForKeys: nil)
            .filter { ["py", "lean"].contains($0.pathExtension) }
        let bindingSwift = root.appendingPathComponent("Sources/CompilerCore/Parser/GeneratedLeanBindings.swift")
        let buildScript = root.appendingPathComponent("Scripts/build_lean.sh")
        let sources = ["Bridge.c", "BridgeSupport.h", "lakefile.toml", "lake-manifest.json", "lean-toolchain"]
            .map { source.appendingPathComponent($0) }
        let enumSources = [
            "Sources/CompilerCore/Sema/Models/SemanticsModels.swift",
            "Sources/CompilerCore/AST/ASTModels.swift",
            "Sources/CompilerCore/Sema/TypeSystem/TypeModels.swift",
            "Sources/CompilerCore/Sema/NameMangler.swift",
            "Sources/CompilerCore/Sema/DataFlow/DeclarationPositionValidation.swift",
            "Sources/CompilerCore/Parser/LeanFeatures/LeanParser+Annotations.swift",
            "Sources/CompilerCore/Parser/LeanParser.swift",
            "Sources/CompilerCore/Driver/JVMProgram.swift",
            "Sources/CompilerCore/AST/ASTExprModels.swift",
        ].map { root.appendingPathComponent($0) }
        let runtimeLeanFiles = Self.resolveRuntimeLeanFiles(sourceDir: source)
        let bridgeFiles = FileManager.default.enumerator(at: bridges, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "c" } ?? []
        let outputDirectory = context.pluginWorkDirectoryURL
        let output = outputDirectory.appendingPathComponent("VerifiedLeanParser.swift")
        #if os(macOS)
        let libraries = ["liblean_parser.dylib"]
        #else
        let libraries = ["liblean_parser.so", "libleanshared.so"]
        #endif
        let identity = root.appendingPathComponent("Sources/CompilerCore/Parser/LeanParserBuildIdentity.swift")
        let artifacts = ((libraries + [".lean-parser-fingerprint", ".build-id"])
            .map { resources.appendingPathComponent($0) } + [identity])
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let generatedInputs = FileManager.default.fileExists(atPath: bindingSwift.path) ? [bindingSwift] : []
        let directoriesAndSources = [resources, runtimeDir, bridges, buildScript, bindingTools] + sources + generatedInputs
        let inputs = directoriesAndSources + enumSources + runtimeLeanFiles + bridgeFiles + artifacts + generators
        return [
            .buildCommand(
                displayName: "Verify bundled Lean parser",
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: [
                    "-c", """
                    set -eu
                    /bin/bash "$1" --verify
                    mkdir -p "$2"
                    : > "$3"
                    """,
                    "verify-lean-parser", buildScript.path, outputDirectory.path, output.path,
                ],
                inputFiles: inputs,
                outputFiles: [output]
            )
        ]
    }

    private static func resolveRuntimeLeanFiles(sourceDir: URL) -> [URL] {
        let lakefile = sourceDir.appendingPathComponent("lakefile.toml")
        let globs = parseTargetGlobs(lakefile: lakefile, targetName: "ParserRuntime")
        var visited = Set<String>()
        var stack: [String] = []
        for glob in globs {
            for rel in expandGlob(sourceDir: sourceDir, glob: glob) {
                if !isGeneratedRuntime(relPath: rel) && !visited.contains(rel) {
                    stack.append(rel)
                }
            }
        }
        let fm = FileManager.default
        while let rel = stack.popLast() {
            if visited.contains(rel) || isGeneratedRuntime(relPath: rel) {
                continue
            }
            let fileURL = sourceDir.appendingPathComponent(rel)
            guard fm.fileExists(atPath: fileURL.path) else { continue }
            visited.insert(rel)
            for mod in parseHeaderImports(fileURL: fileURL) {
                let impRel = mod.replacingOccurrences(of: ".", with: "/") + ".lean"
                if !visited.contains(impRel) && !isGeneratedRuntime(relPath: impRel) {
                    let impURL = sourceDir.appendingPathComponent(impRel)
                    if fm.fileExists(atPath: impURL.path) {
                        stack.append(impRel)
                    }
                }
            }
        }
        return visited.sorted().map { sourceDir.appendingPathComponent($0) }
    }

    private static func isGeneratedRuntime(relPath: String) -> Bool {
        if relPath == "ParserProofs/GeneratedEnumCodes.lean" { return true }
        guard relPath.hasPrefix("ParserProofs/Runtime/") else { return false }
        let name = (relPath as NSString).lastPathComponent
        return name == "TypedScalar.lean" || (name.hasPrefix("TypedDispatch") && name.hasSuffix(".lean"))
    }

    private static func parseTargetGlobs(lakefile: URL, targetName: String) -> [String] {
        guard let content = try? String(contentsOf: lakefile, encoding: .utf8) else {
            return ["ParserProofs.Runtime.+", "ParserProofs.MethodDescriptor"]
        }
        let lines = content.components(separatedBy: .newlines)
        var inLeanLib = false
        var currentName: String?
        var currentRoots: [String]?
        var currentGlobs: [String]?

        func extractArray(startIndex: Int, initialRHS: String) -> ([String], Int) {
            var buf = initialRHS
            var idx = startIndex
            while !buf.contains("]") && idx + 1 < lines.count {
                idx += 1
                buf += " " + lines[idx]
            }
            guard let open = buf.firstIndex(of: "["),
                  let close = buf[buf.index(after: open)...].firstIndex(of: "]")
            else {
                return ([], idx)
            }
            let inner = buf[buf.index(after: open)..<close]
            var items: [String] = []
            var cursor = inner.startIndex
            while let q1 = inner[cursor...].firstIndex(of: "\"") {
                let afterQ1 = inner.index(after: q1)
                guard let q2 = inner[afterQ1...].firstIndex(of: "\"") else { break }
                items.append(String(inner[afterQ1..<q2]))
                cursor = inner.index(after: q2)
            }
            return (items, idx)
        }

        func finishSection() -> [String]? {
            guard inLeanLib && currentName == targetName else { return nil }
            return currentGlobs ?? currentRoots ?? [targetName]
        }

        var idx = 0
        while idx < lines.count {
            let stripped = lines[idx].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if stripped.hasPrefix("[") {
                if let found = finishSection() {
                    return found
                }
                inLeanLib = (stripped == "[[lean_lib]]")
                currentName = nil
                currentRoots = nil
                currentGlobs = nil
                idx += 1
                continue
            }
            if inLeanLib, let eq = stripped.firstIndex(of: "=") {
                let key = stripped[..<eq].trimmingCharacters(in: .whitespaces)
                let rhs = stripped[stripped.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if key == "name", rhs.hasPrefix("\""), rhs.hasSuffix("\""), rhs.count >= 2 {
                    currentName = String(rhs.dropFirst().dropLast())
                } else if key == "roots" {
                    let (vals, nextIdx) = extractArray(startIndex: idx, initialRHS: rhs)
                    currentRoots = vals
                    idx = nextIdx
                } else if key == "globs" {
                    let (vals, nextIdx) = extractArray(startIndex: idx, initialRHS: rhs)
                    currentGlobs = vals
                    idx = nextIdx
                }
            }
            idx += 1
        }
        return finishSection() ?? ["ParserProofs.Runtime.+", "ParserProofs.MethodDescriptor"]
    }

    private static func expandGlob(sourceDir: URL, glob: String) -> [String] {
        let fm = FileManager.default
        var results: [String] = []
        let sourcePrefix = sourceDir.standardizedFileURL.path + "/"
        if glob.hasSuffix(".+") {
            let relPrefix = String(glob.dropLast(2)).replacingOccurrences(of: ".", with: "/")
            let rootFile = relPrefix + ".lean"
            if fm.fileExists(atPath: sourceDir.appendingPathComponent(rootFile).path) {
                results.append(rootFile)
            }
            let dirURL = sourceDir.appendingPathComponent(relPrefix)
            if let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) {
                for case let url as URL in enumerator where url.pathExtension == "lean" {
                    let full = url.standardizedFileURL.path
                    if full.hasPrefix(sourcePrefix) {
                        results.append(String(full.dropFirst(sourcePrefix.count)))
                    }
                }
            }
        } else if glob.hasSuffix(".*") {
            let relPrefix = String(glob.dropLast(2)).replacingOccurrences(of: ".", with: "/")
            let rootFile = relPrefix + ".lean"
            if fm.fileExists(atPath: sourceDir.appendingPathComponent(rootFile).path) {
                results.append(rootFile)
            }
            let dirURL = sourceDir.appendingPathComponent(relPrefix)
            if let entries = try? fm.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: nil) {
                for url in entries where url.pathExtension == "lean" {
                    let full = url.standardizedFileURL.path
                    if full.hasPrefix(sourcePrefix) {
                        results.append(String(full.dropFirst(sourcePrefix.count)))
                    }
                }
            }
        } else {
            let rel = glob.replacingOccurrences(of: ".", with: "/") + ".lean"
            if fm.fileExists(atPath: sourceDir.appendingPathComponent(rel).path) {
                results.append(rel)
            }
        }
        return results
    }

    private static func parseHeaderImports(fileURL: URL) -> [String] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let bytes = [UInt8](data)
        let n = bytes.count
        var i = 0
        var imports: [String] = []

        func skipWSAndComments(_ start: Int) -> Int {
            var pos = start
            while pos < n {
                let b = bytes[pos]
                if b == 32 || b == 9 || b == 13 || b == 10 {
                    pos += 1
                } else if b == 45 && pos + 1 < n && bytes[pos + 1] == 45 {
                    pos += 2
                    while pos < n && bytes[pos] != 10 { pos += 1 }
                } else if b == 47 && pos + 1 < n && bytes[pos + 1] == 45 {
                    var depth = 1
                    pos += 2
                    while pos < n && depth > 0 {
                        if bytes[pos] == 47 && pos + 1 < n && bytes[pos + 1] == 45 {
                            depth += 1
                            pos += 2
                        } else if bytes[pos] == 45 && pos + 1 < n && bytes[pos + 1] == 47 {
                            depth -= 1
                            pos += 2
                        } else {
                            pos += 1
                        }
                    }
                } else {
                    break
                }
            }
            return pos
        }

        func isIdentByte(_ b: UInt8) -> Bool {
            (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b == 46
        }

        func readToken(_ start: Int) -> (String, Int) {
            var end = start
            while end < n && isIdentByte(bytes[end]) { end += 1 }
            let token = String(decoding: bytes[start..<end], as: UTF8.self)
            return (token, end)
        }

        while true {
            i = skipWSAndComments(i)
            if i >= n { break }
            let (tok, nextI) = readToken(i)
            if tok == "prelude" {
                i = nextI
                continue
            }
            if tok == "import" {
                i = skipWSAndComments(nextI)
                let (mod, afterMod) = readToken(i)
                if mod.isEmpty { break }
                imports.append(mod)
                i = afterMod
                continue
            }
            break
        }
        return imports
    }
}
