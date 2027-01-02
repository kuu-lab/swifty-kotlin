#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemberExtensionPropertyExecutionTests {
    @Test
    func importedGettersAndSettersCarryBothReceivers() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        func compile(_ source: String, module: String, emit: EmitMode, searchPaths: [String] = []) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt").path
            let output = directory.appendingPathComponent(module).path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(
                moduleName: module, inputs: [input], outputPath: output, emit: emit,
                searchPaths: searchPaths, target: defaultTargetTriple(),
                includeStdlib: emit == .executable, allowDefaultStdlibLibrary: false
            )
            let ctx = makeBackendTestContext(options: options)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            if emit == .executable { try LinkPhase().run(ctx) }
            return emit == .library ? output + ".kklib" : output
        }

        let library = try compile("""
        package properties
        open class Holder(protected val off: Int) {
            protected var stored: Int = 0
            fun readStored(): Int = stored
            val Int.score: Int get() = this + off
            var Int.total: Int
                get() = this + off + stored
                set(value) { stored = value - this - off }
        }
        """, module: "PropertyLibrary", emit: .library)
        let metadata = try Data(contentsOf: URL(fileURLWithPath: library + "/metadata.bin"))
        let property = try #require(MetadataDecoder().decode(metadata).first {
            $0.fqName == "properties.Holder.total"
        })
        #expect(property.isMemberExtension)

        let executable = try compile("""
        import properties.Holder
        class Derived : Holder(10) {
            fun use() {
                println(2.score)
                3.total = 20
                3.total += 4
                println(3.total)
                println(readStored())
            }
        }
        fun main() { Derived().use() }
        """, module: "PropertyConsumer", emit: .executable, searchPaths: [library])
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stdout == "12\n24\n11\n")
    }

}


@Suite
struct ImportedExtensionPropertyLexicalScopeTests {
    private static let provider = """
        package provider
        class Box(var value:Int)
        val Box.hidden: Int get() = value
        var Box.mutable: Int get() = value
            set(x) { value = x }
        class Owner {
            val Box.member: Int get() = value
            var Box.memberWrite: Int
                get() = value
                set(x) { value = x }
        }
        """

    private static func directClient(header: String, getter: String = "hidden", setter: String = "mutable") -> String {
        """
        \(header)
        fun direct(b:Box):Int = b.\(getter)
        fun safe(b:Box?):Int? = b?.\(getter)
        fun write(b:Box) { b.\(setter)=1 }
        fun writeSafe(b:Box?) { b?.\(setter)=1 }
        """
    }

    private static let scopeHelper = """
        fun <T,R> withBox(receiver:T, body:T.()->R):R = receiver.body()
        """
    private static let implicitClient = """
        fun readImplicit(b:Box):Int = withBox(b) { hidden }
        fun writeImplicit(b:Box) { withBox(b) { mutable=1 } }
        \(scopeHelper)
        """
    private static let memberClient = """
        package consumer
        import provider.Box
        import provider.Owner
        \(scopeHelper)
        fun memberRead(o:Owner,b:Box):Int = withBox(o) { b.member }
        fun memberWrite(o:Owner,b:Box) { withBox(o) { b.memberWrite=9 } }
        """

    @Test(arguments: [false, true])
    func topLevelPropertiesRequireLexicalImport(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PropertyProvider.kklib")
        let base = "package consumer\nimport provider.Box"
        let visible = base + "\nimport provider.hidden\nimport provider.mutable"
        let alias = base + "\nimport provider.hidden as visible\nimport provider.mutable as writable"
        try withTemporaryFile(contents: Self.provider) { provider in
            if imported {
                let options = CompilerOptions(moduleName: "PropertyProvider", inputs: [provider],
                    outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                try #require(result.exitCode == 0, "\(result.diagnostics)")
                try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
            }
            func context(_ input: String) -> CompilationContext {
                makeCompilationContext(inputs: imported ? [input] : [provider, input],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            }
            for source in [
                Self.directClient(header: visible),
                Self.directClient(header: alias, getter: "visible", setter: "writable"),
                Self.directClient(header: "package consumer\nimport provider.*"),
                Self.directClient(header: "package provider"),
            ] {
                try withTemporaryFile(contents: source) { input in
                    let ctx = context(input)
                    try runToKIR(ctx)
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    try checkAccessors(ctx, imported: imported)
                }
            }
            try withTemporaryFile(contents: visible + "\n" + Self.implicitClient) { input in
                let ctx = context(input)
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            }
            try withTemporaryFile(contents: Self.memberClient) { input in
                let ctx = context(input)
                try runToKIR(ctx)
                try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                try checkMemberAccessors(ctx, imported: imported)
            }
            for source in [Self.directClient(header: base), Self.directClient(header: alias)] {
                try withTemporaryFile(contents: source) { input in
                    let ctx = context(input)
                    try runSema(ctx)
                    #expect(ctx.errorDiagnostics.map(\.code).sorted() == [
                        "KSWIFTK-SEMA-0022", "KSWIFTK-SEMA-0022", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024",
                    ])
                }
            }
            try withTemporaryFile(contents: base + "\n" + Self.implicitClient) { input in
                let ctx = context(input)
                try runSema(ctx)
                #expect(ctx.errorDiagnostics.map(\.code).sorted() == ["KSWIFTK-SEMA-0013", "KSWIFTK-SEMA-0022"])
            }
        }
    }

    @Test(arguments: [false, true])
    func functionReceiverExtensionGettersEvaluateOnce(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("CallableProvider.kklib")
        try withTemporaryFile(contents: """
        package provider
        var count = 0
        val (() -> Int).name: Int get() = this()
        val (() -> Int).returnType: Int get() = this()
        val (() -> Int).parameters: Int get() = this()
        val (() -> Int).other: Int get() = this()
        fun make(): () -> Int { count++; return { 7 } }
        """) { provider in
            if imported {
                let options = CompilerOptions(moduleName: "CallableProvider", inputs: [provider],
                    outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                try #require(result.exitCode == 0, "\(result.diagnostics)")
                try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
            }
            try withTemporaryFile(contents: """
            package consumer
            import provider.*
            import provider.name as shown
            fun nameScore(): Int = make().name
            fun returnTypeScore(): Int = make().returnType
            fun parametersScore(): Int = make().parameters
            fun otherScore(): Int = make().other
            fun aliasScore(): Int = make().shown
            fun plainReference(): Int = make()()
            """) { input in
                let ctx = makeCompilationContext(inputs: imported ? [input] : [provider, input],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                try runToKIR(ctx)
                try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                let sema = try #require(ctx.sema)
                let kir = try #require(ctx.kir)
                let make = try #require(sema.symbols.lookupAll(fqName: ["provider", "make"].map(ctx.interner.intern)).first {
                    sema.symbols.functionSignature(for: $0) != nil
                })
                for (functionName, propertyName) in [
                    ("nameScore", "name"), ("returnTypeScore", "returnType"),
                    ("parametersScore", "parameters"), ("otherScore", "other"), ("aliasScore", "name")
                ] {
                    let id = try property(ctx, ["provider", propertyName])
                    let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: id))
                    #expect(sema.symbols.extensionPropertyReceiverType(for: id) != nil)
                    #expect((sema.symbols.importedProjectProvider(for: id) != nil) == imported)
                    let function = try #require(findAllKIRFunctions(in: kir).first {
                        ctx.interner.resolve($0.name) == functionName
                    })
                    let receivers = function.body.compactMap { instruction -> KIRExprID? in
                        guard case let .call(symbol, _, args, result, _, _, _, _) = instruction,
                              symbol == make, args.isEmpty else { return nil }
                        return result
                    }
                    #expect(receivers.count == 1)
                    let getterCalls = function.body.compactMap { instruction -> [KIRExprID]? in
                        guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                              symbol == getter else { return nil }
                        return args
                    }
                    #expect(getterCalls == [receivers])
                }
                let plain = try #require(findAllKIRFunctions(in: kir).first {
                    ctx.interner.resolve($0.name) == "plainReference"
                })
                #expect(plain.body.filter {
                    guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                    return symbol == make
                }.count == 1)
            }
        }
    }

    private func property(_ ctx: CompilationContext, _ fqn: [String]) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        return try #require(sema.symbols.lookupAll(fqName: fqn.map(ctx.interner.intern)).first {
            sema.symbols.symbol($0)?.kind == .property
        })
    }

    private func checkAccessors(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let hidden = try property(ctx, ["provider", "hidden"])
        let mutable = try property(ctx, ["provider", "mutable"])
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: hidden))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: mutable))
        for id in [hidden, mutable] {
            #expect((sema.symbols.importedProjectProvider(for: id) != nil) == imported)
            #expect(!sema.symbols.isImportedStdlibSymbol(id))
        }
        for (name, target, arity) in [
            ("direct", getter, 1), ("safe", getter, 1), ("write", setter, 2), ("writeSafe", setter, 2),
        ] {
            let function = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                return symbol == target && args.count == arity
            })
        }
    }

    private func checkMemberAccessors(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let member = try property(ctx, ["provider", "Owner", "member"])
        let mutable = try property(ctx, ["provider", "Owner", "memberWrite"])
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: member))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: mutable))
        for id in [member, mutable] {
            #expect(sema.symbols.memberExtensionOwnerSymbol(for: id) != nil)
            #expect(sema.symbols.symbol(id)?.flags.contains(.importedLibrary) == imported)
        }
        for (target, arity) in [(getter, 2), (setter, 3)] {
            #expect(findAllKIRFunctions(in: kir).contains { function in
                function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == target && args.count == arity
                }
            })
        }
    }

    @Test(arguments: [false, true])
    func actualBundledStringPropertyKeepsCompatibility(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ScopedStringStdlib.kklib")
        let catalog = try BundledStdlib.collectBundledStdlibSources()
        func addStringSources(_ ctx: CompilationContext) throws {
            for path in ["__bundled_kotlin/String.kt", "__bundled_kotlin/CharSequence.kt",
                         "__bundled_kswiftk/internal/RuntimePrimitives.kt"] {
                let file = try #require(catalog.first { $0.path == path })
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
        }
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "ScopedStringStdlib", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
            try addStringSources(producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/string-length-lexical-scope.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun <T:String> size(s:T):Int = s.length".utf8))
        if !imported { try addStringSources(ctx) }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let length = try property(ctx, ["kotlin", "length"])
        #expect(sema.symbols.importedProjectProvider(for: length) == nil)
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: length))
        let size = try #require(findAllKIRFunctions(in: kir).first { ctx.interner.resolve($0.name) == "size" })
        #expect(size.body.contains { instruction in
            guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
            return symbol == getter && args.count == 1
        })
    }


    @Test(arguments: [false, true])
    func explicitlyImportedGetterOutranksSamePackage(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = dir.appendingPathComponent("PropertyTierProvider.kklib")
        let base = """
            package provider
            class Box(val value:Int)
            val Box.marker: Int get() = value
            val Box.sameType: String get() = "package"
            interface Left
            interface Right
            class Both: Left, Right
            """
        let alternate = """
            package alternate
            import provider.Box
            val Box.marker: String get() = "alternate"
            val Box.sameType: String get() = "explicit"
            val provider.Left.ambig: String get() = "left"
            val provider.Right.ambig: String get() = "right"
            """
        let unrelated = """
            package unrelated
            class Other
            val Other.marker: String get() = "other"
            """
        let baseReads = """
            fun direct(b:Box):Int = b.marker
            fun safe(b:Box?):Int? = b?.marker
            """
        let importedReads = """
            fun direct(b:Box):String = b.marker
            fun safe(b:Box?):String? = b?.marker
            fun sameType(b:Box):String = b.sameType
            fun safeSameType(b:Box?):String? = b?.sameType
            """
        try withTemporaryFiles(contents: [base, alternate, unrelated]) { providers in
            if imported {
                let options = CompilerOptions(moduleName: "PropertyTierProvider", inputs: providers,
                    outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            func context(_ input: String) -> CompilationContext {
                makeCompilationContext(inputs: imported ? [input] : providers + [input],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            }
            for header in ["package provider", "package provider\nimport alternate.*",
                           "package provider\nimport unrelated.marker"] {
                try withTemporaryFile(contents: header + "\n" + baseReads) { input in
                    let ctx = context(input)
                    try runToKIR(ctx)
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    try checkGetterTier(ctx, expected: ["direct": ["provider", "marker"],
                                                       "safe": ["provider", "marker"]])
                }
            }
            try withTemporaryFile(contents: """
                package provider
                import alternate.marker as foreign
                fun direct(b:Box):Int = b.marker
                fun safe(b:Box?):String? = b?.foreign
                """) { input in
                let ctx = context(input)
                try runToKIR(ctx)
                try #require(!ctx.diagnostics.hasError)
                try checkGetterTier(ctx, expected: ["direct": ["provider", "marker"],
                                                   "safe": ["alternate", "marker"]])
            }
            try withTemporaryFile(contents: """
                package provider
                import alternate.ambig
                fun ambiguous(b:Both):String = b.ambig
                """) { input in
                let ctx = context(input)
                try runSema(ctx)
                // Existing ambiguity path diagnoses rather than binding a
                // first arbitrary property; this leaf does not change it.
                #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
                let sema = try #require(ctx.sema)
                let ast = try #require(ctx.ast)
                let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                    guard case let .memberCall(_, name, _, _, _) = expr,
                          ctx.interner.resolve(name) == "ambig"
                    else { return nil }
                    return ExprID(rawValue: Int32(index))
                }
                try #require(calls.count == 1)
                #expect(sema.bindings.callBinding(for: calls[0]) == nil)
                #expect(sema.bindings.exprType(for: calls[0]) == sema.types.errorType)
            }
            try withTemporaryFile(contents: """
                package provider
                import alternate.sameType
                fun sameType(b:Box):String = b.sameType
                fun safeSameType(b:Box?):String? = b?.sameType
                """) { input in
                let ctx = context(input)
                try runToKIR(ctx)
                try #require(!ctx.diagnostics.hasError)
                try checkGetterTier(ctx, expected: ["sameType": ["alternate", "sameType"],
                                                   "safeSameType": ["alternate", "sameType"]])
            }
            try withTemporaryFile(contents: "package provider\nimport alternate.marker\n" + baseReads) { input in
                let ctx = context(input)
                try runSema(ctx)
                #expect(ctx.errorDiagnostics.map(\.code).sorted() == ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0469"])
            }
            try withTemporaryFile(contents: "package provider\nimport alternate.marker\nimport alternate.sameType\n" + importedReads) { input in
                let ctx = context(input)
                try runToKIR(ctx)
                try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                try checkGetterTier(ctx, expected: [
                    "direct": ["alternate", "marker"], "safe": ["alternate", "marker"],
                    "sameType": ["alternate", "sameType"], "safeSameType": ["alternate", "sameType"],
                ])
            }
        }
    }

    private func checkGetterTier(_ ctx: CompilationContext, expected: [String: [String]]) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        var expectedGetterCounts: [SymbolID: Int] = [:]
        for (functionName, fqn) in expected {
            let selected = try property(ctx, fqn)
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: selected))
            expectedGetterCounts[getter, default: 0] += 1
            let receiver = try #require(sema.symbols.functionSignature(for: getter)?.receiverType)
            let function = try #require(findAllKIRFunctions(in: kir).first {
                ctx.interner.resolve($0.name) == functionName
            })
            #expect(function.body.filter { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                return symbol == getter && args.count == 1
                    && args.first.flatMap { kir.arena.exprType($0) }.map(sema.types.makeNonNullable)
                        == sema.types.makeNonNullable(receiver)
            }.count == 1)
        }
        for (getter, count) in expectedGetterCounts {
            let bindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == getter }
            #expect(bindings.count == count)
            #expect(bindings.allSatisfy { $0.parameterMapping.isEmpty })
        }
    }
}
#endif
