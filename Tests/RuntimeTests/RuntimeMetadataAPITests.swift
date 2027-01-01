import Foundation
@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeMetadataAPITests {
    private func makeRuntimeString(_ value: String) -> Int {
        value.withCString { cString in
            cString.withMemoryRebound(to: UInt8.self, capacity: value.utf8.count) { ptr in
                Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
            }
        }
    }

    @Test func registryReregistrationPreservesOnlyExistingMetadataDefaults() throws {
        let registry = RuntimeKClassMetadataRegistry()
        func entry(_ name: String) -> RuntimeKClassMetadataEntry {
            RuntimeKClassMetadataEntry(
                qualifiedName: name, simpleName: name, supertypeDisplayNames: [],
                isDataClass: false, isSealedClass: false, isValueClass: false,
                isInterface: false, isObject: false, isEnumClass: false, isAbstract: false,
                fieldCount: 0, memberCount: 0, constructorCount: 0,
                isFinal: true, isOpen: false, visibility: "PUBLIC"
            )
        }
        var previous = entry("old")
        previous.annotations = [
            RuntimeAnnotationRecord(annotationFQName: "legacy", arguments: ["discard"]),
            RuntimeAnnotationRecord(annotationFQName: "factory", arguments: ["keep"], factory: 17),
        ]
        previous.typeParameters = [RuntimeKTypeParameterMetadata(identity: 42, name: "T", varianceOrdinal: 1)]
        previous.typeParameterCount = 3
        previous.enclosingClassName = "Outer"
        previous.declaringClassName = "Declaring"
        previous.enclosingMember = RuntimeKClassEnclosingMember(kind: .method, name: "f", signature: "()V")
        registry.register(typeToken: 1, entry: previous)
        registry.register(typeToken: 2, entry: entry("new"))
        registry.register(typeToken: 1, entry: entry("new"))
        let inherited = try #require(registry.lookup(typeToken: 1))
        #expect(inherited.annotations.map(\.annotationFQName) == ["factory"])
        #expect(inherited.annotations.map(\.arguments) == [["keep"]])
        #expect(inherited.annotations.map(\.factory) == [17])
        #expect(inherited.typeParameters == previous.typeParameters && inherited.typeParameterCount == 3)
        #expect(inherited.enclosingClassName == "Outer" && inherited.declaringClassName == "Declaring")
        #expect(inherited.enclosingMember == previous.enclosingMember)
        #expect(registry.lookup(qualifiedName: "old") == nil)
        #expect(registry.lookup(qualifiedName: "new")?.annotations.isEmpty == true) // token 2 wins

        var explicit = entry("last")
        explicit.annotations = [RuntimeAnnotationRecord(annotationFQName: "explicit", arguments: [])]
        explicit.typeParameters = [RuntimeKTypeParameterMetadata(identity: 7, name: "R", varianceOrdinal: 0)]
        explicit.typeParameterCount = 1
        explicit.enclosingClassName = "NewOuter"
        explicit.declaringClassName = "NewDeclaring"
        explicit.enclosingMember = RuntimeKClassEnclosingMember(kind: .constructor, name: "<init>", signature: "()V")
        registry.register(typeToken: 1, entry: explicit)
        let actual = try #require(registry.lookup(typeToken: 1))
        #expect(actual.annotations.map(\.annotationFQName) == ["explicit"])
        #expect(actual.typeParameters == explicit.typeParameters && actual.typeParameterCount == 1)
        #expect(actual.enclosingClassName == explicit.enclosingClassName && actual.declaringClassName == explicit.declaringClassName)
        #expect(actual.enclosingMember == explicit.enclosingMember)
        #expect(registry.lookup(qualifiedName: "new")?.annotations.isEmpty == true)
        #expect(registry.lookup(qualifiedName: "last")?.annotations.map(\.annotationFQName) == ["explicit"])
    }

    @Test func metadataSerializationRoundTrip() throws {
        let metadata = KotlinMetadata(
            functions: [
                KmFunction(
                    name: "greet",
                    returnType: "kotlin.String",
                    valueParameters: [
                        KmValueParameter(name: "name", type: "kotlin.String")
                    ],
                    annotations: [
                        KmAnnotation(className: "sample.Logged", arguments: ["level=debug"])
                    ],
                    isSuspend: false,
                    typeSignature: "(kotlin.String) -> kotlin.String"
                )
            ],
            constructors: [
                KmConstructor(
                    valueParameters: [
                        KmValueParameter(name: "name", type: "kotlin.String")
                    ],
                    annotations: [
                        KmAnnotation(className: "sample.Inject")
                    ],
                    isPrimary: true,
                    visibility: "PUBLIC",
                    declaringClassName: "sample.Greeter"
                )
            ],
            annotations: [
                KmAnnotation(className: "sample.FileAnno", arguments: ["enabled=true"])
            ],
            compilerPlugins: [
                KmCompilerPluginMetadata(
                    pluginId: "sample.plugin",
                    version: "1.2.3",
                    data: ["mode": "strict"]
                )
            ]
        )

        let encoder = JSONEncoder()
        if #available(macOS 10.13, *) {
            encoder.outputFormatting = [.sortedKeys]
        }
        let data = try encoder.encode(metadata)
        let serialized = String(decoding: data, as: UTF8.self)
        let decoded = try JSONDecoder().decode(KotlinMetadata.self, from: data)

        #expect(decoded == metadata)
        #expect(serialized.contains("\"pluginId\":\"sample.plugin\""))
    }

    @Test func deserializeRejectsInvalidJSON() {
        let data = Data("{not-json}".utf8)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(KotlinMetadata.self, from: data)
        }
    }

    @Test func kmFunctionCanBeBuiltFromRuntimeBoxes() throws {
        let parameterRaw = __kk_kparameter_create(
            0,
            makeRuntimeString("value"),
            makeRuntimeString("kotlin.Int"),
            1,
            2
        )
        let parameterList = registerRuntimeObject(RuntimeListBox(elements: [parameterRaw]))
        let functionRaw = __kk_kfunction_create_full(
            makeRuntimeString("plusOne"),
            1,
            makeRuntimeString("kotlin.Int"),
            0,
            0,
            0,
            parameterList,
            makeRuntimeString("(kotlin.Int) -> kotlin.Int")
        )

        let functionBox = try #require(
            runtimeObject(functionRaw, as: RuntimeKFunctionBox.self),
            "Expected RuntimeKFunctionBox"
        )

        let metadata = KmFunction(functionBox, annotations: [KmAnnotation(className: "sample.Test")])
        #expect(metadata.name == "plusOne")
        #expect(metadata.returnType == "kotlin.Int")
        #expect(metadata.valueParameters.count == 1)
        #expect(metadata.valueParameters.first?.name == "value")
        #expect(metadata.valueParameters.first?.isOptional == true)
        #expect(metadata.typeSignature == "(kotlin.Int) -> kotlin.Int")
        #expect(metadata.annotations.map(\.className) == ["sample.Test"])
    }

    @Test func kmConstructorCanBeBuiltFromRuntimeBoxes() {
        let classEntry = RuntimeKClassMetadataEntry(
            qualifiedName: "sample.Person",
            simpleName: "Person",
            supertypeDisplayNames: [],
            isDataClass: true,
            isSealedClass: false,
            isValueClass: false,
            isInterface: false,
            isObject: false,
            isEnumClass: false,

            isAbstract: false,
            fieldCount: 2,
            memberCount: 3,
            constructorCount: 1,
            isFinal: true,
            isOpen: false,
            visibility: "PUBLIC",
            typeParameterCount: 0
        )
        runtimeKClassMetadataRegistry.register(typeToken: 501, entry: classEntry)
        let kclassRaw = __kk_kclass_create(501, makeRuntimeString("Person"))

        let box = RuntimeKConstructorBox(
            nameRaw: makeRuntimeString("<init>"),
            arity: 2,
            returnTypeRaw: makeRuntimeString("sample.Fallback"),
            isPrimary: true,
            visibilityRaw: makeRuntimeString("PUBLIC"),
            declaringClassRaw: kclassRaw,
            parameterNameRaws: [makeRuntimeString("name"), makeRuntimeString("age")]
        )

        let metadata = KmConstructor(box, annotations: [KmAnnotation(className: "sample.Inject")])
        #expect(metadata.name == "<init>")
        #expect(metadata.declaringClassName == "sample.Person")
        #expect(metadata.valueParameters.map(\.name) == ["name", "age"])
        #expect(metadata.visibility == "PUBLIC")
        #expect(metadata.isPrimary)
        #expect(metadata.annotations.map(\.className) == ["sample.Inject"])
    }

    @Test func parameterKindKeepsRuntimeEncodingAndCodableNames() throws {
        let cases: [(Int, Int, KmValueParameter.Kind, String)] = [
            (Int.min, 3, .value, "value"), (-1, 3, .value, "value"),
            (0, 0, .instance, "instance"), (1, 2, .extensionReceiver, "extensionReceiver"),
            (2, 3, .value, "value"), (3, 1, .context, "context"),
            (4, 3, .value, "value"), (Int.max, 3, .value, "value"),
        ]
        let name = makeRuntimeString("parameter")
        let type = makeRuntimeString("kotlin.Int")
        for (rawKind, ordinal, expected, encodedName) in cases {
            let raw = __kk_kparameter_create_typed(0, name, type, 0, rawKind, 0)
            let box = try #require(runtimeKParameterBox(from: raw))
            #expect(box.kind == rawKind)
            #expect(__kk_kparameter_get_kind(raw) == ordinal)
            let metadata = KmValueParameter(box)
            #expect(metadata.kind == expected)
            let data = try JSONEncoder().encode(metadata.kind)
            #expect(String(decoding: data, as: UTF8.self) == "\"\(encodedName)\"")
            #expect(try JSONDecoder().decode(KmValueParameter.Kind.self, from: data) == expected)
        }
        let wrongKind = registerRuntimeObject(RuntimeListBox(elements: []))
        for invalid in [0, runtimeNullSentinelInt, wrongKind] {
            #expect(__kk_kparameter_get_kind(invalid) == 3)
        }
    }

    @Test func metadataStringsPreserveNullAndMissingDeclaringClassFallback() {
        let unicode = makeRuntimeString("sample.人🧪")
        let empty = makeRuntimeString("")
        let wrongType = registerRuntimeObject(RuntimeListBox(elements: []))
        for raw in [0, runtimeNullSentinelInt, empty, wrongType] {
            let parameter = KmValueParameter(RuntimeKParameterBox(index: 0, nameRaw: raw, typeRaw: raw))
            #expect(parameter.name == nil)
            #expect(parameter.type == nil)
        }
        let named = KmValueParameter(RuntimeKParameterBox(index: 0, nameRaw: unicode, typeRaw: unicode))
        #expect(named.name == "sample.人🧪")
        #expect(named.type == "sample.人🧪")

        let unknown = RuntimeKClassBox(typeToken: 987654321, nameHint: unicode)
        #expect(unknown.metadata == nil)
        let unknownClass = registerRuntimeObject(unknown)
        for declaring in [0, runtimeNullSentinelInt, wrongType, unknownClass] {
            let box = RuntimeKConstructorBox(
                nameRaw: runtimeNullSentinelInt, arity: 3,
                returnTypeRaw: unicode, isPrimary: false, visibilityRaw: 0,
                declaringClassRaw: declaring, parameterNameRaws: [0, empty, unicode]
            )
            let metadata = KmConstructor(box)
            #expect(metadata.name == "<init>")
            #expect(metadata.declaringClassName == "sample.人🧪")
            #expect(metadata.visibility == nil)
            #expect(metadata.valueParameters.map(\.name) == [nil, "", "sample.人🧪"])
        }
    }

    @Test func findAssociatedObjectReturnsNullWhenNoRuntimeHandleIsRecorded() {
        var classEntry = RuntimeKClassMetadataEntry(
            qualifiedName: "sample.Host",
            simpleName: "Host",
            supertypeDisplayNames: [],
            isDataClass: false,
            isSealedClass: false,
            isValueClass: false,
            isInterface: false,
            isObject: false,
            isEnumClass: false,

            isAbstract: false,
            fieldCount: 0,
            memberCount: 0,
            constructorCount: 0,
            isFinal: true,
            isOpen: false,
            visibility: "PUBLIC",
            typeParameterCount: 0
        )
        classEntry.annotations = [
            RuntimeAnnotationRecord(annotationFQName: "sample.Binding", arguments: ["value=sample.Associated::class"]),
        ]
        runtimeKClassMetadataRegistry.register(typeToken: 90210, entry: classEntry)

        let kclassRaw = __kk_kclass_create(90210, makeRuntimeString("Host"))
        let result = __kk_kclass_find_associated_object(kclassRaw, makeRuntimeString("Binding"))

        #expect(result == runtimeNullSentinelInt)
    }

    private func runtimeObject<T: AnyObject>(_ raw: Int, as type: T.Type) -> T? {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else {
            return nil
        }
        return tryCast(ptr, to: type)
    }
    @Test func primaryConstructorRegistryPreservesFirstRegisteredPrimary() {
        let registry = RuntimeKConstructorRegistry()
        let owner = __kk_kclass_create(12341, makeRuntimeString("fixture.Owner"))
        let other = __kk_kclass_create(12342, makeRuntimeString("fixture.Other"))
        let name = makeRuntimeString("<init>")
        let secondary = __kk_kconstructor_create(name, 0, 0, 0, 0, 0, owner)
        let primary = __kk_kconstructor_create(name, 0, 0, 0, 1, 0, owner)
        let later = __kk_kconstructor_create(name, 1, 0, 0, 1, 0, owner)
        let nonConstructor = makeRuntimeString("not a constructor")
        #expect(registry.primaryConstructor(for: owner) == nil)
        registry.register(classRaw: owner, constructorRaw: nonConstructor)
        registry.register(classRaw: owner, constructorRaw: secondary)
        #expect(registry.primaryConstructor(for: owner) == nil)
        registry.register(classRaw: owner, constructorRaw: primary)
        registry.register(classRaw: owner, constructorRaw: later)
        registry.register(classRaw: owner, constructorRaw: primary)
        registry.register(classRaw: other, constructorRaw: later)
        #expect(registry.primaryConstructor(for: owner) == primary)
        #expect(registry.primaryConstructor(for: other) == later)
        #expect(registry.constructors(for: owner) == [nonConstructor, secondary, primary, later, primary])
    }

}
