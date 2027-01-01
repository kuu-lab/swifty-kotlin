@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AnnotatedReceiverOverloadTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)], ["Box", "MutableList"])
    func concreteReceiverWinsBeforeLambdaReturnRefinement(input: (Bool, Bool), receiver: String) throws {
        let (imported, reversed) = input
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("AnnotatedReceiver.kklib")
        let generic = """
            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> choose(block: \(receiver)<T>.() -> Unit): T = null as T
            """
        let concrete = "fun choose(marker: Int = 0, block: \(receiver)<String>.() -> Unit): String = \"ordinary\""
        let overloads = reversed ? [concrete, generic] : [generic, concrete]
        let declarations = """
            package provider
            import kotlin.experimental.ExperimentalTypeInference
            import kotlin.OverloadResolutionByLambdaReturnType
            class Box<T> { fun add(value: T) {} }
            \(overloads.joined(separator: "\n"))
            \(generic.replacingOccurrences(of: "choose", with: "solo"))
            """
        let provider = "/virtual/Provider.kt"
        let client = "/virtual/Client.kt"
        let root = try BundledStdlib.stdlibResourceRoot()
        func addProvider(_ ctx: CompilationContext) throws {
            for path in ["kotlin/Annotation.kt", "kotlin/OptIn.kt", "kotlin/experimental/inferenceMarker.kt", "kotlin/OverloadResolutionByLambdaReturnType.kt"] {
                let source = try Data(contentsOf: root.appendingPathComponent(path))
                _ = ctx.sourceManager.addFile(path: "__bundled_" + path, contents: source, origin: .bundledStdlib)
            }
            _ = ctx.sourceManager.addFile(path: provider, contents: Data(declarations.utf8))
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [provider], moduleName: "AnnotatedReceiver",
                emit: .library, outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
            try addProvider(producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        }
        func check(_ source: String) throws -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [client] : [provider, client],
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            if !imported { try addProvider(ctx) }
            _ = ctx.sourceManager.addFile(path: client, contents: Data(("package client\nimport provider.*\n" + source).utf8))
            try runSema(ctx)
            return ctx
        }
        let good = try check(#"fun good() = choose { add("x") }"#)
        #expect(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let calls = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.name == good.interner.intern("choose")
        }
        #expect(calls.count == 1)
        for (id, binding) in calls {
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(binding.parameterMapping == [0: 1])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            guard case let .functionType(callback) = sema.types.kind(of: try #require(signature.parameterTypes.last)),
                  let receiverID = callback.receiver,
                  case let .classType(owner) = sema.types.kind(of: receiverID) else {
                Issue.record("Expected a receiver lambda")
                return
            }
            #expect(owner.classSymbol == good.symbol(receiver == "Box" ? "provider.Box" : "kotlin.collections.MutableList"))
            #expect(owner.args == [.invariant(sema.types.stringType)])
        }
        let bad = try check("fun bad() = choose { add(1) }")
        #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0473"])
        let negative = try #require(bad.sema)
        #expect(!negative.bindings.callBindings.values.contains { binding in
            negative.symbols.symbol(binding.chosenCallee)?.name == bad.interner.intern("choose")
                && binding.substitutedTypeArguments == [negative.types.intType]
        })
        let controls = try check("""
            fun explicit(): Int = choose<Int> { add(1) }
            fun marker(): String = choose(1) { add("x") }
            fun generic(): Int = solo { add(1) }
            """)
        #expect(!controls.diagnostics.hasError, "\(controls.diagnostics.diagnostics)")
        let controlSema = try #require(controls.sema)
        let choices = controlSema.bindings.callBindings.values.filter { binding in
            controlSema.symbols.symbol(binding.chosenCallee)?.name == controls.interner.intern("choose")
        }
        #expect(choices.count == 2)
        #expect(choices.contains {
            $0.parameterMapping == [0: 0] && $0.substitutedTypeArguments == [controlSema.types.intType]
        })
        #expect(choices.contains {
            $0.parameterMapping == [0: 0, 1: 1] && $0.substitutedTypeArguments.isEmpty
        })
        let solo = try #require(controlSema.bindings.callBindings.values.first { binding in
            controlSema.symbols.symbol(binding.chosenCallee)?.name == controls.interner.intern("solo")
        })
        #expect(solo.substitutedTypeArguments == [controlSema.types.intType])
    }
}
