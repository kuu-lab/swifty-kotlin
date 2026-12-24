@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct IntroducedAtSourceOwnershipTests {
    @Test(arguments: [false, true])
    func sourceAndBareContracts(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        fun render(@IntroducedAt("1.1") suffix: String = "!"): String = suffix
        """, frontendFlags: ["opt-in=kotlin.ExperimentalVersionOverloading"])
        if bundled {
            try addDeclarations(to: ctx)
        }
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "IntroducedAt"].map(ctx.interner.intern)
        let nominals = sema.symbols.lookupAll(fqName: fqName)
        #expect(nominals.count == 1)
        let nominal = try #require(nominals.first)
        let info = try #require(sema.symbols.symbol(nominal))
        #expect(info.kind == .annotationClass)
        #expect(info.visibility == .public)
        #expect(info.flags.contains(.synthetic) != bundled)
        let origin = info.declSite.flatMap { ctx.sourceManager.origin(of: $0.start.file) }
        #expect(origin == (bundled ? .bundledStdlib : nil))
        let version = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern("version")]))
        #expect(sema.symbols.propertyType(for: version) == sema.types.stringType)
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
            .compactMap { sema.symbols.functionSignature(for: $0) }
            .filter { $0.parameterTypes == [sema.types.stringType] }
        #expect(constructors.count == 1)
        let signature = try #require(constructors.first)
        let parameter = try #require(signature.valueParameterSymbols.first)
        #expect(sema.symbols.symbol(parameter)?.name == ctx.interner.intern("version"))
        let annotations = sema.symbols.annotations(for: nominal)
        #expect(annotations.contains { KnownCompilerAnnotation.experimentalVersionOverloading.matches($0.annotationFQName) })
        #expect(annotations.contains { $0.annotationFQName == "kotlin.annotation.MustBeDocumented" })
        #expect(annotations.contains {
            KnownCompilerAnnotation.target.matches($0.annotationFQName) &&
                $0.arguments == ["AnnotationTarget.VALUE_PARAMETER"]
        })
        if bundled {
            #expect(annotations.contains {
                KnownCompilerAnnotation.sinceKotlin.matches($0.annotationFQName) &&
                    $0.arguments.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == "2.3"
            })
        }
    }

    @Test(arguments: [false, true])
    func rejectsNonParameterTarget(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        @IntroducedAt("1.1")
        class Invalid
        """, frontendFlags: ["opt-in=kotlin.ExperimentalVersionOverloading"])
        if bundled {
            try addDeclarations(to: ctx)
        }
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET"
        }.count == 1)
    }

    private func addDeclarations(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for name in ["ExperimentalVersionOverloading.kt", "SinceKotlin.kt", "IntroducedAt.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(name)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }
}
