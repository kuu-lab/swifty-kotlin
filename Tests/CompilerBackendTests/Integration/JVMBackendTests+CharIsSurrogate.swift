#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4666CharIsSurrogateCompiles(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println('\\uD7FF'.isSurrogate())
                println('\\uD800'.isSurrogate())
                println('\\uDFFF'.isSurrogate())
                println('\\uE000'.isSurrogate())
                println('A'.isSurrogate())
            }
            """
            let compilation = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: [library.path]
            )
            try #require(compilation.1 == 0, "\(compilation.2.map(\.message))")
        }
    }
}
#endif
