@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImportedMethodDispatchTests {
    @Test
    func overloadsDispatchThroughGenericVtableAcrossLibraries() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        func compile(
            _ source: String, module: String, outputName: String, emit: EmitMode,
            imports: [String] = [], linkLibraries: [String] = []
        ) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt")
            let output = directory.appendingPathComponent(outputName).path
            try source.write(to: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(
                moduleName: module, inputs: [input.path], outputPath: output,
                emit: emit, searchPaths: imports, libraryPaths: [directory.path],
                linkLibraries: linkLibraries, target: .hostDefault(),
                optLevel: .O0,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }

        let base = try compile(
            """
            package routes

            open class Router<T> {
                open fun route(value: T): String = "base generic"
                open fun route(value: T, count: Int): String = "base extra"
            }

            fun marker(value: Int): String = "base marker"
            """,
            module: "RouterBase", outputName: "libRouterBase", emit: .library
        )
        let payload = try compile(
            """
            package routes

            class Payload
            fun marker(value: Payload): String = "payload marker"
            """,
            module: "RouterPayload", outputName: "libRouterPayload", emit: .library
        )
        let executable = try compile(
            """
            import routes.Payload
            import routes.Router
            import routes.marker

            class LocalRouter<T> : Router<T>() {
                override fun route(value: T): String = "local generic"
                override fun route(value: T, count: Int): String = "local extra"
            }

            fun verify(actual: String, expected: String) {
                val match = if (actual == expected) actual else null
                match!!
            }

            fun dispatch(router: Router<Payload>) {
                verify(router.route(Payload()), "local generic")
                verify(router.route(Payload(), 7), "local extra")
            }

            fun main() {
                verify(marker(7), "base marker")
                verify(marker(Payload()), "payload marker")
                dispatch(LocalRouter<Payload>())
            }
            """,
            module: "RouterConsumer", outputName: "router-consumer", emit: .executable,
            imports: [base, payload], linkLibraries: ["RouterBase", "RouterPayload"]
        )
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
    }

    @Test(arguments: [0, 2])
    func separatelyProducedSubclassesRetainInheritedVtableEntries(level: Int) throws {
        try verifySeparateSubclassArtifacts(level: try #require(OptimizationLevel(rawValue: level)), execute: false)
    }

    @Test(arguments: [0, 2])
    func separatelyProducedSubclassesExecuteInheritedMethods(level: Int) throws {
        try verifySeparateSubclassArtifacts(level: try #require(OptimizationLevel(rawValue: level)), execute: true)
    }

    private func verifySeparateSubclassArtifacts(level: OptimizationLevel, execute: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        func compile(_ source: String, module: String, emit: EmitMode, imports: [String] = []) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt")
            let output = directory.appendingPathComponent(module).path
            try source.write(to: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(moduleName: module, inputs: [input.path], outputPath: output,
                emit: emit, searchPaths: imports, target: .hostDefault(), optLevel: level,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }
        func metadata(_ path: String) throws -> [MetadataRecord] {
            MetadataDecoder().decode(try Data(contentsOf: URL(fileURLWithPath: path + "/metadata.bin")))
        }
        func slots(_ records: [MetadataRecord], owner: String) throws -> [Substring] {
            let record = try #require(records.first { $0.fqName == owner })
            let wire = try #require(record.vtableSlots)
            #expect(wire.hasPrefix("v2:"))
            return wire.dropFirst(3).split(separator: "|")
        }
        let baseSource = """
            package inherited
            open class Base {
                open fun prior(): Int = 1
                open fun added(): Int = 2
                open val inheritedProperty: Int get() = 4
                open fun changed(): Int = 3
                private fun hidden(): Int = 9
            }
            """
        let childSource = """
            package inherited
            open class Child : Base() {
                override fun changed(): Int = 5
                open fun marker(): Int = 123
            }
            """
        let grandchildSource = """
            package inherited
            class Grandchild : Child()
            """
        let consumerSource = """
            package inherited
            fun verify(value: Int, expected: Int) {
                val correct = if (value == expected) "yes" else null
                correct!!
            }
            fun probe(base: Base) {
                verify(base.prior(), 1)
                verify(base.added(), 2)
                verify(base.inheritedProperty, 4)
                verify(base.changed(), 5)
            }
            fun main() {
                val child = Child()
                val grandchild = Grandchild()
                probe(child)
                probe(grandchild)
                verify(child.marker(), 123)
                verify(grandchild.marker(), 123)
            }
            """
        let base = try compile(baseSource, module: "Base", emit: .library)
        let child = try compile(childSource, module: "Child", emit: .library, imports: [base])
        let grandchild = try compile(grandchildSource, module: "Grandchild", emit: .library, imports: [base, child])
        let baseSlots = try slots(metadata(base), owner: "inherited.Base")
        let childRecords = try metadata(child), grandchildRecords = try metadata(grandchild)
        let childSlots = try slots(childRecords, owner: "inherited.Child")
        let grandchildSlots = try slots(grandchildRecords, owner: "inherited.Grandchild")
        var requiredSlots = Set<Int>()
        for name in ["inherited.Base.prior#", "inherited.Base.added#", "pget:inherited.Base.inheritedProperty@"] {
            let row = try #require(baseSlots.first { $0.hasPrefix(name) })
            #expect(childSlots.contains(row))
            #expect(grandchildSlots.contains(row))
            requiredSlots.insert(try #require(row.split(separator: "@").last.flatMap { Int($0) }))
        }
        for name in ["inherited.Child.changed#", "inherited.Child.marker#"] {
            let row = try #require(childSlots.first { $0.hasPrefix(name) })
            #expect(grandchildSlots.contains(row))
            requiredSlots.insert(try #require(row.split(separator: "@").last.flatMap { Int($0) }))
        }
        #expect(!childRecords.contains { $0.fqName.hasPrefix("inherited.Base.") })
        #expect(!grandchildRecords.contains { $0.fqName.hasPrefix("inherited.Base.") || $0.fqName.hasPrefix("inherited.Child.") })
        if !execute {
            let input = directory.appendingPathComponent("ConsumerStructural.kt")
            try consumerSource.write(to: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(moduleName: "ConsumerStructural", inputs: [input.path],
                outputPath: directory.appendingPathComponent("consumer-structural").path,
                emit: .object, searchPaths: [base, child, grandchild], target: .hostDefault(), optLevel: level,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let ctx = CompilationContext(options: options, sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            try CompilerTestSupport.runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let kir = try #require(ctx.kir)
            let main = try #require(kir.arena.declarations.compactMap { entry -> KIRFunction? in
                guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "main" else { return nil }
                return function
            }.first)
            var constants: [KIRExprID: Int] = [:], registrations: [KIRExprID: Set<Int>] = [:]
            for instruction in main.body {
                if case let .constValue(result, .intLiteral(value)) = instruction { constants[result] = Int(value) }
                if case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                   ctx.interner.resolve(callee) == "__kk_object_register_vtable_method", arguments.count == 3,
                   let slot = constants[arguments[1]] {
                    registrations[arguments[0], default: []].insert(slot)
                }
            }
            #expect(registrations.values.filter { requiredSlots.isSubset(of: $0) }.count == 2)
            return
        }
        let executable = try compile(consumerSource, module: "Consumer", emit: .executable, imports: [base, child, grandchild])
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0, "Separate execution stderr: \(result.stderr)")
        let monolithic = [baseSource, childSource, grandchildSource, consumerSource].enumerated().map { index, source in
            index == 0 ? source : source.replacingOccurrences(of: "package inherited\n", with: "")
        }.joined(separator: "\n")
        let direct = try compile(monolithic, module: "Monolithic", emit: .executable)
        let directResult = try CommandRunner.run(executable: direct, arguments: [])
        #expect(directResult.exitCode == 0, "Monolithic execution stderr: \(directResult.stderr)")
    }

    @Test
    func boundImportedVarargReferencesKeepOrdinaryVirtualDispatch() throws {
        try verifyBoundVarargReferences(level: .O0, execute: false)
    }

    @Test(arguments: [0, 2])
    func boundImportedVarargReferencesExecuteOverrides(level: Int) throws {
        try verifyBoundVarargReferences(level: try #require(OptimizationLevel(rawValue: level)), execute: true)
    }

    private func verifyBoundVarargReferences(level: OptimizationLevel, execute: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let producer = """
        package importedwords
        open class BaseWords {
            open fun take(vararg values: String): String = "base:" + values.size
            open fun fail(vararg values: String): String = "base"
        }
        class DerivedWords : BaseWords() {
            override fun take(vararg values: String): String = "derived:" + values.size
            override fun fail(vararg values: String): String { val value: String? = null; return value!! }
        }
        interface WordSink { fun insert(vararg values: String): String }
        class DerivedSink : WordSink {
            override fun insert(vararg values: String): String = "interface:" + values.size
        }
        class FinalWords { fun take(vararg values: String): String = "final:" + values.size }
        fun BaseWords.extensionTake(vararg values: String): String = "extension:" + values.size
        fun top(vararg values: String): String = "top:" + values.size
        """
        let consumer = """
        import importedwords.*
        var receiverCount = 0
        var argumentCount = 0
        fun receiver(): BaseWords { receiverCount += 1; return DerivedWords() }
        fun argument(): String { argumentCount += 1; return "a" }
        fun classScalar(): String { val f: (String) -> String = receiver()::take; return f(argument()) }
        fun classPacked(a: Array<out String>): String { val f: (Array<out String>) -> String = receiver()::take; return f(a) }
        fun interfaceScalar(r: WordSink): String { val f: (String) -> String = r::insert; return f("a") }
        fun interfacePacked(r: WordSink, a: Array<out String>): String { val f: (Array<out String>) -> String = r::insert; return f(a) }
        fun throwing(r: BaseWords): String {
            val f: (String) -> String = r::fail
            try { f("a"); return "missed" } catch (failure: Throwable) { return "caught" }
        }
        fun finalScalar(r: FinalWords): String { val f: (String) -> String = r::take; return f("a") }
        fun finalUnbound(r: FinalWords, a: Array<out String>): String { val f: (FinalWords, Array<out String>) -> String = FinalWords::take; return f(r, a) }
        fun extensionScalar(r: BaseWords): String { val f: (String) -> String = r::extensionTake; return f("a") }
        fun topScalar(): String { val f: (String) -> String = ::top; return f("a") }
        fun verify(actual: String, expected: String) {
            val match = if (actual == expected) actual else null
            match!!
        }
        fun main() {
            verify(classScalar(), "derived:1")
            verify(classPacked(Array<String>(2) { "a" }), "derived:2")
            verify(receiverCount.toString(), "2")
            verify(argumentCount.toString(), "1")
            verify(interfaceScalar(DerivedSink()), "interface:1")
            verify(interfacePacked(DerivedSink(), Array<String>(2) { "a" }), "interface:2")
            verify(throwing(DerivedWords()), "caught")
            verify(finalScalar(FinalWords()), "final:1")
            verify(finalUnbound(FinalWords(), Array<String>(2) { "a" }), "final:2")
            verify(extensionScalar(DerivedWords()), "extension:1")
            verify(topScalar(), "top:1")
        }
        """
        let monolithic = producer + "\n" + consumer.replacingOccurrences(of: "import importedwords.*\n", with: "")
        func options(_ source: String, module: String, emit: EmitMode, imports: [String] = []) throws -> CompilerOptions {
            let input = directory.appendingPathComponent(module + ".kt")
            try source.write(to: input, atomically: true, encoding: .utf8)
            return CompilerOptions(
                moduleName: module, inputs: [input.path], outputPath: directory.appendingPathComponent(module).path,
                emit: emit, searchPaths: imports, target: .hostDefault(), optLevel: level,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
        }
        let producerOptions = try options(producer, module: "VarargWords", emit: .library)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: producerOptions), context: "VarargWords")
        let library = producerOptions.outputPath + ".kklib"
        if execute {
            for (name, source, imports) in [("Monolithic", monolithic, [String]()), ("Consumer", consumer, [library])] {
                let executable = try options(source, module: name, emit: .executable, imports: imports)
                try assertCompilationSucceeded(makeTestDriver().runForTesting(options: executable), context: name)
                let result = try CommandRunner.run(executable: executable.outputPath, arguments: [])
                #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
            }
            return
        }

        let expected = [
            "importedwords.BaseWords.take": 2,
            "importedwords.BaseWords.fail": 1,
            "importedwords.WordSink.insert": 2,
        ]
        for (name, source, imports) in [("SourceKIR", monolithic, [String]()), ("ImportedKIR", consumer, [library])] {
            let context = CompilationContext(
                options: try options(source, module: name, emit: .kirDump, imports: imports),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try CompilerTestSupport.runToLowering(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let kir = try #require(context.kir)
            let sema = try #require(context.sema)
            var virtualCalls: [String: Int] = [:]
            for declaration in kir.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                let functionName = context.interner.resolve(function.name)
                let ownerName = sema.symbols.symbol(function.symbol)?.fqName.first.map(context.interner.resolve)
                guard functionName.hasPrefix("kk_lambda_")
                    || ownerName?.hasPrefix("kk_function_virtual_thunk_") == true
                else { continue }
                for instruction in function.body {
                    switch instruction {
                    case let .virtualCall(symbol?, _, receiver, arguments, _, canThrow, _, dispatch):
                        let callee = try #require(sema.symbols.symbol(symbol))
                        let fqName = callee.fqName.map(context.interner.resolve).joined(separator: ".")
                        guard expected[fqName] != nil else { continue }
                        let receiverType = try #require(kir.arena.exprType(receiver))
                        let receiverOwner = try #require(sema.symbols.parentSymbol(for: symbol))
                        guard case let .classType(nominal) = sema.types.kind(of: sema.types.makeNonNullable(receiverType))
                        else { Issue.record("Expected a nominal callable-reference receiver"); continue }
                        #expect(nominal.classSymbol == receiverOwner)
                        #expect(arguments.count == 1)
                        #expect(canThrow)
                        if fqName.contains(".WordSink.") {
                            guard case .itableDynamic = dispatch else { Issue.record("Expected the selected interface slot"); continue }
                        } else {
                            guard case .vtable = dispatch else { Issue.record("Expected the selected class slot"); continue }
                        }
                        if !imports.isEmpty {
                            #expect(sema.symbols.importedProjectProvider(for: symbol) != nil)
                        }
                        virtualCalls[fqName, default: 0] += 1
                    case let .call(symbol?, _, _, _, _, _, _, _):
                        let fqName = sema.symbols.symbol(symbol)?.fqName.map(context.interner.resolve).joined(separator: ".")
                        #expect(fqName.map { expected[$0] == nil } ?? true,
                                "A typed adapter must not call the selected base implementation directly")
                    default:
                        continue
                    }
                }
            }
            #expect(virtualCalls == expected, "\(name): \(virtualCalls)")
        }
    }

    @Test
    func dependencySlotReferencesRequireCurrentProjectMemberProvenance() {
        let symbols = SymbolTable(), interner = StringInterner(), types = TypeSystem()
        func method(_ package: String, imported: Bool, compact: Bool, stdlib: Bool = false) -> SymbolID {
            let ownerName = [package, "Base"].map(interner.intern)
            let owner = symbols.define(kind: .class, name: ownerName[1], fqName: ownerName, declSite: nil, visibility: .public)
            let name = interner.intern("call")
            let id = symbols.define(kind: .function, name: name, fqName: ownerName + [name], declSite: nil,
                visibility: .public, flags: imported ? [.synthetic, .importedLibrary] : [.synthetic])
            symbols.setParentSymbol(owner, for: id)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: id)
            if compact {
                symbols.setImportedMemberIndexShape(.init(arity: 0, receiverOwnerFQName: ownerName), for: id)
            }
            if stdlib { symbols.markImportedStdlibSymbol(id) }
            return id
        }
        let project = method("project", imported: true, compact: true)
        let official = method("official", imported: true, compact: false)
        let stdlib = method("stdlib", imported: true, compact: true, stdlib: true)
        let local = method("local", imported: false, compact: true)
        let propertyName = ["project", "Base", "value"].map(interner.intern)
        let property = symbols.define(kind: .property, name: propertyName[2], fqName: propertyName, declSite: nil,
            visibility: .public, flags: [.synthetic, .importedLibrary, .mutable])
        symbols.setImportedMemberIndexShape(.init(arity: 0, receiverOwnerFQName: Array(propertyName.dropLast())), for: property)
        let getter = SyntheticSymbolScheme.propertyAccessorSymbol(for: property, kind: .getter)
        let setter = SyntheticSymbolScheme.propertyAccessorSymbol(for: property, kind: .setter)
        let wire = MetadataEncoder().serializeVTableSlots(
            [project: 1, official: 4, stdlib: 5, local: 6, getter: 2, setter: 3],
            symbols: symbols, interner: interner, includedSymbolIDs: [])
        #expect(wire == "v2:project.Base.call#0#0@1|pget:project.Base.value@2|pset:project.Base.value@3")
    }
}
