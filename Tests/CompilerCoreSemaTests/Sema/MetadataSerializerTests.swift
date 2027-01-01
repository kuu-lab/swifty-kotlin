#if canImport(Testing)
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing
@testable import CompilerTestSupport

@Suite
struct MetadataSerializerTests {
    private static let expectedVisibilityNames: Set<String> = ["Outer", "Outer.Inner", "Outer.Inner.member", "Outer.Inner.value"]

    @Test
    func inlineKIRFileNameUsesStableFNV1aDigestForUnsafeOrLongNames() {
        #expect(MetadataEncoder.inlineKIRFileName(for: "safe_Name-123") == "safe_Name-123.kirbin")
        #expect(
            MetadataEncoder.inlineKIRFileName(for: "unsafe/name with spaces")
                == "8647280029711134856.kirbin"
        )
        #expect(
            MetadataEncoder.inlineKIRFileName(for: String(repeating: "x", count: 65))
                == "9038906031697053191.kirbin"
        )
        #expect("hello".fnv1a64Hash == 0xA430_D846_80AA_BD0B)
    }

    @Test(arguments: [false, true])
    func authoredAndSyntheticDataAnnotationMembersKeepTheirExportContracts(includeSynthetic: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        var offset = 0
        func site() -> SourceRange {
            offset += 1
            let location = SourceLocation(file: FileID(rawValue: 0), offset: offset)
            return SourceRange(start: location, end: location)
        }
        let owners: [(String, SymbolKind, SymbolFlags)] = [
            ("Data", .class, [.dataType]), ("Annotation", .annotationClass, []), ("Ordinary", .class, []),
        ]
        for (name, kind, flags) in owners {
            let ownerName = interner.intern(name)
            let owner = symbols.define(kind: kind, name: ownerName, fqName: [ownerName],
                                       declSite: site(), visibility: .public, flags: flags)
            for synthetic in [false, true] {
                let memberName = interner.intern(synthetic ? "synthesized" : "authored")
                let member = symbols.define(
                    kind: .function, name: memberName, fqName: [ownerName, memberName],
                    declSite: synthetic ? nil : site(), visibility: .public, flags: synthetic ? [.synthetic] : []
                )
                symbols.setParentSymbol(owner, for: member)
                symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: member)
            }
        }
        let encoder = MetadataEncoder()
        func records() -> [MetadataRecord] {
            encoder.buildRecords(symbols: symbols, types: types, moduleName: "Fixture", interner: interner,
                                 functionLinkNames: [:], includeSynthetic: includeSynthetic)
        }
        let ordinary = records()
        let (observed, _) = symbols.collectOverloadReads { records() }
        #expect(encoder.serializeCompactIndexed(ordinary) == encoder.serializeCompactIndexed(observed))
        let exported = Set(ordinary.map(\.fqName))
        for (name, _, _) in owners {
            #expect(exported.contains(name))
            #expect(exported.contains(name + ".authored"))
            #expect(exported.contains(name + ".synthesized") == (includeSynthetic || name != "Ordinary"))
        }
    }

    @Test
    func precomputedStdlibSyntheticRecordsAreExportedOnlyForStdlibArtifacts() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerName = interner.intern("Lazy")
        let owner = symbols.define(
            kind: .interface,
            name: ownerName,
            fqName: [interner.intern("kotlin"), interner.intern("properties"), ownerName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .precomputedStdlibSynthetic]
        )
        let memberName = interner.intern("getValue")
        let member = symbols.define(
            kind: .function,
            name: memberName,
            fqName: [interner.intern("kotlin"), interner.intern("properties"), ownerName, memberName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .precomputedStdlibSynthetic]
        )
        symbols.setParentSymbol(owner, for: member)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: types.unitType),
            for: member
        )
        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 0,
                instanceSizeWords: 2,
                vtableSlots: [member: 0],
                itableSlots: [:],
                vtableSize: 1,
                itableSize: 0,
                superClass: nil
            ),
            for: owner
        )

        let encoder = MetadataEncoder()
        let compatibilityRecords = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:],
            includeSynthetic: false,
            includeSyntheticNominalAnchors: true
        )
        #expect(compatibilityRecords.contains { $0.fqName == "kotlin.properties.Lazy" })
        #expect(!compatibilityRecords.contains { $0.fqName == "kotlin.properties.Lazy.getValue" })
        #expect(compatibilityRecords.first { $0.fqName == "kotlin.properties.Lazy" }?.vtableSlots == nil)

        let stdlibRecords = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "KSwiftKStdlib",
            interner: interner,
            functionLinkNames: [:],
            includeNonPublic: true,
            includeSynthetic: false,
            includeSyntheticNominalAnchors: true,
            includePrecomputedStdlibSynthesis: true
        )
        #expect(stdlibRecords.contains { $0.fqName == "kotlin.properties.Lazy" })
        #expect(stdlibRecords.contains { $0.fqName == "kotlin.properties.Lazy.getValue" })
        #expect(stdlibRecords.first { $0.fqName == "kotlin.properties.Lazy" }?.vtableSlots != nil)
        #expect(stdlibRecords.first { $0.fqName == "kotlin.properties.Lazy" }?.declaredVtableSize == 1)
    }

    /// KUU-4127: bootstrap type-parameter stubs carry no `.synthetic` flag,
    /// no declSite, and no sourceFileID, so inline dependency collection could
    /// rescue them through `requiredNonPublicSymbols` straight into user
    /// metadata. They must stay stdlib-artifact-only; a shell param adopted by
    /// a bundled source decl is filtered by its stamped sourceFileID instead.
    /// The owner models `kotlin.Array` after a bundled decl claimed the shell:
    /// `.synthetic` is removed on adoption and only the bundled fileID remains.
    @Test
    func precomputedStdlibSyntheticTypeParametersStayOutOfUserMetadata() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let bundledFileID = FileID(rawValue: 7)
        let ownerName = interner.intern("Array")
        let owner = symbols.define(
            kind: .class,
            name: ownerName,
            fqName: [interner.intern("kotlin"), ownerName],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setSourceFileID(bundledFileID, for: owner)
        let paramName = interner.intern("T")
        let stubParam = symbols.define(
            kind: .typeParameter,
            name: paramName,
            fqName: [interner.intern("kotlin"), ownerName, paramName],
            declSite: nil,
            visibility: .private,
            flags: [.precomputedStdlibSynthetic]
        )
        let adoptedParam = symbols.define(
            kind: .typeParameter,
            name: interner.intern("T2"),
            fqName: [interner.intern("kotlin"), ownerName, interner.intern("T2")],
            declSite: nil,
            visibility: .private,
            flags: []
        )
        symbols.setSourceFileID(bundledFileID, for: adoptedParam)
        symbols.setParentSymbol(owner, for: stubParam)
        symbols.setParentSymbol(owner, for: adoptedParam)
        types.setNominalTypeParameterSymbols([stubParam], for: owner)

        let encoder = MetadataEncoder()
        let consumerRecords = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:],
            requiredNonPublicSymbols: [stubParam, adoptedParam],
            includeSynthetic: false,
            excludeSourceFileIDs: [bundledFileID.rawValue]
        )
        #expect(!consumerRecords.contains { $0.fqName == "kotlin.Array.T" })
        #expect(!consumerRecords.contains { $0.fqName == "kotlin.Array.T2" })

        let stdlibRecords = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "KSwiftKStdlib",
            interner: interner,
            functionLinkNames: [:],
            includeNonPublic: true,
            includeSynthetic: false,
            includeSyntheticNominalAnchors: true,
            includePrecomputedStdlibSynthesis: true
        )
        #expect(stdlibRecords.contains { $0.fqName == "kotlin.Array.T" })
        #expect(stdlibRecords.contains { $0.fqName == "kotlin.Array.T2" })
    }

    @Test(arguments: [
        (Visibility.private, Set<String>()),
        (.internal, Set<String>()),
        (.protected, expectedVisibilityNames),
        (.public, expectedVisibilityNames),
    ])
    func testNestedDeclarationsRespectEffectiveVisibility(outerVisibility: Visibility, expectedPublicNames: Set<String>) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let outerName = interner.intern("Outer")
        let innerName = interner.intern("Inner")
        let memberName = interner.intern("member")
        let propertyName = interner.intern("value")
        let outer = symbols.define(
            kind: .class, name: outerName, fqName: [outerName],
            declSite: nil, visibility: outerVisibility
        )
        let inner = symbols.define(
            kind: .class, name: innerName, fqName: [outerName, innerName],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(outer, for: inner)
        let member = symbols.define(
            kind: .function, name: memberName, fqName: [outerName, innerName, memberName],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(inner, for: member)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: types.intType), for: member
        )
        let property = symbols.define(
            kind: .property, name: propertyName, fqName: [outerName, innerName, propertyName],
            declSite: nil, visibility: .protected
        )
        symbols.setParentSymbol(inner, for: property)
        symbols.setPropertyType(types.intType, for: property)

        let encoder = MetadataEncoder()
        let publicRecords = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Visibility",
            interner: interner, functionLinkNames: [:]
        )
        #expect(Set(publicRecords.map(\.fqName)) == expectedPublicNames)

        let completeRecords = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Visibility",
            interner: interner, functionLinkNames: [:], includeNonPublic: true
        )
        #expect(Set(completeRecords.map(\.fqName)) == Self.expectedVisibilityNames)
    }

    /// KUU-4287: expect/actual contracts must reach the matching compilation
    /// at any visibility — an `internal expect` member is still part of the
    /// contract a platform source set must satisfy (the kotlinx-datetime
    /// `Instant.Companion.MIN` shape). Ordinary internal declarations stay
    /// filtered out; only contract records bypass the visibility gate.
    @Test
    func testExpectActualContractSymbolsExportAtAnyVisibility() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerName = interner.intern("Owner")
        let memberName = interner.intern("member")
        let actualName = interner.intern("impl")
        let plainName = interner.intern("plain")
        let owner = symbols.define(
            kind: .class, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .internal, flags: [.expectDeclaration]
        )
        let member = symbols.define(
            kind: .property, name: memberName, fqName: [ownerName, memberName],
            declSite: nil, visibility: .internal, flags: [.expectDeclaration]
        )
        symbols.setParentSymbol(owner, for: member)
        symbols.setPropertyType(types.intType, for: member)
        let actual = symbols.define(
            kind: .property, name: actualName, fqName: [ownerName, actualName],
            declSite: nil, visibility: .private, flags: [.actualDeclaration]
        )
        symbols.setParentSymbol(owner, for: actual)
        symbols.setPropertyType(types.intType, for: actual)
        // Non-contract internal/private declarations stay filtered out.
        let plain = symbols.define(
            kind: .property, name: plainName, fqName: [ownerName, plainName],
            declSite: nil, visibility: .internal
        )
        symbols.setParentSymbol(owner, for: plain)
        symbols.setPropertyType(types.intType, for: plain)

        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Contract",
            interner: interner, functionLinkNames: [:]
        )
        #expect(Set(records.map(\.fqName)) == ["Owner", "Owner.member", "Owner.impl"])
        #expect(records.allSatisfy { $0.isExpect || $0.isActual })
    }

    @Test func testAutoInlineBodiesDoNotEnableNonLocalCallbackReturns() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let callbackType = types.make(.functionType(FunctionType(params: [], returnType: types.unitType)))
        let testCases: [(isDeclaredInline: Bool, name: String, expectedNonLocalReturns: [Bool])] = [
            (false, "escapingCallback", [false, false, false]),
            (true, "inlineCallback", [true, false, false]),
        ]
        for testCase in testCases {
            let name = interner.intern(testCase.name)
            let symbol = symbols.define(
                kind: .function,
                name: name,
                fqName: [name],
                declSite: nil,
                visibility: .public,
                flags: testCase.isDeclaredInline ? [.inlineFunction] : []
            )
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: [callbackType, callbackType, callbackType],
                    returnType: types.unitType,
                    valueParameterAllowsNonLocalReturn: [true, false, false]
                ),
                for: symbol
            )
            let record = MetadataEncoder().buildRecord(
                for: try #require(symbols.symbol(symbol)),
                symbols: symbols,
                types: types,
                moduleName: "Callbacks",
                interner: interner,
                inlineFunctionSymbols: [symbol]
            )
            #expect(record.isInline)
            #expect(record.valueParameterAllowsNonLocalReturn == testCase.expectedNonLocalReturns)
        }
    }

    // MARK: - Helpers

    /// Parse the serialized record line (after the header) into space-separated tokens,
    /// then extract key=value pairs for precise field assertions.
    private func parseRecordLine(_ output: String) -> (kind: String, mangledName: String, fields: [String: String]) {
        // The serialized format is: "symbols=N\nkind mangledName key=val key=val...\n"
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true)
        guard lines.count >= 2 else { return ("", "", [:]) }
        let recordLine = String(lines[1])
        let tokens = recordLine.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard tokens.count >= 2 else { return ("", "", [:]) }
        let kind = tokens[0]
        let mangledName = tokens[1]
        var fields: [String: String] = [:]
        for token in tokens.dropFirst(2) {
            if let eqIdx = token.firstIndex(of: "=") {
                let key = String(token[token.startIndex ..< eqIdx])
                let value = String(token[token.index(after: eqIdx)...])
                fields[key] = value
            }
        }
        return (kind, mangledName, fields)
    }

    // MARK: - MetadataRecord init

    @Test func testMetadataRecordDefaults() {
        let record = MetadataRecord(kind: .function)
        #expect(record.kind == .function)
        #expect(record.mangledName == "")
        #expect(record.fqName == "")
        #expect(record.arity == 0)
        #expect(!(record.isSuspend))
        #expect(!(record.isInline))
        #expect(record.typeSignature == nil)
        #expect(record.externalLinkName == nil)
        #expect(record.declaredFieldCount == nil)
        #expect(record.declaredInstanceSizeWords == nil)
        #expect(record.declaredVtableSize == nil)
        #expect(record.declaredItableSize == nil)
        #expect(record.superFQName == nil)
        #expect(record.fieldOffsets == nil)
        #expect(record.vtableSlots == nil)
        #expect(record.itableSlots == nil)
        #expect(!(record.isDataClass))
        #expect(!(record.isSealedClass))
        #expect(!(record.isValueClass))
        #expect(record.valueClassUnderlyingTypeSig == nil)
        #expect(record.sealedSubclassFQNames.isEmpty)
        #expect(record.annotations.isEmpty)
        #expect(record.propertyReceiverTypeSignature == nil)
        #expect(record.propertyGetterExternalLinkName == nil)
        #expect(!record.isMutable)
    }

    @Test func testMetadataRecordWithAllFields() {
        let getterLink = RuntimeABISpec.compilerGeneratedLinkNamePrefix + "get_abc"
        let setterLink = RuntimeABISpec.compilerGeneratedLinkNamePrefix + "set_abc"
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_mod__Foo__C__abc",
            fqName: "com.example.Foo",
            arity: 2,
            isSuspend: true,
            isInline: true,
            typeSignature: "sig",
            externalLinkName: "link",
            declaredFieldCount: 3,
            declaredInstanceSizeWords: 4,
            declaredVtableSize: 5,
            declaredItableSize: 6,
            superFQName: "com.example.Base",
            fieldOffsets: "f1@0,f2@1",
            vtableSlots: "v2:m1#0#0@0",
            itableSlots: "i1@0",
            isDataClass: true,
            isSealedClass: true,
            annotations: [MetadataAnnotationRecord(annotationFQName: "kotlin.Deprecated")],
            isValueClass: true,
            valueClassUnderlyingTypeSig: "I",
            sealedSubclassFQNames: ["com.example.SubA", "com.example.SubB"],
            propertyReceiverTypeSignature: "Lkotlin/reflect/KClass<*>;",
            propertyGetterExternalLinkName: getterLink,
            propertySetterExternalLinkName: setterLink,
            isMutable: true
        )
        #expect(record.kind == .class)
        #expect(record.mangledName == "_KK_mod__Foo__C__abc")
        #expect(record.fqName == "com.example.Foo")
        #expect(record.arity == 2)
        #expect(record.isSuspend)
        #expect(record.isInline)
        #expect(record.typeSignature == "sig")
        #expect(record.externalLinkName == "link")
        #expect(record.declaredFieldCount == 3)
        #expect(record.declaredInstanceSizeWords == 4)
        #expect(record.declaredVtableSize == 5)
        #expect(record.declaredItableSize == 6)
        #expect(record.superFQName == "com.example.Base")
        #expect(record.isDataClass)
        #expect(record.isSealedClass)
        #expect(record.isValueClass)
        #expect(record.valueClassUnderlyingTypeSig == "I")
        #expect(record.sealedSubclassFQNames == ["com.example.SubA", "com.example.SubB"])
        #expect(record.annotations.count == 1)
        #expect(record.propertyReceiverTypeSignature == "Lkotlin/reflect/KClass<*>;")
        #expect(record.propertyGetterExternalLinkName == getterLink)
        #expect(record.propertySetterExternalLinkName == setterLink)
        #expect(record.isMutable)
    }

    // MARK: - MetadataAnnotationRecord

    @Test func testAnnotationRecordDefaults() {
        let ann = MetadataAnnotationRecord(annotationFQName: "kotlin.Deprecated")
        #expect(ann.annotationFQName == "kotlin.Deprecated")
        #expect(ann.arguments.isEmpty)
        #expect(ann.useSiteTarget == nil)
    }

    @Test func testAnnotationRecordWithAllFields() {
        let ann = MetadataAnnotationRecord(
            annotationFQName: "kotlin.Deprecated",
            arguments: ["Use newMethod instead", "WARNING"],
            useSiteTarget: "get"
        )
        #expect(ann.annotationFQName == "kotlin.Deprecated")
        #expect(ann.arguments == ["Use newMethod instead", "WARNING"])
        #expect(ann.useSiteTarget == "get")
    }

    @Test func testAnnotationRecordEquatable() {
        let ann1 = MetadataAnnotationRecord(annotationFQName: "kotlin.Deprecated")
        let ann2 = MetadataAnnotationRecord(annotationFQName: "kotlin.Deprecated")
        let ann3 = MetadataAnnotationRecord(annotationFQName: "kotlin.JvmStatic")
        #expect(ann1 == ann2)
        #expect(ann1 != ann3)
    }

    @Test func testMetadataAnnotationPayloadRoundTripsThroughDecoder() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_demo__Box__C__",
            fqName: "demo.Box",
            declaredFieldCount: 1,
            annotations: [MetadataAnnotationRecord(annotationFQName: "kotlin.Deprecated", arguments: ["legacy"])]
        )

        let metadataAnnotation = encoder.metadataAnnotationRecord(for: record)
        #expect(metadataAnnotation.annotationFQName == KnownCompilerAnnotation.metadata.qualifiedName)
        #expect(metadataAnnotation.arguments.count == 1)

        let decoded = MetadataDecoder().decode(metadataAnnotation.arguments[0])
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .class)
        #expect(decoded[0].fqName == "demo.Box")
        #expect(decoded[0].declaredFieldCount == 1)
        #expect(decoded[0].annotations.first?.annotationFQName == "kotlin.Deprecated")
    }

    // MARK: - MetadataEncoder serialize

    @Test func testSerializeFunctionRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_KK_test__add__F__sig",
            fqName: "test.add",
            arity: 2,
            isSuspend: false,
            isInline: false,
            typeSignature: "F2<I,I,I>"
        )
        let output = encoder.serialize([record])
        #expect(output.hasPrefix("symbols=1\n"))
        let parsed = parseRecordLine(output)
        #expect(parsed.kind == "function")
        #expect(parsed.fields["fq"] == "test.add")
        #expect(parsed.fields["arity"] == "2")
        #expect(parsed.fields["suspend"] == "0")
        #expect(parsed.fields["inline"] == "0")
        #expect(parsed.fields["sig"] == "F2<I,I,I>")
    }

    @Test func testSerializeSuspendFunction() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_KK_test__fetch__F__sig",
            fqName: "test.fetch",
            arity: 1,
            isSuspend: true,
            isInline: true,
            typeSignature: "SF1<I,U>"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.fields["suspend"] == "1")
        #expect(parsed.fields["inline"] == "1")
    }

    @Test func testSerializeClassWithLayout() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__Foo__C__",
            fqName: "test.Foo",
            declaredFieldCount: 3,
            declaredInstanceSizeWords: 5,
            declaredVtableSize: 2,
            declaredItableSize: 1,
            superFQName: "test.Base",
            fieldOffsets: "test.Foo.x@0,test.Foo.y@1",
            vtableSlots: "v2:test.Foo.bar#0#0@0",
            itableSlots: "test.IFoo.baz@0"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.kind == "class")
        #expect(parsed.fields["layoutWords"] == "5")
        #expect(parsed.fields["fields"] == "3")
        #expect(parsed.fields["vtable"] == "2")
        #expect(parsed.fields["itable"] == "1")
        #expect(parsed.fields["superFq"] == "test.Base")
        #expect(parsed.fields["fieldOffsets"] == "test.Foo.x@0,test.Foo.y@1")
        #expect(parsed.fields["vtableSlots"] == "v2:test.Foo.bar#0#0@0")
        #expect(parsed.fields["itableSlots"] == "test.IFoo.baz@0")
    }

    @Test func testSerializeDataClassFlag() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__Data__C__",
            fqName: "test.Data",
            isDataClass: true
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.fields["dataClass"] == "1")
    }

    @Test func testSerializeSealedClassFlag() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__Sealed__C__",
            fqName: "test.Sealed",
            isSealedClass: true,
            sealedSubclassFQNames: ["test.SubA", "test.SubB"]
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.fields["sealedClass"] == "1")
        #expect(parsed.fields["sealedSubs"] == "test.SubA,test.SubB")
    }

    @Test func testSerializeValueClassFlag() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_KK_test__Wrapper__C__",
            fqName: "test.Wrapper",
            isValueClass: true,
            valueClassUnderlyingTypeSig: "I"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.fields["valueClass"] == "1")
        #expect(parsed.fields["valueUnderlying"] == "I")
    }

    @Test func testSerializePropertyWithSignature() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .property,
            mangledName: "_KK_test__x__P__I",
            fqName: "test.x",
            typeSignature: "I"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.kind == "property")
        #expect(parsed.fields["sig"] == "I")
    }

    @Test func testSerializeTypeAliasWithSignature() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .typeAlias,
            mangledName: "_KK_test__MyInt__T__I",
            fqName: "test.MyInt",
            typeSignature: "I"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.kind == "typeAlias")
        #expect(parsed.fields["sig"] == "I")
    }

    @Test func testSerializeConstructorRecord() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .constructor,
            mangledName: "_KK_test__Foo__init__K__sig",
            fqName: "test.Foo.init",
            arity: 1,
            typeSignature: "F1<I,U>",
            externalLinkName: "Foo_init"
        )
        let output = encoder.serialize([record])
        let parsed = parseRecordLine(output)
        #expect(parsed.kind == "constructor")
        #expect(parsed.fields["arity"] == "1")
        #expect(parsed.fields["link"] == "Foo_init")
    }

    @Test func testSerializeAnnotations() {
        let encoder = MetadataEncoder()
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_KK_test__fn__F__sig",
            fqName: "test.fn",
            annotations: [
                MetadataAnnotationRecord(
                    annotationFQName: "kotlin.Deprecated",
                    arguments: ["old"],
                    useSiteTarget: "get"
                ),
            ]
        )
        let output = encoder.serialize([record])
        #expect(output.contains("annotations="))
        #expect(output.contains("kotlin.Deprecated"))
        #expect(output.contains("target:get"))
    }

    @Test func testBuildRecordSkipsMissingValueClassUnderlyingType() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let symbol = symbols.define(
            kind: .class,
            name: interner.intern("Wrapper"),
            fqName: [interner.intern("demo"), interner.intern("Wrapper")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )

        let record = encoder.buildRecord(
            for: try #require(symbols.symbol(symbol)),
            symbols: symbols,
            types: types,
            moduleName: "Demo",
            interner: interner
        )

        #expect(record.isValueClass)
        #expect(record.valueClassUnderlyingTypeSig == nil)
    }

    @Test func testBuildRecordsCanExportSyntheticNominalAnchorsOnly() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let kotlin = interner.intern("kotlin")

        let charSequence = symbols.define(
            kind: .interface,
            name: interner.intern("CharSequence"),
            fqName: [kotlin, interner.intern("CharSequence")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        let range = symbols.define(
            kind: .class,
            name: interner.intern("IntRange"),
            fqName: [kotlin, interner.intern("ranges"), interner.intern("IntRange")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        let first = symbols.define(
            kind: .property,
            name: interner.intern("first"),
            fqName: [kotlin, interner.intern("ranges"), interner.intern("IntRange"), interner.intern("first")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 1,
                instanceSizeWords: 3,
                fieldOffsets: [first: 2],
                vtableSlots: [first: 0],
                itableSlots: [charSequence: 0],
                superClass: nil
            ),
            for: range
        )
        let function = symbols.define(
            kind: .function,
            name: interner.intern("syntheticFunction"),
            fqName: [kotlin, interner.intern("syntheticFunction")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: nil,
                parameterTypes: [],
                returnType: types.unitType,
                isSuspend: false
            ),
            for: function
        )

        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Stdlib",
            interner: interner,
            functionLinkNames: [:],
            includeSynthetic: false,
            includeSyntheticNominalAnchors: true
        )

        #expect(records.map(\.fqName) == ["kotlin.CharSequence", "kotlin.ranges.IntRange"])
        #expect(records.map(\.kind) == [.interface, .class])
        #expect(records.allSatisfy { !$0.mangledName.isEmpty })
        let charSequenceRecord = try #require(records.first { $0.fqName == "kotlin.CharSequence" })
        #expect(charSequenceRecord.declaredInstanceSizeWords == nil)
        let intRange = try #require(records.first { $0.fqName == "kotlin.ranges.IntRange" })
        #expect(intRange.declaredFieldCount == 1)
        #expect(intRange.declaredInstanceSizeWords == 3)
        #expect(intRange.declaredVtableSize == 1)
        #expect(intRange.declaredItableSize == 1)
        #expect(records.allSatisfy { $0.fieldOffsets == nil })
        #expect(records.allSatisfy { $0.vtableSlots == nil })
        #expect(records.allSatisfy { $0.itableSlots == nil })
    }

    @Test func testSerializeVTableSlotsUsesOwningPropertyForSyntheticGetter() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let demo = interner.intern("demo")
        let boxName = interner.intern("Box")
        let valueName = interner.intern("value")

        let box = symbols.define(
            kind: .class,
            name: boxName,
            fqName: [demo, boxName],
            declSite: nil,
            visibility: .public
        )
        let value = symbols.define(
            kind: .property,
            name: valueName,
            fqName: [demo, boxName, valueName],
            declSite: nil,
            visibility: .protected,
            flags: [.abstractType]
        )
        symbols.setParentSymbol(box, for: value)
        symbols.setPropertyType(types.intType, for: value)

        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: value)
        func serialize(including includedSymbolIDs: Set<SymbolID>?) -> String {
            encoder.serializeVTableSlots(
                [getter: 3],
                symbols: symbols,
                interner: interner,
                includedSymbolIDs: includedSymbolIDs,
                mangler: NameMangler(),
                types: types
            )
        }

        // Exported metadata includes the protected owning property, not the
        // synthetic accessor ID. An explicit empty inclusion set excludes it.
        let serialized = serialize(including: [value])
        #expect(serialized == "v2:pget:demo.Box.value@3")
        #expect(serialize(including: nil) == serialized)
        #expect(serialize(including: []) == "v2:")
        #expect(serialize(including: [getter]) == "v2:")
    }

    @Test func testSerializeITableSlotsPreservesDependencyInterfaces() {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let dependencyName = interner.intern("Dependency")
        let localName = interner.intern("Local")
        let dependency = symbols.define(
            kind: .interface, name: dependencyName, fqName: [dependencyName],
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let local = symbols.define(
            kind: .interface, name: localName, fqName: [localName],
            declSite: nil, visibility: .public
        )
        let serialized = encoder.serializeITableSlots(
            [local: 0, dependency: 1], symbols: symbols, interner: interner,
            includedSymbolIDs: []
        )
        #expect(serialized == "Dependency@1")
    }

    @Test func testSerializeMultipleRecords() {
        let encoder = MetadataEncoder()
        let records = [
            MetadataRecord(kind: .function, mangledName: "m1", fqName: "test.fn1"),
            MetadataRecord(kind: .class, mangledName: "m2", fqName: "test.Cls"),
        ]
        let output = encoder.serialize(records)
        #expect(output.hasPrefix("symbols=2\n"))
        #expect(output.contains("function"))
        #expect(output.contains("class"))
    }

    @Test func testSerializeEmptyRecords() {
        let encoder = MetadataEncoder()
        let output = encoder.serialize([])
        #expect(output == "symbols=0\n")
    }

    // MARK: - MetadataDecoder

    @Test func testDecodeFunctionRecord() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nfunction _KK_test__fn__F__sig fq=test.fn schema=v1 arity=2 suspend=0 inline=0 sig=F2<I,I,I>\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .function)
        #expect(records[0].fqName == "test.fn")
        #expect(records[0].arity == 2)
        #expect(!(records[0].isSuspend))
        #expect(!(records[0].isInline))
        #expect(records[0].typeSignature == "F2<I,I,I>")
    }

    @Test func testDecodeSuspendFunction() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nfunction _KK fq=test.fn schema=v1 arity=1 suspend=1 inline=1 sig=SF1<I,U>\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].isSuspend)
        #expect(records[0].isInline)
    }

    @Test func testDecodeClassWithLayout() {
        let decoder = MetadataDecoder()
        let content = "symbols=1\nclass _KK fq=test.Foo schema=v1 layoutWords=5 fields=3 vtable=2 itable=1 superFq=test.Base fieldOffsets=x@0 vtableSlots=v2:bar#0#0@0 itableSlots=baz@0\n"
        let records = decoder.decode(content)
        #expect(records.count == 1)
        #expect(records[0].kind == .class)
        #expect(records[0].declaredInstanceSizeWords == 5)
        #expect(records[0].declaredFieldCount == 3)
        #expect(records[0].declaredVtableSize == 2)
        #expect(records[0].declaredItableSize == 1)
        #expect(records[0].superFQName == "test.Base")
        #expect(records[0].fieldOffsets == "x@0")
        #expect(records[0].vtableSlots == "v2:bar#0#0@0")
        #expect(records[0].itableSlots == "baz@0")
    }

    @Test func testPropertyAccessorLinkRoundTrips() {
        // A `var` property emits both accessor link names; dropping the setter
        // link makes `a.prop = x` fail to link on the consumer side.
        let encoder = MetadataEncoder()
        let decoder = MetadataDecoder()
        let record = MetadataRecord(
            kind: .property,
            mangledName: "_KK_test__x__P__I",
            fqName: "test.x",
            typeSignature: "I",
            propertyGetterExternalLinkName: RuntimeABISpec.compilerGeneratedLinkNamePrefix + "x_get",
            propertySetterExternalLinkName: RuntimeABISpec.compilerGeneratedLinkNamePrefix + "x_set",
            isMutable: true
        )
        let records = decoder.decode(encoder.serialize([record]))
        #expect(records.count == 1)
        #expect(records[0].propertyGetterExternalLinkName == record.propertyGetterExternalLinkName)
        #expect(records[0].propertySetterExternalLinkName == record.propertySetterExternalLinkName)
        #expect(records[0].isMutable)
    }

    @Test func testRuntimePropertyBridgeTakesPrecedenceOverAbstractGetterStub() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let property = symbols.define(
            kind: .property,
            name: interner.intern("size"),
            fqName: [interner.intern("Collection"), interner.intern("size")],
            declSite: nil,
            visibility: .public,
            flags: [.abstractType]
        )
        symbols.setPropertyType(types.intType, for: property)
        symbols.setExternalLinkName(runtimeABIName(.collectionSize), for: property)
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
        let encoder = MetadataEncoder()
        let record = encoder.buildRecord(
            for: try #require(symbols.symbol(property)),
            symbols: symbols,
            types: types,
            moduleName: "Test",
            interner: interner,
            functionLinkNames: [getter: RuntimeABISpec.compilerGeneratedLinkNamePrefix + "get_stub"]
        )
        #expect(record.propertyGetterExternalLinkName == runtimeABIName(.collectionSize))
        let decoded = MetadataDecoder().decode(encoder.serialize([record]))
        #expect(decoded.first?.propertyGetterExternalLinkName == runtimeABIName(.collectionSize))
    }

    @Test func testBuildRecordsPreservesNominalSupertypeSignaturesForNonGenericClass() {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let kotlin = interner.intern("kotlin")
        let myPack = interner.intern("test")

        let enumBase = symbols.define(
            kind: .class,
            name: interner.intern("Enum"),
            fqName: [kotlin, interner.intern("Enum")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let typeParamE = symbols.define(
            kind: .typeParameter,
            name: interner.intern("E"),
            fqName: [kotlin, interner.intern("Enum"), interner.intern("E")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        types.setNominalTypeParameterSymbols([typeParamE], for: enumBase)

        let myEnum = symbols.define(
            kind: .enumClass,
            name: interner.intern("MyEnum"),
            fqName: [myPack, interner.intern("MyEnum")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        symbols.setDirectSupertypes([enumBase], for: myEnum)
        let myEnumType = types.make(.classType(ClassType(classSymbol: myEnum, args: [], nullability: .nonNull)))
        let superArgs: [TypeArg] = [.invariant(myEnumType)]
        types.setNominalSupertypeTypeArgs(superArgs, for: myEnum, supertype: enumBase)

        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "TestModule",
            interner: interner,
            functionLinkNames: [:],
            includeSynthetic: false,
            includeSyntheticNominalAnchors: false
        )

        let myEnumRecord = records.first { $0.fqName == "test.MyEnum" }
        #expect(myEnumRecord != nil)
        #expect(myEnumRecord?.nominalSupertypeSignatures.isEmpty == false)
    }

    /// `$enumConstructorProperty$` helpers are the only representation of an
    /// enum constructor-property read; without export, consumers of a .kklib
    /// emit an unresolvable placeholder call (undefined symbol at link time).
    @Test func testEnumConstructorPropertyHelperIsExportedForSourceBackedEnum() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let kotlin = interner.intern("kotlin")
        let native = interner.intern("native")
        let site = CompilerCore.SourceRange(start: CompilerCore.SourceLocation(file: FileID(rawValue: 1), offset: 0), end: CompilerCore.SourceLocation(file: FileID(rawValue: 1), offset: 1))

        let enumSymbol = symbols.define(
            kind: .enumClass,
            name: interner.intern("CpuArchitecture"),
            fqName: [kotlin, native, interner.intern("CpuArchitecture")],
            declSite: site,
            visibility: .public
        )
        let propSymbol = symbols.define(
            kind: .property,
            name: interner.intern("bitness"),
            fqName: [kotlin, native, interner.intern("CpuArchitecture"), interner.intern("bitness")],
            declSite: site,
            visibility: .public
        )
        symbols.setParentSymbol(enumSymbol, for: propSymbol)

        let helperName = interner.intern("$enumConstructorProperty$bitness")
        let helperSymbol = symbols.define(
            kind: .function,
            name: helperName,
            fqName: [kotlin, native, interner.intern("CpuArchitecture"), helperName],
            declSite: site,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(enumSymbol, for: helperSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [types.anyType], returnType: types.intType, isSuspend: false),
            for: helperSymbol
        )

        let helperLink = RuntimeABISpec.compilerGeneratedLinkNamePrefix + "_enumConstructorProperty_bitness_42"
        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Stdlib",
            interner: interner,
            functionLinkNames: [helperSymbol: helperLink],
            includeNonPublic: true,
            includeSynthetic: false
        )

        let helperRecord = try #require(records.first { $0.fqName == "kotlin.native.CpuArchitecture.$enumConstructorProperty$bitness" })
        #expect(helperRecord.externalLinkName == helperLink)
    }

    /// Bundled stdlib enums may reuse a synthetic nominal shell (synthetic
    /// flag + nil declSite) while remaining source-backed via a tracked
    /// sourceFileID. Their ctor-prop helpers must still export.
    @Test func testEnumConstructorPropertyHelperIsExportedForShellBackedEnum() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let kotlin = interner.intern("kotlin")
        let site = CompilerCore.SourceRange(start: CompilerCore.SourceLocation(file: FileID(rawValue: 1), offset: 0), end: CompilerCore.SourceLocation(file: FileID(rawValue: 1), offset: 1))

        let enumSymbol = symbols.define(
            kind: .enumClass,
            name: interner.intern("TransferMode"),
            fqName: [kotlin, interner.intern("TransferMode")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setSourceFileID(FileID(rawValue: 7), for: enumSymbol)

        let helperName = interner.intern("$enumConstructorProperty$value")
        let helperSymbol = symbols.define(
            kind: .function,
            name: helperName,
            fqName: [kotlin, interner.intern("TransferMode"), helperName],
            declSite: site,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(enumSymbol, for: helperSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [types.anyType], returnType: types.anyType, isSuspend: false),
            for: helperSymbol
        )
        // A synthetic helper without the ctor-prop prefix stays excluded.
        let otherHelper = symbols.define(
            kind: .function,
            name: interner.intern("$otherHelper"),
            fqName: [kotlin, interner.intern("TransferMode"), interner.intern("$otherHelper")],
            declSite: site,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(enumSymbol, for: otherHelper)

        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Stdlib",
            interner: interner,
            functionLinkNames: [helperSymbol: RuntimeABISpec.compilerGeneratedLinkNamePrefix + "_enumConstructorProperty_value_9"],
            includeNonPublic: true,
            includeSynthetic: false
        )

        #expect(records.contains { $0.fqName == "kotlin.TransferMode.$enumConstructorProperty$value" })
        #expect(!records.contains { $0.fqName == "kotlin.TransferMode.$otherHelper" })
    }

    @Test func testPublicImplicitEnumHelpersAreExportedForShellBackedEnum() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let kotlin = interner.intern("kotlin")
        let enumName = interner.intern("TransferMode")
        let companionName = interner.intern("Companion")

        let enumSymbol = symbols.define(
            kind: .enumClass,
            name: enumName,
            fqName: [kotlin, enumName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setSourceFileID(FileID(rawValue: 7), for: enumSymbol)
        let enumType = types.make(.classType(ClassType(classSymbol: enumSymbol, args: [], nullability: .nonNull)))

        let companionSymbol = symbols.define(
            kind: .object,
            name: companionName,
            fqName: [kotlin, enumName, companionName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(enumSymbol, for: companionSymbol)
        symbols.setCompanionObjectSymbol(companionSymbol, for: enumSymbol)

        for propertyName in ["name", "ordinal", "entries"] {
            let name = interner.intern(propertyName)
            let parent = propertyName == "entries" ? companionSymbol : enumSymbol
            let fqName = propertyName == "entries"
                ? [kotlin, enumName, companionName, name]
                : [kotlin, enumName, name]
            let property = symbols.define(
                kind: .property,
                name: name,
                fqName: fqName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(parent, for: property)
            symbols.setPropertyType(types.anyType, for: property)
        }

        for functionName in ["values", "valueOf"] {
            let name = interner.intern(functionName)
            let parent = functionName == "valueOf" ? companionSymbol : enumSymbol
            let fqName = functionName == "valueOf"
                ? [kotlin, enumName, companionName, name]
                : [kotlin, enumName, name]
            let function = symbols.define(
                kind: .function,
                name: name,
                fqName: fqName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .static]
            )
            symbols.setParentSymbol(parent, for: function)
            symbols.setFunctionSignature(
                FunctionSignature(
                    parameterTypes: functionName == "valueOf" ? [types.stringType] : [],
                    returnType: functionName == "valueOf" ? enumType : types.anyType,
                    isSuspend: false
                ),
                for: function
            )
        }

        let unrelatedHelperName = interner.intern("$otherHelper")
        let unrelatedHelper = symbols.define(
            kind: .function,
            name: unrelatedHelperName,
            fqName: [kotlin, enumName, unrelatedHelperName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(enumSymbol, for: unrelatedHelper)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: types.unitType, isSuspend: false),
            for: unrelatedHelper
        )

        let nonPublicHelperName = interner.intern("internalHelper")
        let nonPublicHelper = symbols.define(
            kind: .function,
            name: nonPublicHelperName,
            fqName: [kotlin, enumName, nonPublicHelperName],
            declSite: nil,
            visibility: .internal,
            flags: [.synthetic, .static]
        )
        symbols.setParentSymbol(enumSymbol, for: nonPublicHelper)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: types.unitType, isSuspend: false),
            for: nonPublicHelper
        )

        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Stdlib",
            interner: interner,
            functionLinkNames: [:],
            includeNonPublic: true,
            includeSynthetic: false
        )

        for member in ["name", "ordinal", "values"] {
            #expect(records.contains { $0.fqName == "kotlin.TransferMode.\(member)" })
        }
        for member in ["entries", "valueOf"] {
            #expect(records.contains { $0.fqName == "kotlin.TransferMode.Companion.\(member)" })
        }
        let valueOfRecord = try #require(records.first {
            $0.fqName == "kotlin.TransferMode.Companion.valueOf"
        })
        #expect(valueOfRecord.arity == 1)
        #expect(valueOfRecord.valueParameterNames == ["name"])
        #expect(!records.contains { $0.fqName == "kotlin.TransferMode.$otherHelper" })
        #expect(!records.contains { $0.fqName == "kotlin.TransferMode.internalHelper" })
    }
}
#endif
