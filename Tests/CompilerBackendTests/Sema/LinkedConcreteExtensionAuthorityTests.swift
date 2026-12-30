@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedConcreteExtensionAuthorityTests {
    @Test func samePackageUserBodyRemainsSeparateFromLinkedFallback() throws {
        let path = "/virtual/ArrayCValues.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let userFile = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop

            public fun ByteArray.toCValues(): CValues<ByteVar> = this as CValues<ByteVar>
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let array = try #require(ctx.symbol("kotlin.ByteArray"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: array, args: [], nullability: .nonNull)))
        let name = ["kotlinx", "cinterop", "toCValues"].map(ctx.interner.intern)
        let matches = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        let authored = try #require(matches.first {
            sema.symbols.symbol($0)?.declSite?.start.file == userFile
        })
        #expect(!sema.symbols.isSyntheticStubSymbol(authored))
        #expect(sema.symbols.externalLinkName(for: authored) == nil)
        let runtime = try #require(matches.first {
            sema.symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues"
        })
        #expect(runtime != authored)
        #expect(sema.symbols.isSyntheticStubSymbol(runtime))
    }

    @Test func projectFunctionKeepsActualProducerLinkBesideRuntimeFallback() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ProjectConversion.kklib")
        let path = "/virtual/project-conversion.kt"
        let producer = makeCompilationContext(inputs: [path], moduleName: "ProjectConversion",
            emit: .library, outputPath: library.path, includeStdlib: false)
        _ = producer.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package kotlinx.cinterop

            public fun ByteArray.toCValues(): CValues<ByteVar> = this as CValues<ByteVar>
            """.utf8))
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with:
            Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
        let authored = records.filter {
            $0.fqName == "kotlinx.cinterop.toCValues" && $0.receiverOwnerFQName == "kotlin.ByteArray"
        }
        try #require(authored.count == 1)
        let producerLink = authored[0].externalLinkName ?? authored[0].mangledName
        #expect(producerLink != "kk_byteArray_toCValues")

        let consumerPath = "/virtual/project-consumer.kt"
        let consumer = makeCompilationContext(inputs: [consumerPath], searchPaths: [library.path],
            includeStdlib: false)
        _ = consumer.sourceManager.addFile(path: consumerPath, contents: Data("fun marker(): Int = 1".utf8))
        try runSema(consumer)
        try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
        let sema = try #require(consumer.sema)
        let array = try #require(consumer.symbol("kotlin.ByteArray"))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: array, args: [], nullability: .nonNull)))
        let name = ["kotlinx", "cinterop", "toCValues"].map(consumer.interner.intern)
        let matches = sema.symbols.lookupAll(fqName: name).filter {
            sema.symbols.functionSignature(for: $0)?.receiverType == receiver
        }
        let imported = try #require(matches.first {
            sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == true
        })
        #expect(!sema.symbols.isImportedStdlibSymbol(imported))
        #expect(sema.symbols.externalLinkName(for: imported) == producerLink)
        let runtime = try #require(matches.first {
            sema.symbols.externalLinkName(for: $0) == "kk_byteArray_toCValues"
        })
        #expect(runtime != imported)
        #expect(sema.symbols.isSyntheticStubSymbol(runtime))
    }

}


@Suite
struct ImplicitContextualExtensionTierTests {
    private static let provider = """
        package provider
        class Outer
        interface Left
        interface Right
        class Inner: Left, Right
        fun Outer.choose(value: Int): Int = value
        fun Inner.choose(value: String): String = value
        fun Outer.callback(block: (Int)->Int): Int = block(5)
        fun Inner.callback(value: Int): Int = value
        fun Outer.named(count:Int, callback:(Int)->Int):Int = callback(count)
        fun Inner.named(callback:Int, count:(Int)->Int):Int = count(callback)
        fun Outer.anyCallback(block: ()->Int): Int = block()
        fun Inner.anyCallback(value: Any): String = "any"
        fun Outer.genericCallback(block: ()->Int): Int = block()
        fun <T> Inner.genericCallback(value: T): String = "generic"
        fun interface Action { fun run(): Int }
        fun Outer.samCallback(block: ()->Int): Int = block()
        fun Inner.samCallback(value: Action): String = "sam"
        fun Outer.stringCallback(block:(Int)->Int):Int = block(7)
        fun Inner.stringCallback(value:String):String = value
        fun Outer.ambiguous(block:()->Int):Int = block()
        fun Left.ambiguous(block:()->Int):Int = block()
        fun Right.ambiguous(block:()->Int):Int = block()
        fun Outer.invalidBody(block:(Int)->Int):Int = block(5)
        fun Inner.invalidBody(block:(Int)->String):Int = 0
        """
    private static let client = """
        package consumer
        import provider.Outer
        import provider.Inner
        import provider.choose
        import provider.callback
        import provider.named
        import provider.anyCallback
        import provider.genericCallback
        import provider.samCallback
        import provider.stringCallback
        import provider.ambiguous
        import provider.invalidBody
        fun <T,R> scoped(receiver:T, body:T.()->R):R = receiver.body()
        fun check1(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { choose(1) } }
        fun check2(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { callback { it+1 } } }
        fun check3(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { named(callback={it+1}, count=2) } }
        fun control1(o:Outer,i:Inner):String = scoped(o) { scoped(i) { choose("inner") } }
        fun control2(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { callback(2) } }
        fun control3(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { named(callback=2,count={it+1}) } }

        fun check4(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { stringCallback { it+1 } } }
        fun anyControl(o:Outer,i:Inner):String = scoped(o) { scoped(i) { anyCallback { 4 } } }
        fun genericControl(o:Outer,i:Inner):String = scoped(o) { scoped(i) { genericCallback { 4 } } }
        fun samControl(o:Outer,i:Inner):String = scoped(o) { scoped(i) { samCallback { 4 } } }
        """
    private static let invalid = """
        package consumer
        import provider.Outer
        import provider.Inner
        import provider.choose
        import provider.callback
        import provider.named
        import provider.anyCallback
        import provider.genericCallback
        import provider.samCallback
        import provider.stringCallback
        import provider.ambiguous
        import provider.invalidBody
        fun <T,R> scoped(receiver:T, body:T.()->R):R = receiver.body()
        fun ambiguousCall(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { ambiguous { 4 } } }
        fun badBody(o:Outer,i:Inner):Int = scoped(o) { scoped(i) { invalidBody { it+1 } } }
        """

    @Test(arguments: [false, true])
    func nearerScalarCannotBlockOuterContextualLambda(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ImplicitContextualProvider.kklib")
        try withTemporaryFile(contents: Self.provider) { provider in
            if imported {
                let options = CompilerOptions(moduleName: "ImplicitContextualProvider", inputs: [provider],
                    outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                    includeStdlib: false, allowDefaultStdlibLibrary: false)
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                try #require(result.exitCode == 0, "\(result.diagnostics)")
                try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
            }
            try withTemporaryFile(contents: Self.invalid) { invalid in
                let ctx = makeCompilationContext(inputs: imported ? [invalid] : [provider, invalid],
                    searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                try runSema(ctx)
                #expect(ctx.errorDiagnostics.map(\.code).sorted() == ["KSWIFTK-SEMA-0003", "KSWIFTK-SEMA-0469"])
            }
            // Independently check the previously valid controls before the
            // regression cases so an old compiler's intended error cannot
            // prevent the controls from being tested.
            let controls = Self.client.split(separator: "\n").filter { line in
                !["fun check2(", "fun check3(", "fun check4("].contains { line.hasPrefix($0) }
            }.joined(separator: "\n")
            for (source, includesRecovered) in [(controls, false), (Self.client, true)] {
                try withTemporaryFile(contents: source) { client in
                    let ctx = makeCompilationContext(inputs: imported ? [client] : [provider, client],
                        searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try runToKIR(ctx)
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    try checkSelectedTargets(ctx, imported: imported, includesRecovered: includesRecovered)
                }
            }
        }
    }

    private func checkSelectedTargets(_ ctx: CompilationContext, imported: Bool, includesRecovered: Bool) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        var cases: [String: (String, [Int: Int])] = [
            "choose(1)": ("Outer", [0: 0]),
            "callback { it+1 }": ("Outer", [0: 0]),
            "named(callback={it+1}, count=2)": ("Outer", [0: 1, 1: 0]),
            "stringCallback { it+1 }": ("Outer", [0: 0]),
            "choose(\"inner\")": ("Inner", [0: 0]),
            "callback(2)": ("Inner", [0: 0]),
            "named(callback=2,count={it+1})": ("Inner", [0: 0, 1: 1]),
            "anyCallback { 4 }": ("Inner", [0: 0]),
            "genericCallback { 4 }": ("Inner", [0: 0]),
            "samCallback { 4 }": ("Inner", [0: 0]),
        ]
        if !includesRecovered {
            for key in ["callback { it+1 }", "named(callback={it+1}, count=2)", "stringCallback { it+1 }"] {
                cases.removeValue(forKey: key)
            }
        }
        var seen: Set<String> = []
        let functions = findAllKIRFunctions(in: kir)
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .call(callee, _, _, range) = expr,
                  case .nameRef = ast.arena.expr(callee),
                  let (owner, mapping) = cases[String(ctx.sourceManager.slice(range))]
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            seen.insert(String(ctx.sourceManager.slice(range)))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: target.id))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominal) = sema.types.kind(of: receiver) else {
                Issue.record("Expected nominal receiver: \(receiver)")
                continue
            }
            #expect(sema.symbols.symbol(nominal.classSymbol)?.fqName.map(ctx.interner.resolve) == ["provider", owner])
            #expect(binding.parameterMapping == mapping)
            #expect(target.flags.contains(.importedLibrary) == imported)
            #expect(functions.contains { function in
                function.body.contains { instruction in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                    return symbol == target.id && args.count == signature.parameterTypes.count + 1
                        && args.first.flatMap { kir.arena.exprType($0) } == receiver
                }
            })
        }
        #expect(seen == Set(cases.keys))
    }
}
