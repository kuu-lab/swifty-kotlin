#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func metadataStringIndicesRetainExactUTF16AndFirstInsertionOrder(nominal: Bool) throws {
        let spellings = ["\u{00E9}", "e\u{0301}", "\u{212B}", "\u{00C5}", "A\u{030A}"]
        let literals = spellings + ["\u{0000}", "\u{1F600}", "", spellings[0], spellings[1]]
        let marker = JVMAnnotation(
            descriptor: "Lfixture/Marker;",
            values: [("value", .array(literals.map { .constant(.string($0)) }))]
        )
        // Exercise repeated exact names before and after the table grows.
        let names = [spellings[0], spellings[1]] + (0..<96).map { "Alias\($0)" } + Array(spellings.dropFirst(2))
        var aliases = names.map { JVMTypeAlias(
            name: $0, modifiers: [], typeParameters: [],
            underlyingType: .named("kotlin/Int", [], nullable: false)
        ) }
        aliases[0].annotations = [marker]
        aliases[aliases.count - 1].annotations = [marker]
        var program = JVMProgram(internalClassName: "fixture/AliasesKt",
            sourceFileName: "Aliases.kt", functions: [], hasMain: false, moduleName: "Audit")
        let owner = "fixture/Owner"
        if nominal {
            var declaration = JVMClass(name: owner, superclass: "java/lang/Object",
                interfaces: [], access: 0x31, functions: [], properties: [])
            declaration.typeAliases = aliases
            program.classes = [declaration]
        } else {
            program.typeAliases = aliases
        }
        let classIndex = JVMClassFile.ClassIndex(program)
        let bytecode = try nominal
            ? JVMClassFile.emit(program.classes[0], program: program, classIndex: classIndex)
            : JVMClassFile.emit(program, classIndex: classIndex)
        var reader = JVMClassReader(bytes: Array(bytecode))
        let info = try reader.read()
        let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        func strings(_ element: String) throws -> [String] {
            let value = try #require(annotation.values.first { $0.0 == element }?.1)
            guard case let .array(entries) = value else { throw JVMClassfileFormatError() }
            return try entries.map { entry in
                guard case let .constant(.string(string)) = entry else { throw JVMClassfileFormatError() }
                return string
            }
        }
        let d2 = try strings("d2")
        let d1 = try strings("d1")
        let data = try #require(try LeanParser.decodeKotlinMetadata(d1, limit: d1.reduce(0) { $0 + $1.utf16.count }))
        var cursor = ProtoCursor(data[...])
        let size = try Int(cursor.readVarint())
        _ = try cursor.readBytes(size)
        let records = try ProtoFields(data[cursor.position...]).messages(nominal ? 11 : 5)
        // First alias inserts its name, type, marker, argument name, and literal
        // spellings; subsequent aliases reuse already-present literal spellings.
        let expected = (nominal ? [owner] : []) + [names[0], "kotlin/Int", "fixture/Marker", "value"]
            + Array(literals[1...7]) + Array(names[2..<98])
            + (nominal ? ["kotlin/Any"] : []) + ["Audit"]
        #expect(d2.map { Array($0.utf16) } == expected.map { Array($0.utf16) })
        #expect(records.count == names.count)
        for (record, name) in zip(records, names) {
            let index = try #require(record.int32(2).map(Int.init))
            #expect(index == expected.firstIndex { $0.utf16.elementsEqual(name.utf16) })
            #expect(try record.message(4)?.int32(6) == Int32(nominal ? 2 : 1))
        }
        for record in [try #require(records.first), try #require(records.last)] {
            let marker = try #require(try record.message(8))
            let argument = try #require(try marker.message(2))
            let array = try #require(try argument.message(2))
            let indices = try array.messages(9).map { try #require($0.int32(5).map(Int.init)) }
            #expect(indices.map { Array(d2[$0].utf16) } == literals.map { Array($0.utf16) })
            #expect(indices[0] == indices[8])
            #expect(indices[1] == indices[9])
            #expect(indices[0] != indices[1])
        }
    }

    func kotlinMetadataJar() throws -> String {
        let compiler = URL(fileURLWithPath: CommandRunner.resolveExecutable("kotlinc", fallback: "/usr/bin/kotlinc")).resolvingSymlinksInPath()
        let home = compiler.deletingLastPathComponent().deletingLastPathComponent()
        let library = [home.appendingPathComponent("lib"), home.appendingPathComponent("libexec/lib")]
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("kotlin-metadata-jvm.jar").path) }
        let jar = library?.appendingPathComponent("kotlin-metadata-jvm.jar").path
        try #require(jar.map { FileManager.default.fileExists(atPath: $0) } == true, "Missing Kotlin metadata JVM library")
        return try #require(jar)
    }

    @Test
    func typeAliasAnnotationsMatchKotlinJvmMetadata() throws {
        let source = """
        import kotlin.reflect.KClass

        @Target(AnnotationTarget.TYPEALIAS)
        annotation class Mark

        @Target(AnnotationTarget.TYPEALIAS)
        annotation class Labeled(val value: String = "default")

        @Target(AnnotationTarget.TYPEALIAS)
        @Retention(AnnotationRetention.BINARY)
        annotation class BinaryMark(val value: Int)

        @Target(AnnotationTarget.TYPEALIAS)
        @Retention(AnnotationRetention.SOURCE)
        annotation class SourceMark(val value: String)

        annotation class Inner(val text: String)
        enum class Kind { FIRST, SECOND }
        @Target(AnnotationTarget.TYPEALIAS)
        annotation class Compound(val number: Long, val child: Inner, val many: Array<Inner>, val values: LongArray, val kind: Kind, val klass: KClass<*>)
        @Compound(-1234567890123L, Inner("nested"), [Inner("a"), Inner("b")], [0L, -1L, 9223372036854775807L], Kind.SECOND, String::class)
        typealias CompoundName = String

        @Mark typealias Name = String
        @Labeled typealias Defaulted = String
        @Labeled("custom") typealias Named = Int
        @BinaryMark(7) typealias BinaryName = Long
        @SourceMark("source") typealias SourceOnly = Boolean
        typealias Plain = Char

        fun aliasValue(): Name = "ok"
        fun main() { val name: Name = aliasValue(); println(name) }
        """

        try withWorkspace { root in
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let artifact = root.appendingPathComponent("hello.jar")
            let runtime = try m11Runtime()
            let generatedRun = try java(["-cp", artifact.path + ":" + runtime, "HelloKt"])
            #expect(generatedRun.exitCode == 0, "\(generatedRun.stderr)")
            #expect(generatedRun.stdout == "ok\n")
            #expect(generatedRun.stderr.isEmpty)

            let referenceCompile = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            #expect(referenceCompile.exitCode == 0, "\(referenceCompile.stderr)")
            let referenceRun = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == generatedRun.stdout)

            let inspector = """
            import kotlin.metadata.jvm.KotlinClassMetadata

            fun main(args: Array<String>) {
                val metadata = Class.forName(args[0]).getAnnotation(Metadata::class.java)
                val facade = KotlinClassMetadata.readStrict(metadata) as KotlinClassMetadata.FileFacade
                for (alias in facade.kmPackage.typeAliases.sortedBy { it.name }) {
                    println("${alias.name}:${alias.annotations}")
                }
            }
            """
            try inspector.write(to: root.appendingPathComponent("InspectMetadata.kt"), atomically: true, encoding: .utf8)
            let metadataJar = try kotlinMetadataJar()
            let inspectorCompile = try jvmTool("kotlinc", ["InspectMetadata.kt", "-cp", metadataJar, "-d", "inspector.jar"], root: root)
            #expect(inspectorCompile.exitCode == 0, "\(inspectorCompile.stderr)")

            let inspectorPath = root.appendingPathComponent("inspector.jar").path
            let generatedMetadata = try java(["-cp", inspectorPath + ":" + artifact.path + ":" + runtime + ":" + metadataJar, "InspectMetadataKt", "HelloKt"])
            let referenceMetadata = try java(["-cp", inspectorPath + ":" + root.appendingPathComponent("reference.jar").path + ":" + runtime + ":" + metadataJar, "InspectMetadataKt", "HelloKt"])
            #expect(generatedMetadata.exitCode == 0, "\(generatedMetadata.stderr)")
            #expect(referenceMetadata.exitCode == 0, "\(referenceMetadata.stderr)")
            #expect(generatedMetadata.stdout == referenceMetadata.stdout)
            #expect(generatedMetadata.stdout.trimmingCharacters(in: .newlines) == """
            BinaryName:[@BinaryMark(value = IntValue(7))]
            CompoundName:[@Compound(number = LongValue(-1234567890123), child = AnnotationValue(@Inner(text = StringValue("nested"))), many = ArrayValue([AnnotationValue(@Inner(text = StringValue("a"))), AnnotationValue(@Inner(text = StringValue("b")))]), values = ArrayValue([LongValue(0), LongValue(-1), LongValue(9223372036854775807)]), kind = EnumValue(Kind.SECOND), klass = KClassValue(kotlin/String))]
            Defaulted:[@Labeled()]
            Name:[@Mark()]
            Named:[@Labeled(value = StringValue("custom"))]
            Plain:[]
            SourceOnly:[]
            """)

            try """
            public class JavaConsumer {
                public static void main(String[] args) {
                    String value = HelloKt.aliasValue();
                    if (!value.equals("ok")) throw new AssertionError(value);
                    System.out.println(value);
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            let consumerClasses = root.appendingPathComponent("java-consumer")
            try FileManager.default.createDirectory(at: consumerClasses, withIntermediateDirectories: true)
            let javaCompilation = try javac(["-cp", artifact.path + ":" + runtime, "-d", consumerClasses.path, root.appendingPathComponent("JavaConsumer.java").path])
            #expect(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")
            let javaConsumer = try java(["-cp", artifact.path + ":" + runtime + ":" + consumerClasses.path, "JavaConsumer"])
            #expect(javaConsumer.exitCode == 0, "\(javaConsumer.stderr)")
            #expect(javaConsumer.stdout == "ok\n")

            try "fun main() { val value: Name = aliasValue(); println(value) }".write(to: root.appendingPathComponent("KotlinConsumer.kt"), atomically: true, encoding: .utf8)
            let kotlinCompilation = try jvmTool("kotlinc", ["KotlinConsumer.kt", "-cp", artifact.path + ":" + runtime, "-d", "kotlin-consumer.jar"], root: root)
            #expect(kotlinCompilation.exitCode == 0, "\(kotlinCompilation.stderr)")
            let kotlinConsumer = try java(["-cp", root.appendingPathComponent("kotlin-consumer.jar").path + ":" + artifact.path + ":" + runtime, "KotlinConsumerKt"])
            #expect(kotlinConsumer.exitCode == 0, "\(kotlinConsumer.stderr)")
            #expect(kotlinConsumer.stdout == "ok\n")
        }
    }

    @Test
    func typeAliasAnnotationsWithInvalidTargetAreRejected() throws {
        let source = """
        @Target(AnnotationTarget.FUNCTION)
        annotation class FunctionMark
        @FunctionMark typealias InvalidName = String
        fun main() {}
        """

        try withWorkspace { root in
            let compilation = try compile(source, root: root, mode: .jvmJar)
            #expect(compilation.0 == 1)
            #expect(compilation.1.contains { $0.severity == .error && $0.message.contains("type alias") })
            #expect(!compilation.1.contains { $0.message.contains("Unsupported JVM typealias declaration") })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("hello.jar").path))

            do {
                _ = try jvmTool("kotlinc", ["hello.kt", "-d", "invalid-reference.jar"], root: root)
                Issue.record("kotlinc accepted a function-only annotation on a typealias")
            } catch CommandRunnerError.nonZeroExit(let result) {
                #expect(result.stderr.localizedCaseInsensitiveContains("annotation"))
            }
        }
    }
}
#endif
