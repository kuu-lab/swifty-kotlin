#if canImport(Testing)
import CompilerCore
@testable import KSwiftKCLI
import Testing

extension CLIParserTests {
    @Test(arguments: [
        "wasm32-wasi", "wasm-wasi", "wasm32-unknown-wasi",
        "wasm32-wasip1", "wasm32-unknown-wasip1",
    ])
    func targetTripleCanonicalizesWASIAliases(value: String) throws {
        let options = try CLIParser.parse(args: ["--target", value, "main.kt"])
        #expect(options.target == .wasmWASI)
    }

    @Test(arguments: ["wasm-js", "wasm32-js", "wasm32-unknown-js", "wasm32-web"])
    func targetTripleCanonicalizesJSAliases(value: String) throws {
        let options = try CLIParser.parse(args: ["--target", value, "main.kt"])
        #expect(options.target == .wasmJS)
    }

    @Test(arguments: [
        ("x86_64-apple-macosx", TargetTriple(arch: "x86_64", vendor: "apple", os: "macosx", osVersion: nil)),
        ("x86_64-unknown-linux-gnu-extra", TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux", osVersion: "gnu")),
        ("--", TargetTriple(arch: "", vendor: "", os: "", osVersion: nil)),
        ("-vendor---ignored", TargetTriple(arch: "", vendor: "vendor", os: "", osVersion: "")),
        ("wasm32-unknown-wasip1-v1", TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasip1", osVersion: "v1")),
        ("a-\u{0301}b-販売-os-🚀", TargetTriple(arch: "a-\u{0301}b", vendor: "販売", os: "os", osVersion: "🚀")),
    ])
    func targetTriplePreservesComponents(value: String, expected: TargetTriple) throws {
        let options = try CLIParser.parse(args: ["--target", value, "main.kt"])
        #expect(options.target == expected)
    }

    @Test(arguments: ["", "x86_64-linux", "wasm-wasip1", "WASM32-WASI", "arch-vendor-\u{0301}os"])
    func targetTripleRejectsUnsupportedShortSpellings(value: String) {
        #expect(throws: CLIParseError.invalidTargetTriple(value)) {
            try CLIParser.parse(args: ["--target", value, "main.kt"])
        }
    }
}
#endif
