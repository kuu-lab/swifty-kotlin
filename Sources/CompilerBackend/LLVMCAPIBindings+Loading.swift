import Foundation
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

import CompilerCore

extension LLVMCAPIBindings {
    static func loadUsable(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        diagnose: (String) -> Void = writeStandardError
    ) -> LLVMCAPIBindings? {
        if case .rejected(let diagnostic) = libraryOverride(environment: environment) {
            diagnose(diagnostic)
        }
        return firstUsable(
            candidates: candidateLibraryPaths(environment: environment),
            bind: { load(candidates: [$0]) },
            isUsable: { $0.smokeTestContextLifecycle() },
            prepare: { $0.prepareTargetRegistry() },
            diagnose: diagnose
        )
    }

    static func firstUsable<Bindings>(
        candidates: [String],
        bind: (String) -> Bindings?,
        isUsable: (Bindings) -> Bool,
        prepare: (Bindings) -> Void = { _ in },
        diagnose: (String) -> Void
    ) -> Bindings? {
        for candidate in candidates {
            guard let bindings = bind(candidate) else {
                continue
            }
            if isUsable(bindings) {
                prepare(bindings)
                return bindings
            }
            diagnose(smokeTestFailedDiagnostic(libraryPath: candidate))
        }
        return nil
    }

    static func smokeTestFailedDiagnostic(libraryPath: String) -> String {
        "kswiftc: skipping LLVM library candidate \(libraryPath): LLVMContextCreate returned null\n"
    }

    static func writeStandardError(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }

    enum LibraryOverride: Equatable {
        case unset
        case accepted(path: String)
        case rejected(diagnostic: String)
    }

    static func libraryOverride(environment: [String: String]) -> LibraryOverride {
        guard let override = environment["KSWIFTK_LLVM_DYLIB"], !override.isEmpty else {
            return .unset
        }
        guard override.hasPrefix("/") else {
            return .rejected(diagnostic: overrideRejectedDiagnostic(override, reason: "path is not absolute"))
        }
        let resolved = URL(fileURLWithPath: override).standardized.path
        guard FileManager.default.fileExists(atPath: resolved) else {
            return .rejected(diagnostic: overrideRejectedDiagnostic(resolved, reason: "file does not exist"))
        }
        return .accepted(path: resolved)
    }

    private static func overrideRejectedDiagnostic(_ path: String, reason: String) -> String {
        "kswiftc: skipping LLVM library candidate \(path) from KSWIFTK_LLVM_DYLIB: \(reason)\n"
    }

    /// Every entry is a canonical absolute path inside a well-known install
    /// location; generic library-search variables (`LIBRARY_PATH`,
    /// `LD_LIBRARY_PATH`, `DYLD_LIBRARY_PATH`) are
    /// deliberately ignored because relative or group/other-writable entries
    /// in them would let another local user substitute a malicious library.
    /// The only environment-driven override is `KSWIFTK_LLVM_DYLIB`, which
    /// must name an absolute path and is still verified before `dlopen`.
    static func candidateLibraryPaths(environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        var candidates: [String] = []
        if case .accepted(let path) = libraryOverride(environment: environment) {
            candidates.append(path)
        }
        let commonLibraryNames = [
            "libLLVM.dylib",
            "libLLVM.so",
            "libLLVM-19.so",
            "libLLVM-18.so",
            "libLLVM-17.so",
            "libLLVM-16.so",
            "libLLVM-15.so",
            "libLLVM-14.so",
        ]
        for directory in candidateLibraryDirectories() {
            candidates.append(contentsOf: discoveredLibraryPaths(in: directory))
            candidates.append(contentsOf: commonLibraryNames.map {
                URL(fileURLWithPath: directory).appendingPathComponent($0).standardized.path
            })
        }
        candidates.append(contentsOf: [
            "/opt/homebrew/opt/llvm/lib/libLLVM.dylib",
            "/usr/local/opt/llvm/lib/libLLVM.dylib",
            "/Library/Developer/CommandLineTools/usr/lib/libLLVM.dylib",
            "/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk/usr/lib/libLLVM.dylib",
            "/usr/lib/llvm-19/lib/libLLVM.so",
            "/usr/lib/llvm-18/lib/libLLVM.so",
            "/usr/lib/llvm-17/lib/libLLVM.so",
            "/usr/lib/llvm-16/lib/libLLVM.so",
            "/usr/lib/x86_64-linux-gnu/libLLVM-15.so",
            "/usr/lib/x86_64-linux-gnu/libLLVM.so",
            "/usr/lib/aarch64-linux-gnu/libLLVM.so",
        ])
        return deduplicated(candidates)
    }

    private static func candidateLibraryDirectories() -> [String] {
        deduplicated([
            "/opt/homebrew/opt/llvm/lib",
            "/usr/local/opt/llvm/lib",
            "/usr/lib",
            "/usr/local/lib",
            "/usr/lib/x86_64-linux-gnu",
            "/usr/lib/aarch64-linux-gnu",
            "/usr/lib/llvm-19/lib",
            "/usr/lib/llvm-18/lib",
            "/usr/lib/llvm-17/lib",
            "/usr/lib/llvm-16/lib",
            "/usr/lib/llvm-15/lib",
            "/usr/lib/llvm-14/lib",
        ].map { URL(fileURLWithPath: $0).standardized.path })
    }

    private static func discoveredLibraryPaths(in directory: String) -> [String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
            return []
        }
        return entries
            .filter { entry in
                if !entry.hasPrefix("libLLVM") {
                    return false
                }
                return entry.hasSuffix(".dylib")
                    || entry.contains(".so")
            }
            .sorted()
            .map { URL(fileURLWithPath: directory).appendingPathComponent($0).standardized.path }
    }

    static func load(environment: [String: String] = ProcessInfo.processInfo.environment) -> LLVMCAPIBindings? {
        loadUsable(environment: environment)
    }

    private static func load(candidates: [String]) -> LLVMCAPIBindings? {
        for candidate in candidates {
            let libraryPath: String
            switch TrustedFileSystem.inspectLoadableFile(candidate) {
            case .trusted(let resolvedPath):
                libraryPath = resolvedPath
            case .rejected(let component, let reason):
                if reason != .missing {
                    FileHandle.standardError.write(Data(
                        "kswiftc: skipping LLVM library candidate \(candidate): \(component) \(reason.diagnosticDetail)\n".utf8
                    ))
                }
                continue
            }
            _ = CompilerImageIdentity.imagesBeforeLLVM
            guard let handle = dlopen(libraryPath, RTLD_NOW | RTLD_LOCAL) else {
                let message = dlerror().map { String(cString: $0) } ?? "unknown dlopen error"
                FileHandle.standardError.write(Data(
                    "kswiftc: could not load LLVM library at \(libraryPath): \(message)\n".utf8
                ))
                continue
            }

            switch makeBindings(handle: handle, libraryPath: libraryPath, lookup: { dlsym(handle, $0) }) {
            case .success(let bindings):
                return bindings
            case .failure(let missing):
                FileHandle.standardError.write(Data(
                    missingRequiredSymbolsDiagnostic(libraryPath: libraryPath, missing: missing.names).utf8
                ))
                dlclose(handle)
                continue
            }
        }
        return nil
    }

    struct MissingRequiredSymbols: Error, Equatable {
        let names: [String]
    }

    static func missingRequiredSymbolsDiagnostic(libraryPath: String, missing: [String]) -> String {
        "kswiftc: skipping LLVM library candidate \(libraryPath): missing required symbols: \(missing.joined(separator: ", "))\n"
    }

    final class SymbolResolver {
        private let lookup: (String) -> UnsafeMutableRawPointer?
        private(set) var missingRequired: [String] = []

        init(lookup: @escaping (String) -> UnsafeMutableRawPointer?) {
            self.lookup = lookup
        }

        func required<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = optional(name, as: type) else {
                missingRequired.append(name)
                return nil
            }
            return symbol
        }

        func optional<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = lookup(name) else {
                return nil
            }
            return unsafeBitCast(symbol, to: type)
        }
    }

    static func makeBindings(
        handle: UnsafeMutableRawPointer,
        libraryPath: String,
        lookup: @escaping (String) -> UnsafeMutableRawPointer?
    ) -> Result<LLVMCAPIBindings, MissingRequiredSymbols> {
        do {
            return .success(try LLVMCAPIBindings(
                handle: handle, libraryPath: libraryPath, symbols: SymbolResolver(lookup: lookup)
            ))
        } catch {
            return .failure(error)
        }
    }

    static func deduplicated(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for value in values where seen.insert(value).inserted {
            ordered.append(value)
        }
        return ordered
    }
}
