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
            }
            """
            let app = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let bytecode = try javap(["-c", "-cp", app.0.path, "MainKt"])
            #expect(bytecode.stdout.components(separatedBy: "CharIterator.nextChar:()C").count >= 3)
            let official = try java(["-cp", app.0.path + ":" + officialRuntime, "MainKt"])
            #expect(official.stdout == "a\nb\n")
            #expect(official.stderr.isEmpty)
            let own = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(own.stdout == "a\nb\n")
            #expect(own.stderr.isEmpty)

            let subclassSource = """
            class Letters : kotlin.collections.CharIterator() {
                override fun hasNext(): Boolean = true
                override fun nextChar(): Char = 'x'
            }
            fun main() { println(Letters().next()) }
            """
            let subclassApp = try m22Build(
                root: root,
                sources: [("Subclass.kt", subclassSource)],
                name: "subclass.jar",
                classpath: officialRuntime.components(separatedBy: ":")
            )
            try #require(subclassApp.1 == 0, "\(subclassApp.2.map(\.message))")
            let officialSubclass = try java(["-cp", subclassApp.0.path + ":" + officialRuntime, "SubclassKt"])
            #expect(officialSubclass.stdout == "x\n")
            #expect(officialSubclass.stderr.isEmpty)
            let ownSubclass = try java(["-cp", subclassApp.0.path + ":" + library.path, "SubclassKt"])
            #expect(ownSubclass.stdout == "x\n")
            #expect(ownSubclass.stderr.isEmpty)
        }
    }
}
#endif
