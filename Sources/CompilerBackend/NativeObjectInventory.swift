import CompilerCore
import Foundation

struct NativeObjectInventory {
    enum Unverified: Error, Equatable {
        case noSingleProvider
        case noReceipt
        case inspectionFailed
        case unsupportedTarget
        case toolUnavailable
        case unsupportedObject
        case invalidOutput
        case inconsistentReceipt
        case unsupportedSymbol
        case exceededLimit
    }

    enum Linkage: Equatable {
        case strong, weak, common, local, required, optional
    }

    struct Symbol: Equatable {
        let name: String
        let linkage: Linkage
    }

    enum Format: String {
        case darwin, posix

        init(target: TargetTriple) throws {
            if target.vendor == "apple", target.os == "macosx" {
                self = .darwin
            } else if target.os.hasPrefix("linux") {
                self = .posix
            } else {
                throw Unverified.unsupportedTarget
            }
        }

        func checkObject(_ path: String, arch: String) throws {
            let url = URL(fileURLWithPath: path)
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw Unverified.unsupportedObject
            }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            let header = try file.read(upToCount: 20) ?? Data()
            guard header.count == 20 else { throw Unverified.unsupportedObject }
            let arm = arch == "arm64" || arch == "aarch64"
            guard arm || arch == "x86_64" else { throw Unverified.unsupportedTarget }
            switch self {
            case .darwin:
                guard header.starts(with: [0xcf, 0xfa, 0xed, 0xfe, arm ? 12 : 7, 0, 0, 1]),
                      header[12 ..< 16].elementsEqual([1, 0, 0, 0])
                else { throw Unverified.unsupportedObject }
            case .posix:
                guard header.starts(with: [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]),
                      header[16 ..< 20].elementsEqual([1, 0, arm ? 183 : 62, 0])
                else { throw Unverified.unsupportedObject }
            }
        }
    }

    let records: [String: [Symbol]]

    static func inspect(_ paths: [String], target: TargetTriple, bindings: LLVMCAPIBindings) throws -> Self {
        let format = try Format(target: target)
        let batches = try batches(paths)
        guard let tool = matchingTool(for: bindings) else { throw Unverified.toolUnavailable }
        var records: [String: [Symbol]] = [:]
        let deadline = ProcessInfo.processInfo.systemUptime + 15
        var budget = 32 * 1024 * 1024
        for batch in batches {
            for path in batch { try format.checkObject(path, arch: target.arch) }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0, budget > 0 else { throw Unverified.exceededLimit }
            let result = try CommandRunner.run(
                executable: tool,
                arguments: ["--no-demangle", "--print-file-name", "--no-sort", "--format=\(format.rawValue)"] + batch,
                environmentOverrides: ["LC_ALL": "C"],
                timeout: min(5, remaining), maximumOutputBytesPerStream: min(8 * 1024 * 1024, budget)
            )
            guard result.exitCode == 0, result.stderr.isEmpty, let bytes = result.stdoutBytes,
                  let output = String(data: bytes, encoding: .utf8)
            else { throw Unverified.invalidOutput }
            budget -= bytes.count
            let parsed = try parse(output, paths: batch, format: format)
            for (path, symbols) in parsed { records[path] = symbols }
        }
        return Self(records: records)
    }

    static func matchingTool(for bindings: LLVMCAPIBindings) -> String? {
        guard let version = bindings.llvmVersion, let tool = selectedTool(library: bindings.libraryPath),
              let banner = try? CommandRunner.run(
                  executable: tool, arguments: ["--version"], timeout: 2, maximumOutputBytesPerStream: 16384
              ),
              banner.exitCode == 0, banner.stderr.isEmpty, matchesVersion(banner.stdout, expected: version)
        else { return nil }
        return tool
    }

    static func matchesVersion(_ banner: String, expected: String) -> Bool {
        let versions = banner.split(separator: "\n").compactMap { line -> Substring? in
            let parts = line.split(separator: " ").suffix(3)
            guard parts.prefix(2).elementsEqual(["LLVM", "version"]) else { return nil }
            return parts.last
        }
        return versions == [Substring(expected)]
    }

    static func selectedTool(library: String) -> String? {
        guard let path = TrustedFileSystem.trustedLoadableFile(library), path == library else { return nil }
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        guard ["lib", "lib64"].contains(directory.lastPathComponent) else { return nil }
        let bin = directory.deletingLastPathComponent().appendingPathComponent("bin")
        guard let tool = CommandRunner.trustedExecutablePath(bin.appendingPathComponent("llvm-nm").path),
              URL(fileURLWithPath: tool).deletingLastPathComponent().path == bin.path
        else { return nil }
        return tool
    }

    static func batches(_ paths: [String]) throws -> [[String]] {
        guard !paths.isEmpty, paths.count <= 1024 else { throw Unverified.exceededLimit }
        guard Set(paths).count == paths.count else { throw Unverified.unsupportedObject }
        var batches: [[String]] = []
        var batch: [String] = []
        var size = 0
        for path in paths {
            let bytes = path.utf8.count + 1
            guard path.hasPrefix("/"), !path.utf8.contains(where: { $0 < 32 }), bytes <= 16384 else {
                throw Unverified.unsupportedObject
            }
            if batch.count == 64 || size + bytes > 16384 || batch.contains(where: {
                path.hasPrefix($0 + ": ") || $0.hasPrefix(path + ": ")
            }) {
                batches.append(batch)
                batch = []
                size = 0
            }
            size += bytes
            batch.append(path)
        }
        batches.append(batch)
        guard batches.count <= 32 else { throw Unverified.exceededLimit }
        return batches
    }

    static func parse(_ output: String, paths: [String], format: Format) throws -> [String: [Symbol]] {
        guard output.hasSuffix("\n"), !output.utf8.contains(0) else { throw Unverified.invalidOutput }
        var records: [String: [Symbol]] = [:]
        let prefixes = paths.map { $0 + ": " }
        var previous = 0
        let lines = output.dropLast().split(separator: "\n", maxSplits: 200000, omittingEmptySubsequences: false)
        guard lines.count <= 200000 else { throw Unverified.exceededLimit }
        for line in lines {
            guard line.utf8.count <= 65536, !paths.isEmpty else { throw Unverified.invalidOutput }
            if !line.utf8.starts(with: prefixes[previous].utf8) {
                guard let index = prefixes.firstIndex(where: { line.utf8.starts(with: $0.utf8) }) else {
                    throw Unverified.invalidOutput
                }
                previous = index
            }
            let content = line.dropFirst(prefixes[previous].count)
            let symbol = try format == .darwin ? parseDarwin(content) : parseELF(content)
            records[paths[previous], default: []].append(symbol)
        }
        guard records.count == paths.count else { throw Unverified.invalidOutput }
        return records
    }

    private static func parseELF(_ row: Substring) throws -> Symbol {
        let parts = row.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ !$0.isEmpty }),
              UInt64(parts[2], radix: 16) != nil, UInt64(parts[3], radix: 16) != nil else {
            throw Unverified.invalidOutput
        }
        let linkage: Linkage
        switch parts[1] {
        case "T", "B", "D", "R", "S", "G", "A": linkage = .strong
        case "t", "b", "d", "r", "s", "g", "a": linkage = .local
        case "V", "W": linkage = .weak
        case "C": linkage = .common
        case "U": linkage = .required
        case "v", "w": linkage = .optional
        default: throw Unverified.unsupportedSymbol
        }
        return Symbol(name: String(parts[0]), linkage: linkage)
    }

    private static func parseDarwin(_ row: Substring) throws -> Symbol {
        var parts = row.split(separator: " ")[...]
        let hasAddress = parts.first?.allSatisfy(\.isHexDigit) == true
        if hasAddress {
            guard parts.first?.count == 16 else { throw Unverified.invalidOutput }
            parts = parts.dropFirst()
        }
        guard let section = parts.popFirst(),
              hasAddress == (section != "(undefined)" && section != "(indirect)")
        else { throw Unverified.invalidOutput }
        switch section {
        case "(common)":
            if parts.first == "(alignment" {
                parts = parts.dropFirst()
                guard let alignment = parts.popFirst(), alignment.hasPrefix("2^"), alignment.hasSuffix(")"),
                      UInt8(alignment.dropFirst(2).dropLast()) != nil
                else { throw Unverified.invalidOutput }
            }
        case "(absolute)", "(undefined)", "(indirect)": break
        default:
            guard section.hasPrefix("("), section.contains(","), section.hasSuffix(")") else {
                throw Unverified.unsupportedSymbol
            }
        }
        let weak = parts.first == "weak"
        if weak { parts = parts.dropFirst() }
        if parts.first == "private" { parts = parts.dropFirst() }
        guard let visibility = parts.popFirst(), let name = parts.popFirst() else { throw Unverified.invalidOutput }
        guard visibility == "external" || visibility == "non-external" else {
            throw Unverified.unsupportedSymbol
        }
        if section == "(indirect)" {
            guard parts.count == 2, parts.first == "(for", parts.last?.hasSuffix(")") == true else {
                throw Unverified.invalidOutput
            }
        } else if !parts.isEmpty {
            throw Unverified.invalidOutput
        }
        let linkage: Linkage
        if visibility == "non-external" {
            guard !weak, hasAddress, section != "(common)" else { throw Unverified.unsupportedSymbol }
            linkage = .local
        } else if section == "(common)" {
            guard !weak else { throw Unverified.unsupportedSymbol }
            linkage = .common
        } else if section == "(undefined)" {
            linkage = weak ? .optional : .required
        } else {
            linkage = weak ? .weak : .strong
        }
        return Symbol(name: String(name), linkage: linkage)
    }
}
