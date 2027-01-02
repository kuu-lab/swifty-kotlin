#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ParserStarConsumeCodegenTests {
    @Test
    func twoStageMapMatchesReference() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = try StdlibArtifactBuilder.build(
            outputBase: directory.appendingPathComponent("stdlib").path,
            target: TargetTriple.hostDefault()
        )
        print("Parser consume stdlib artifact: \(artifact)")
        let fixture = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/parser_star_consume")
        let originals = ["ParserResult.kt", "Parser.kt", "Map.kt", "Consumer.kt", "Main.kt"]
            .map { fixture.appendingPathComponent($0).path }
        let concatenated = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/parser_star_consume_two_stage_map.kt").path
        for (index, inputs) in [originals, [concatenated]].enumerated() {
            let output = directory.appendingPathComponent("consumer\(index)").path
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "ParserConsumer", inputs: inputs, outputPath: output, emit: .executable,
                target: TargetTriple.hostDefault(), optLevel: .O0,
                stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: true
            )))
            let execution = try CommandRunner.run(executable: output, arguments: [])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "Success(value=kotlin.Unit, remaining=tail)\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

@Suite(.serialized)
struct PropertyReferenceGetDelegateExecutionTests {
    @Test func delegatePlannerPreservesGeneratedEnumTagsAndInvalidInputs() {
        typealias Planner = LeanPropertyReferenceGetDelegatePlanner
        let receivers: [Planner.ReceiverSource] = [.none, .parameter, .capture]
        let delegates: [Planner.DelegateSource] = [.null, .memberField, .enumAccessor, .globalStorage]
        for raw in UInt8.min ... UInt8.max {
            let index = Int(raw)
            #expect(Planner.ReceiverSource(rawValue: raw) == (receivers.indices.contains(index) ? receivers[index] : nil))
            #expect(Planner.DelegateSource(rawValue: raw) == (delegates.indices.contains(index) ? delegates[index] : nil))
        }

        func decision(
            _ arity: Int, _ parameter: Bool, _ capture: Bool,
            _ storage: Bool, _ owner: Planner.OwnerKind, _ offset: Bool, _ name: Bool
        ) -> Planner.Decision? {
            Planner.decision(
                receiverArity: arity, hasParameterReceiver: parameter, hasCapturedReceiver: capture,
                hasDelegateStorage: storage, ownerKind: owner,
                hasMemberStorageOffset: offset, hasStorageName: name
            )
        }
        #expect(decision(0, false, false, false, .other, false, false) == Planner.Decision(receiverSource: .none, delegateSource: .null))
        #expect(decision(1, true, true, true, .classOwner, true, true) == Planner.Decision(receiverSource: .parameter, delegateSource: .memberField))
        #expect(decision(0, false, true, true, .interface, true, false) == Planner.Decision(receiverSource: .capture, delegateSource: .memberField))
        #expect(decision(2, true, false, true, .enumClass, false, true) == Planner.Decision(receiverSource: .parameter, delegateSource: .enumAccessor))
        #expect(decision(0, false, false, true, .classOwner, true, true) == Planner.Decision(receiverSource: .none, delegateSource: .globalStorage))
        for arity in [-1, 3, 255, 256, Int.max] {
            #expect(decision(arity, true, true, true, .enumClass, true, true) == nil)
        }
    }

    @Test func forwardTopLevelBoundUnboundAndNonDelegateReferences() throws {
        let source = """
        import kotlin.reflect.KProperty

        object TopLevelDelegate {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = "top"
        }

        class InstanceDelegate(private val value: String) {
            operator fun getValue(thisRef: Any?, property: KProperty<*>): String = value
        }

        class Owner(value: String) {
            val delegated: String by InstanceDelegate(value)
            val plain: String = value
        }

        fun main() {
            val first = Owner("first")
            val second = Owner("second")
            val unbound = Owner::delegated
            val bound = first::delegated
            println(::forward.getDelegate() === TopLevelDelegate)
            println(::plainTop.getDelegate() == null)
            println(unbound.getDelegate(first) === bound.getDelegate())
            println(unbound.getDelegate(first) !== unbound.getDelegate(second))
            println(Owner::plain.getDelegate(first) == null)
        }

        val forward: String by TopLevelDelegate
        val plainTop: String = "plain"
        """

        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\ntrue\ntrue\ntrue\n",
            moduleName: "PropertyReferenceGetDelegateExecution",
            allowDefaultStdlibLibrary: false,
            stdlibProfile: .minimal,
            frontendFlags: ["jobs=8", "sema-parallel", "codegen-parallel"]
        )
    }
}

@Suite
struct ExtensionSetterPropertySelectionTests {
    private let declarations = """
        interface Parent
        interface Child:Parent
        class Both:Child
        interface Left
        interface Right
        class Diamond:Left,Right
        var Parent.slot:Int get()=1; set(value){}
        var Child.slot:String get()="child"; set(value){}
        var Parent.readOnly:Int get()=1; set(value){}
        val Child.readOnly:Int get()=2
        var Parent.privateSlot:Int get()=1; set(value){}
        var Child.privateSlot:Int get()=2; private set(value){}
        var Parent?.nullableSlot:Int get()=1; set(value){}
        var Child?.nullableSlot:String get()="child"; set(value){}
        var Left.ambiguousSlot:Int get()=1; set(value){}
        var Right.ambiguousSlot:String get()="right"; set(value){}
        var Parent.callback:(Boolean)->Boolean get()={it}; set(value){}
        var Child.callback:(String)->String get()={it}; set(value){}
        fun <T> makeArray():Array<T> = null as Array<T>
        var Parent.items:Array<Int> get()=makeArray(); set(value){}
        var Child.items:Array<String> get()=makeArray(); set(value){}
        """

    @Test(arguments: [false, true])
    func ordinarySelectedSetterRetainsValueContext(imported: Bool) throws {
        let calls = """
            fun valid(x:Both, y:Parent, z:Both?) {
                x.slot="ok"
                y.slot=1
                z?.slot="ok"
                z.nullableSlot="ok"
                x.callback={ value -> value }
                x.items=makeArray()
            }
            """
        try withContext(imported: imported, consumer: calls) { context, prefix in
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            for (owner, name, count) in [
                ("Child", "slot", 2), ("Parent", "slot", 1),
                ("Child", "nullableSlot", 1), ("Child", "callback", 1), ("Child", "items", 1),
            ] {
                let getter = try selectedProperty(owner: owner, name: name, prefix: prefix, context: context)
                let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: getter))
                #expect(sema.bindings.callBindings.values.filter {
                    $0.chosenCallee == setter && $0.parameterMapping == [0: 0]
                }.count == count)
            }
        }
    }

    @Test(arguments: [false, true], [
        ("slot", "fun bad(x:Both){x.slot=1}", nil),
        ("slot", "fun bad(x:Both?){x?.slot=1}", nil),
        ("nullableSlot", "fun bad(x:Both?){x.nullableSlot=1}", nil),
        ("readOnly", "fun bad(x:Both){x.readOnly=1}", "KSWIFTK-SEMA-0014"),
        ("readOnly", "fun bad(x:Both?){x?.readOnly=1}", "KSWIFTK-SEMA-0014"),
        ("callback", "fun bad(x:Both){x.callback={ value:Boolean -> value }}", nil),
        ("items", "fun bad(x:Both){x.items=makeArray<Int>()}", nil),
        ("ambiguousSlot", "fun bad(x:Diamond){x.ambiguousSlot=1}", "KSWIFTK-SEMA-0003"),
    ] as [(String, String, String?)])
    func wrongValueOrReadonlyCannotPromoteOtherProperty(imported: Bool, scenario: (String, String, String?)) throws {
        let (name, source, diagnostic) = scenario
        try withContext(imported: imported, consumer: source) { context, prefix in
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(!errors.isEmpty, "\(source): \(context.diagnostics.diagnostics)")
            if let diagnostic { #expect(errors.contains { $0.code == diagnostic }) }
            let sema = try #require(context.sema)
            let disallowedOwners = name == "ambiguousSlot" ? ["Left", "Right"] : ["Parent"]
            for owner in disallowedOwners {
                let property = try selectedProperty(owner: owner, name: name, prefix: prefix, context: context)
                let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
                #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == setter })
            }
        }
    }

    @Test
    func selectedPrivateSetterRespectsSameFileAndSplitSourceVisibility() throws {
        let same = CompilerTestSupport.makeContextFromSource(
            declarations + "\nfun valid(x:Both){x.privateSlot=1}", includeStdlib: false
        )
        try runSema(same)
        try #require(!same.diagnostics.hasError, "\(same.diagnostics.diagnostics)")
        let selected = try selectedProperty(owner: "Child", name: "privateSlot", prefix: [], context: same)
        let sema = try #require(same.sema)
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: selected))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == setter })
        let split = CompilerTestSupport.makeContextFromSources([
            declarations,
            "fun bad(x:Both){x.privateSlot=1}\nfun badSafe(x:Both?){x?.privateSlot=1}",
        ], includeStdlib: false)
        try runSema(split)
        #expect(split.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0040" }.count == 2)
        try withContext(imported: true, consumer: """
            fun bad(x:Both){x.privateSlot=1}
            fun badSafe(x:Both?){x?.privateSlot=1}
            """) { context, _ in
            #expect(context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0040" }.count == 2)
        }
    }

    @Test(arguments: [false, true])
    func explicitImportOwnsSetterBeforeWildcardSpecificity(imported: Bool) throws {
        let declarations = [
            "package model\ninterface Parent\ninterface Child:Parent\nclass Both:Child",
            "package high\nimport model.Parent\nvar Parent.slot:Int get()=1; set(value){}",
            "package low\nimport model.Child\nvar Child.slot:String get()=\"low\"; set(value){}",
        ]
        let consumer = """
            package client
            import model.Both
            import high.slot
            import low.*
            fun direct(x:Both){x.slot=1}
            fun safe(x:Both?){x?.slot=1}
            """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(fqName: ["high", "slot"].map(context.interner.intern)))
            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
            #expect(sema.bindings.callBindings.values.filter {
                $0.chosenCallee == setter && $0.parameterMapping == [0: 0]
            }.count == 2)
        }
        if !imported {
            let context = CompilerTestSupport.makeContextFromSources(declarations + [consumer], includeStdlib: false)
            try runSema(context)
            try check(context)
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let inputs = try declarations.enumerated().map { index, source in
            let file = directory.appendingPathComponent("input\(index).kt")
            try source.write(to: file, atomically: true, encoding: .utf8)
            return file.path
        }
        let library = directory.appendingPathComponent("SetterTier.kklib")
        let options = CompilerOptions(moduleName: "SetterTier", inputs: inputs,
            outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        try #require(result.exitCode == 0, "\(result.diagnostics)")
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: consumer) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }

    private func selectedProperty(owner: String, name: String, prefix: [String], context: CompilationContext) throws -> SymbolID {
        let sema = try #require(context.sema)
        let interner = context.interner
        let nominal = try #require(sema.symbols.lookup(fqName: (prefix + [owner]).map(interner.intern)))
        return try #require(sema.symbols.lookupAll(fqName: (prefix + [name]).map(interner.intern)).first { property in
            guard let receiver = sema.symbols.extensionPropertyReceiverType(for: property),
                  case let .classType(cls) = sema.types.kind(of: sema.types.makeNonNullable(receiver))
            else { return false }
            return cls.classSymbol == nominal
        })
    }

    private func withContext(
        imported: Bool, consumer: String, check: (CompilationContext, [String]) throws -> Void
    ) throws {
        if !imported {
            let context = CompilerTestSupport.makeContextFromSource(declarations + "\n" + consumer, includeStdlib: false)
            try runSema(context)
            try check(context, [])
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("SetterSelection.kklib")
        try withTemporaryFile(contents: "package adapters\n" + declarations) { input in
            let options = CompilerOptions(moduleName: "SetterSelection", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: "package client\nimport adapters.*\n" + consumer) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context, ["adapters"])
        }
    }
}
#endif
