#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    private func metadataFunctionTypeClassfile() throws -> Data {
        func named(_ name: String, nullable: Bool = false) -> JVMKotlinType {
            .named("kotlin/" + name, [], nullable: nullable)
        }
        func method(
            _ name: String, arity: Int, callback: JVMKotlinType,
            result: JVMValueType, sourceResult: JVMKotlinType? = nil
        ) -> JVMFunction {
            JVMFunction(
                reference: JVMFunctionReference(name: name, parameters: [
                    .reference("kotlin/jvm/functions/Function\(arity)", nullable: false)
                ], result: result),
                isPrivate: false, locals: [], parameterCount: 1, instructions: [],
                parameterNames: ["callback"], isInternal: false, access: 0x0401,
                isAbstract: true, kotlinParameters: [callback], kotlinResult: sourceResult
            )
        }

        let contextual = JVMKotlinType.function(
            [named("Long"), named("Byte")], named("Char", nullable: true),
            receiver: named("Double"), nullable: true, isSuspend: true,
            context: [named("String"), named("Boolean")]
        )
        let declaration = JVMClass(
            name: "dependency/Shapes", superclass: "java/lang/Object", interfaces: [], access: 0x0601,
            functions: [
                method("plain", arity: 0, callback: .function([], named("String"), receiver: nil, nullable: false), result: .string),
                method(
                    "contextual", arity: 6, callback: contextual,
                    result: .reference("java/lang/Character", nullable: true),
                    sourceResult: named("Char", nullable: true)
                )
            ], properties: [], kotlinSupertypes: [named("Any")]
        )
        let program = JVMProgram(
            internalClassName: "dependency/ShapesKt", sourceFileName: "Shapes.kt",
            functions: [], hasMain: false, moduleName: "provider", classes: [declaration]
        )
        return try JVMClassFile.emit(declaration, program: program, classIndex: .init(program))
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedFacadeMetadataUsesPhysicalNameAndDescriptor(mode: EmitMode) throws {
        try withWorkspace { root in
            let provider = """
                package dependency
                @JvmName("wire") fun number(value: Int): String = "int:" + value
                @JvmName("wire") fun text(value: String): String = "text:" + value
                suspend fun wire(value: Boolean): String = value.toString()
                fun ordinary(): String = "plain"
                private fun hidden(): String = "hidden"
                """
            try provider.write(to: root.appendingPathComponent("Facade.kt"), atomically: true, encoding: .utf8)
            let jar = root.appendingPathComponent("facade.jar")
            _ = try jvmTool("kotlinc", ["Facade.kt", "-d", jar.path], root: root)
            let index = try JVMClasspathIndex.load([jar.path], archiveJobs: 1)
            let info = try #require(index.classes["dependency/FacadeKt"])
            let wire = info.methods.filter { $0.name == "wire" }
            #expect(wire.count == 3)
            #expect(wire.first { $0.descriptor == "(I)Ljava/lang/String;" }?.kotlinFunction?.name == "number")
            #expect(wire.first { $0.descriptor == "(Ljava/lang/String;)Ljava/lang/String;" }?.kotlinFunction?.name == "text")
            let suspend = try #require(wire.first { $0.descriptor == "(ZLkotlin/coroutines/Continuation;)Ljava/lang/Object;" })
            #expect(suspend.kotlinFunction?.name == "wire" && suspend.kotlinFunction?.isSuspend == true)
            #expect(suspend.kotlinSuspendFunction != nil)
            #expect(info.methods.first { $0.name == "ordinary" }?.kotlinFunction?.name == "ordinary")
            #expect(!info.methods.contains { $0.name == "hidden" })
            try assertJVMAppOutput(root: root, sources: [("Main.kt", """
                import dependency.number
                import dependency.text
                import dependency.ordinary
                fun main() { println(number(2)); println(text("x")); println(ordinary()) }
                """)], mode: mode,
                classpath: [jar.path] + (try m11Runtime()).components(separatedBy: ":"),
                expected: "int:2\ntext:x\nplain\n", expectEmptyStderr: true)
        }
    }

    @Test
    func emittedMetadataFunctionTypeLayout() throws {
        let bytes = try metadataFunctionTypeClassfile()
        var reader = JVMClassReader(bytes: Array(bytes))
        let info = try reader.read()
        let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        let metadata = try #require(try JVMKotlinClassMetadata.read(annotation))
        let callback = try #require(metadata.functions.first { $0.name == "contextual" }?.parameters.first?.type)
        guard case let .function(parameters, result, receiver, nullable, suspend, context, _) = callback else {
            Issue.record("Expected a function type in the generated metadata")
            return
        }
        func className(_ type: JVMKotlinType?) -> String? {
            guard case let .named(name, _, nullable)? = type else { return nil }
            return name + (nullable ? "?" : "")
        }
        #expect(context.map { className($0) } == ["kotlin/String", "kotlin/Boolean"])
        #expect(className(receiver) == "kotlin/Double")
        #expect(parameters.map { className($0) } == ["kotlin/Long", "kotlin/Byte"])
        #expect(className(result) == "kotlin/Char?")
        #expect(nullable && suspend)
    }

    @Test
    func emittedMetadataFunctionTypesRoundTripThroughKotlin() throws {
        try withWorkspace { root in
            let bytes = try metadataFunctionTypeClassfile()
            let classes = root.appendingPathComponent("classes")
            let classFile = classes.appendingPathComponent("dependency/Shapes.class")
            try FileManager.default.createDirectory(at: classFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: classFile)

            try """
            import dependency.Shapes

            class Consumer : Shapes {
                override fun plain(callback: () -> String): String = callback()
                override fun contextual(callback: (suspend context(String, Boolean) Double.(Long, Byte) -> Char?)?): Char? = null
            }

            fun main() {
                val provider: Shapes = Consumer()
                println(provider.plain { "metadata" })
                println(provider.contextual(null))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let jar = root.appendingPathComponent("consumer.jar")
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-classpath", classes.path, "-include-runtime", "-d", jar.path], root: root)
            let execution = try java(["-cp", [jar.path, classes.path].joined(separator: ":"), "ConsumerKt"])
            #expect(execution.stdout == "metadata\nnull\n")
        }
    }
}
#endif
