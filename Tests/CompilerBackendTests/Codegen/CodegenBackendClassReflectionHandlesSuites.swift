#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendJvmJavaClassTests {

    @Test
    func testJavaClassInvocationOnAnyReturnsNonNull() throws {
        let source = """
        fun main() {
            val n = 42
            val c = n.javaClass()
            println(c != null)
        }
        """
        try assertKotlinOutput(source, moduleName: "JvmJavaClassTest", expected: "true\n")
    }


    @Test
    func testLambdaJavaClassEnclosingMetadataMatchesFileFacade() throws {
        let source = """
        val l: Any = {}

        fun box(): String {
            val enclosingClass = l.javaClass.getEnclosingClass()!!.getName()
            if (enclosingClass != "LambdaInPackageKt") return "enclosing class: $enclosingClass"

            val enclosingConstructor = l.javaClass.getEnclosingConstructor()
            if (enclosingConstructor != null) return "enclosing constructor found: $enclosingConstructor"

            val enclosingMethod = l.javaClass.getEnclosingMethod()
            if (enclosingMethod != null) return "enclosing method found: $enclosingMethod"

            val declaringClass = l.javaClass.getDeclaringClass()
            if (declaringClass != null) return "anonymous function has a declaring class: $declaringClass"

            return "OK"
        }

        fun main() { println(box()) }
        """
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("lambdaInPackage.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("lambda-in-package").path
        let context = try runCodegenPipeline(
            inputPath: input.path,
            moduleName: "LambdaInPackageTest",
            outputPath: output
        )
        try LinkPhase().run(context)
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.stdout == "OK\n")
    }

}

private func runKClassReflectionHandlesPipeline(
    inputPath: String,
    moduleName: String,
    outputPath: String
) throws -> CompilationContext {
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputPath,
        emit: .executable,
        target: defaultTargetTriple()
    )
    let ctx = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
    try runToKIR(ctx)
    try LoweringPhase().run(ctx)
    try CodegenPhase().run(ctx)
    return ctx
}

@Suite
struct CodegenBackendKClassReflectionHandlesTests {
    @Test
    func kClassReflectionHandlesSupportNominalChecksAndCallableName() throws {
        let source = """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        import kotlin.reflect.KProperty
        import kotlin.reflect.full.*

        class ReflectionSample(val value: Int) {
            fun increment(): Int = value + 1
        }

        fun main() {
            val klass = ReflectionSample::class
            val member = klass.members.firstOrNull()
            println(member is KCallable<*>)
            println(!(member as? KCallable<*>)?.name.isNullOrEmpty())

            val constructor = klass.constructors.firstOrNull()
            println(constructor is KCallable<*>)
            println(!(constructor as? KCallable<*>)?.name.isNullOrEmpty())

            val primary = klass.primaryConstructor
            println(primary is KFunction<*>)
            println(!(primary as? KCallable<*>)?.name.isNullOrEmpty())

            val property = klass.memberProperties.firstOrNull()
            println(property is KProperty<*>)
            println(!(property as? KCallable<*>)?.name.isNullOrEmpty())

            println(klass.memberProperties.isNotEmpty())
            println(klass.declaredMemberProperties.isNotEmpty())

            val function = klass.functions.firstOrNull()
            println(function is KFunction<*>)
            println(!(function as? KCallable<*>)?.name.isNullOrEmpty())
            println(klass.memberFunctions.isNotEmpty())
            println(klass.declaredMemberFunctions.isNotEmpty())
            println(klass.nestedClasses.isEmpty())
            println(klass.supertypes.isNotEmpty())
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = try runKClassReflectionHandlesPipeline(
                inputPath: path,
                moduleName: "KClassReflectionHandles",
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let normalizedStdout = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(
                normalizedStdout == """
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                true
                """ + "\n"
            )
        }
    }
}
#endif
