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
                val progression: CharProgression = CharRange('a', 'd')
                val iterator: kotlin.collections.CharIterator = progression.iterator()
                println(iterator.nextChar())
                println(iterator.next())
                val read = iterator::next
                println(read())
                println(read.call())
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
            #expect(official.stdout == "a\nb\nc\nd\nx\n")
            #expect(official.stderr.isEmpty)
            let own = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(own.stdout == "a\nb\nc\nd\nx\n")
            #expect(own.stderr.isEmpty)

            let officialClasspathApp = try m22Build(
                root: root,
                sources: [("Main.kt", source)],
                name: "official-classpath-app.jar",
                classpath: officialRuntime.components(separatedBy: ":")
            )
            try #require(officialClasspathApp.1 == 0, "\(officialClasspathApp.2.map(\.message))")
            let officialClasspathRun = try java(["-cp", officialClasspathApp.0.path + ":" + officialRuntime, "MainKt"])
            #expect(officialClasspathRun.stdout == "a\nb\nc\nd\nx\n")
            #expect(officialClasspathRun.stderr.isEmpty)
        }
    }
}
#endif
