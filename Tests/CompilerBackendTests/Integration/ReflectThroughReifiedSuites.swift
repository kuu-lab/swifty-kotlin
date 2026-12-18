@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct ReflectFindAnnotationImportTests {
    @Test(arguments: [true, false])
    func originalCases(useArtifact: Bool) throws {
        if useArtifact { _ = try testStdlibArtifactPath() }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        for (name, expected) in [
            ("annotation_reflection", "annotation count: 2\nfound MyAnnotation\nfound AnotherAnnotation\nunannotated count: 0\n"),
            ("metadata_api", "User\ntrue\n1\n1\ntrue\n"),
        ] {
            let source = try String(contentsOf: root.appendingPathComponent(
                "Tests/SharedFixtures/Kotlin/\(name).kt"
            ), encoding: .utf8)
            try assertKotlinOutput(source, moduleName: "FindAnnotation_\(name)", expected: expected,
                                  allowDefaultStdlibLibrary: useArtifact)
        }
    }

    @Test(arguments: [true, false])
    func aliasAndAnnotatedElement(useArtifact: Bool) throws {
        if useArtifact { _ = try testStdlibArtifactPath() }
        try assertKotlinOutput("""
        import kotlin.reflect.KAnnotatedElement
        import kotlin.reflect.KClass
        import kotlin.reflect.full.findAnnotation as lookup
        annotation class Tag(val value: String)
        annotation class Absent
        @Tag("native") class Host
        class Plain
        class Element(override val annotations: List<Annotation>) : KAnnotatedElement
        fun read(k: KClass<*>): Tag? = k.lookup<Tag>()
        fun inferred(k: KClass<*>): Tag? = k.lookup()
        fun main() {
            val present: Tag? = Host::class.lookup<Tag>()
            println(present != null)
            println(read(Host::class) != null)
            println(inferred(Host::class) != null)
            println(Host::class.lookup<Absent>() == null)
            println(Plain::class.lookup<Tag>() == null)
            val element: KAnnotatedElement = Element(listOf(Tag("source")))
            println(element.lookup<Tag>()?.value)
            println(element.lookup<Absent>() == null)
            val empty: KAnnotatedElement = Element(emptyList())
            println(empty.lookup<Tag>() == null)
            val native: KAnnotatedElement = Host::class
            println(native.annotations.size)
        }
        """, moduleName: "FindAnnotationAlias", expected: "true\ntrue\ntrue\ntrue\ntrue\nsource\ntrue\ntrue\n1\n",
            allowDefaultStdlibLibrary: useArtifact)
    }
}

@Suite(.serialized)
struct ReifiedMemberDefaultArtifactTests {
    private let expectedOutput = "[A, B]\n[X, Y, Z]\nString\nInt\n0\nIAE\n0\nIAE\n11\n13\nString:Int\nexplicit:Int:String\n"

    @Test(arguments: [false, true])
    func sourceAndStdlibArtifactPreserveMemberDefaults(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("reified_member_defaults.kt")
        try compileAndRunKotlin(
            source, expectedOutput: expectedOutput, moduleName: "ReifiedMemberDefaults",
            allowDefaultStdlibLibrary: !fromSource,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test
    func libraryProducerAndConsumerPreserveMemberDefaults() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let stdlib = try testStdlibArtifactPath()
        let source = try diffCaseSource("reified_member_defaults.kt")
        let declarations = try #require(source.range(of: "enum class Entry"))
        let producer = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("ReifiedClassEnum").path
        try String(source[..<declarations.lowerBound]).write(toFile: producer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ReifiedClassEnum", inputs: [producer], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let consumer = directory.appendingPathComponent("consumer.kt").path
        try ("import fixture.*\n" + source[declarations.lowerBound...])
            .write(toFile: consumer, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("consumer").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ReifiedMemberConsumer", inputs: [consumer], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }
}
