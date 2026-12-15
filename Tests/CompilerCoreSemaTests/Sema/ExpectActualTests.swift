#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ExpectActualAbstractCompletenessTests {
    @Test
    func concreteActualMayImplementAnAbstractMemberInheritedByExpectClass() throws {
        let ctx = try semaContext(from: [
            """
            abstract class Token { abstract fun match(): Int }
            expect class RegexToken : Token { constructor() }
            """,
            """
            actual class RegexToken actual constructor() : Token() {
                override fun match() = 3
            }
            """,
        ], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "The expect declaration must defer completeness to its actual: \(errors)")

        let sema = try #require(ctx.sema)
        let regexToken = [ctx.interner.intern("RegexToken")]
        let classes = sema.symbols.lookupAll(fqName: regexToken)
            .compactMap { sema.symbols.symbol($0) }
        let expectClass = try #require(classes.first { $0.flags.contains(.expectDeclaration) })
        let actualClass = try #require(classes.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expectClass.id) == actualClass.id)
    }

    @Test
    func concreteActualStillMustImplementAnInheritedAbstractMember() throws {
        let ctx = try semaContext(from: [
            """
            abstract class Token { abstract fun match(): Int }
            expect class RegexToken : Token { constructor() }
            """,
            """
            actual class RegexToken actual constructor() : Token()
            """,
        ], expecting: [.anySeverity("KSWIFTK-SEMA-ABSTRACT", atLeast: true)], includeStdlib: true)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Only the concrete actual should report the missing implementation: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-ABSTRACT")
        #expect(errors.first?.message.contains("'match'") == true)
    }

}

@Suite
struct ExpectActualCovariantOverrideReturnTypeTests {
    @Test
    func covariantOverrideOfExpectActualMemberTypeChecks() throws {
        // Regression: Okio 3.16.2's `expect class Buffer` overrides
        // `fun emit(): BufferedSink` with `override fun emit(): Buffer`.
        // Override validation ran before expect/actual linking, so the
        // return-type covariance check could not bridge the two class
        // symbols and reported a false KSWIFTK-SEMA-OVERRIDE-RETURN.
        _ = try semaContext(from: [
            """
            package sample.kmp
            expect interface Greeter {
              fun greet(): Greeter
            }
            expect class Impl : Greeter {
              override fun greet(): Impl
            }
            """,
            """
            package sample.kmp
            actual interface Greeter {
              actual fun greet(): Greeter
            }
            actual class Impl : Greeter {
              actual override fun greet(): Impl = this
            }
            """,
        ], includeStdlib: true)
    }
}

@Suite
struct ExpectActualExtensionReceiverTests {
    @Test func testSameNameExtensionPropertiesMatchTheirReceivers() throws {
        let ctx = try semaContext(from: [
            """
            package io.ktor.utils.io.charsets
            expect abstract class CharsetEncoder
            expect abstract class CharsetDecoder
            expect class Charset
            expect val CharsetEncoder.charset: Charset
            expect val CharsetDecoder.charset: Charset
            """,
            """
            package io.ktor.utils.io.charsets
            actual abstract class CharsetEncoder
            actual abstract class CharsetDecoder
            actual class Charset
            actual val CharsetEncoder.charset: Charset get() = TODO()
            actual val CharsetDecoder.charset: Charset get() = TODO()
            """,
        ], includeStdlib: true)

        let errors = errorCodes(in: ctx)
        #expect(!errors.contains("KSWIFTK-MPP-AMBIGUOUS"), "Unexpected ambiguity: \(ctx.diagnostics.diagnostics)")
        #expect(!errors.contains("KSWIFTK-MPP-UNRESOLVED"), "Expected both receiver-specific actuals to match: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ktorPackage = ["io", "ktor", "utils", "io", "charsets"]
        let expectEncoder = try propertySymbol("charset", flag: .expectDeclaration, packageComponents: ktorPackage, in: ctx)
        let expectDecoder = try propertySymbol("charset", flag: .expectDeclaration, excluding: expectEncoder.id, packageComponents: ktorPackage, in: ctx)
        let actualEncoder = try propertySymbol("charset", flag: .actualDeclaration, receiver: "CharsetEncoder", packageComponents: ktorPackage, in: ctx)
        let actualDecoder = try propertySymbol("charset", flag: .actualDeclaration, receiver: "CharsetDecoder", packageComponents: ktorPackage, in: ctx)
        #expect(sema.symbols.actualSymbol(for: expectEncoder.id) == actualEncoder.id)
        #expect(sema.symbols.actualSymbol(for: expectDecoder.id) == actualDecoder.id)
    }

    @Test func testDifferentReceiverDoesNotMatch() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect class Encoder
            expect class Decoder
            expect val Encoder.label: Int
            """,
            """
            package sample.kmp
            actual class Encoder
            actual class Decoder
            actual val Decoder.label: Int = 1
            """,
        ], expecting: [.anySeverity("KSWIFTK-MPP-UNRESOLVED", atLeast: true)], includeStdlib: true)

        let errors = errorCodes(in: ctx)
        #expect(errors.contains("KSWIFTK-MPP-UNRESOLVED"), "Receiver mismatch should leave the expect unresolved: \(ctx.diagnostics.diagnostics)")
        #expect(!errors.contains("KSWIFTK-MPP-AMBIGUOUS"), "A receiver mismatch is not a duplicate match: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testExtensionAndNonExtensionPropertiesDoNotMatch() throws {
        let ctx = makeContextFromSources([
            """
            package sample.kmp
            expect val String.extensionOnly: Int
            expect val regularOnly: Int
            """,
            """
            package sample.kmp
            actual val extensionOnly: Int = 1
            actual val String.regularOnly: Int = 2
            """,
        ], includeStdlib: true)
        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.filter { $0.code == "KSWIFTK-MPP-UNRESOLVED" }.count == 2, "Both receiver-presence mismatches should be unresolved: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-MPP-AMBIGUOUS" }, "Receiver-presence mismatch should not be ambiguous: \(errors)")
    }

    @Test func testNullableAndGenericReceiverTypesAreCompared() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect class Box<T>
            // Separate '?' and '.' so this parser treats the nullable receiver as a type suffix.
            expect val Box<String> ? .nullableMatch: Int
            expect val Box<String>.genericMatch: Int
            expect val Box<String> ? .nullabilityMismatch: Int
            expect val Box<String>.genericMismatch: Int
            """,
            """
            package sample.kmp
            actual class Box<T>
            actual val Box<String> ? .nullableMatch: Int = 1
            actual val Box<String>.genericMatch: Int = 2
            actual val Box<String>.nullabilityMismatch: Int = 3
            actual val Box<Int>.genericMismatch: Int = 4
            """,
        ], expecting: [.anySeverity("KSWIFTK-MPP-UNRESOLVED", atLeast: true)], includeStdlib: true)

        let sema = try #require(ctx.sema)
        for name in ["nullableMatch", "genericMatch"] {
            let expect = try propertySymbol(name, flag: .expectDeclaration, in: ctx)
            let actual = try propertySymbol(name, flag: .actualDeclaration, in: ctx)
            #expect(sema.symbols.actualSymbol(for: expect.id) == actual.id, "Expected \(name) to link")
        }
        for name in ["nullabilityMismatch", "genericMismatch"] {
            let expect = try propertySymbol(name, flag: .expectDeclaration, in: ctx)
            #expect(sema.symbols.actualSymbol(for: expect.id) == nil, "Expected \(name) receiver mismatch to remain unresolved")
        }
        #expect(errorCodes(in: ctx).filter { $0 == "KSWIFTK-MPP-UNRESOLVED" }.count == 2, "Expected only the two receiver mismatches to be unresolved: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testMutableAndPropertyTypeMismatchesRemainUnresolved() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect val mutableMismatch: Int
            expect val typeMismatch: String
            """,
            """
            package sample.kmp
            actual var mutableMismatch: Int = 1
            actual val typeMismatch: Int = 1
            """,
        ], expecting: [.anySeverity("KSWIFTK-MPP-UNRESOLVED", atLeast: true)], includeStdlib: true)

        let unresolvedCount = errorCodes(in: ctx).filter { $0 == "KSWIFTK-MPP-UNRESOLVED" }.count
        #expect(unresolvedCount == 2, "Mutability and property-type mismatches must still reject candidates: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testDuplicateActualsWithMatchingReceiverRemainAmbiguous() throws {
        let ctx = try semaContext(from: [
            """
            package sample.kmp
            expect val String.label: Int
            """,
            """
            package sample.kmp
            actual val String.label: Int = 1
            actual val String.label: Int = 2
            """,
        ], expecting: [.anySeverity("KSWIFTK-MPP-AMBIGUOUS", atLeast: true)], includeStdlib: true)

        #expect(errorCodes(in: ctx).contains("KSWIFTK-MPP-AMBIGUOUS"), "Matching duplicate actuals should remain ambiguous: \(ctx.diagnostics.diagnostics)")
    }

    private func propertySymbol(
        _ name: String,
        flag: SymbolFlags,
        excluding excluded: SymbolID? = nil,
        receiver: String? = nil,
        packageComponents: [String] = ["sample", "kmp"],
        in ctx: CompilationContext
    ) throws -> SemanticSymbol {
        let sema = try #require(ctx.sema)
        let fqName = (packageComponents + [name]).map(ctx.interner.intern)
        let candidates = sema.symbols.lookupAll(fqName: fqName)
            .compactMap { sema.symbols.symbol($0) }
            .filter { symbol in
                symbol.kind == .property
                    && symbol.flags.contains(flag)
                    && symbol.id != excluded
            }
        if let receiver {
            return try #require(candidates.first { candidate in
                guard let receiverType = sema.symbols.extensionPropertyReceiverType(for: candidate.id),
                      case let .classType(classType) = sema.types.kind(of: receiverType),
                      let receiverSymbol = sema.symbols.symbol(classType.classSymbol)
                else {
                    return false
                }
                return ctx.interner.resolve(receiverSymbol.name) == receiver
            })
        }
        return try #require(
            candidates.first,
            "Missing \(flag) property symbol for \((packageComponents + [name]).joined(separator: ".")): \(ctx.diagnostics.diagnostics)"
        )
    }

    private func errorCodes(in ctx: CompilationContext) -> [String] {
        ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .compactMap(\.code)
    }
}

@Suite
struct ExpectActualLazyMetadataTests {
    @Test
    func noExpectDeclarationsLeaveImportedShellsUnloaded() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        _ = defineUnrelatedShells(symbols: symbols, interner: interner)
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { loaded.append($0) }
        let diagnostics = DiagnosticEngine()

        validate(symbols: symbols, types: TypeSystem(), interner: interner, diagnostics: diagnostics)

        #expect(loaded.isEmpty)
        #expect(!diagnostics.hasError)
    }

    @Test
    func optionalExpectationLoadsOnlyItsOwnMetadata() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        _ = defineUnrelatedShells(symbols: symbols, interner: interner)
        let name = interner.intern("OptionalTag")
        let expectSymbol = symbols.define(
            kind: .annotationClass, name: name, fqName: [name],
            declSite: nil, visibility: .public, flags: [.importedLibrary, .expectDeclaration]
        )
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { symbol in
            loaded.append(symbol)
            if symbol == expectSymbol {
                symbols.setAnnotations([
                    MetadataAnnotationRecord(annotationFQName: "kotlin.OptionalExpectation"),
                ], for: symbol)
            }
        }
        let diagnostics = DiagnosticEngine()

        validate(symbols: symbols, types: TypeSystem(), interner: interner, diagnostics: diagnostics)

        #expect(loaded == [expectSymbol])
        #expect(!diagnostics.hasError)
    }

    @Test(arguments: [false, true], [false, true])
    func importedExpectFunctionLoadsOnlyItsOwnMetadata(hasActual: Bool, commonModuleMode: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let interner = StringInterner()
        _ = defineUnrelatedShells(symbols: symbols, interner: interner)
        let name = interner.intern("platformValue")
        let expectSymbol = symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: nil, visibility: .public, flags: [.importedLibrary, .expectDeclaration]
        )
        let actualSymbol: SymbolID? = hasActual ? symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: nil, visibility: .public, flags: [.actualDeclaration]
        ) : nil
        let signature = FunctionSignature(parameterTypes: [], returnType: types.intType)
        if let actualSymbol {
            symbols.setFunctionSignature(signature, for: actualSymbol)
        }
        var loaded: [SymbolID] = []
        let alreadyLoaded: Set<SymbolID> = actualSymbol.map { [$0] } ?? []
        symbols.setLazyImportedMetadataLoader(alreadyLoaded: alreadyLoaded) { symbol in
            loaded.append(symbol)
            if symbol == expectSymbol {
                symbols.setFunctionSignature(signature, for: symbol)
            }
        }
        let diagnostics = DiagnosticEngine()

        validate(
            symbols: symbols, types: types, interner: interner, diagnostics: diagnostics,
            commonModuleMode: commonModuleMode
        )

        #expect(loaded == [expectSymbol])
        #expect(symbols.actualSymbol(for: expectSymbol) == actualSymbol)
        let expectedCodes = hasActual || commonModuleMode ? [] : ["KSWIFTK-MPP-UNRESOLVED"]
        #expect(diagnostics.diagnostics.map(\.code) == expectedCodes)
    }

    @Test
    func abstractClassMatchingPreservesInheritanceWithoutLoadingUnrelatedShells() throws {
        let ctx = try semaContext(from: [
            "expect abstract class Contract { fun value(): Int }",
            "actual abstract class Contract { actual fun value(): Int }",
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols
        let method = try #require(symbols.lookupAll(fqName: ["Contract", "value"].map(ctx.interner.intern))
            .first { symbols.symbol($0)?.flags.contains(.actualDeclaration) == true })
        symbols.removeFlags(.abstractType, for: method)
        let alreadyLoaded = Set(symbols.allSymbols().map(\.id))
        let shells = defineUnrelatedShells(symbols: symbols, interner: ctx.interner)
        // A metadata-only function with the same FQ parent has no AST body.
        // It must not be queried even while source members are being checked.
        let importedName = ctx.interner.intern("importedOnly")
        _ = symbols.define(
            kind: .function, name: importedName,
            fqName: [ctx.interner.intern("Contract"), importedName],
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader(alreadyLoaded: alreadyLoaded) { loaded.append($0) }
        let diagnostics = DiagnosticEngine()

        DataFlowSemaPhase().validateExpectActualMatching(
            ast: ast, symbols: symbols, types: sema.types, diagnostics: diagnostics,
            interner: ctx.interner, commonModuleMode: false
        )

        #expect(loaded.isEmpty)
        #expect(!diagnostics.hasError, "\(diagnostics.diagnostics)")
        #expect(symbols.symbol(method)?.flags.contains(.abstractType) == true)
        // Ordinary semantic queries must still materialize a shell on demand.
        _ = symbols.functionSignature(for: shells[0])
        #expect(loaded == [shells[0]])
    }

    private func defineUnrelatedShells(symbols: SymbolTable, interner: StringInterner) -> [SymbolID] {
        (0..<128).map { index in
            let name = interner.intern("unused\(index)")
            return symbols.define(
                kind: .function, name: name, fqName: [interner.intern("unrelated"), name],
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
        }
    }

    private func validate(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        commonModuleMode: Bool = false
    ) {
        DataFlowSemaPhase().validateExpectActualMatching(
            ast: ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0),
            symbols: symbols, types: types, diagnostics: diagnostics,
            interner: interner, commonModuleMode: commonModuleMode
        )
    }
}

@Suite
struct ExpectActualPlatformSupertypeCompatibilityTests {
    @Test
    func testActualClassAllowsAdditionalSupertypeButPreservesExpectedContract() throws {
        let ctx = makeContextFromSourcesWithoutStdlib([
            """
            package sample.kmp
            expect interface Contract
            expect class Impl : Contract
            expect interface GenericContract<T>
            expect class GenericImpl<T> : GenericContract<T>
            expect interface MissingContract
            expect class MissingImpl : MissingContract
            """,
            """
            package sample.kmp
            actual interface Contract
            interface PlatformOnly
            actual class Impl : Contract, PlatformOnly
            actual interface GenericContract<T>
            actual class GenericImpl<T> : GenericContract<Int>, PlatformOnly
            actual interface MissingContract
            actual class MissingImpl : PlatformOnly
            """,
        ])

        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let unresolvedErrors = errors.filter { $0.code == "KSWIFTK-MPP-UNRESOLVED" }
        #expect(
            unresolvedErrors.count == 2,
            "Only the missing and mismatched common supertypes should remain unresolved: \(errors)"
        )

        let sema = try #require(ctx.sema)
        func nominalSymbols(named name: String) -> [SemanticSymbol] {
            sema.symbols.lookupAll(fqName: [
                ctx.interner.intern("sample"),
                ctx.interner.intern("kmp"),
                ctx.interner.intern(name),
            ]).compactMap { sema.symbols.symbol($0) }
        }

        let implSymbols = nominalSymbols(named: "Impl")
        let expectImpl = try #require(implSymbols.first { $0.flags.contains(.expectDeclaration) })
        let actualImpl = try #require(implSymbols.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expectImpl.id) == actualImpl.id)

        let expectGenericImpl = try #require(
            nominalSymbols(named: "GenericImpl").first { $0.flags.contains(.expectDeclaration) }
        )
        #expect(sema.symbols.actualSymbol(for: expectGenericImpl.id) == nil)

        let expectMissingImpl = try #require(
            nominalSymbols(named: "MissingImpl").first { $0.flags.contains(.expectDeclaration) }
        )
        #expect(sema.symbols.actualSymbol(for: expectMissingImpl.id) == nil)
    }

    // KUU-4178 / KUU-4373: an expect class may omit the supertype constructor
    // arguments because the actual declaration provides the delegation —
    // kotlinx's `UndispatchedCoroutine<in T> : ScopeCoroutine<T>` relies on it.
    @Test
    func testExpectClassMayOmitSupertypeConstructorArguments() throws {
        let ctx = makeContextFromSourcesWithoutStdlib([
            """
            package test
            internal abstract class ScopeCoroutine<in T>(val context: Int, val uCont: Int)
            internal expect class UndispatchedCoroutine<in T>(
                context: Int,
                uCont: Int
            ) : ScopeCoroutine<T>
            """,
            """
            package test
            internal actual class UndispatchedCoroutine<in T> actual constructor(
                context: Int,
                uCont: Int
            ) : ScopeCoroutine<T>(context, uCont)
            """,
        ])

        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Expect class supertype constructor omission should be accepted: \(errors)"
        )
    }

    private func makeContextFromSourcesWithoutStdlib(_ sources: [String]) -> CompilationContext {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let inputs = sources.indices.map { index in
            tempDirectory.appendingPathComponent("input\(index).kt").path
        }
        let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false)
        for (path, source) in zip(inputs, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }
}
#endif
