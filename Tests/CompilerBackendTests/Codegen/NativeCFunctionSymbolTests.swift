#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct NativeCFunctionSymbolTests {
    @Test
    func preservesLegacySymbolBytes() {
        let names = [
            "", "_", "A", "¿foo-bar", "1é", "٣\u{301}", "\u{301}a",
            "e\u{301}", "é", "名", "𐐀😀", "👩‍💻", "a\0b",
        ]
        let namespace = ["", "a-b", "a_b", "é", "e\u{301}", "名", "😀", "x\0y"]
        let encodedNamespace = namespace.map { component in
            "\(component.utf8.count)x" + component.utf8.map { String(format: "%02x", $0) }.joined()
        }.joined(separator: "_")

        for id: Int32 in [.min, -1, 0, 1, .max] {
            let suffix = id < 0 ? "s\(id.magnitude)" : "\(id)"
            for name in names {
                for facade in names {
                    let prefix = facade.isEmpty ? "" : legacySanitize(facade) + "_"
                    let expected = "kk_fn_\(prefix)\(legacySanitize(name))_\(suffix)__\(encodedNamespace)"
                    let declared = renderNativeCFunctionSymbolWithLean(
                        id: id, declaredName: name, jvmName: nil, facade: facade, namespace: namespace
                    )
                    #expect(declared.utf8.elementsEqual(expected.utf8))
                    if !name.isEmpty {
                        let overridden = renderNativeCFunctionSymbolWithLean(
                            id: id, declaredName: "original", jvmName: name, facade: facade, namespace: namespace
                        )
                        #expect(overridden.utf8.elementsEqual(expected.utf8))
                    }
                }
            }
        }
    }

    @Test
    func selectsFirstUsableFileFacadeArgument() throws {
        let file = ASTFile(
            fileID: FileID(rawValue: 0),
            packageFQName: [],
            imports: [],
            topLevelDecls: [],
            scriptBody: [],
            annotations: [
                .init(name: "JvmName", arguments: ["ignored"], useSiteTarget: nil),
                .init(name: "NotJvmName", arguments: ["ignored"], useSiteTarget: "file"),
                .init(name: "JvmName", useSiteTarget: "file"),
                .init(name: "JvmName", arguments: ["\"\""], useSiteTarget: "file"),
                .init(name: "kotlin.jvm.JvmName", arguments: ["\"\"名e\u{301}\"\"", "ignored"], useSiteTarget: "file"),
                .init(name: "JvmName", arguments: ["ignored"], useSiteTarget: "file"),
            ]
        )
        let facade = try #require(CodegenSymbolSupport.fileFacadeName(for: file))
        #expect(facade.utf8.elementsEqual("名e\u{301}".utf8))
        #expect(selectNativeJvmNameWithLean(arguments: ["", "\"\""]) == nil)
    }

    private static let annotatedSource = """
    @file:kotlin.jvm.JvmName("Facade名")
    package symbols

    @kotlin.jvm.JvmName("renamé")
    fun original() = 42
    """

    @Test
    func emitsTheAnnotatedNameInLLVMDefinitions() throws {
        try withTemporaryFile(contents: Self.annotatedSource) { path in
            let output = path + ".ll"
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = try runCodegenPipeline(
                inputPath: path, moduleName: "native-symbols", emit: .llvmIR,
                outputPath: output, includeStdlib: false
            )
            let irPath = try #require(context.generatedLLVMIRPath)
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            let start = #"@"kk_fn_Facade\E5\90\8D_renam\C3\A9_"#
            let end = "__14x6e61746976652d73796d626f6c73_7x73796d626f6c73_8x6f726967696e616c\""
            #expect(ir.split(separator: "\n").contains { line in
                line.hasPrefix("define ") && line.contains(start) && line.contains(end)
            })
        }
    }

    @Test
    func linksAnAnnotatedFunctionImportedFromKlib() throws {
        let consumer = """
        package consumer
        import symbols.original

        fun main() {
            val actual = original()
            if (actual != 42) {
                val zero = actual - actual
                1 / zero
            }
        }
        """
        try withTemporaryFiles(contents: [Self.annotatedSource, consumer]) { paths in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }

            let library = directory.appendingPathComponent("annotated").path
            let executable = directory.appendingPathComponent("consumer").path
            let driver = makeTestDriver()
            let libraryOptions = CompilerOptions(
                moduleName: "native-symbols", inputs: [paths[0]], outputPath: library,
                emit: .library, target: .hostDefault(), includeStdlib: false
            )
            try assertCompilationSucceeded(driver.runForTesting(options: libraryOptions), context: "Library emission")

            let consumerOptions = CompilerOptions(
                moduleName: "consumer", inputs: [paths[1]], outputPath: executable,
                emit: .executable, searchPaths: [library + ".kklib"], target: .hostDefault(), includeStdlib: false
            )
            try assertCompilationSucceeded(driver.runForTesting(options: consumerOptions), context: "Cross-module native link")
            let result = try CommandRunner.run(executable: executable, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
        }
    }

    private func legacySanitize(_ text: String) -> String {
        if text.isEmpty { return "_" }
        var result = ""
        for (index, scalar) in text.unicodeScalars.enumerated() {
            let isAlphanumeric = CharacterSet.alphanumerics.contains(scalar)
            if scalar == "_" || (index == 0 ? CharacterSet.letters.contains(scalar) : isAlphanumeric) {
                result.append(Character(scalar))
            } else {
                result.append("_")
                if index == 0 && isAlphanumeric {
                    result.append(Character(scalar))
                }
            }
        }
        return result
    }
}
#endif
