@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedBooleanConstValidationTests {
    @Test(arguments: ["b:0", "b:1", "b:", "b:2", "b:false", "b:garbage", "b:01"], [false, true])
    func onlyCanonicalBooleanMetadataCanInitializeConsumerConst(literal: String, indexed: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var completed = false
        defer { if completed { try? FileManager.default.removeItem(at: directory) } }
        let artifact = directory.appendingPathComponent("boolean.kklib")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        try """
        {"formatVersion":1,"moduleName":"BooleanMetadata","metadata":"metadata.bin"}
        """.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(
            kind: .property, fqName: "booleanproducer.ENABLED", typeSignature: "Z",
            constValueLiteral: literal
        )
        let encoder = MetadataEncoder()
        let metadata = indexed ? encoder.serializeIndexed([record]) : encoder.serialize([record])
        try metadata.write(to: artifact.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let source = directory.appendingPathComponent("Consumer.kt")
        try """
        package booleanconsumer
        import booleanproducer.ENABLED
        const val COPIED: Boolean = ENABLED
        """.write(to: source, atomically: true, encoding: .utf8)
        let ctx = makeCompilationContext(
            inputs: [source.path], searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let imported = try #require(ctx.symbol("booleanproducer.ENABLED"))
        let copied = try #require(ctx.symbol("booleanconsumer.COPIED"))
        let canonical = literal == "b:0" || literal == "b:1"
        try #require(sema.symbols.symbol(imported)?.flags.contains(.constValue) == canonical)
        if canonical {
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try #require(sema.symbols.constValueExprKind(for: copied) == .boolLiteral(literal == "b:1"))
        } else {
            let errors = ctx.errorDiagnostics
            try #require(errors.count == 1, "\(errors)")
            try #require(errors.first?.code == "KSWIFTK-SEMA-0083")
            try #require(sema.symbols.constValueExprKind(for: imported) == nil)
            try #require(sema.symbols.constValueExprKind(for: copied) == nil)
        }
        completed = true
    }
}

// Records come from real Kotlin producer Sema and the production encoder.
// This Core test is not a claim of native-object producer/link validation.
@Suite
struct ImportedConstProducerContractTests {
    @Test(arguments: [false, true])
    func producerConstContractSurvivesConsumerImport(indexed: Bool) throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var completed = false
        defer { if completed { try? fm.removeItem(at: base) } }
        let producerPath = base.appendingPathComponent("Producer.kt")
        try """
        package constantproducer
        class Capacity {
            companion object {
                const val SIZE: Int = 8192
                const val MESSAGE: String = "日本語 🐈"
                val ordinary: Int = 8192
            }
        }
        """.write(to: producerPath, atomically: true, encoding: .utf8)
        let producer = makeCompilationContext(
            inputs: [producerPath.path], moduleName: "ConstProducer", includeStdlib: false
        )
        try runSema(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: producerSema.symbols, types: producerSema.types,
            moduleName: "ConstProducer", interner: producer.interner, functionLinkNames: [:]
        ).filter { $0.fqName == "constantproducer" || $0.fqName.hasPrefix("constantproducer.") }
        let constant = try #require(records.first { $0.fqName == "constantproducer.Capacity.Companion.SIZE" })
        let ordinary = try #require(records.first { $0.fqName == "constantproducer.Capacity.Companion.ordinary" })
        try #require(constant.constValueLiteral == "i:8192")
        try #require(ordinary.constValueLiteral == nil)

        let artifact = base.appendingPathComponent("producer.kklib")
        try fm.createDirectory(at: artifact, withIntermediateDirectories: true)
        try """
        {"formatVersion":1,"moduleName":"ConstProducer","metadata":"metadata.bin"}
        """.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let metadata = indexed ? encoder.serializeIndexed(records) : encoder.serialize(records)
        try metadata.write(to: artifact.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        let positivePath = base.appendingPathComponent("Positive.kt")
        try """
        package constantconsumer
        import constantproducer.Capacity
        const val COPIED = Capacity.SIZE
        const val COPIED_MESSAGE = Capacity.MESSAGE
        fun ordinaryValue(): Int = Capacity.ordinary
        """.write(to: positivePath, atomically: true, encoding: .utf8)
        let positive = makeCompilationContext(
            inputs: [positivePath.path], moduleName: "ConstConsumer",
            searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(positive)
        try #require(!positive.diagnostics.hasError, "\(positive.diagnostics.diagnostics)")
        let sema = try #require(positive.sema)
        let imported = try #require(positive.symbol("constantproducer.Capacity.Companion.SIZE"))
        try #require(sema.symbols.symbol(imported)?.flags.contains(.constValue) == true)
        try #require(sema.symbols.constValueExprKind(for: imported) == .intLiteral(8192))
        let copied = try #require(positive.symbol("constantconsumer.COPIED"))
        try #require(sema.symbols.constValueExprKind(for: copied) == .intLiteral(8192))
        let copiedMessage = try #require(positive.symbol("constantconsumer.COPIED_MESSAGE"))
        try #require(sema.symbols.constValueExprKind(for: copiedMessage) ==
            .stringLiteral(positive.interner.intern("日本語 🐈")))
        let ordinaryImported = try #require(positive.symbol("constantproducer.Capacity.Companion.ordinary"))
        try #require(sema.symbols.symbol(ordinaryImported)?.flags.contains(.constValue) == false)
        try #require(sema.symbols.constValueExprKind(for: ordinaryImported) == nil)

        let negativePath = base.appendingPathComponent("Negative.kt")
        try """
        package invalidconsumer
        import constantproducer.Capacity
        const val NOT_CONSTANT = Capacity.ordinary
        """.write(to: negativePath, atomically: true, encoding: .utf8)
        let negative = makeCompilationContext(
            inputs: [negativePath.path], moduleName: "NegativeConsumer",
            searchPaths: [artifact.path], includeStdlib: false
        )
        try runSema(negative)
        let errors = negative.errorDiagnostics
        try #require(errors.count == 1, "\(errors)")
        try #require(errors.first?.code == "KSWIFTK-SEMA-0083")
        let negativeSema = try #require(negative.sema)
        let invalid = try #require(negativeSema.symbols.lookup(
            fqName: ["invalidconsumer", "NOT_CONSTANT"].map(negative.interner.intern)
        ))
        try #require(negativeSema.symbols.constValueExprKind(for: invalid) == nil)
        completed = true
    }
}

@Suite
struct ImportedInnerClassMetadataTests {
    private func producerRecords() throws -> (records: [MetadataRecord], outerOffset: Int) {
        var result: (records: [MetadataRecord], outerOffset: Int)?
        let ctx = try semaContext(
            from: """
        package importedinner
        open class Parent(val marker: Int)
        class Outer {
            inner class Inner : Parent(7)
            class Nested
            private val hidden = 9
        }
        enum class EnumOuter {
            VALUE;
            inner class Inner
        }
        """,
            moduleName: "InnerProducer",
            includeStdlib: false
        )
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let inner = try #require(ctx.symbol("importedinner.Outer.Inner"))
        let field = try #require(sema.symbols.outerInstanceFieldSymbol(for: inner))
        let offset = try #require(sema.symbols.nominalLayout(for: inner)?.fieldOffsets[field])
        // A base-class field precedes $outer; the importer cannot assume slot 2.
        try #require(offset > 2)
        result = (MetadataEncoder().buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "InnerProducer", interner: ctx.interner,
            functionLinkNames: [:], includeNonPublic: false, includeSynthetic: false
        ), offset)
        return try #require(result)
    }

    private func metadataData(_ records: [MetadataRecord], format: String) -> Data {
        let encoder = MetadataEncoder()
        switch format {
        case "v1": return Data(encoder.serialize(records).utf8)
        case "v2": return Data(encoder.serializeIndexed(records).utf8)
        default: return encoder.serializeCompactIndexed(records)
        }
    }

    private func writeMetadata(_ records: [MetadataRecord], format: String, directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "{\"formatVersion\":\(format == "v3" ? 2 : 1),\"moduleName\":\"InnerProducer\",\"metadata\":\"metadata.bin\"}"
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadataData(records, format: format).write(to: directory.appendingPathComponent("metadata.bin"))
    }

    @Test(arguments: ["v1", "v2", "v3"])
    func innerFlagPrivateStorageAndConstructorCallSurviveImport(format: String) throws {
        let producer = try producerRecords()
        let record = try #require(producer.records.first { $0.fqName == "importedinner.Outer.Inner" })
        try #require(record.isInnerClass)
        try #require(record.fieldOffsets?.contains("importedinner.Outer.Inner.$outer@\(producer.outerOffset)") == true)
        try #require(!producer.records.contains { $0.fqName.hasSuffix(".$outer") || $0.fqName == "importedinner.Outer.hidden" })
        let ctor = try #require(producer.records.first { $0.fqName == "importedinner.Outer.Inner.<init>" })
        try #require(ctor.arity == 0 && ctor.valueParameterNames.isEmpty)
        let decoded = MetadataDecoder().decode(metadataData(producer.records, format: format))
        try #require(decoded.first { $0.fqName == record.fqName }?.isInnerClass == true)
        if format != "v1" {
            let file = try #require(IndexedMetadataFile(data: metadataData(producer.records, format: format)))
            // Member constructor discovery reads the compact symbol before its body.
            try #require(file.entries.first { $0.record.fqName == record.fqName }?.record.isInnerClass == true)
        }
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        defer { try? FileManager.default.removeItem(at: library) }
        try writeMetadata(producer.records, format: format, directory: library)
        try withTemporaryFile(contents: "import importedinner.*\nfun main() { Outer().Inner() }\nfun fromEnum(value: EnumOuter): EnumOuter.Inner = value.Inner()") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let inner = try #require(ctx.symbol("importedinner.Outer.Inner"))
            try #require(sema.symbols.symbol(inner)?.flags.contains(.innerClass) == true)
            // Querying this map must materialize a lazy nominal before returning.
            let field = try #require(sema.symbols.outerInstanceFieldSymbol(for: inner))
            try #require(sema.symbols.symbol(field)?.visibility == .private)
            try #require(sema.symbols.parentSymbol(for: field) == inner)
            try #require(sema.symbols.propertyType(for: field) != nil)
            try #require(sema.symbols.nominalLayout(for: inner)?.fieldOffsets[field] == producer.outerOffset)
            let constructor = try #require(ctx.symbol("importedinner.Outer.Inner.<init>"))
            try #require(sema.symbols.functionSignature(for: constructor)?.parameterTypes.isEmpty == true)
            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
            let store = try #require(kirCalls(to: .arraySet, in: body, interner: ctx.interner).first { call in
                guard call.arguments.count == 3,
                      case let .intLiteral(offset)? = module.arena.expr(call.arguments[1]) else { return false }
                return offset == Int64(producer.outerOffset)
            })
            let call = try #require(kirCalls(to: constructor, in: body).first)
            try #require(store.index < call.index)
            try #require(call.arguments.count == 1 && call.arguments.first == store.arguments.first)
            try #require(store.arguments[0] != store.arguments[2])

            // Kotlin permits an enum enclosing instance as well as a class.
            let enumInner = try #require(sema.symbols.lookup(fqName:
                ["importedinner", "EnumOuter", "Inner"].map(ctx.interner.intern)))
            let enumField = try #require(sema.symbols.outerInstanceFieldSymbol(for: enumInner))
            let enumOwner = try #require(sema.symbols.parentSymbol(for: enumInner))
            try #require(sema.symbols.symbol(enumOwner)?.kind == .enumClass)
            try #require(sema.symbols.symbol(enumField)?.visibility == .private)
            let enumOffset = try #require(sema.symbols.nominalLayout(for: enumInner)?.fieldOffsets[enumField])
            let enumConstructor = try #require(sema.symbols.lookup(fqName:
                ["importedinner", "EnumOuter", "Inner", "<init>"].map(ctx.interner.intern)))
            let enumBody = try findKIRFunctionBody(named: "fromEnum", in: module, interner: ctx.interner)
            let enumStore = try #require(kirCalls(to: .arraySet, in: enumBody, interner: ctx.interner).first { call in
                guard call.arguments.count == 3,
                      case let .intLiteral(offset)? = module.arena.expr(call.arguments[1]) else { return false }
                return offset == Int64(enumOffset)
            })
            let enumCall = try #require(kirCalls(to: enumConstructor, in: enumBody).first)
            try #require(enumStore.index < enumCall.index)
            try #require(enumCall.arguments.count == 1 && enumCall.arguments.first == enumStore.arguments.first)
        }
    }

    @Test(arguments: ["v1", "v2", "v3"], [false, true])
    func unmarkedNestedClassKeepsStaticConstruction(format: String, instanceReceiver: Bool) throws {
        let producer = try producerRecords()
        let nested = try #require(producer.records.first { $0.fqName == "importedinner.Outer.Nested" })
        try #require(!nested.isInnerClass)
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        defer { try? FileManager.default.removeItem(at: library) }
        try writeMetadata(producer.records, format: format, directory: library)
        let call = instanceReceiver ? "Outer().Nested()" : "Outer.Nested()"
        try withTemporaryFile(contents: "import importedinner.*\nfun main() { \(call) }") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == instanceReceiver, "\(ctx.diagnostics.diagnostics)")
            if instanceReceiver { assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx) }
        }
    }
}

@Suite
struct ImportedMetadataVisibilityTests {
    @Test
    func visibilitySurvivesMetadataRoundTripAndLegacyDefaultsPublic() throws {
        let records = [
            MetadataRecord(kind: .function, visibility: .internal, mangledName: "internalFn", fqName: "demo.internalFn"),
            MetadataRecord(kind: .property, visibility: .private, mangledName: "secret", fqName: "demo.secret"),
            MetadataRecord(kind: .class, visibility: .protected, mangledName: "Nested", fqName: "demo.Nested"),
            MetadataRecord(kind: .function, mangledName: "publicFn", fqName: "demo.publicFn"),
        ]
        let text = MetadataEncoder().serialize(records)
        let decoded = MetadataDecoder().decode(text)
        #expect(decoded.map(\.visibility) == [.internal, .private, .protected, .public])
        #expect(!text.contains("visibility=public"))

        let old = MetadataDecoder().decode("symbols=1\nfunction old fq=demo.old schema=v1 arity=0")
        #expect(try #require(old.first).visibility == .public)
        let invalid = MetadataDecoder().decode("symbols=1\nfunction invalid fq=demo.invalid schema=v1 visibility=invalid")
        #expect(try #require(invalid.first).visibility == .private)
    }

    @Test
    func importedInternalAndPrivateCannotBeCalledFromClient() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let file = FileID(rawValue: 100)
        func imported(_ name: String, _ visibility: Visibility) -> SemanticSymbol {
            let interned = interner.intern(name)
            let id = symbols.define(
                kind: .function,
                name: interned,
                fqName: [interned],
                declSite: nil,
                visibility: visibility,
                flags: [.importedLibrary]
            )
            return symbols.symbol(id)!
        }
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        #expect(checker.isAccessible(imported("publicFn", .public), fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(imported("internalFn", .internal), fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(imported("privateFn", .private), fromFile: file, enclosingClass: nil))
        let suppressed = VisibilityChecker(symbols: symbols, interner: interner, invisibleAccessFiles: [file.rawValue])
        #expect(suppressed.isAccessible(imported("publishedApi", .internal), fromFile: file, enclosingClass: nil))

        let className = interner.intern("Hidden")
        let hiddenClass = symbols.define(
            kind: .class, name: className, fqName: [className],
            declSite: nil, visibility: .internal, flags: [.importedLibrary]
        )
        let ctorName = interner.intern("<init>")
        let constructor = symbols.define(
            kind: .constructor, name: ctorName, fqName: [className, ctorName],
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        symbols.setParentSymbol(hiddenClass, for: constructor)
        #expect(!checker.isAccessible(symbols.symbol(constructor)!, fromFile: file, enclosingClass: nil))
    }

    @Test
    func importedInternalAccessHonorsDiagnosticSuppressionWithoutWideningPrivateAccess() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let file = FileID(rawValue: 100)
        let range = SourceRange(
            start: SourceLocation(file: file, offset: 10),
            end: SourceLocation(file: file, offset: 20)
        )
        let outsideRange = SourceRange(
            start: SourceLocation(file: file, offset: 30),
            end: SourceLocation(file: file, offset: 40)
        )
        diagnostics.addSuppression(code: "INVISIBLE_MEMBER", range: range)

        func imported(_ name: String, _ visibility: Visibility) -> SemanticSymbol {
            let interned = interner.intern(name)
            let id = symbols.define(
                kind: .function,
                name: interned,
                fqName: [interned],
                declSite: nil,
                visibility: visibility,
                flags: [.importedLibrary]
            )
            return symbols.symbol(id)!
        }

        let checker = VisibilityChecker(symbols: symbols, diagnostics: diagnostics, interner: interner)
        let internalSymbol = imported("internalFn", .internal)
        let privateSymbol = imported("privateFn", .private)
        #expect(checker.isAccessible(internalSymbol, fromFile: file, enclosingClass: nil, usageRange: range))
        #expect(!checker.isAccessible(internalSymbol, fromFile: file, enclosingClass: nil, usageRange: outsideRange))
        #expect(!checker.isAccessible(privateSymbol, fromFile: file, enclosingClass: nil, usageRange: range))
    }

    @Test
    func privateAccessKeepsFileLocalAndCompanionScopes() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let file = FileID(rawValue: 100)
        let otherFile = FileID(rawValue: 101)
        func define(
            _ name: String,
            kind: SymbolKind,
            visibility: Visibility,
            declarationFile: FileID? = nil
        ) -> SymbolID {
            let interned = interner.intern(name)
            let declSite = declarationFile.map { fileID in
                let location = SourceLocation(file: fileID, offset: 0)
                return SourceRange(start: location, end: location)
            }
            return symbols.define(
                kind: kind,
                name: interned,
                fqName: [interned],
                declSite: declSite,
                visibility: visibility
            )
        }

        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let filePrivate = try #require(symbols.symbol(define(
            "FilePrivate", kind: .class, visibility: .private, declarationFile: file
        )))
        #expect(checker.isAccessible(filePrivate, fromFile: file, enclosingClass: nil))
        #expect(!checker.isAccessible(filePrivate, fromFile: otherFile, enclosingClass: nil))

        let local = try #require(symbols.symbol(define("local", kind: .local, visibility: .private)))
        #expect(checker.isAccessible(local, fromFile: otherFile, enclosingClass: nil))

        let owner = define("Owner", kind: .class, visibility: .public)
        let companion = define("Companion", kind: .object, visibility: .public)
        symbols.setCompanionObjectSymbol(companion, for: owner)
        let ownerMember = define("ownerMember", kind: .property, visibility: .private)
        symbols.setParentSymbol(owner, for: ownerMember)
        let ownerMemberSymbol = try #require(symbols.symbol(ownerMember))
        #expect(checker.isAccessible(ownerMemberSymbol, fromFile: otherFile, enclosingClass: companion))

        let companionMember = define("companionMember", kind: .property, visibility: .private)
        symbols.setParentSymbol(companion, for: companionMember)
        let companionMemberSymbol = try #require(symbols.symbol(companionMember))
        #expect(checker.isAccessible(companionMemberSymbol, fromFile: otherFile, enclosingClass: owner))

        let nested = define("Nested", kind: .class, visibility: .public)
        symbols.setParentSymbol(owner, for: nested)
        #expect(checker.isAccessible(ownerMemberSymbol, fromFile: otherFile, enclosingClass: nested))
    }

    @Test
    func importedNestedConstructorHonorsDeclarationLocalInvisibleSuppression() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: """
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        fun accepted() {
            val directBuilder = HexFormat.Builder()
            println(directBuilder.number.minLength)
            println(directBuilder.bytes.byteSeparator)
        }
        fun rejected() { HexFormat.Builder() }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.options.includeStdlib)
        #expect(ctx.options.stdlibLibraryPath == artifact)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ctor = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "text", "HexFormat", "Builder", "<init>"].map(ctx.interner.intern)
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let signature = try #require(sema.symbols.functionSignature(for: ctor))
        #expect(sema.symbols.symbol(ctor)?.visibility == .internal)
        let bound = sema.bindings.callBindings.filter { expression, binding in
            guard binding.chosenCallee == ctor,
                  let range = ast.arena.exprRange(expression)
            else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        }
        #expect(bound.count == 1)
        let accepted = try #require(bound.first)
        let acceptedRange = try #require(ast.arena.exprRange(accepted.key))
        #expect(ctx.sourceManager.lineColumn(of: acceptedRange.start).line == 3)
        #expect(sema.bindings.exprTypes[accepted.key] == signature.returnType)
        let error = try #require(ctx.errorDiagnostics.first)
        #expect(ctx.errorDiagnostics.count == 1)
        #expect(error.code == "KSWIFTK-SEMA-0044")
        let rejectedRange = try #require(error.primaryRange)
        #expect(ctx.sourceManager.lineColumn(of: rejectedRange.start).line == 7)
    }

    @Test
    func importedStdlibTypesCannotBeNamedOrInheritedByClient() throws {
        TestStdlibCache.shared.prepare()
        let sources = [
            "private fun probe(x: kotlin.ranges.IntProgressionIterator): Any = x",
            "abstract class Leak : kotlin.native.ref.WeakReferenceImpl()",
        ]
        for source in sources {
            let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
            #expect(ctx.options.stdlibLibraryPath != nil)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct ImportedObjectPropertyAssignmentTests {
    @Test
    func importedObjectPropertySupportsBareReadAndWrite() throws {
        let ctx = try kirContext(from: """
        import C.p
        object C { var p: Int = 0 }
        fun read(): Int = p
        fun write() { p = 1 }
        fun qualifiedWrite() { C.p = 2 }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected error diagnostics: \(errors.map(\.code))")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(ctx.symbol("C.p"))
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .localAssign(name, _, _) = expr else { return false }
            return name == ctx.interner.intern("p")
        })
        let writeBody = try findKIRFunctionBody(named: "write", in: module, interner: ctx.interner)
        let objectInitGuardIndex = try #require(writeBody.firstIndex { instruction in
            if case let .call(_, callee, _, _, _, _, _, _) = instruction {
                return ctx.interner.resolve(callee).hasPrefix("__object_lazy_init_")
            }
            return false
        })
        let propertyWriteIndex = try #require(writeBody.firstIndex { instruction in
            if case let .copy(_, to) = instruction {
                return module.arena.expr(to) == .symbolRef(property)
            }
            return false
        })

        #expect(sema.bindings.identifierSymbol(for: assignment) == property)
        #expect(objectInitGuardIndex < propertyWriteIndex)
    }

    @Test
    func aliasedImportedObjectPropertyUsesItsSingletonSetterReceiver() throws {
        let ctx = try kirContext(from: """
        import D.q as aliasQ
        object D {
            var q: Int = 0
                set(value) { field = value * 2 }
        }
        fun writeAlias() { aliasQ = 1 }
        fun readAlias(): Int = aliasQ
        fun readQualified(): Int = D.q
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected error diagnostics: \(errors.map(\.code))")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let property = try #require(ctx.symbol("D.q"))
        let backingField = try #require(sema.symbols.backingFieldSymbol(for: property))
        let owner = try #require(sema.symbols.parentSymbol(for: property))
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .localAssign(name, _, _) = expr else { return false }
            return name == ctx.interner.intern("aliasQ")
        })
        let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
            ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
        let body = try findKIRFunctionBody(named: "writeAlias", in: module, interner: ctx.interner)
        let aliasReadBody = try findKIRFunctionBody(named: "readAlias", in: module, interner: ctx.interner)
        let qualifiedReadBody = try findKIRFunctionBody(named: "readQualified", in: module, interner: ctx.interner)
        let setterCalls = body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == setter else { return nil }
            return arguments
        }

        #expect(sema.bindings.identifierSymbol(for: assignment) == property)
        #expect(setterCalls.count == 1)
        #expect(setterCalls.first?.count == 2)
        #expect(aliasReadBody.contains {
            if case let .loadGlobal(_, symbol) = $0 { return symbol == backingField }
            return false
        })
        #expect(qualifiedReadBody.contains {
            if case let .loadGlobal(_, symbol) = $0 { return symbol == backingField }
            return false
        })
        if let receiver = setterCalls.first?.first {
            #expect(module.arena.expr(receiver) == .symbolRef(owner))
        }
    }

    @Test
    func unimportedInstancePropertyIsNotBareAssignable() throws {
        let ctx = try semaContext(from: """
        class Box { var p: Int = 0 }
        fun write() { p = 1 }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0013", atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0013" })
    }
}
