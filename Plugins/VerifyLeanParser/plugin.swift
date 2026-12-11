import Foundation
import PackagePlugin

@main
struct VerifyLeanParser: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let root = context.package.directoryURL
        let resources = root.appendingPathComponent("Sources/CompilerCore/LeanParserResources")
        let source = root.appendingPathComponent("Sources/LeanParser")
        let proofs = source.appendingPathComponent("ParserProofs")
        let bridges = source.appendingPathComponent("Bridge")
        let bindingTools = root.appendingPathComponent("Scripts/lean_bindings")
        let generators = try FileManager.default.contentsOfDirectory(at: bindingTools, includingPropertiesForKeys: nil)
            .filter { ["py", "lean"].contains($0.pathExtension) }
        let bindingSwift = root.appendingPathComponent("Sources/CompilerCore/Parser/GeneratedLeanBindings.swift")
        let buildScript = root.appendingPathComponent("Scripts/build_lean.sh")
        let sources = ["Bridge.c", "BridgeSupport.h", "lakefile.toml", "lake-manifest.json", "lean-toolchain"]
            .map { source.appendingPathComponent($0) }
        let proofTests = proofs.appendingPathComponent("Tests").standardizedFileURL
        let proofFiles = FileManager.default.enumerator(at: proofs, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { url in
                guard url.pathExtension == "lean" else { return false }
                let path = url.standardizedFileURL.path
                return path != proofTests.path && !path.hasPrefix(proofTests.path + "/")
            } ?? []
        let bridgeFiles = FileManager.default.enumerator(at: bridges, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "c" } ?? []
        let outputDirectory = context.pluginWorkDirectoryURL
        let output = outputDirectory.appendingPathComponent("VerifiedLeanParser.swift")
        #if os(macOS)
        let libraries = ["liblean_parser.dylib"]
        #else
        let libraries = ["liblean_parser.so", "libleanshared.so"]
        #endif
        let artifacts = (libraries + [".lean-parser-fingerprint", ".build-id"])
            .map { resources.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        // GeneratedLeanBindings.swift is produced by build_lean.sh and may not exist yet on a fresh checkout.
        let generatedInputs = FileManager.default.fileExists(atPath: bindingSwift.path) ? [bindingSwift] : []
        let directoriesAndSources = [resources, proofs, bridges, buildScript, bindingTools] + sources + generatedInputs
        let inputs = directoriesAndSources + proofFiles + bridgeFiles + artifacts + generators
        return [
            .buildCommand(
                displayName: "Verify bundled Lean parser",
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: [
                    "-c", """
                    set -eu
                    /bin/bash "$1" --verify
                    mkdir -p "$2"
                    if [ ! -f "$3" ]; then
                        : > "$3"
                    fi
                    """,
                    "verify-lean-parser", buildScript.path, outputDirectory.path, output.path,
                ],
                inputFiles: inputs,
                outputFiles: [output]
            )
        ]
    }
}
