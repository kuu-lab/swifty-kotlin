@testable import CompilerCore
import JVMFrontend
import Testing

@Suite(.serialized)
struct CompanionBlocksAndExtensionsExecutionTests {
    @Test
    func blockMembersAndExtensionsExecuteThroughClassNames() throws {
        try compileAndRunKotlin(
            """
            var blockInitialized = false

            class BlockHost {
                companion {
                    val prefix = run { blockInitialized = true; "block:" }
                    fun value() = prefix + "member"
                }
            }

            class ExtensionHost
            companion val ExtensionHost.suffix = "extension"
            companion fun ExtensionHost.value() = "companion:"

            fun main() {
                println(BlockHost.value() + BlockHost.prefix)
                println(ExtensionHost.value() + ExtensionHost.suffix)
                println(blockInitialized)
            }
            """,
            expectedOutput: "block:memberblock:\ncompanion:extension\ntrue\n",
            moduleName: "CompanionBlocksAndExtensions",
            requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func companionBlocksAndCompanionObjectInitializeInOneScope() throws {
        try compileAndRunKotlin(
            """
            var initLog = ""
            private fun init(tag: String, value: String): String { initLog += tag; return value }

            class Mixed {
                companion { val beforeObject = init("A", "before") }
                companion object {
                    val objectValue = init("B", "object")
                    init { initLog += "I" }
                }
                companion { val afterObject = init("C", "after") }
            }

            fun main() {
                println(Mixed.objectValue)
                println(Mixed.beforeObject)
                println(Mixed.afterObject)
                println(initLog)
            }
            """,
            expectedOutput: "object\nbefore\nafter\nACBI\n",
            moduleName: "CompanionBlockWithObjectInitOrder",
            requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func companionBlocksInitializeSupertypeCompanionsFirst() throws {
        try compileAndRunKotlin(
            """
            var initOrder = ""

            open class Parent {
                companion {
                    val parentProp1: String = run { initOrder += "P1 "; "parent1" }
                    val parentProp2: String = run { initOrder += "P2 "; "parent2" }
                }
            }

            class Child : Parent() {
                companion {
                    val childProp1: String = run { initOrder += "C1 "; "child1" }
                    val childProp2: String = run { initOrder += "C2 "; "child2" }
                }
            }

            fun main() {
                println(Child.childProp1)
                println(initOrder)
            }
            """,
            expectedOutput: "child1\nP1 P2 C1 C2 \n",
            moduleName: "CompanionBlockSupertypeInitOrder",
            requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func enumCompanionBlockInitializesAfterEntries() throws {
        try compileAndRunKotlin(
            """
            var propertyInitLog = ""
            private fun initProperty(tag: String, value: String): String { propertyInitLog += tag; return value }

            enum class TriggeredByProperty(val value: String) {
                Entry(initProperty("1", "entry"));

                companion { val blockValue = initProperty("2", "block") }
            }

            fun main() {
                println(TriggeredByProperty.blockValue)
                println(propertyInitLog)
            }
            """,
            expectedOutput: "block\n12\n",
            moduleName: "EnumCompanionBlockAfterEntries",
            requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func enumEntriesTriggerCompanionBlockInitialization() throws {
        try compileAndRunKotlin(
            """
            var initOrder = ""

            enum class Foo(val f: String) {
                Alpha(run { initOrder += "1"; "alpha" });

                companion {
                    val blockProp: String = run { initOrder += "2"; "block" }
                }
            }

            fun main() {
                println(Foo.entries)
                println(initOrder)
            }
            """,
            expectedOutput: "[Alpha]\n12\n",
            moduleName: "EnumEntriesTriggerCompanionBlock",
            requireNoCompilerDiagnostics: true
        )
    }
}

@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation

@Suite
struct ExplicitExtensionGetterAmbiguityTests {
    @Test(arguments: [false, true], [false, true])
    func ordinaryTopLevelPropertyAmbiguityIsTerminal(imported: Bool, ambiguous: Bool) throws {
        let alpha = """
            package alpha
            val Char.code:String get()="alpha"
            val Char.mark:String get()="alpha"
            val Char.same:String get()="alpha"
            val Any.wide:Int get()=1
            val Char.wide:String get()="alpha"
            """
        let beta = """
            package beta
            val Char.code:Int get()=2
            val Char.mark:Int get()=2
            val Char.same:String get()="beta"
            val Any.wide:Int get()=2
            """
        let client = """
            package client
            import alpha.*
            import beta.*
            """ + "\n" + (ambiguous ? """
            fun a(c:Char):Int = c.code
            fun b(c:Char):String = c.code
            fun c(c:Char) = c.code
            fun d(c:Char):Int = c.mark
            fun e(c:Char):String = c.mark
            fun f(c:Char) = c.mark
            fun g(c:Char):String = c.same
            fun h(c:Char) = c.same
            fun i(c:Char?):String? = c?.mark
            """ : """
            import alpha.code as firstCode
            import beta.mark as secondMark
            fun a(c:Char):String = c.firstCode
            fun b(c:Char):Int = c.secondMark
            fun c(c:Char):String = c.wide
            fun d(c:Char?):String? = c?.wide
            class Box(val mark:String)
            val Box.mark:Int get()=1
            fun member(x:Box):String=x.mark
            """)
        func check(_ context: CompilationContext) throws {
            try runSema(context)
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let reads = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
                switch expression {
                case .memberCall, .safeMemberCall: return ExprID(rawValue: Int32(index))
                default: return nil
                }
            }
            #expect(reads.count == (ambiguous ? 9 : 5))
            if ambiguous {
                #expect(context.errorDiagnostics.count == 9)
                for id in reads {
                    let range = try #require(ast.arena.exprRange(id))
                    #expect(context.errorDiagnostics.contains {
                        $0.code == "KSWIFTK-SEMA-0003" && $0.primaryRange.map(range.contains) == true
                    })
                    #expect(sema.bindings.identifierSymbol(for: id) == nil)
                    #expect(sema.bindings.callBinding(for: id) == nil)
                    #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
                }
            } else {
                try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                let expected = ["alpha.code.$get", "beta.mark.$get", "alpha.wide.$get", "alpha.wide.$get"]
                let expectedTypes = [sema.types.stringType, sema.types.intType, sema.types.stringType,
                                     sema.types.makeNullable(sema.types.stringType)]
                for (id, pair) in zip(reads, zip(expected, expectedTypes)) {
                    let binding = try #require(sema.bindings.callBinding(for: id))
                    #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(context.interner.resolve).joined(separator: ".") == pair.0)
                    #expect(binding.parameterMapping.isEmpty)
                    #expect(sema.bindings.exprType(for: id) == pair.1)
                }
                let member = try #require(reads.last)
                let property = try #require(sema.bindings.identifierSymbol(for: member))
                #expect(sema.symbols.symbol(property)?.fqName.map(context.interner.resolve) == ["client", "Box", "mark"])
                #expect(sema.bindings.exprType(for: member) == sema.types.stringType)
                try BuildKIRPhase().run(context)
                try LoweringPhase().run(context)
                #expect(!context.diagnostics.hasError)
            }
        }
        if !imported {
            try withTemporaryFiles(contents: [alpha, beta, client]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths,
                    includeStdlib: false, allowDefaultStdlibLibrary: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for (name, source) in [("Alpha", alpha), ("Beta", beta)] {
            let library = directory.appendingPathComponent(name + ".kklib")
            try withTemporaryFile(contents: source) { input in
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: name, inputs: [input], outputPath: library.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        try withTemporaryFile(contents: client) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }
}

@Suite
struct ImplicitCharCodeDeclarationTests {
    @Test(arguments: [false, true], [false, true])
    func ordinaryPropertyOwnsImplicitCharRead(imported: Bool, aliased: Bool) throws {
        let name = aliased ? "renamed" : "code"
        let declarations = """
            package adapters
            val Char.\(name): String get() = "ordinary"
            """
        let importLine = aliased ? "import adapters.renamed as code" : "import adapters.code"
        let client = """
            package client
            \(importLine)
            class Other
            fun <T,R> use(x:T, block:T.()->R):R = x.block()
            fun Char.implicit():String = code
            fun explicit(c:Char):String = c.code
            fun Char.outer(x:Other):String = use(x) { code }
            fun active(c:Char):String = use(c) { code }
            """
        func check(_ context: CompilationContext) throws {
            try runToKIR(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(fqName: ["adapters", name].map(context.interner.intern)))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == getter }
            #expect(bindings.count == 4)
            let implicitReads = bindings.keys.filter {
                sema.bindings.implicitReceiverMemberReceiverType(for: $0) == sema.types.charType
            }
            #expect(implicitReads.count == 3)
            #expect(implicitReads.allSatisfy { sema.bindings.identifierSymbol(for: $0) == property })
            #expect(bindings.keys.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
            #expect(bindings.values.allSatisfy { $0.parameterMapping.isEmpty })
            #expect(bindings.keys.filter { sema.bindings.implicitReceiverOuterReceiver(for: $0) != nil }.count == 1)
            let kir = try #require(context.kir)
            let calls = findAllKIRFunctions(in: kir).flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, args, result, _, _, _, _) = instruction,
                      symbol == getter else { return nil }
                #expect(result.flatMap { kir.arena.exprType($0) } == sema.types.stringType)
                return args
            }
            #expect(calls.count == 4)
            #expect(calls.allSatisfy { args in
                args.count == 1 && kir.arena.exprType(args[0]) == sema.types.charType
            })
        }

        if !imported {
            try withTemporaryFiles(contents: [declarations, client]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("CharCodeProperty.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: "CharCodeProperty", inputs: [input], outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: client) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }

    @Test(arguments: [false, true], [false, true])
    func ordinarySingleReceiverCodeGettersUseRankAndAmbiguity(imported: Bool, ranked: Bool) throws {
        let alpha = """
            package alpha
            val Char.code: String get() = "alpha"
            """
        let beta = """
            package beta
            val \(ranked ? "Any" : "Char").code: \(ranked ? "Int" : "String") get() = \(ranked ? "42" : "\"beta\"")
            """
        let client = """
            package consumer
            import alpha.*
            import beta.*
            fun Char.implicit():\(ranked ? "String" : "Int") = code
            """
        func check(_ context: CompilationContext) throws {
            try runSema(context)
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let name = context.interner.intern("code")
            let reads = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .nameRef(n, _) = expr, n == name else { return nil }
                return ExprID(rawValue: Int32(index))
            }
            try #require(reads.count == 1)
            let id = try #require(reads.first)
            if ranked {
                try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                let property = try #require(sema.symbols.lookup(fqName: ["alpha", "code"].map(context.interner.intern)))
                let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
                #expect(sema.bindings.identifierSymbol(for: id) == property)
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == getter)
                #expect(sema.bindings.callBinding(for: id)?.parameterMapping.isEmpty == true)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                #expect(sema.bindings.implicitReceiverMemberReceiverType(for: id) == sema.types.charType)
                try BuildKIRPhase().run(context)
                try LoweringPhase().run(context)
                #expect(!context.diagnostics.hasError)
            } else {
                let range = try #require(ast.arena.exprRange(id))
                #expect(context.errorDiagnostics.count == 1)
                #expect(context.errorDiagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-0003" && $0.primaryRange.map(range.contains) == true
                })
                #expect(sema.bindings.identifierSymbol(for: id) == nil)
                #expect(sema.bindings.callBinding(for: id) == nil)
                #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
            }
        }
        if !imported {
            try withTemporaryFiles(contents: [alpha, beta, client]) { paths in
                try check(CompilerTestSupport.makeCompilationContext(inputs: paths,
                    includeStdlib: false, allowDefaultStdlibLibrary: false))
            }
            return
        }
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for (name, source) in [("Alpha", alpha), ("Beta", beta)] {
            let library = directory.appendingPathComponent(name + ".kklib")
            try withTemporaryFile(contents: source) { input in
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: name, inputs: [input], outputPath: library.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
                ))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        try withTemporaryFile(contents: client) { input in
            try check(CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false))
        }
    }

    @Test(arguments: [false, true])
    func unrelatedOrUnimportedExtensionPreservesCompatibility(importedWrongReceiver: Bool) throws {
        let declaration = importedWrongReceiver
            ? "package adapters; class Other; val Other.code:String get()=\"unrelated\""
            : "package adapters; val Char.code:String get()=\"hidden\""
        let importLine = importedWrongReceiver ? "import adapters.code\n" : ""
        try withTemporaryFiles(contents: [declaration, """
            package client
            \(importLine)fun Char.read():Int = code
            fun explicit(c:Char):Int = c.code
            fun first():Int = '\\u0000'.read()
            fun last():Int = '\\uFFFF'.read()
            """]) { paths in
            let context = CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false)
            try runToKIR(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(fqName: ["adapters", "code"].map(context.interner.intern)))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == getter })
        }
    }

    @Test
    func nullableCompatibilityStillRequiresSafeAccess() throws {
        let context = CompilerTestSupport.makeContextFromSource(
            "fun Char?.read():Int = code", includeStdlib: false
        )
        try runSema(context)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0026"
        })
    }

}
