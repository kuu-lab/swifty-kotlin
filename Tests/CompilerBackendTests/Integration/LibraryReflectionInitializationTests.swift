@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LibraryReflectionInitializationTests {
    @Test
    func importedEnumHelpersUseProducerEvidenceWithoutHidingAuthoredNames() throws {
        let authoredNames = ["$enumConstructorProperty$ordinary", "$enumPropertySetter$ordinary", "$enumEnsureInit$ordinary"]
        let helperNames = ["$enumConstructorProperty$value", "$enumPropertySetter$value", "$enumEnsureInit$"]
        let producer = """
        package sample
        enum class Color(var value: Int) {
            RED(1);
            fun `$enumConstructorProperty$ordinary`(): Int = 7
            fun `$enumPropertySetter$ordinary`(): Int = 8
            fun `$enumEnsureInit$ordinary`(): Int = 9
        }
        fun colorMetadata(): Any = Color::class
        """
        let consumer = """
        import sample.Color
        fun members(value: Color): Int = value.`$enumConstructorProperty$ordinary`() + value.`$enumPropertySetter$ordinary`() + value.`$enumEnsureInit$ordinary`() + value.value
        fun metadata(): Any = Color::class
        """
        try withCompiledLibrary(
            source: producer, moduleName: "EnumHelperProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            let artifact = URL(fileURLWithPath: library, isDirectory: true)
            let metadataURL = artifact.appendingPathComponent("metadata.bin")
            let decoder = MetadataDecoder()
            let encoder = MetadataEncoder()
            let records = decoder.decode(try Data(contentsOf: metadataURL))
            for name in helperNames + authoredNames {
                let record = try #require(records.first { $0.fqName == "sample.Color." + name })
                #expect(record.callableBodyOrigin == (helperNames.contains(name) ? .noSourceBody : .compiledSource))
            }

            // A real current-format artifact without the newly written
            // producer evidence represents the previous writer's behavior.
            // Keep its genuine object and all other metadata records.
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let legacy = directory.appendingPathComponent("EnumHelperProvider.kklib")
            try FileManager.default.copyItem(at: artifact, to: legacy)
            let text = encoder.serialize(records)
            let marker = " callableBodyOrigin=noSourceBody"
            #expect(text.components(separatedBy: marker).count - 1 == helperNames.count)
            let unmarked = decoder.decode(text.replacingOccurrences(of: marker, with: "")
                .replacingOccurrences(of: " callableBodyOrigin=compiledSource", with: ""))
            #expect(unmarked.count == records.count)
            for name in helperNames + authoredNames {
                #expect(unmarked.first { $0.fqName == "sample.Color." + name }?.callableBodyOrigin == .unknown)
            }
            try encoder.serializeCompactIndexed(unmarked)
                .write(to: legacy.appendingPathComponent("metadata.bin"), options: .atomic)

            for (provider, hasProducerEvidence) in [(library, true), (legacy.path, false)] {
                try withTemporaryFile(contents: consumer) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path], moduleName: "EnumHelperConsumer", emit: .kirDump,
                        searchPaths: [provider], includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    try runToLowering(ctx)
                    #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    let sema = try #require(ctx.sema)
                    let module = try #require(ctx.kir)
                    let owner = try #require(sema.symbols.lookup(fqName: ["sample", "Color"].map(ctx.interner.intern)))
                    let type = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
                    let token = RuntimeTypeCheckToken.encode(type: type, sema: sema, interner: ctx.interner)
                    var registered: Set<String> = []
                    for case let .function(function) in module.arena.declarations {
                        for case let .call(_, callee, args, _, _, _, _, _) in function.body
                        where ctx.interner.resolve(callee) == "__kk_java_class_register_declared_method" && args.count >= 2 {
                            guard case let .intLiteral(actual) = module.arena.expr(args[0]), actual == token,
                                  case let .stringLiteral(name) = module.arena.expr(args[1])
                            else { continue }
                            registered.insert(ctx.interner.resolve(name))
                        }
                    }
                    #expect(Set(authoredNames).isSubset(of: registered))
                    #expect(registered.contains("getValue"))
                    if hasProducerEvidence {
                        #expect(Set(helperNames).isDisjoint(with: registered))
                    } else {
                        #expect(Set(helperNames).isSubset(of: registered))
                    }
                }
            }
        }
    }

    @Test
    func projectLibraryKeepsAuthoredCallableBodyEvidence() throws {
        let producer = """
        package floatingprovider
        fun <T> pick(a: T, b: T): T = a
        fun concrete(x: Int): Int = x + 1
        interface Contract { fun required(x: Int): Int }
        data class Point(val x: Int)
        enum class Choice(var value: Int) { ONE(1) }
        """
        try withCompiledLibrary(
            source: producer, moduleName: "ProjectOrigins",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            let artifact = URL(fileURLWithPath: library, isDirectory: true)
            let metadataURL = artifact.appendingPathComponent("metadata.bin")
            let decoder = MetadataDecoder()
            let encoder = MetadataEncoder()
            let records = decoder.decode(try Data(contentsOf: metadataURL))
            let authored: [String] = ["floatingprovider.pick", "floatingprovider.concrete"]
            let abstract = "floatingprovider.Contract.required"
            let synthetic = "floatingprovider.Point.copy"
            let generated = [
                "floatingprovider.Choice.$enumConstructorProperty$value", "floatingprovider.Choice.$enumPropertySetter$value",
                "floatingprovider.Choice.$enumEnsureInit$"
            ]
            for name in authored {
                let record = try #require(records.first { $0.fqName == name })
                #expect(record.callableBodyOrigin == .compiledSource)
                #expect(record.externalLinkName?.isEmpty == false)
            }
            #expect(records.first { $0.fqName == abstract }?.callableBodyOrigin == .noSourceBody)
            #expect(records.first { $0.fqName == synthetic }?.callableBodyOrigin == .unknown)
            for name in generated {
                #expect(records.first { $0.fqName == name }?.callableBodyOrigin == .noSourceBody)
            }
            let objects = try FileManager.default.contentsOfDirectory(atPath: artifact.appendingPathComponent("objects").path)
            #expect(objects.contains { $0.hasSuffix(".o") })

            // Only the new authored/abstract evidence is removed here.
            // Generated enum helpers already carried noSourceBody in old
            // project writers and must keep that independent contract.
            let directory = try makeBackendTestTemporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let legacy = directory.appendingPathComponent("ProjectOrigins.kklib")
            try FileManager.default.copyItem(at: artifact, to: legacy)
            let oldText = encoder.serialize(records).replacingOccurrences(of: " callableBodyOrigin=compiledSource", with: "")
                .split(separator: "\n", omittingEmptySubsequences: false).map { line in
                    line.contains(" fq=\(abstract) ") ? line.replacingOccurrences(of: " callableBodyOrigin=noSourceBody", with: "") : String(line)
                }.joined(separator: "\n")
            let oldRecords = decoder.decode(oldText)
            #expect(oldRecords.count == records.count)
            try encoder.serializeCompactIndexed(oldRecords)
                .write(to: legacy.appendingPathComponent("metadata.bin"), options: .atomic)
            for (provider, current) in [(library, true), (legacy.path, false)] {
                try withTemporaryFile(contents: """
                package client
                import floatingprovider.*
                fun invoke(): Int = pick<Int>(1, 2) + concrete(3)
                """) { path in
                    let ctx = makeCompilationContext(inputs: [path], searchPaths: [provider],
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try runToKIR(ctx)
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    let sema = try #require(ctx.sema)
                    let expected: [(String, KotlinCallableBodyOrigin)] =
                        authored.map { ($0, current ? .compiledSource : .unknown) }
                        + [(abstract, current ? .noSourceBody : .unknown), (synthetic, .unknown)]
                        + generated.map { ($0, .noSourceBody) }
                    for (name, origin) in expected {
                        let fqName = name.split(separator: ".").map { ctx.interner.intern(String($0)) }
                        let symbol = try #require(sema.symbols.lookupAll(fqName: fqName).first {
                            sema.symbols.symbol($0)?.kind == .function
                        })
                        #expect(sema.symbols.importedProjectProvider(for: symbol) != nil)
                        #expect(sema.symbols.importedKotlinCallableBodyOrigin(for: symbol) == origin)
                    }
                }
            }
        }
        // User external declarations are rejected, not turned into a
        // positive body-origin artifact. Abstract declarations above are the
        // valid project no-body control.
        try withTemporaryFile(contents: "external fun bridge(x: Int): Int") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0008" })
        }
    }

    @Test
    func libraryNominalTypesRegisterReflectionMembers() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()

        func compile(_ source: String, module: String, emit: EmitMode, paths: [String] = []) throws -> String {
            let sourcePath = directory.appendingPathComponent(module + ".kt").path
            let outputPath = directory.appendingPathComponent(module).path
            try source.write(toFile: sourcePath, atomically: true, encoding: .utf8)
            let options = CompilerOptions(
                moduleName: module, inputs: [sourcePath], outputPath: outputPath,
                emit: emit, searchPaths: paths, target: defaultTargetTriple(),
                stdlibLibraryPath: stdlib
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? outputPath + ".kklib" : outputPath
        }

        let library = try compile("""
        package sample
        class Example(val value: Int) { fun greet() = value }
        object O {
            var y: String = ""
            fun objectMember() = y
        }
        interface I {
            var x: Int
            fun interfaceMember(): Int = 1
        }
        class Holder {
            object Nested {
                var value: Int = 0
                fun nestedObjectMember() = value
            }
            interface NestedContract {
                val flag: Boolean
                fun nestedInterfaceMember(): Boolean = true
            }
        }
        """, module: "ReflectionLibrary", emit: .library)
        let executable = try compile("""
        import kotlin.reflect.full.*
        import kotlin.text.StringBuilder
        import sample.Example
        import sample.Holder
        import sample.I
        import sample.O
        fun main() {
            val klass = Example::class
            println(klass.memberFunctions.any { it.name == "greet" })
            println(klass.memberProperties.any { it.name == "value" })
            println(klass.constructors.isNotEmpty())
            val builder = StringBuilder::class
            println(builder.memberFunctions.any { it.name == "append" })
            println(builder.memberProperties.any { it.name == "length" })
            println(builder.constructors.isNotEmpty())

            println(O::class.memberFunctions.any { it.name == "objectMember" })
            println(O::class.memberProperties.any { it.name == "y" })
            println(O::class.members.any { it.name == "y" })
            println(O::class.constructors.isEmpty())

            println(I::class.memberFunctions.any { it.name == "interfaceMember" })
            println(I::class.memberProperties.any { it.name == "x" })
            println(I::class.members.any { it.name == "x" })
            println(I::class.constructors.isEmpty())

            println(Holder.Nested::class.memberFunctions.any { it.name == "nestedObjectMember" })
            println(Holder.Nested::class.memberProperties.any { it.name == "value" })
            println(Holder.Nested::class.members.any { it.name == "value" })
            println(Holder.Nested::class.constructors.isEmpty())

            println(Holder.NestedContract::class.memberFunctions.any { it.name == "nestedInterfaceMember" })
            println(Holder.NestedContract::class.memberProperties.any { it.name == "flag" })
            println(Holder.NestedContract::class.members.any { it.name == "flag" })
            println(Holder.NestedContract::class.constructors.isEmpty())
        }
        """, module: "ReflectionConsumer", emit: .executable, paths: [library])
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stdout == String(repeating: "true\n", count: 22))
    }
}
