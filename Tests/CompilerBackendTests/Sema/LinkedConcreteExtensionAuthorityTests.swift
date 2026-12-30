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
struct OrdinaryOverloadFailureAuthorityTests {
    @Test(arguments: [false, true])
    func mappedArgumentMismatchOutranksMissingRequiredParameter(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("DiagnosticProvider.kklib")
        let providerPath = "/virtual/diagnostic-provider.kt"
        let consumerPath = "/virtual/diagnostic-user.kt"
        let provider = """
            package provider
            fun choose(a:Int,b:Int):Int = a
            fun choose(value:Int):Int = value
            fun swapped(value:Int):Int = value
            fun swapped(a:Int,b:Int):Int = a
            class Receiver {
                fun choose(a:Int,b:Int):Int = a
                fun choose(value:Int):Int = value
                fun swapped(value:Int):Int = value
                fun swapped(a:Int,b:Int):Int = a
            }
            fun only(a:Int,b:Int):Int = a
            fun defaulted(a:Int,b:Int=1):Int = a+b
            fun variadic(vararg values:Int):Int = 1
            class Ops {
                operator fun plus(x:Int):Int = x
                operator fun plus(x:Long):Int = 1
            }
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "DiagnosticProvider", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        func context(_ source: String) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [consumerPath] : [providerPath, consumerPath],
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        let invalid = context("""
            package client
            import provider.*
            fun badA() = choose("bad")
            fun badB() = swapped("bad")
            fun badM(r:Receiver) = r.choose("bad")
            fun badN(r:Receiver) = r.swapped("bad")
            """)
        try CompilerTestSupport.runSema(invalid)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0473", count: 4))
        let invalidSema = try #require(invalid.sema)
        #expect(!invalidSema.bindings.callBindings.values.contains { binding in
            invalidSema.symbols.symbol(binding.chosenCallee)?.fqName.first == invalid.interner.intern("provider")
        })

        let controls = context("""
            package client
            import provider.*
            fun missingTrue() = only(1)
            fun missingBoth() = choose()
            fun wrongLabel() = choose(wrong=1)
            fun badOperator(o:Ops) = o + "bad"
            """)
        try CompilerTestSupport.runSema(controls)
        #expect(controls.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
            == ["KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002"])

        let good = context("""
            package client
            import provider.*
            fun goodA() = choose(1)
            fun goodB() = swapped(1,2)
            fun goodM(r:Receiver) = r.choose(1,2)
            fun goodN(r:Receiver) = r.swapped(1)
            fun goodDefault() = defaulted(1)
            fun goodVararg() = variadic(1,2)
            fun goodNamed() = choose(value=1)
            fun goodOperator(o:Ops) = o + 1
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        let calls = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.first == good.interner.intern("provider")
        }
        // Operators may have their own expression binding but the seven
        // ordinary calls must select the matching declared signatures.
        let ordinary = calls.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.name != good.interner.intern("plus")
        }
        #expect(ordinary.count == 7)
        for (expr, binding) in ordinary {
            #expect(sema.bindings.exprType(for: expr) == sema.types.intType)
            #expect(!binding.parameterMapping.isEmpty)
        }
    }
}
