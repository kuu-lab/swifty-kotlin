#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func smartCastImplicitForeignReceiversUseTheImportedMemberOwner() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let dependency = try javaFixture(root)
            let source = """
            import dep.Counter
            fun Any.read(): Int = if (this is Counter) add(0) else -1
            fun Any.explicit(): Int = if (this is Counter) (this as Counter).add(0) else -1
            fun main() {
                println(Counter(19).read())
                println(Counter(19).explicit())
                println("other".read())
            }
            """
            let result = try compile(source, root: root, mode: .jvmClass, classpath: [dependency.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let run = try java(["-cp", artifact.path + ":" + dependency.path, "HelloKt"])
            #expect(run.stdout == "19\n19\n-1\n")
            #expect(run.stderr.isEmpty)
            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", dependency.path, "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + dependency.path, "HelloKt"])
            #expect(reference.stdout == run.stdout)
        }
    }
}
#endif
