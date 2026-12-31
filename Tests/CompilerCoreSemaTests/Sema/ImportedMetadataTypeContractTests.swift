@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedHierarchyRestorationContractTests {
    @Test
    func compactMetadataRetainsEdgesAndSealedCompleteness() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manifest = """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "HierarchyContract", "metadata": "metadata.bin"}
        """
        let records = [
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Root", fqName: "proof.Root", modality: .abstract,
                           isSealedClass: true, sealedSubclassFQNames: ["proof.ChildB", "proof.ChildA"]),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_ChildA", fqName: "proof.ChildA", superFQName: "proof.Root"),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_ChildB", fqName: "proof.ChildB", superFQName: "proof.Root"),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Partial", fqName: "proof.Partial", modality: .abstract,
                           isSealedClass: true, sealedSubclassFQNames: ["proof.Present", "proof.Absent"]),
            MetadataRecord(kind: .class, mangledName: "_KK_proof_Present", fqName: "proof.Present", superFQName: "proof.Partial"),
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: """
        fun fromA(value: proof.ChildA): proof.Root = value
        fun fromB(value: proof.ChildB): proof.Root = value
        fun fromPartial(value: proof.Present): proof.Partial = value
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let root = try #require(ctx.symbol("proof.Root"))
            let childA = try #require(ctx.symbol("proof.ChildA"))
            let childB = try #require(ctx.symbol("proof.ChildB"))
            let partial = try #require(ctx.symbol("proof.Partial"))
            let present = try #require(ctx.symbol("proof.Present"))

            for (child, parent) in [(childA, root), (childB, root), (present, partial)] {
                #expect(sema.symbols.directSupertypes(for: child).filter { $0 == parent }.count == 1)
                #expect(sema.types.isNominalSubtypeSymbol(child, of: parent))
            }
            #expect(sema.symbols.sealedSubclasses(for: root) == [childB, childA])
            #expect(sema.symbols.sealedSubclasses(for: partial) == [])
        }
    }
}

#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedNominalSupertypeAuthorityTests {
    @Test
    func freshProjectMetadataRetainsGenericSupertypeArgumentsInBothStores() throws {
        let producer = """
        package hierarchy
        interface Transform<in T, out R> {
            fun apply(value: T): R
        }
        interface Converter<T> : Transform<T, T?>
        interface FunctionConverter<T> : (T) -> T?
        interface Unused<T> : Transform<T, T?>
        """
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Exercise the production compact metadata encoder from real source Sema.
        // The Sema-only test product deliberately does not emit object files.
        let sourceContext = try semaContext(from: producer, moduleName: "Hierarchy", includeStdlib: false)
        let sourceSema = try #require(sourceContext.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sourceSema.symbols, types: sourceSema.types, moduleName: "Hierarchy",
            interner: sourceContext.interner, functionLinkNames: [:],
            includeSynthetic: false, includeSyntheticNominalAnchors: false
        )
        let metadata = encoder.serializeCompactIndexed(records)
        for owner in ["Converter", "FunctionConverter"] {
            let record = try #require(MetadataDecoder().decode(metadata).first { $0.fqName == "hierarchy.\(owner)" })
            try #require(record.nominalSupertypeSignatures.count == 1)
        }
        let artifact = directory.appendingPathComponent("Hierarchy.kklib")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        let target = sourceContext.options.target
        let manifest = """
        {"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"Hierarchy","kotlinLanguageVersion":"2.4.20","target":"\(target.arch)-\(target.vendor)-\(target.os)","metadata":"metadata.bin"}
        """
        try manifest.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: artifact.appendingPathComponent("metadata.bin"))
        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        import hierarchy.Converter
        import hierarchy.FunctionConverter
        import hierarchy.Transform
        fun convert(value: Converter<Int>): Transform<Int, Int?> = value
        fun invoke(value: FunctionConverter<Int>): Int? = value(1)
        """.write(to: consumer, atomically: true, encoding: .utf8)
        let context = makeCompilationContext(
            inputs: [consumer.path], searchPaths: [artifact.path], includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.errorDiagnostics)")
        let sema = try #require(context.sema)

        func lookup(_ path: [String]) throws -> SymbolID {
            try #require(sema.symbols.lookupNominal(fqName: path.map(context.interner.intern)))
        }
        let unused = try #require(sema.symbols.lookup(fqName: ["hierarchy", "Unused"].map(context.interner.intern)))
        #expect(sema.symbols.isUnmaterializedImportedShell(unused))
        for (childName, parentPath, projected) in [
            ("Converter", ["hierarchy", "Transform"], false),
            ("FunctionConverter", ["kotlin", "Function", "Function1"], true),
        ] {
            let child = try lookup(["hierarchy", childName])
            let parent = try lookup(parentPath)
            let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: child).first)
            let inputType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            let resultType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
            let expected: [TypeArg] = projected
                ? [.in(inputType), .out(resultType)] : [.invariant(inputType), .invariant(resultType)]
            #expect(sema.symbols.directSupertypes(for: child).contains(parent))
            #expect(sema.types.directNominalSupertypes(for: child).contains(parent))
            #expect(sema.types.nominalSupertypeTypeArgs(for: child, supertype: parent) == expected)
            #expect(sema.symbols.supertypeTypeArgs(for: child, supertype: parent) == expected)
        }
        #expect(sema.symbols.isUnmaterializedImportedShell(unused))
    }
}

@Suite
struct ImportedTypeAliasSyntheticParameterTests {
    @Test(arguments: [false, true])
    func collectsUniqueSyntheticParametersAcrossNestedTypeShapes(useCache: Bool) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let target = TargetTriple.hostDefault()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "AliasParameters",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": "0.1.0",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "metadata": "metadata.bin",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: dir.appendingPathComponent("manifest.json"))

        // Context receivers, extension receiver, invariant/out/in/star arguments,
        // intersection parts, KClass argument, repeated and boundary T0 tokens.
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "aliasprobe.Container",
                           nominalTypeParameters: "T90:i,T91:i,T92:i,T93:i"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Combined",
                           typeSignature: "F2<C2<T3,T0>,RT2,Laliasprobe.Container<T5,O<T1>,N<T3>,*>;,X<T4&T1>,KC<T7>>"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Repeated",
                           typeSignature: "F1<T0,T0>"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Plain",
                           typeSignature: "I"),
        ]
        try MetadataEncoder().serializeCompactIndexed(records).write(
            to: dir.appendingPathComponent("metadata.bin"), options: .atomic
        )

        try withTemporaryFile(contents: "fun main() = 0") { source in
            let ctx = makeCompilationContext(inputs: [source], emit: .kirDump, searchPaths: [dir.path],
                                             includeStdlib: false)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let cache = useCache ? LibraryMetadataCache() : nil
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore(), cache: cache
            )
            let base = DataFlowSemaPhase.syntheticTypeParameterBase
            for (name, expectedOffsets) in [
                ("Combined", [0, 1, 2, 3, 4, 5, 7]),
                ("Repeated", [0]),
                ("Plain", []),
            ] {
                let alias = try #require(symbols.lookup(fqName: ["aliasprobe", name].map(interner.intern)))
                #expect(symbols.typeAliasUnderlyingType(for: alias) != nil)
                #expect(symbols.typeAliasTypeParameters(for: alias).map(\.rawValue)
                    == expectedOffsets.map { base - Int32($0) })
            }
            #expect(!diagnostics.hasError)
            #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0003" || $0.code == "KSWIFTK-LIB-0004" })
        }
    }
}

@Suite
struct ImportedBindingSignatureContextTests {
    @Test(arguments: [false, true])
    func importsCallableAndNominalSignaturesWithOrWithoutCache(useCache: Bool) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let target = TargetTriple.hostDefault()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "SignatureContext",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": "0.1.0",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "metadata": "metadata.bin",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: dir.appendingPathComponent("manifest.json"))
        let records = [
            MetadataRecord(kind: .function, mangledName: "_", fqName: "probe.f", typeSignature: "F0<I>", abiReturnTypeSignature: "B"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "probe.plain", typeSignature: "F0<I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.member", typeSignature: "I",
                           propertyGetterExternalLinkName: "probe_get_member",
                           propertyGetterAbiReturnTypeSignature: "B"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.ext", typeSignature: "I",
                           typeParameterUpperBoundsSignatures: [["I"]], callableTypeParameterSignatures: ["T42"],
                           propertyReceiverTypeSignature: "T42", propertyGetterExternalLinkName: "probe_get_ext",
                           propertyGetterAbiReturnTypeSignature: "B"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "probe.Box",
                           typeParameterUpperBoundsSignatures: [["I"]], nominalTypeParameters: "T43:o"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.bad", typeSignature: "I",
                           propertyReceiverTypeSignature: "?", propertyGetterExternalLinkName: "probe_get_bad",
                           propertyGetterAbiReturnTypeSignature: "UNREACHED_SIGNATURE"),
        ]
        try MetadataEncoder().serializeCompactIndexed(records).write(
            to: dir.appendingPathComponent("metadata.bin"), options: .atomic
        )

        try withTemporaryFile(contents: "fun main() = 0") { source in
            let ctx = makeCompilationContext(inputs: [source], emit: .kirDump, searchPaths: [dir.path],
                                             includeStdlib: false)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let cache = useCache ? LibraryMetadataCache() : nil
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore(), cache: cache
            )

            func imported(_ name: String) throws -> SymbolID {
                try #require(symbols.lookup(fqName: ["probe", name].map(interner.intern)))
            }
            let f = try imported("f")
            let plain = try imported("plain")
            #expect(symbols.functionSignature(for: f)?.returnType == types.intType)
            #expect(symbols.functionABIReturnType(for: f) == types.byteType)
            #expect(symbols.functionABIReturnType(for: plain) == nil)

            let member = try imported("member")
            let memberGetter = try #require(symbols.extensionPropertyGetterAccessor(for: member))
            #expect(symbols.functionABIReturnType(for: memberGetter) == types.byteType)
            let ext = try imported("ext")
            let extGetter = try #require(symbols.extensionPropertyGetterAccessor(for: ext))
            let signature = try #require(symbols.functionSignature(for: extGetter))
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(signature.receiverType != nil)
            #expect(signature.typeParameterUpperBoundsList == [[types.intType]])
            #expect(symbols.functionABIReturnType(for: extGetter) == types.byteType)

            let box = try imported("Box")
            // Nominal bounds live in the compact body, not its registration shell.
            symbols.ensureLazyImportedMetadataLoaded(for: box)
            #expect(types.nominalTypeParameterSymbols(for: box).count == 1)
            #expect(types.nominalTypeParameterVariances(for: box) == [.out])
            #expect(types.nominalTypeParameterUpperBounds(for: box) == [[types.intType]])

            let bad = try imported("bad")
            #expect(symbols.extensionPropertyGetterAccessor(for: bad) == nil)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.contains { $0.message.contains("Malformed type signature") && $0.message.contains(": ? (") })
            #expect(!warnings.contains { $0.message.contains("UNREACHED_SIGNATURE") })
            #expect(!diagnostics.hasError)
        }
    }
}
#endif
