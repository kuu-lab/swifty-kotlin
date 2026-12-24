#if canImport(Testing)
import Foundation
import Testing

@Suite
struct CodegenBackendFileForEachBlockTests {
    @Test func reusesByteArrayReportsValidByteCountAndPropagatesFailure() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-file-blocks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        var data = Data(repeating: 65, count: 512)
        data.append(Data(repeating: 90, count: 9))
        try data.write(to: file)
        let source = """
        import java.io.File

        fun main() {
            val file = File("\(file.path)")
            var first: ByteArray? = null
            file.forEachBlock(blockSize = 8, action = { bytes, size ->
                if (first == null) first = bytes
                println("${bytes.size}/$size/${bytes[0]}/${first === bytes}")
            })
            file.forEachBlock { bytes, size -> println("default ${bytes.size}/$size") }
            val absent: File? = null
            println(absent?.forEachBlock { _, _ -> println("unexpected") })
            try {
                file.forEachBlock { _, _ -> throw IllegalArgumentException("callback") }
            } catch (problem: IllegalArgumentException) { println(problem.message) }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "FileForEachBlock",
            expected: "512/512/65/true\n512/9/90/true\ndefault 4096/521\nnull\ncallback\n"
        )
    }
}
#endif
