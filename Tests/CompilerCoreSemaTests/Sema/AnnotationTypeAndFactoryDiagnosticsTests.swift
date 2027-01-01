@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AnnotationFactoryStageTests {

    @Test
    func sourceAndBinaryAnnotationArgumentsStillReportTheirOwnTypeErrors() throws {
        let source = """
        @Retention(AnnotationRetention.SOURCE)
        annotation class SourceMark(val value: Int)
        @Retention(AnnotationRetention.BINARY)
        annotation class BinaryMark(val value: Int)
        @SourceMark("source") class SourceTagged
        @BinaryMark("binary") class BinaryTagged
        """
        let context = try semaContext(
            from: source, expecting: [.error("KSWIFTK-SEMA-0473", count: 2)],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )

        let errors = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0473" && $0.severity == .error
        }
        #expect(errors.count == 2, "\(context.diagnostics.diagnostics)")
        let expectedOffsets = ["@SourceMark(\"source\")", "@BinaryMark(\"binary\")"].compactMap { target in
            source.range(of: target).map {
                source.distance(from: source.startIndex, to: source.index(after: $0.lowerBound))
            }
        }.sorted()
        let actualOffsets = errors.compactMap { $0.primaryRange?.start.offset }.sorted()
        #expect(actualOffsets == expectedOffsets, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        for (ownerName, annotationName) in [("SourceTagged", "SourceMark"), ("BinaryTagged", "BinaryMark")] {
            let owner = try #require(sema.symbols.lookup(fqName: [context.interner.intern(ownerName)]))
            let record = try #require(sema.symbols.annotations(for: owner).first {
                $0.annotationFQName == annotationName
            })
            #expect(record.factorySymbol == nil, "\(ownerName)")
        }
    }

    @Test
    func explicitMetadataNominalComesFromTheJVMDeclaration() throws {
        let path = "/virtual/metadata-client.kt"
        let context = try makeCompilationContext(
            inputs: [path], bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )
        let arrays = try JVMStdlibCatalog.read("declarations/Arrays.kt")
        _ = context.sourceManager.addFile(path: "__bundled_jvm/declarations/Arrays.kt", contents: arrays, origin: .bundledStdlib)
        let client = """
        fun kind(metadata: kotlin.Metadata): Int = metadata.k
        fun version(metadata: kotlin.Metadata): IntArray = metadata.mv
        fun data(metadata: kotlin.Metadata): Array<String> = metadata.d1
        class Tagged
        """
        _ = context.sourceManager.addFile(path: path, contents: Data(client.utf8))
        let source = try JVMStdlibCatalog.read("kotlin/Metadata.kt")
        let file = context.sourceManager.addFile(path: "__bundled_jvm/kotlin/Metadata.kt", contents: source, origin: .bundledStdlib)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let fqName = ["kotlin", "Metadata"].map(context.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        try #require(declarations.count == 1)
        let nominal = declarations[0]
        #expect(sema.symbols.symbol(nominal)?.kind == .annotationClass)
        #expect(sema.symbols.sourceFileID(for: nominal) == file)
        #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
        let tagged = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Tagged")]))
        let record = try #require(sema.symbols.annotations(for: tagged).first { $0.annotationFQName == "kotlin.Metadata" })
        #expect(record.factorySymbol == nil)
    }

    @Test
    func repeatedPrimaryConstructorAnnotationCreatesOneRuntimeFactory() throws {
        let context = try semaContext(from: """
        @Retention(AnnotationRetention.RUNTIME)
        @Target(AnnotationTarget.CONSTRUCTOR)
        annotation class Constructed(val value: Int)
        class Tagged @Constructed(1) constructor()
        """, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let sema = try #require(context.sema)
        #expect(sema.symbols.lookupNominal(fqName: ["kotlin", "Metadata"].map(context.interner.intern)) == nil)
        let tagged = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Tagged")]))
        let metadata = try #require(sema.symbols.annotations(for: tagged).first {
            $0.annotationFQName == "kotlin.Metadata"
        })
        #expect(metadata.factorySymbol == nil)
        #expect(metadata.arguments.count == 1)
        #expect(metadata.arguments.first?.contains("Tagged") == true)

        let constructor = try #require(sema.symbols.lookupAll(
            fqName: [context.interner.intern("Tagged"), context.interner.intern("<init>")]
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let constructorAnnotations = sema.symbols.annotations(for: constructor)
        let factoryRecordIndex = try #require(constructorAnnotations.firstIndex {
            $0.annotationFQName == "Constructed"
        })
        let factoryRecord = constructorAnnotations[factoryRecordIndex]
        let factory = try #require(factoryRecord.factorySymbol)
        let factoryName = "$annotationFactory$\(constructor.rawValue)$\(factoryRecordIndex)"
        let matchingFactories = sema.symbols.lookupAll(fqName: [context.interner.intern(factoryName)])
        #expect(matchingFactories == [factory])
        let construction = try #require(sema.bindings.annotationFactoryExpressions[factory])
        let ast = try #require(context.ast)
        guard case let .call(callee, typeArgs, arguments, _) = ast.arena.expr(construction),
              case let .nameRef(name, _) = ast.arena.expr(callee)
        else {
            Issue.record("Expected a normalized annotation constructor call")
            return
        }
        #expect(name == context.interner.intern("Constructed"))
        #expect(typeArgs.isEmpty)
        #expect(arguments.count == 1)
    }
}

@Suite
struct AnnotatedFunctionTypeLeanTests {
    private let types = TypeSystem()
    private let symbols = SymbolTable()
    private let interner = StringInterner()
    private let diagnostics = DiagnosticEngine()

    private let markers = ["kotlin/ExtensionFunctionType.kt", "kotlin/ContextFunctionTypeParams.kt"]
    private let extensionAnnotation = AnnotationNode(name: "kotlin.ExtensionFunctionType")

    init() {
        for marker in ["ExtensionFunctionType", "ContextFunctionTypeParams"] {
            let name = interner.intern(marker)
            let symbol = symbols.define(
                kind: .annotationClass, name: name, fqName: [interner.intern("kotlin"), name],
                declSite: nil, visibility: .public
            )
            symbols.markImportedStdlibSymbol(symbol)
        }
    }

    private func contextAnnotation(_ arguments: [String]) -> AnnotationNode {
        AnnotationNode(name: "kotlin.ContextFunctionTypeParams", arguments: arguments)
    }

    private func normalize(_ type: TypeID, annotations: [AnnotationNode]) -> TypeID {
        ExtensionFunctionTypeSupport.normalizeAnnotatedType(
            baseType: type,
            annotations: annotations,
            file: ASTFile(fileID: FileID(rawValue: 0), packageFQName: [], imports: [], topLevelDecls: [], scriptBody: []),
            sourceManager: nil,
            symbols: symbols,
            types: types,
            interner: interner,
            diagnostics: diagnostics
        )
    }

    private func functionClass(arity: Int, arguments: [TypeArg], nullability: Nullability = .nonNull) -> TypeID {
        let name = interner.intern("Function\(arity)")
        let symbol = symbols.define(kind: .class, name: name, fqName: [name], declSite: nil, visibility: .public)
        return types.make(.classType(ClassType(classSymbol: symbol, args: arguments, nullability: nullability)))
    }

    @Test
    func projectedArgumentsKeepTheirOrderAndLastContextAnnotationWins() {
        let base = functionClass(arity: 3, arguments: [
            .in(types.stringType), .star, .out(types.intType),
            .invariant(types.booleanType), .out(types.unitType),
        ], nullability: .nullable)
        let normalized = normalize(base, annotations: [
            contextAnnotation(["-1"]), extensionAnnotation, contextAnnotation(["count = 1"]),
        ])
        #expect(types.kind(of: normalized) == .functionType(FunctionType(
            contextReceivers: [types.stringType],
            receiver: types.intType,
            params: [types.booleanType],
            returnType: types.unitType,
            isSuspend: false,
            nullability: .nullable
        )))
        #expect(diagnostics.diagnostics.isEmpty)
    }

    @Test
    func arityThenArgumentCountThenReceiverDeterminesDiagnostic() {
        let base = functionClass(arity: 1, arguments: [.star, .invariant(types.unitType)])
        #expect(normalize(base, annotations: [extensionAnnotation, contextAnnotation(["2"])]) == types.errorType)
        #expect(normalize(base, annotations: [extensionAnnotation, contextAnnotation(["1"])]) == types.errorType)
        #expect(diagnostics.diagnostics.map(\.message) == [
            "ContextFunctionTypeParams count 2 exceeds Function1 arity.",
            "ContextFunctionTypeParams with ExtensionFunctionType requires Function1 to have exactly 2 type arguments.",
        ])
    }

    @Test(arguments: [
        ([], "ContextFunctionTypeParams requires a non-negative count argument."),
        (["-1"], "ContextFunctionTypeParams count must be a non-negative Int literal."),
        (["9223372036854775808"], "ContextFunctionTypeParams count must be a non-negative Int literal."),
    ])
    func contextArgumentIsValidatedBeforeReturningExistingFunction(
        arguments: [String],
        message: String
    ) {
        let base = types.make(.functionType(FunctionType(
            params: [], returnType: types.unitType, isSuspend: true, nullability: .nonNull
        )))
        #expect(normalize(base, annotations: [contextAnnotation(arguments)]) == types.errorType)
        #expect(normalize(base, annotations: [contextAnnotation(["1"])]) == base)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-SEMA-CONTEXT-FN-TYPE"])
        #expect(diagnostics.diagnostics.map(\.message) == [message])
    }

    @Test
    func maximumFunctionArityReportsExpectedCountWithoutOverflow() throws {
        _ = try semaContext(
            from: """
            interface Function9223372036854775807<T>
            interface Host {
                val block: @ExtensionFunctionType Function9223372036854775807<Unit>
            }
            """,
            expecting: [.error(
                "KSWIFTK-SEMA-EXTFN-TYPE",
                containing: "Function9223372036854775807 to have exactly 9223372036854775808 type arguments."
            )],
            bundledStdlibFiles: ["kotlin/ExtensionFunctionType.kt"]
        )
    }

    @Test
    func importedFunctionTypeMarkersPreserveContextReceiverAndParameterOrder() throws {
        let context = try semaContext(from: """
        package sample
        import kotlin.ContextFunctionTypeParams as Contexts
        import kotlin.ExtensionFunctionType as Receiver
        typealias Extension = kotlin.ExtensionFunctionType
        interface Parent<T>
        interface Host : Parent<@Contexts(1) @Receiver Function3<String, Int, Double, Unit>> {
            val action: @Contexts(1) @Extension Function3<String, Int, Double, Unit>
        }
        """, bundledStdlibFiles: markers)
        let sema = try #require(context.sema)
        let action = try #require(context.symbol("sample.Host.action"))
        let type = try #require(sema.symbols.propertyType(for: action))
        let host = try #require(context.symbol("sample.Host"))
        let parent = try #require(context.symbol("sample.Parent"))
        #expect(sema.symbols.supertypeTypeArgs(for: host, supertype: parent) == [.invariant(type)])
        #expect(sema.types.kind(of: type) == .functionType(FunctionType(
            contextReceivers: [sema.types.stringType],
            receiver: sema.types.intType,
            params: [sema.types.doubleType],
            returnType: sema.types.unitType,
            isSuspend: false,
            nullability: .nonNull
        )))
    }

    @Test
    func foreignFunctionTypeMarkersLeaveTheBaseTypeUnchanged() throws {
        let context = try semaContext(from: """
        package foreign
        @Target(AnnotationTarget.TYPE) annotation class ExtensionFunctionType
        @Target(AnnotationTarget.TYPE) annotation class ContextFunctionTypeParams(val count: Int)
        interface Host {
            val plain: Function2<String, Int, Unit>
            val annotated: @ContextFunctionTypeParams(5) @ExtensionFunctionType Function2<String, Int, Unit>
            val text: @ExtensionFunctionType String
        }
        """, bundledStdlibFiles: markers)
        let sema = try #require(context.sema)
        let plain = try #require(context.symbol("foreign.Host.plain"))
        let annotated = try #require(context.symbol("foreign.Host.annotated"))
        let expected = try #require(sema.symbols.propertyType(for: plain))
        #expect(sema.symbols.propertyType(for: annotated) == expected)
    }

    @Test
    func userDefinedKotlinMarkersCannotAuthorizeFunctionTypeNormalization() throws {
        _ = try semaContext(from: """
        package kotlin
        @Target(AnnotationTarget.TYPE) annotation class ExtensionFunctionType
        interface Host {
            val text: @kotlin.ExtensionFunctionType String
        }
        """)
    }

    @Test
    func invalidAliasedAndUnresolvedMarkersReportDistinctDiagnostics() throws {
        _ = try semaContext(from: """
        import kotlin.ContextFunctionTypeParams as Contexts
        import kotlin.ExtensionFunctionType as Receiver
        interface Host {
            val missing: @missing.ExtensionFunctionType Function0<Unit>
            val empty: @Receiver Function0<Unit>
            val tooMany: @Contexts(2) Function1<String, Int>
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0022", containing: "missing.ExtensionFunctionType"),
            .error("KSWIFTK-SEMA-EXTFN-TYPE"),
            .error("KSWIFTK-SEMA-CONTEXT-FN-TYPE"),
        ], bundledStdlibFiles: markers)
    }
}

struct TypeAnnotationParameterScopeTests {
    @Test func typeAnnotationsResolveAliasSignatureAndCapturedParameters() throws {
        let context = try semaContext(from: """
        @Target(AnnotationTarget.TYPE) annotation class Mark<T>
        class Box<T>
        typealias Tagged<AliasParam> = @Mark<AliasParam> Box<AliasParam>
        fun <SignatureParam> signature(x: @Mark<SignatureParam> Int): Int = x
        class Outer<OuterParam> {
            inner class Inner {
                fun use(x: @Mark<OuterParam> Int): Int = x
            }
            fun local() {
                class Local<LocalParam> {
                    fun use(x: @Mark<(OuterParam) -> LocalParam> Int): Int = x
                }
            }
        }
        """, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
        let sema = try #require(context.sema)
        let local = try #require(sema.symbols.lookupByShortName(context.interner.intern("Local")).first)
        #expect(sema.symbols.symbol(local)?.flags.contains(.localDeclSynthetic) == true)
    }

    @Test func typeAnnotationsDiagnoseNamesBeyondNominalBoundaries() throws {
        _ = try semaContext(from: """
        @Target(AnnotationTarget.TYPE) annotation class Mark<T>
        class Outer<Hidden> {
            class Nested<Visible> {
                fun own(x: @Mark<Visible> Int): Int = x
                fun unavailable(x: @Mark<Hidden> Int): Int = x
                fun local() {
                    class Local {
                        fun own(x: @Mark<Visible> Int): Int = x
                        fun unavailable(x: @Mark<Hidden> Int): Int = x
                    }
                }
            }
            companion object {
                fun unavailable(x: @Mark<Hidden> Int): Int = x
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0025", containing: "Unresolved type 'Hidden'", count: 3)],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
    }

}
