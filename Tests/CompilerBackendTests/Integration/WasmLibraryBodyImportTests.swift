#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct WasmLibraryBodyImportTests {
    @Test
    func topLevelFunctionRunsFromSourceAndFreshWasmLibrary() throws {
        let source = """
            package sample

            fun adjust(value: Int): Int = value + 2
            """
        let entry = """
            fun main() {
                if (adjust(40) != 42) null!!
            }
            """
        let libraryPath = try compileWasmLibrary(moduleName: "AdjustLib", source: source)
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        let localWasm = try compileWasmConsumer(
            moduleName: "LocalAdjust",
            source: source + "\n" + entry
        )
        let importedWasm = try compileWasmConsumer(
            moduleName: "ImportedAdjust",
            source: """
                import sample.adjust

                \(entry)
                """,
            libraryPath: libraryPath
        )
        let runner = WasmCodegenTests()
        for wasm in [localWasm, importedWasm] {
            #expect(wasm.range(of: Data("$stub_kk_fn_adjust".utf8)) == nil)
            if let run = try runner.runUnderNode(Array(wasm)) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
            }
        }
    }

    @Test
    func nonVirtualMemberBodyShipsInWasmLibraryAndMaterializesInConsumer() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "BoxLib",
            source: """
            package test

            class Box {
                companion object {
                    fun parse(value: String): String = value + "!"
                }
            }
            """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let metadata = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
        let parseRecord = try #require(MetadataDecoder().decode(metadata).first {
            $0.kind == .function && $0.fqName == "test.Box.Companion.parse"
        })
        let linkName = try #require(parseRecord.externalLinkName)
        let kirPath = libraryPath + "/inline-kir/" + MetadataEncoder.inlineKIRFileName(for: linkName)
        #expect(FileManager.default.fileExists(atPath: kirPath))

        let wasm = try compileWasmConsumer(
            moduleName: "BoxConsumer",
            source: """
            import test.Box

            fun main() {
                val x = Box.parse("x")
            }
            """,
            libraryPath: libraryPath
        )
        #expect(wasm.range(of: Data("$stub_\(linkName)".utf8)) == nil)
    }

    @Test
    func initTransitiveDependencyIncludesDefaultArgumentStub() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "ClosureLib",
            source: """
            package test

            class Box {
                companion object {
                    private fun helper(value: String = "x"): String = value
                    fun parse(): String = helper()
                }
            }

            object Registry {
                val value: String = Box.parse()
            }
            """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let wasm = try compileWasmConsumer(
            moduleName: "ClosureConsumer",
            source: """
            import test.Registry

            fun main() {
                val x = Registry.value
            }
            """,
            libraryPath: libraryPath
        )
        #expect(wasm.range(of: Data("$stub_kk_fn_helper".utf8)) == nil)
        #expect(wasm.range(of: Data("kk_fn_helper_default".utf8)) != nil)
    }

    @Test
    func materializesAddressOnlySAMMethodFromWasmLibrary() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "AddressOnlyLib",
            source: """
                package sample

                fun interface Adjustment {
                    fun apply(value: Int): Int
                }

                fun makeAdjustment(offset: Int): Adjustment =
                    Adjustment { value -> value + offset }
                """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let wasm = try compileWasmConsumer(
            moduleName: "AddressOnlyConsumer",
            source: """
                import sample.makeAdjustment

                fun main() {
                    val first = makeAdjustment(2)
                    val second = makeAdjustment(5)
                    if (first.apply(40) != 42) null!!
                    if (second.apply(37) != 42) null!!
                    if (first.apply(10) != 12) null!!
                }
                """,
            libraryPath: libraryPath
        )
        let runner = WasmCodegenTests()
        if let run = try runner.runUnderNode(Array(wasm)) {
            #expect(run.status == 0, Comment(rawValue: run.stderr))
        }
    }

    @Test
    func materializesErasedInterfaceBridgeFromWasmLibrary() throws {
        let source = """
            package sample

            interface Predicate<T> {
                fun accepts(value: T): Boolean
                fun ready(): Boolean
            }

            class NumberPredicate : Predicate<Int> {
                override fun accepts(value: Int): Boolean = value == 9
                override fun ready(): Boolean = true
            }

            fun predicate(): Predicate<Int> = NumberPredicate()
            """
        let entry = """
            fun main() {
                val p = predicate()
                if (!p.accepts(9)) null!!
                if (p.accepts(3)) null!!
                if (!p.ready()) null!!
            }
            """
        let libraryPath = try compileWasmLibrary(moduleName: "BridgeLib", source: source)
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        let local = try compileWasmConsumer(moduleName: "LocalBridge", source: source + "\n" + entry)
        let imported = try compileWasmConsumer(
            moduleName: "ImportedBridge", source: "import sample.predicate\n" + entry,
            libraryPath: libraryPath
        )
        let runner = WasmCodegenTests()
        for wasm in [local, imported] {
            #expect(wasm.range(of: Data("kk_itable_bridge_".utf8)) != nil)
            if let run = try runner.runUnderNode(Array(wasm)) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
            }
        }
    }

    @Test
    func materializesBoxedClosureBodyFromWasmLibrary() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "BoxedClosureLib",
            source: """
                package sample

                fun interface Adjustment {
                    fun apply(value: Int): Int
                }

                private fun wrap(selector: (Int) -> Int): Adjustment =
                    Adjustment { value -> selector(value) }

                fun makeAdjustment(offset: Int): Adjustment =
                    wrap { value -> value + offset }
                """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let library = URL(fileURLWithPath: libraryPath)
        let metadata = try Data(contentsOf: library.appendingPathComponent("metadata.bin"))
        let factory = try #require(MetadataDecoder().decode(metadata).first {
            $0.kind == .function && $0.fqName == "sample.makeAdjustment"
        })
        let factoryLink = try #require(factory.externalLinkName)
        let bodies = library.appendingPathComponent("inline-kir")
        let factoryLines = try String(
            contentsOf: bodies.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: factoryLink)),
            encoding: .utf8
        ).split(separator: "\n")
        let create = Data("kk_function_create_1".utf8).base64EncodedString()
        let creation = try #require(factoryLines.first { $0.contains("calleeB64=\(create) ") })
        let args = try #require(creation.range(of: " args=["))
        let callbackID = try #require(creation[args.upperBound...].split(separator: ",").first)
        let prefix = "const result=\(callbackID) value=externB64:"
        let address = try #require(factoryLines.first { $0.hasPrefix(prefix) })
        let linkBytes = try #require(Data(base64Encoded: String(address.dropFirst(prefix.count))))
        let link = try #require(String(data: linkBytes, encoding: .utf8))
        let callback = try String(
            contentsOf: bodies.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: link)),
            encoding: .utf8
        )
        // One captured-environment input followed by the Function1 value.
        #expect(callback.split(separator: "\n").contains("params=2"))

        let wasm = try compileWasmConsumer(
            moduleName: "BoxedClosureConsumer",
            source: """
                import sample.makeAdjustment

                fun main() {
                    val first = makeAdjustment(2)
                    val second = makeAdjustment(5)
                    if (first.apply(40) != 42) null!!
                    if (second.apply(2) != 7) null!!
                    if (first.apply(-12) != -10) null!!
                }
                """,
            libraryPath: libraryPath
        )
        let runner = WasmCodegenTests()
        if let run = try runner.runUnderNode(Array(wasm)) {
            #expect(run.status == 0, Comment(rawValue: run.stderr))
        }
    }

    @Test
    func initTransitiveClosureDoesNotShipVirtualMemberBodies() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "VirtualLib",
            source: """
            package test

            open class Base {
                open fun value(): String = "B"
            }

            object Registry {
                val value: String = Base().value()
            }
            """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let metadata = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
        let valueRecord = try #require(MetadataDecoder().decode(metadata).first {
            $0.kind == .function && $0.fqName == "test.Base.value"
        })
        let linkName = try #require(valueRecord.externalLinkName)
        let kirPath = libraryPath + "/inline-kir/" + MetadataEncoder.inlineKIRFileName(for: linkName)
        #expect(!FileManager.default.fileExists(atPath: kirPath))
    }

    @Test
    func superCallDependencyShipsDespiteOpenModality() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "SuperLib",
            source: """
            package test

            open class Base {
                open fun value(): String = "B"
            }

            class Child : Base() {
                override fun value(): String = "C"
                fun readSuper(): String = super.value()
            }
            """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let metadata = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
        let valueRecord = try #require(MetadataDecoder().decode(metadata).first {
            $0.kind == .function && $0.fqName == "test.Base.value"
        })
        let linkName = try #require(valueRecord.externalLinkName)
        let kirPath = libraryPath + "/inline-kir/" + MetadataEncoder.inlineKIRFileName(for: linkName)
        #expect(FileManager.default.fileExists(atPath: kirPath))

        let wasm = try compileWasmConsumer(
            moduleName: "SuperConsumer",
            source: """
            import test.Child

            fun main() {
                val x = Child().readSuper()
            }
            """,
            libraryPath: libraryPath
        )
        #expect(wasm.range(of: Data("$stub_value".utf8)) == nil)
    }

    @Test
    func sameNamedPrivateMemberBodiesRemainDistinct() throws {
        let libraryPath = try compileWasmLibrary(
            moduleName: "CollisionLib",
            source: """
            package test

            class Left {
                private fun value(): String = "L"
                fun read(): String = value()
            }

            class Right {
                private fun value(): String = "R"
                fun read(): String = value()
            }
            """
        )
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }

        let wasm = try compileWasmConsumer(
            moduleName: "CollisionConsumer",
            source: """
            import test.Left
            import test.Right

            fun main() {
                val l = Left().read()
                val r = Right().read()
            }
            """,
            libraryPath: libraryPath
        )
        #expect(wasm.range(of: Data("$stub_kk_fn_value".utf8)) == nil)
    }

    func compileWasmLibrary(moduleName: String, source: String) throws -> String {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourcePath = directory.appendingPathComponent("Library.kt")
        try source.write(to: sourcePath, atomically: true, encoding: .utf8)
        let libraryBase = directory.appendingPathComponent(moduleName)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: moduleName,
            inputs: [sourcePath.path],
            outputPath: libraryBase.path,
            emit: .library,
            target: .wasmWASI,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )))
        let persistedPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(moduleName)-\(UUID().uuidString).kklib")
        try FileManager.default.moveItem(
            at: libraryBase.appendingPathExtension("kklib"),
            to: persistedPath
        )
        return persistedPath.path
    }

    func compileWasmConsumer(moduleName: String, source: String, libraryPath: String? = nil) throws -> Data {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourcePath = directory.appendingPathComponent("Main.kt")
        try source.write(to: sourcePath, atomically: true, encoding: .utf8)
        let wasmPath = directory.appendingPathComponent("main.wasm")
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: moduleName,
            inputs: [sourcePath.path],
            outputPath: wasmPath.path,
            emit: .executable,
            searchPaths: libraryPath.map { [$0] } ?? [],
            target: .wasmWASI,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )))
        return try Data(contentsOf: wasmPath)
    }
}


@Suite
struct WasmPrivateMetadataTests {
    @Test
    func exportedCompanionRetainsReachablePrivateMetadataOnly() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let producer = directory.appendingPathComponent("Library.kt")
        try """
        package tinycompanion
        private var count = 0
        private var hiddenCount = 0
        private fun initialize(): Int {
            count += 1
            hiddenCount += 1
            return 17 + hiddenCount
        }
        private fun unusedHelper(): Int = 99
        class Counter {
            companion object {
                val value: Int = initialize()
                fun read(): Int = value
            }
        }
        fun countNow(): Int = count
        """.write(to: producer, atomically: true, encoding: .utf8)
        let base = directory.appendingPathComponent("TinyCompanion")
        let driver = CompilerDriver(backendPhases: makeBackendPhases)
        let built = driver.runForTesting(options: CompilerOptions(
            moduleName: "TinyCompanion", inputs: [producer.path], outputPath: base.path,
            emit: .library, target: .wasmWASI, includeStdlib: false, allowDefaultStdlibLibrary: false
        ))
        try #require(built.exitCode == 0, Comment(rawValue: String(describing: built.diagnostics)))
        let library = base.appendingPathExtension("kklib")
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
        for name in ["count", "hiddenCount", "initialize"] {
            let record = try #require(records.first { $0.fqName == "tinycompanion.\(name)" })
            #expect(record.visibility == .private)
        }
        #expect(!records.contains { $0.fqName == "tinycompanion.unusedHelper" })

        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        import tinycompanion.Counter
        import tinycompanion.countNow
        fun result(): Int = Counter.read() + Counter.value + countNow()
        """.write(to: consumer, atomically: true, encoding: .utf8)
        let imported = driver.runForTesting(options: CompilerOptions(
            moduleName: "Consumer", inputs: [consumer.path], outputPath: directory.appendingPathComponent("consumer.kir").path,
            emit: .kirDump, searchPaths: [library.path], target: .wasmWASI,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ))
        #expect(imported.exitCode == 0, Comment(rawValue: String(describing: imported.diagnostics)))

        // A metadata dependency is not a public source declaration.
        let visibility = directory.appendingPathComponent("Visibility.kt")
        try """
        import tinycompanion.initialize
        fun result(): Int = initialize()
        """.write(to: visibility, atomically: true, encoding: .utf8)
        let inaccessible = driver.runForTesting(options: CompilerOptions(
            moduleName: "Visibility", inputs: [visibility.path], outputPath: directory.appendingPathComponent("visibility.kir").path,
            emit: .kirDump, searchPaths: [library.path], target: .wasmWASI,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ))
        #expect(inaccessible.exitCode != 0)
        #expect(inaccessible.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" })
    }
}
#endif
