#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionIteratorMatchesRuntimeABI() throws {
        let library = try ownStdlibLibrary()
        let officialRuntime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val progression: CharProgression = CharRange('a', 'c')
                val iterator: kotlin.collections.CharIterator = progression.iterator()
                println(iterator.nextChar())
                println(iterator.next())
                val read: () -> Char = iterator::next
                println(read())
                println(Letters().read())
            }

            class Letters : kotlin.collections.CharIterator() {
                override fun hasNext(): Boolean = true
                override fun nextChar(): Char = 'x'
                fun read(): Char = super.next()
            }
            """
            let app = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let bytecode = try javap(["-c", "-cp", app.0.path, "MainKt"])
            #expect(bytecode.stdout.components(separatedBy: "CharIterator.nextChar:()C").count >= 4)
            let official = try java(["-cp", app.0.path + ":" + officialRuntime, "MainKt"])
            #expect(official.stdout == "a\nb\nc\nx\n")
            #expect(official.stderr.isEmpty)
            let own = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(own.stdout == "a\nb\nc\nx\n")
            #expect(own.stderr.isEmpty)
        }
    }
}
#endif
