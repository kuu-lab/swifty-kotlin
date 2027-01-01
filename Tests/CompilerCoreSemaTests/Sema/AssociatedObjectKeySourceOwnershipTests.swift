@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AssociatedObjectKeySourceOwnershipTests {
    @Test func noStdlibDoesNotInventAssociatedObjectKey() throws {
        let ctx = makeContextFromSource("annotation class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "AssociatedObjectKey"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceMarkerRetainsOptInAndAnnotationClassTarget() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.AssociatedObjectKey
        import kotlin.reflect.ExperimentalAssociatedObjects

        @OptIn(ExperimentalAssociatedObjects::class)
        @AssociatedObjectKey
        annotation class Key

        @OptIn(ExperimentalAssociatedObjects::class)
        @AssociatedObjectKey
        class WrongTarget
        """)
        let input = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/AssociatedObjects.kt"
        })
        _ = ctx.sourceManager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "AssociatedObjectKey"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let declaration = try #require(sema.symbols.symbol(marker))
        #expect(declaration.kind == .annotationClass)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let annotations = sema.symbols.annotations(for: marker)
        #expect(annotations.contains { $0.annotationFQName == "kotlin.reflect.ExperimentalAssociatedObjects" })
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 1)
    }
}

@Suite
struct IntroducedAtSourceOwnershipTests {
    private let files = [
        "kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt", "kotlin/ExperimentalVersionOverloading.kt",
        "kotlin/SinceKotlin.kt", "kotlin/IntroducedAt.kt",
    ]

    @Test
    func sourceOwnsIntroducedAtAndItsConstructor() throws {
        let ctx = try semaContext(from: """
        fun render(@IntroducedAt("1.1") suffix: String = "!"): String = suffix
        """, frontendFlags: ["opt-in=kotlin.ExperimentalVersionOverloading"], bundledStdlibFiles: files)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "IntroducedAt"].map(ctx.interner.intern)
        let nominals = sema.symbols.lookupAll(fqName: fqName)
        #expect(nominals.count == 1)
        let nominal = try #require(nominals.first)
        let info = try #require(sema.symbols.symbol(nominal))
        #expect(info.kind == .annotationClass)
        #expect(info.visibility == .public)
        #expect(!info.flags.contains(.synthetic))
        let origin = info.declSite.flatMap { ctx.sourceManager.origin(of: $0.start.file) }
        #expect(origin == .bundledStdlib)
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
        #expect(annotations.contains {
            KnownCompilerAnnotation.sinceKotlin.matches($0.annotationFQName) &&
                $0.arguments.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == "2.3"
        })
    }

    @Test
    func rejectsNonParameterTarget() throws {
        _ = try semaContext(from: """
        @IntroducedAt("1.1")
        class Invalid
        """, expecting: [.error("KSWIFTK-SEMA-ANNOTATION-TARGET")],
            frontendFlags: ["opt-in=kotlin.ExperimentalVersionOverloading"], bundledStdlibFiles: files)
    }
}
