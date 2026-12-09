@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct SerializationAnnotationMetadataTests {
    @Test(arguments: [false, true])
    func sourceAnnotationContractAndBinaryMetadataSurvive(fromSource: Bool) throws {
        let context = try frontend("""
        @file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        import kotlinx.serialization.*
        @SerialInfo @Target(AnnotationTarget.CLASS) annotation class Tag(val value: String)
        @InheritableSerialInfo annotation class Inherited
        @SerialName("wire.Tagged") @Tag("tag") class Tagged
        """, fromSource: fromSource)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" })
        let sema = try #require(context.sema)
        for name in ["SerialName", "SerialInfo", "InheritableSerialInfo"] {
            let symbol = try #require(sema.symbols.lookup(fqName: ["kotlinx", "serialization", name].map(context.interner.intern)))
            #expect(sema.symbols.symbol(symbol)?.kind == .annotationClass)
            #expect(sema.symbols.symbol(symbol)?.visibility == .public)
            let records = sema.symbols.annotations(for: symbol)
            #expect(records.contains { $0.annotationFQName == "kotlin.annotation.MustBeDocumented" })
            let target = try #require(records.first { $0.annotationFQName == "kotlin.annotation.Target" })
            if name == "SerialName" {
                #expect(target.arguments.contains { $0.contains("PROPERTY") })
                #expect(target.arguments.contains { $0.contains("CLASS") })
                #expect(!records.contains { $0.annotationFQName == "kotlinx.serialization.ExperimentalSerializationApi" })
            } else {
                #expect(target.arguments.count == 1 && target.arguments[0].contains("ANNOTATION_CLASS"))
                #expect(records.contains { $0.annotationFQName == "kotlinx.serialization.ExperimentalSerializationApi" })
            }
            #expect(resolvedAnnotationRetention(MetadataAnnotationRecord(annotationFQName: "kotlinx.serialization." + name),
                symbols: sema.symbols, interner: context.interner) == (name == "SerialName" ? .runtime : .binary))
        }
        let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types,
            moduleName: "SerialAnnotationMetadata", interner: context.interner, functionLinkNames: [:])
        let decoded = MetadataDecoder().decode(MetadataEncoder().serialize(records))
        let tag = try #require(decoded.first { $0.fqName == "Tag" })
        let marker = try #require(tag.annotations.first { $0.annotationFQName == "kotlinx.serialization.SerialInfo" })
        #expect(marker.retention == .binary && marker.factoryLinkName == nil)
    }

    @Test(arguments: [false, true])
    func stableAnnotationAndValidPropertyTargetsNeedNoOptIn(fromSource: Bool) throws {
        let context = try frontend("""
        import kotlinx.serialization.SerialName
        @SerialName("Record") class Record(@SerialName("value") val value: Int)
        @SerialName("top") val top: Int = 1
        class Explicit(@property:SerialName("property") val value: Int)
        fun runtime(value: String): SerialName = SerialName(value = value)
        fun empty(): SerialName = SerialName("")
        """, fromSource: fromSource)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" })
    }

    @Test(arguments: [false, true])
    func experimentalMetaAnnotationsWarnButDoNotMarkCustomAnnotations(fromSource: Bool) throws {
        for usage in [
            "@SerialInfo annotation class Tag",
            "@InheritableSerialInfo annotation class Inherited",
            "fun meta(value: SerialInfo) {}",
            "fun inherited(value: InheritableSerialInfo) {}",
            "fun meta(): Annotation = SerialInfo()",
            "fun inherited(): Annotation = InheritableSerialInfo()",
        ] {
            let warnings = try frontend("import kotlinx.serialization.*\n" + usage, fromSource: fromSource).diagnostics.diagnostics
            #expect(!warnings.contains { $0.severity == .error }, "\(usage): \(warnings)")
            #expect(warnings.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning && $0.message.contains("ExperimentalSerializationApi") }, "\(usage): \(warnings)")
        }
        let context = try frontend("""
        import kotlinx.serialization.*
        @OptIn(ExperimentalSerializationApi::class)
        @SerialInfo annotation class Tag(val value: String)
        @OptIn(ExperimentalSerializationApi::class)
        @InheritableSerialInfo annotation class Inherited(val value: String)
        @Tag("class") class Tagged
        fun ordinary(value: Tag): Tag = Tag(value.value)
        fun inherited(value: Inherited): Inherited = Inherited(value.value)
        """, fromSource: fromSource)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func invalidTargetsAndConstructorArgumentsAreRejected(fromSource: Bool) throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/Serialization/serialization_annotation_api_invalid.kt"), encoding: .utf8)
        let context = try frontend(source, fromSource: fromSource)
        let diagnostics = context.diagnostics.diagnostics
        for usage in [
            "@SerialName(\"fun\") fun badNameFunction() {}",
            "fun badParameter(@SerialName(\"param\") value: Int) {}",
            "class BadParam(@param:SerialName(\"param\") val value: Int)",
            "class BadField(@field:SerialName(\"field\") val value: Int)",
            "class BadGetter(@get:SerialName(\"getter\") val value: Int)",
            "@SerialInfo class NotAnnotation",
            "@InheritableSerialInfo class NotInheritedAnnotation",
            "@SerialInfo fun badMetaFunction() {}",
            "@InheritableSerialInfo val badMetaProperty: Int = 1",
        ] {
            let prefix = "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.*\n"
            let targetDiagnostics = try frontend(prefix + usage, fromSource: fromSource).diagnostics.diagnostics
            #expect(targetDiagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }, "\(usage): \(targetDiagnostics)")
        }
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST" })
        for call in ["SerialName()", "SerialName(null)", "SerialName(1)", "SerialName(name = \"wrong\")"] {
            let range = try #require(source.range(of: call))
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            #expect(diagnostics.contains { $0.severity == .error && $0.primaryRange?.start.offset == offset }, "\(call): \(diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func experimentalAnnotationsDoNotPropagateTheirErrorMarker(fromSource: Bool) throws {
        let declarations = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Marker
        @Marker annotation class Meta
        @OptIn(Marker::class) @Meta annotation class Tag(val value: String)
        @OptIn(Marker::class) @Meta fun stable(): Int = 1
        @Marker fun experimental(): Int = 2
        """
        let safe = try frontend(declarations + """
        \nfun ordinary(value: Tag): Tag { stable(); return Tag(value.value) }
        """, fromSource: fromSource)
        #expect(!safe.diagnostics.hasError, "\(safe.diagnostics.diagnostics)")
        #expect(!safe.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" })
        for usage in [
            "@Meta class InvalidSite",
            "fun needsType(value: Meta) {}",
            "fun needsConstructor(): Annotation = Meta()",
            "fun needsFunction(): Int = experimental()",
        ] {
            let invalid = try frontend(declarations + "\n" + usage, fromSource: fromSource).diagnostics.diagnostics
            #expect(invalid.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error && $0.message.contains("Marker") }, "\(usage): \(invalid)")
        }
    }

    private func frontend(_ source: String, fromSource: Bool) throws -> CompilationContext {
        let input = "/tmp/serialization-annotation-contract-\(UUID().uuidString).kt"
        let stdlib: String?
        if fromSource {
            stdlib = nil
        } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "SerialAnnotationContract", inputs: [input], outputPath: "/tmp/serialization-annotation-contract", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: [input: Data(source.utf8)]).context
    }
}

@Suite
struct SerializationKindSemaTests {
    private func analyze(_ source: String) -> CompilationContext {
        let input = "/tmp/serialization-kind-\(UUID().uuidString).kt"
        let options = CompilerOptions(moduleName: "Kinds", inputs: [input], outputPath: "/tmp/kinds",
                                      emit: .executable, target: defaultTargetTriple(), allowDefaultStdlibLibrary: false)
        return CompilerDriver().runFrontend(options: options, inMemorySources: [input: Data(source.utf8)]).context
    }

    @Test(arguments: [false, true])
    func polymorphicKindRetainsTheWarningOptInContract(optedIn: Bool) {
        let context = analyze("""
        import kotlinx.serialization.ExperimentalSerializationApi
        import kotlinx.serialization.descriptors.PolymorphicKind
        \(optedIn ? "@OptIn(ExperimentalSerializationApi::class)" : "")
        fun kind(): PolymorphicKind = PolymorphicKind.OPEN
        """)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let warnings = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ExperimentalSerializationApi")
        }
        #expect(warnings.isEmpty == optedIn)
        #expect(warnings.allSatisfy { $0.severity == .warning })
    }

    @Test
    func internalMarkerRequiresErrorLevelOptIn() {
        let context = analyze("""
        import kotlinx.serialization.InternalSerializationApi
        @InternalSerializationApi fun internalApi() {}
        fun caller() { internalApi() }
        """)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error && $0.message.contains("InternalSerializationApi")
        })
    }

    @Test
    func sealedApiMarkerCannotBeUsedAsADirectAnnotation() {
        let context = analyze("""
        import kotlinx.serialization.SealedSerializationApi
        @SealedSerializationApi class Bad
        """)
        #expect(context.diagnostics.diagnostics.contains { $0.message.contains("not applicable") })
    }

    @Test(arguments: [false, true])
    func sealedApiMarkerRetainsSubclassOptInMessage(optedIn: Bool) {
        let context = analyze("""
        import kotlinx.serialization.SealedSerializationApi
        @SubclassOptInRequired(SealedSerializationApi::class) open class Contract
        \(optedIn ? "@OptIn(SealedSerializationApi::class)" : "")
        class Child: Contract()
        """)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }
        #expect(diagnostics.isEmpty == optedIn)
        let expectedMessage = "This class or interface should not be inherited/implemented outside of kotlinx.serialization library. " +
            "Note it is still permitted to use it directly. Read its documentation about inheritance for details."
        #expect(diagnostics.allSatisfy { $0.severity == .error && $0.message.hasSuffix(expectedMessage) })
        #expect(!optedIn || !context.diagnostics.hasError)
    }

    @Test
    func globalOptInMatchesDuplicateBundledSerializationMarker() throws {
        let directory = "/tmp/serialization-kind-\(UUID().uuidString)"
        let libDir = URL(fileURLWithPath: directory).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        try """
        {"formatVersion": 1, "moduleName": "SerializationMarkerDuplicate", "metadata": "metadata.bin"}
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let importedMarker = MetadataRecord(
            kind: .annotationClass,
            fqName: "kotlinx.serialization.SealedSerializationApi",
            annotations: [MetadataAnnotationRecord(annotationFQName: "kotlin.RequiresOptIn")]
        )
        try Data(MetadataEncoder().serialize([importedMarker]).utf8)
            .write(to: libDir.appendingPathComponent("metadata.bin"))

        let input = "\(directory)/Child.kt"
        let source = """
        package kotlinx.serialization.internal
        import kotlinx.serialization.descriptors.SerialDescriptor
        class Sub: SerialDescriptor { override val serialName = "x" }
        """
        let options = CompilerOptions(
            moduleName: "KotlinxSerialization",
            inputs: [input],
            outputPath: "\(directory)/KotlinxSerialization",
            emit: .library,
            searchPaths: [libDir.path],
            target: defaultTargetTriple(),
            frontendFlags: ["opt-in=kotlinx.serialization.SealedSerializationApi"],
            allowDefaultStdlibLibrary: false
        )
        let context = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [input: Data(source.utf8)]
        ).context
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }
        #expect(diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func sealedKindCannotBeSubclassedInAnotherPackage() {
        let context = analyze("""
        package external
        import kotlinx.serialization.descriptors.SerialKind
        class Bad: SerialKind()
        """)
        #expect(context.diagnostics.diagnostics.contains { $0.message.contains("sealed subclasses must be in the same module") })
    }

    @Test(arguments: [false, true])
    func sourceInjectionRetainsTheStdlibModuleBoundary(nested: Bool) {
        let context = analyze("""
        package kotlinx.serialization.descriptors
        \(nested ? "class Holder { class Bad: SerialKind() }" : "class Bad: SerialKind()")
        """)
        #expect(context.diagnostics.diagnostics.contains { $0.message.contains("sealed subclasses must be in the same module") })
    }

    @Test
    func sealedKindCannotBeConstructed() {
        let context = analyze("""
        import kotlinx.serialization.descriptors.SerialKind
        fun bad() = SerialKind()
        """)
        #expect(context.diagnostics.hasError)
        #expect(context.diagnostics.diagnostics.contains { $0.message.contains("abstract") || $0.message.contains("sealed") })
    }
}

@Suite(.serialized)
struct SerializationPropertyAnnotationMetadataTests {
    @Test(arguments: [false, true])
    func stablePropertyAnnotationMetadataSurvives(fromSource: Bool) throws {
        let context = try frontend("""
        import kotlinx.serialization.*
        class Fields(@Required val required: Int = 1, @Transient val temporary: Int = 2,
                     @EncodeDefault(EncodeDefault.Mode.NEVER) val optional: Int = 3)
        @property:Required val top: Int = 1
        fun mode(): EncodeDefault.Mode = EncodeDefault().mode
        """, fromSource: fromSource)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" })
        let sema = try #require(context.sema)
        for name in ["Required", "Transient", "EncodeDefault"] {
            let fqName = "kotlinx.serialization." + name
            let symbol = try #require(sema.symbols.lookup(fqName: fqName.split(separator: ".").map { context.interner.intern(String($0)) }))
            #expect(sema.symbols.symbol(symbol)?.kind == .annotationClass)
            #expect(sema.symbols.symbol(symbol)?.visibility == .public)
            let annotations = sema.symbols.annotations(for: symbol)
            #expect(annotations.contains { $0.annotationFQName == "kotlin.annotation.MustBeDocumented" })
            #expect(!annotations.contains { $0.annotationFQName == "kotlinx.serialization.ExperimentalSerializationApi" })
            let target = try #require(annotations.first { $0.annotationFQName == "kotlin.annotation.Target" })
            #expect(target.arguments.count == 1 && target.arguments[0].contains("PROPERTY"))
            #expect(resolvedAnnotationRetention(MetadataAnnotationRecord(annotationFQName: fqName),
                symbols: sema.symbols, interner: context.interner) == .runtime)
        }
        let mode = try #require(context.symbol("kotlinx.serialization.EncodeDefault.Mode"))
        #expect(sema.symbols.symbol(mode)?.kind == .enumClass)
        #expect(sema.symbols.symbol(mode)?.visibility == .public)
        let records = MetadataEncoder().buildRecords(symbols: sema.symbols, types: sema.types,
            moduleName: "PropertyAnnotationMetadata", interner: context.interner, functionLinkNames: [:])
        let decoded = MetadataDecoder().decode(MetadataEncoder().serialize(records))
        for (field, name) in [("required", "Required"), ("temporary", "Transient"), ("optional", "EncodeDefault")] {
            let record = try #require(decoded.first { $0.fqName == "Fields." + field })
            let annotation = try #require(record.annotations.first { $0.annotationFQName == "kotlinx.serialization." + name })
            #expect(resolvedAnnotationRetention(annotation, symbols: sema.symbols, interner: context.interner) == .runtime)
            let symbol = try #require(sema.symbols.lookup(
                fqName: [context.interner.intern("Fields"), context.interner.intern(field)]
            ))
            #expect(sema.symbols.annotations(for: symbol).contains { $0.factorySymbol != nil })
        }
    }

    @Test(arguments: [false, true])
    func primaryPropertiesReceiveOnlyTheirApplicableAnnotations(fromSource: Bool) throws {
        let context = try frontend("""
        @Target(AnnotationTarget.PROPERTY) annotation class PropertyTag(val value: String)
        @Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY) annotation class DualTag(val value: String)
        @Target(AnnotationTarget.FIELD) annotation class FieldTag
        @Target(AnnotationTarget.PROPERTY_GETTER) annotation class GetterTag
        typealias Alias = PropertyTag
        class Aliased(@Alias("alias") val aliasValue: Int)
        class Targeted(@PropertyTag("implicit") val implicit: Int,
            @property:PropertyTag("explicit") val explicit: Int,
            @DualTag("default-param") val parameter: Int,
            @param:DualTag("explicit-param") val explicitParameter: Int,
            @field:FieldTag val field: Int, @get:GetterTag val getter: Int) {
            class Nested(@PropertyTag("nested") val nested: Int)
        }
        fun local() { class Local(@PropertyTag("local") val localValue: Int); Local(1) }
        @Target(AnnotationTarget.PROPERTY) annotation class Tag(val value: String)
        class Outer {
            @Target(AnnotationTarget.PROPERTY) annotation class Tag(val value: String)
            fun local() { class Local(@Tag("nested-tag") val lexicalValue: Int); Local(1) }
            fun nestedLocal() {
                class First {
                    fun nested() { class Second(@Tag("nested-local-tag") val nestedLexicalValue: Int); Second(1) }
                }
                First().nested()
            }
        }
        """, fromSource: fromSource)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        for name in ["implicit", "explicit", "nested", "localValue", "aliasValue"] {
            let symbol = try #require(sema.symbols.allSymbols().first { $0.kind == .property && context.interner.resolve($0.name) == name })
            let annotation = try #require(sema.symbols.annotations(for: symbol.id).first { $0.annotationFQName == "PropertyTag" })
            #expect(annotation.factorySymbol != nil)
        }
        for name in ["parameter", "explicitParameter", "field", "getter"] {
            let symbol = try #require(sema.symbols.lookup(fqName: [context.interner.intern("Targeted"), context.interner.intern(name)]))
            #expect(sema.symbols.annotations(for: symbol).isEmpty)
        }
        for name in ["lexicalValue", "nestedLexicalValue"] {
            let lexicalProperty = try #require(sema.symbols.allSymbols().first {
                $0.kind == .property && context.interner.resolve($0.name) == name
            })
            let lexicalAnnotation = try #require(sema.symbols.annotations(for: lexicalProperty.id).first)
            #expect(lexicalAnnotation.annotationFQName == "Outer.Tag")
            #expect(lexicalAnnotation.factorySymbol != nil)
        }
    }

    @Test(arguments: [false, true])
    func propertySuppressionDoesNotReachOtherMembers(fromSource: Bool) throws {
        let source = """
        class Suppressed(@property:Suppress("KSWIFTK-SEMA-0022") val value: Int = suppressedMissing) {
            fun broken(): Int = memberMissing
        }
        """
        let context = try frontend(source, fromSource: fromSource)
        let member = try #require(source.range(of: "memberMissing"))
        let memberOffset = source.utf8.distance(from: source.utf8.startIndex, to: member.lowerBound)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0022" && $0.primaryRange?.start.offset == memberOffset
        })
        let initializer = try #require(source.range(of: "suppressedMissing"))
        let initializerOffset = source.utf8.distance(from: source.utf8.startIndex, to: initializer.lowerBound)
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0022" && $0.primaryRange?.start.offset == initializerOffset
        })
    }

    @Test(arguments: [false, true])
    func propertyAnnotationTargetsRejectOtherSites(fromSource: Bool) throws {
        let probes = [
            "@Required class BadRequired", "@Transient class BadTransient", "@EncodeDefault class BadDefault",
            "@Required fun badRequired() {}", "@Transient fun badTransient() {}", "@EncodeDefault fun badDefault() {}",
            "class BadField(@field:Required val value: Int)", "class BadGetter(@get:Transient val value: Int)",
            "class BadParameter(@param:EncodeDefault val value: Int)",
        ]
        let inputs = probes.indices.map { "/tmp/property-target-\(UUID().uuidString)-\($0).kt" }
        let sources = Dictionary(uniqueKeysWithValues: zip(inputs, probes).map { ($0.0, Data(("import kotlinx.serialization.*\n" + $0.1).utf8)) })
        let context = CompilerDriver().runFrontend(options: try options(inputs: inputs, fromSource: fromSource), inMemorySources: sources).context
        for (input, probe) in zip(inputs, probes) {
            let file = try #require(context.sourceManager.fileID(forPath: input))
            #expect(context.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" && $0.primaryRange?.start.file == file
            }, "\(probe): \(context.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func invalidArgumentsAndNonconstantModesAreRejected(fromSource: Bool) throws {
        let source = """
        import kotlinx.serialization.*
        fun badArguments() {
            Required(1)
            Transient(1)
            EncodeDefault(null)
            EncodeDefault(1)
            EncodeDefault(value = EncodeDefault.Mode.ALWAYS)
        }
        @EncodeDefault(EncodeDefault.Mode.valueOf("ALWAYS")) val nonconstant: Int = 1
        class InvalidPrimary(@EncodeDefault(EncodeDefault.Mode.valueOf("NEVER")) val nonconstant: Int)
        """
        let context = try frontend(source, fromSource: fromSource)
        let diagnostics = context.diagnostics.diagnostics
        for call in ["Required(1)", "Transient(1)", "EncodeDefault(null)", "EncodeDefault(1)", "EncodeDefault(value = EncodeDefault.Mode.ALWAYS)"] {
            let range = try #require(source.range(of: call))
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            #expect(diagnostics.contains { $0.severity == .error && $0.primaryRange?.start.offset == offset }, "\(call): \(diagnostics)")
        }
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST" })
        let primary = try #require(source.range(of: "EncodeDefault.Mode.valueOf(\"NEVER\")"))
        let primaryOffset = source.utf8.distance(from: source.utf8.startIndex, to: primary.lowerBound)
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST" && $0.primaryRange?.start.offset == primaryOffset })
    }

    private func frontend(_ source: String, fromSource: Bool) throws -> CompilationContext {
        let input = "/tmp/serialization-property-contract-\(UUID().uuidString).kt"
        return CompilerDriver().runFrontend(options: try options(inputs: [input], fromSource: fromSource),
            inMemorySources: [input: Data(source.utf8)]).context
    }

    private func options(inputs: [String], fromSource: Bool) throws -> CompilerOptions {
        let stdlib: String?
        if fromSource {
            stdlib = nil
        } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerOptions(moduleName: "PropertyAnnotationContract", inputs: inputs, outputPath: "/tmp/property-annotation-contract", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: !fromSource)
    }
}
