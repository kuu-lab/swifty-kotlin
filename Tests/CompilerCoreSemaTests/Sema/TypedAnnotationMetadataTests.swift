@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct TypedAnnotationMetadataTests {
    @Test
    func annotationEnumBootstrapPreservesEntryOrderAndExistingTypes() throws {
        let rows: [(name: String, entries: [String])] = [
            ("AnnotationTarget", [
                "CLASS", "ANNOTATION_CLASS", "TYPE_PARAMETER", "PROPERTY", "FIELD",
                "LOCAL_VARIABLE", "VALUE_PARAMETER", "CONSTRUCTOR", "FUNCTION",
                "PROPERTY_GETTER", "PROPERTY_SETTER", "TYPE", "EXPRESSION", "FILE", "TYPEALIAS",
            ]),
            ("AnnotationRetention", ["SOURCE", "BINARY", "RUNTIME"]),
        ]
        for existing in [false, true] {
            for validPackage in [false, true] {
                let phase = DataFlowSemaPhase()
                let symbols = SymbolTable()
                let types = TypeSystem()
                let interner = StringInterner()
                types.symbolTable = symbols
                let packagePath = phase.ensurePackage(path: ["kotlin", "annotation"], symbols: symbols, interner: interner)
                let packageID = try #require(symbols.lookup(fqName: packagePath))
                let parent: SymbolID? = validPackage ? packageID : nil
                for row in rows {
                    let enumName = interner.intern(row.name)
                    let enumPath = packagePath + [enumName]
                    var existingEnum: SymbolID?
                    var existingEntry: SymbolID?
                    if existing {
                        existingEnum = symbols.define(
                            kind: .enumClass, name: enumName, fqName: enumPath,
                            declSite: nil, visibility: .private, flags: []
                        )
                        let entryName = interner.intern(row.entries[0])
                        let id = symbols.define(
                            kind: .field, name: entryName, fqName: enumPath + [entryName],
                            declSite: nil, visibility: .private, flags: []
                        )
                        symbols.setPropertyType(types.intType, for: id)
                        existingEntry = id
                    }
                    var previousIDs: [SymbolID] = []
                    for _ in 0 ..< 2 {
                        if row.name == "AnnotationTarget" {
                            phase.registerSyntheticAnnotationTargetEnum(
                                packageFQName: packagePath, packageSymbol: parent ?? .invalid,
                                symbols: symbols, types: types, interner: interner
                            )
                        } else {
                            phase.registerSyntheticAnnotationRetentionEnum(
                                packageFQName: packagePath, packageSymbol: parent ?? .invalid,
                                symbols: symbols, types: types, interner: interner
                            )
                        }
                        let enumIDs = symbols.lookupAll(fqName: enumPath)
                        try #require(enumIDs.count == 1)
                        let enumID = try #require(enumIDs.first)
                        #expect(symbols.symbol(enumID)?.kind == .enumClass)
                        #expect(symbols.parentSymbol(for: enumID) == parent)
                        let expectedFlags: SymbolFlags = existing ? [] : [.synthetic]
                        #expect(symbols.symbol(enumID)?.flags == expectedFlags)
                        if let existingEnum {
                            #expect(enumID == existingEnum)
                        }
                        let enumType = types.make(.classType(ClassType(
                            classSymbol: enumID, args: [], nullability: .nonNull
                        )))
                        var ids: [SymbolID] = []
                        for entry in row.entries {
                            let path = enumPath + [interner.intern(entry)]
                            let entryIDs = symbols.lookupAll(fqName: path)
                            try #require(entryIDs.count == 1)
                            let id = try #require(entryIDs.first)
                            #expect(symbols.symbol(id)?.kind == .field)
                            #expect(symbols.symbol(id)?.fqName == path)
                            #expect(symbols.parentSymbol(for: id) == enumID)
                            #expect(symbols.propertyType(for: id) == (id == existingEntry ? types.intType : enumType))
                            ids.append(id)
                        }
                        if let existingEntry {
                            #expect(ids.first == existingEntry)
                        }
                        #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
                        if !previousIDs.isEmpty {
                            #expect(ids == previousIDs)
                        }
                        previousIDs = ids
                    }
                }
            }
        }
    }

    @Test func annotatedElementReadsMaterializeTypedInstances() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KAnnotatedElement
        fun read(element: KAnnotatedElement): List<Annotation> = element.annotations
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let body = try findKIRFunctionBody(named: "read", in: #require(context.kir), interner: context.interner)
        let calls = kirCalls(in: body)
        #expect(!calls.contains {
            ["__kk_kclass_get_annotations", "__kk_kcallable_get_metadata"].contains(context.interner.resolve($0.callee))
        })
        // Source implementations still dispatch through their interface getter.
        #expect(body.contains {
            guard case let .virtualCall(_, _, _, _, _, _, _, dispatch) = $0,
                  case .itableDynamic = dispatch else { return false }
            return true
        })
    }

    @Test func factoryLinkNamesRoundTripWithoutChangingLegacyMetadata() {
        let annotations = [MetadataAnnotationRecord(annotationFQName: "Legacy"),
                           MetadataAnnotationRecord(annotationFQName: "private.Named", arguments: ["value=1"],
                                                    factoryLinkName: "kk_fn_producer_annotation_factory_123")]
        let encoded = MetadataEncoder().serialize([MetadataRecord(kind: .class, fqName: "Tagged", annotations: annotations)])
        #expect(MetadataDecoder().decode(encoded).first?.annotations == annotations)
    }

    @Test func constructorTokensSurviveTheFrontendSnapshot() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        package factorycases
        annotation class Named(val value: String, val codes: IntArray = [1, 2])
        @Named(value = "x\\n" + "y", codes = [3, 4]) class Tagged
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let ast = try #require(context.ast)
            let snapshot = try JSONDecoder().decode(ASTArenaSnapshot.self,
                                                    from: JSONEncoder().encode(ast.arena.snapshot()))
            let reconstructed = ASTArena(snapshot: snapshot)
            let tagged = try #require(reconstructed.declarations().compactMap { decl -> ClassDecl? in
                guard case let .classDecl(value) = decl,
                      context.interner.resolve(value.name) == "Tagged" else { return nil }
                return value
            }.first)
            #expect(tagged.annotations.first?.constructionTokens?.contains(where: { $0.kind == .symbol(.lBracket) }) == true)
            let sema = try #require(context.sema)
            let symbol = try #require(context.symbol("factorycases.Tagged"))
            let record = try #require(sema.symbols.annotations(for: symbol).first { $0.annotationFQName == "factorycases.Named" })
            let factory = try #require(record.factorySymbol)
            #expect(sema.bindings.annotationFactoryExpressions[factory] != nil)
            let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types, moduleName: "Factories",
                interner: context.interner, functionLinkNames: [factory: "kk_fn_factory_actual_link"], includeSynthetic: false)
            #expect(records.first { $0.fqName == "factorycases.Tagged" }?.annotations.first {
                $0.annotationFQName == "factorycases.Named"
            }?.factoryLinkName == "kk_fn_factory_actual_link")
        }
    }

    @Test func forwardConstantsAndPrivateInlineAnnotationsRemainValid() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        annotation class Tag(val x: Int)
        @Tag(A) class C
        const val B: Int = 1
        const val A: Int = B
        private annotation class PrivateTag
        @PrivateTag inline fun marked() {}
        typealias MyInt = Int
        class Numbers(vararg val values: MyInt)
        fun values(): IntArray = Numbers(1, 2).values
        class Holder { annotation class Nested(val value: String = "nested") }
        @Holder.Nested class NestedTagged
        fun nested(): Holder.Nested = Holder.Nested("explicit")
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            var links: [SymbolID: String] = [:]
            for owner in [["Tag"], ["Holder", "Nested"]] {
                for name in ["equals", "hashCode", "toString"] {
                    let members = sema.symbols.lookupAll(fqName: (owner + [name]).map(context.interner.intern))
                    let member = try #require(members.first { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true })
                    links[member] = "kk_annotation_" + (owner + [name]).joined(separator: "_")
                }
            }
            let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types,
                moduleName: "AnnotationLibrary", interner: context.interner, functionLinkNames: links, includeSynthetic: false)
            for owner in [["Tag"], ["Holder", "Nested"]] {
                for name in ["equals", "hashCode", "toString"] {
                    let member = try #require(records.first { $0.fqName == (owner + [name]).joined(separator: ".") })
                    #expect(member.externalLinkName == "kk_annotation_" + (owner + [name]).joined(separator: "_"))
                    #expect(records.first { $0.fqName == owner.joined(separator: ".") }?.vtableSlots?.contains(name) == true)
                }
            }
            #expect(!records.contains { $0.fqName == "PrivateTag" || $0.fqName.hasPrefix("PrivateTag.") })
        }
    }

    @Test func annotationArrayLiteralsIgnoreUserFactoryNames() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        fun intArrayOf(vararg values: Int): IntArray = kotlin.intArrayOf(*values)
        fun arrayOf(vararg values: String): Array<out String> = kotlin.arrayOf(*values)
        annotation class Tag(val ints: IntArray, val names: Array<String>)
        @Tag([1, 2], ["a", "b"]) class Tagged
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        }
    }

    @Test func annotationConstructionPreservesUnvalidatedAndNestedOptInChecks() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Marker
        @Marker annotation class ExperimentalTag
        @OptIn(Marker::class) annotation class Outer(val nested: ExperimentalTag)
        @ExperimentalTag fun rootUsage() {}
        @Outer(ExperimentalTag()) fun nestedUsage() {}
        @OptIn(Marker::class) @ExperimentalTag fun safeRootUsage() {}
        @OptIn(Marker::class) @Outer(ExperimentalTag()) fun safeNestedUsage() {}
        """
        let context = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let diagnostics = context.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        #expect(diagnostics.count == 2, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.message.contains("Marker") })
        #expect(context.diagnostics.diagnostics.filter { $0.code != "KSWIFTK-SEMA-OPT-IN" }.isEmpty)
    }

    @Test func nonconstantAnnotationArgumentsAndNonannotationLookupAreRejected() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.reflect.full.findAnnotation
        annotation class Named(val value: String)
        fun value(): String = "not constant"
        @Named(value()) class Tagged
        @Retention(AnnotationRetention.SOURCE) annotation class SourceName(val value: String)
        @Retention(AnnotationRetention.BINARY) annotation class BinaryName(val value: String)
        @SourceName(value()) @BinaryName(value()) class HiddenTagged
        annotation class DefaultName(val value: String = value())
        enum class E { A }
        @Named("${E.A}") class InterpolatedEnum
        fun main() { Tagged::class.findAnnotation<Int>() }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true, allowDefaultStdlibLibrary: true)
            try runSema(context)
            #expect(context.diagnostics.diagnostics.contains { $0.message.contains("compile-time constants") })
            let lookupOffset = try #require(source.range(of: "Tagged::class.findAnnotation<Int>()")).lowerBound
            let expectedOffset = source[..<lookupOffset].utf8.count
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
                    && $0.primaryRange?.start.offset == expectedOffset
            })
            #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST").count >= 5)
        }
    }

    @Test func genericAnnotationApplicationsKeepTypeArguments() throws {
        let source = """
        annotation class TA<T>
        annotation class TB<T, U>
        @TA<Int> class C {
            @TA<String> fun f(@TA<Boolean> x: Int): Int = x
            @TA<Long> val p: Int = 1
        }
        @TB<Int, String> fun top() {}
        @TA<TB<Int, String>> class Nested
        @TA<(Int) -> Int> class FunctionTyped
        class Holder {
            annotation class Qualified<T>
        }
        @Holder.Qualified<Int> class QualifiedUsage
        """
        let context = makeBoundIdentityContext(source)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let tagged = try #require(ast.arena.declarations().compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration,
                  context.interner.resolve(value.name) == "C" else { return nil }
            return value
        }.first)
        let annotation = try #require(tagged.annotations.first)
        #expect(annotation.name == "TA")
        #expect(annotation.arguments.isEmpty)
        #expect(annotation.constructionTokens?.contains(where: { $0.kind == .symbol(.lessThan) }) == true)
        #expect(annotation.constructionTokens?.contains(where: { $0.kind == .symbol(.greaterThan) }) == true)
        let sema = try #require(context.sema)
        let classSymbol = try #require(context.symbol("C"))
        #expect(sema.symbols.annotations(for: classSymbol).contains { $0.annotationFQName == "TA" })
        let functionSymbol = try #require(context.symbol("top"))
        #expect(sema.symbols.annotations(for: functionSymbol).contains { $0.annotationFQName == "TB" })
        let functionTypedSymbol = try #require(context.symbol("FunctionTyped"))
        #expect(sema.symbols.annotations(for: functionTypedSymbol).contains { $0.annotationFQName == "TA" })
        let qualifiedSymbol = try #require(context.symbol("QualifiedUsage"))
        #expect(sema.symbols.annotations(for: qualifiedSymbol).contains { $0.annotationFQName == "Holder.Qualified" })
    }

    @Test func nonGenericAnnotationRejectsTypeArguments() throws {
        let source = """
        annotation class Plain
        @Plain<Int> class C
        """
        let context = makeBoundIdentityContext(source)
        try runSema(context)
        #expect(context.diagnostics.hasError)
    }

    @Test func typePositionAnnotationTypeArgumentsAreValidated() throws {
        let valid = """
        annotation class TA<T>
        annotation class Pair<T, U>
        typealias Dup<T> = Pair<T, T>
        fun ok(x: @TA<Int> Int): Int = x
        fun alias(x: @Dup<Int> Int): Int = x
        class Foo<T> {
            fun f(x: @TA<T> Int): Int = x
        }
        fun <T> g(x: @TA<T> Int): Int = x
        class Outer<T> {
            inner class Inner {
                fun f(x: @TA<T> Int): Int = x
            }
        }
        class OuterWithLocal<T> {
            fun make() {
                class Local {
                    fun f(x: @TA<T> Int): Int = x
                }
            }
        }
        """
        let validContext = makeBoundIdentityContext(valid)
        try runSema(validContext)
        #expect(!validContext.diagnostics.hasError, "\(validContext.diagnostics.diagnostics)")

        let invalid = """
        annotation class Plain
        annotation class TA<T>
        fun badPlain(x: @Plain<Int> Int) {}
        fun badArity(x: @TA<Int, String> Int) {}
        fun badMissing(x: @TA<Missing> Int) {}
        class Outer<T> {
            class Nested {
                fun badNested(x: @TA<T> Int) {}
                fun make() {
                    class Local {
                        fun badLocal(x: @TA<T> Int) {}
                    }
                }
            }
            companion object {
                fun badCompanion(x: @TA<T> Int) {}
            }
        }
        """
        let invalidContext = makeBoundIdentityContext(invalid)
        try runSema(invalidContext)
        #expect(invalidContext.diagnostics.hasError, "\(invalidContext.diagnostics.diagnostics)")
        #expect(invalidContext.diagnosticsWithCode("KSWIFTK-SEMA-0495").count >= 2)
        #expect(invalidContext.diagnostics.diagnostics.contains { $0.message.contains("Unresolved type 'Missing'") })
        #expect(invalidContext.diagnostics.diagnostics.contains { $0.message.contains("Unresolved type 'T'") })
    }
}

extension TypedAnnotationMetadataTests {

    @Test
    func typePositionAnnotationTypeArgumentsAreValidatedWithNestedCommasAndProjections() throws {
        _ = try semaContext(from: """
        annotation class Pair<T, U>
        fun split(x: @Pair<Pair<Int, String>, (Int, String) -> Int,> Int): Int = x
        fun projections(x: @Pair<*, out String> Int): Int = x
        """, includeStdlib: false)
    }
}
