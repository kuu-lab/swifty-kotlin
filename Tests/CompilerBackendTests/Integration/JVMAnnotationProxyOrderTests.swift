@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct JVMAnnotationProxyOrderTests {
    @Test
    func leanOrdersCollisionsAndSurrogatePairsAcrossResize() {
        let names: [String?] = ["BB", nil, "p", "😀", "a", "Aa", "b", "c", nil, "f", "g", "j", "k", "l"]
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: names)
            == [0, 2, 5, 4, 6, 7, 9, 10, 3, 11, 12, 13, 1, 8])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: names + ["m"])
            == [0, 5, 4, 6, 7, 9, 10, 11, 12, 13, 14, 2, 3, 1, 8])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: [nil, nil]) == [0, 1])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: [nil, ""]) == [1, 0])
        #expect(LeanParser.jvmAnnotationProxyMemberOrder(defaultedNames: []) == [])
    }

    @Test
    func annotationToStringKeepsDistinctUTF16MemberNames() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let decomposed = "e\u{301}"
        let composed = "\u{e9}"
        let source = """
        annotation class Ordered(
            val p: Int = 1,
            val first: Int,
            val a: Int = 2,
            val b: Int = 3,
            val c: Int = 4,
            val `\(decomposed)`: Int = 5,
            val f: Int = 6,
            val last: Int,
            val g: Int = 7,
            val h: Int = 8,
            val j: Int = 9,
            val k: Int = 10,
            val l: Int = 11,
            val m: Int = 12,
            val `\(composed)`: Int = 13,
        )

        @Ordered(first = 14, last = 15)
        class Carrier

        fun main() {
            printResult(annotationsOf(Carrier::class)[0].toString())
            printResult(Ordered(first = 14, last = 15).toString())
        }
        """
        let expected = """
        @Ordered(a=2, b=3, c=4, f=6, g=7, h=8, \(composed)=13, j=9, k=10, l=11, m=12, p=1, \(decomposed)=5, first=14, last=15)
        @Ordered(p=1, first=14, a=2, b=3, c=4, \(decomposed)=5, f=6, last=15, g=7, h=8, j=9, k=10, l=11, m=12, \(composed)=13)

        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let sourceManager = SourceManager()
            _ = sourceManager.addFile(path: "__bundled_annotation_order.kt", contents: Data("""
            package kotlin
            @KsSymbolName("__kk_kclass_get_annotations_typed")
            external fun annotationsOf(value: Any): List<Any>
            @KsSymbolName("__kk_println_raw")
            external fun printResult(value: String)
            """.utf8), origin: .bundledStdlib)
            let context = CompilationContext(options: CompilerOptions(
                moduleName: "JVMAnnotationProxyOrder", inputs: [input], outputPath: output,
                emit: .executable, target: .hostDefault(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            ), sourceManager: sourceManager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            try runToLowering(context)
            try assertNoDiagnosticErrors(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout.utf8.elementsEqual(expected.utf8), "Unexpected stdout: \(result.stdout)")
        }
    }
}
