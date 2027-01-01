#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    private enum FunctionMetadataFixture { case valid, absent, malformed }

    private func metadataFunctionTypeClassfile(_ fixture: FunctionMetadataFixture = .valid) throws -> Data {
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
        var declaration = JVMClass(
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
        if fixture != .valid {
            declaration.emitMetadata = false
            if fixture == .malformed {
                declaration.annotations = [JVMAnnotation(
                    descriptor: "Lkotlin/Metadata;",
                    values: [
                        ("k", .constant(.int(1))),
                        ("mv", .array([.constant(.int(2)), .constant(.int(0)), .constant(.int(0))])),
                        // Valid annotation/classfile structure, truncated metadata protobuf.
                        ("d1", .array([.constant(.string("\u{0000}\u{0080}"))])),
                        ("d2", .array([])),
                    ]
                )]
            }
        }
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
    func readerFunctionMetadataPreservesAbsentAndMalformedTables() throws {
        var signatures: [String]?
        for fixture in [FunctionMetadataFixture.valid, .absent, .malformed] {
            let bytes = try metadataFunctionTypeClassfile(fixture)
            var reader = JVMClassReader(bytes: Array(bytes))
            let info = try reader.read()
            #expect(info.hasKotlinMetadata == (fixture != .absent))
            let methods = info.methods.filter { !$0.isConstructor }
            let physical = methods.map { $0.name + $0.descriptor }
            #expect(methods.map(\.name) == ["plain", "contextual"])
            if let signatures { #expect(physical == signatures) } else { signatures = physical }
            if fixture == .valid {
                #expect(methods.map { $0.kotlinFunction?.name } == ["plain", "contextual"])
            } else {
                #expect(methods.allSatisfy { $0.kotlinFunction == nil && $0.kotlinSuspendFunction == nil })
            }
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

    @Test
    func metadataWriterPreservesComposableCallbackTypeAnnotations() throws {
        let unit = JVMKotlinType.named("kotlin/Unit", [], nullable: false)
        let string = JVMKotlinType.named("kotlin/String", [], nullable: false)
        let int = JVMKotlinType.named("kotlin/Int", [], nullable: false)
        func callback(_ composable: Bool, nullable: Bool = false,
                      receiver: JVMKotlinType? = nil, context: [JVMKotlinType] = [],
                      suspend: Bool = false, parameters: [JVMKotlinType] = []) -> JVMKotlinType {
            .function(parameters, unit, receiver: receiver, nullable: nullable,
                      isSuspend: suspend, context: context, isComposable: composable)
        }
        func sameType(_ actual: JVMKotlinType, _ expected: JVMKotlinType) -> Bool {
            switch (actual, expected) {
            case let (.named(a, aa, an), .named(e, ea, en)):
                return a == e && an == en && aa.count == ea.count
                    && zip(aa, ea).allSatisfy { x, y in
                        guard x.variance == y.variance, let xt = x.type, let yt = y.type else { return false }
                        return sameType(xt, yt)
                    }
            case let (.function(ap, ar, ax, an, asu, ac, am),
                      .function(ep, er, ex, en, esu, ec, em)):
                let receiverMatches: Bool
                switch (ax, ex) {
                case (nil, nil): receiverMatches = true
                case let (a?, e?): receiverMatches = sameType(a, e)
                default: receiverMatches = false
                }
                return an == en && asu == esu && am == em
                    && ap.count == ep.count && zip(ap, ep).allSatisfy { sameType($0.0, $0.1) }
                    && ac.count == ec.count && zip(ac, ec).allSatisfy { sameType($0.0, $0.1) }
                    && sameType(ar, er) && receiverMatches
            default: return false
            }
        }

        // The physical parameter is an independent input. Keep it identical
        // across each writer-only pair: this does not admit any source shape
        // or choose a different JVM callback carrier.
        func encode(_ type: JVMKotlinType, physical: String) throws -> Data {
            let parameter = JVMValueType.reference(physical, nullable: false)
            var function = JVMFunction(
                reference: JVMFunctionReference(name: "accept", parameters: [parameter], result: .unit),
                isPrivate: false, locals: [JVMValue(slot: 0, type: parameter)],
                parameterCount: 1, instructions: [.returnValue(nil)],
                parameterNames: ["content"], isInternal: false
            )
            function.access = 0x0009
            function.checksParameters = false
            function.kotlinParameters = [type]
            let program = JVMProgram(internalClassName: "fixture/CallbacksKt", sourceFileName: "Callbacks.kt",
                functions: [function], hasMain: false, moduleName: "CallbackMetadata")
            return try JVMClassFile.emit(program, classIndex: JVMClassFile.ClassIndex(program))
        }
        func check(_ bytes: Data, expected: JVMKotlinType, physical: String) throws {
            var reader = JVMClassReader(bytes: Array(bytes))
            let info = try reader.read()
            let method = try #require(info.methods.first { $0.name == "accept" })
            #expect(method.descriptor == "(L" + physical + ";)V")
            let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
            let metadata = try #require(try JVMKotlinClassMetadata.read(annotation))
            let function = try #require(metadata.functions.first { $0.name == "accept" })
            let parameter = try #require(function.parameters.first)
            #expect(sameType(parameter.type, expected), "\(parameter.type) != \(expected)")
        }

        let cases: [(JVMKotlinType, JVMKotlinType, String)] = [
            (callback(false), callback(true), "kotlin/jvm/functions/Function2"),
            (callback(false, nullable: true), callback(true, nullable: true), "kotlin/jvm/functions/Function2"),
            (callback(false, receiver: string), callback(true, receiver: string), "kotlin/jvm/functions/Function3"),
            (callback(false, context: [string], parameters: [int]),
                callback(true, context: [string], parameters: [int]), "kotlin/jvm/functions/Function4"),
            (callback(false, suspend: true, parameters: [int]),
                callback(true, suspend: true, parameters: [int]), "kotlin/jvm/functions/Function4"),
            (.named("kotlin/collections/List", [.init(type: callback(false), variance: 2)], nullable: false),
                .named("kotlin/collections/List", [.init(type: callback(true), variance: 2)], nullable: false),
                "java/util/List"),
            (callback(false, parameters: [callback(false)]),
                callback(false, parameters: [callback(true)]), "kotlin/jvm/functions/Function1"),
        ]
        for (ordinary, composable, physical) in cases {
            let before = try encode(ordinary, physical: physical)
            let after = try encode(composable, physical: physical)
            try check(before, expected: ordinary, physical: physical)
            try check(after, expected: composable, physical: physical)
            #expect(before != after)
        }
    }
}
#endif
