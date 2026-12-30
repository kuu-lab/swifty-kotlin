#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// Built-in compiler plugins (`org.jetbrains.kotlinx.serialization`):
/// The Serialization plugin synthesizes a companion object (if missing),
/// a `serializer()` function on the companion object, and a nested
/// `$serializer` class on `@Serializable` classes.
@Suite
struct CompilerPluginSerializationTests {

    private let serializationStubSource = """
    package kotlinx.serialization

    interface KSerializer<T>

    annotation class Serializable
    """

    private let enumSerializerStubSource = """
    package kotlinx.serialization.internal

    import kotlinx.serialization.KSerializer

    fun <T : Enum<T>> createSimpleEnumSerializer(serialName: String, values: Array<T>): KSerializer<T> = TODO()
    """

    private let validSerializableEnumSource = """
    package com.example

    import kotlinx.serialization.Serializable

    @Serializable
    enum class Color { RED, GREEN }
    """

    private let validSerializableSource = """
    package com.example

    import kotlinx.serialization.Serializable

    @Serializable
    class User(val name: String, val age: Int)
    """

    private func findMethodSymbols(
        named name: String,
        inSymbol parentSymbol: SymbolID,
        in ctx: CompilationContext
    ) throws -> [SymbolID] {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let targetName = interner.intern(name)
        guard let parentSym = sema.symbols.symbol(parentSymbol) else { return [] }
        return sema.symbols.lookupAll(fqName: parentSym.fqName + [targetName]).filter {
            sema.symbols.parentSymbol(for: $0) == parentSymbol
                && sema.symbols.symbol($0)?.kind == .function
        }
    }

    @Test
    func pluginGeneratedMembersKeepDefinitionOrderOwnerAndFlags() throws {
        let parcel = """
        package android.os
        interface Parcelable {
            interface Creator<T> {
                fun createFromParcel(parcel: Parcel): T
                fun newArray(size: Int): Array<T?>
            }
        }
        abstract class Parcel {
            abstract fun writeInt(v: Int)
            abstract fun writeString(v: String)
            abstract fun readInt(): Int
            abstract fun readString(): String
        }
        """
        let parcelize = """
        package kotlinx.parcelize
        annotation class Parcelize
        """
        let source = """
        package com.example
        import kotlinx.serialization.Serializable
        import kotlinx.parcelize.Parcelize
        import android.os.Parcelable
        @Serializable class Box<T>(val item: T)
        @Serializable enum class Color { RED, GREEN }
        @Parcelize class Item(val count: Int, val name: String) : Parcelable
        """
        let ctx = try kirContext(from: [serializationStubSource, parcel, parcelize, source],
                                 emit: .kirDump, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let symbols = sema.symbols
        // These are the 21 generated declaration/owner pairs, in allocation
        // order, including generic serializer parameters and the enum route.
        let expected: [(String, SymbolKind, Visibility, SymbolFlags)] = [
            ("Item.describeContents", .function, .public, [.synthetic]),
            ("Item.writeToParcel", .function, .public, [.synthetic]),
            ("Item.writeToParcel.dest", .valueParameter, .private, [.synthetic]),
            ("Item.writeToParcel.flags", .valueParameter, .private, [.synthetic]),
            ("Item.CREATOR", .object, .public, [.synthetic]),
            ("Item.CREATOR.createFromParcel", .function, .public, [.synthetic]),
            ("Item.CREATOR.createFromParcel.parcel", .valueParameter, .private, [.synthetic]),
            ("Item.CREATOR.newArray", .function, .public, [.synthetic]),
            ("Item.CREATOR.newArray.size", .valueParameter, .private, [.synthetic]),
            ("Box.Companion", .object, .public, [.synthetic]),
            ("Box.Companion.serializer", .function, .public, [.synthetic]),
            ("Box.Companion.serializer.typeSerial0", .valueParameter, .private, [.synthetic]),
            ("Box.$serializer", .class, .public, [.synthetic]),
            ("Box.$serializer.<init>", .constructor, .public, [.synthetic]),
            ("Box.$serializer.descriptor", .property, .public, [.synthetic, .overrideMember]),
            ("Box.$serializer.serialize", .function, .public, [.synthetic, .overrideMember]),
            ("Box.$serializer.serialize.encoder", .valueParameter, .private, [.synthetic]),
            ("Box.$serializer.serialize.value", .valueParameter, .private, [.synthetic]),
            ("Box.$serializer.deserialize", .function, .public, [.synthetic, .overrideMember]),
            ("Box.$serializer.deserialize.decoder", .valueParameter, .private, [.synthetic]),
            ("Color.serializer", .function, .public, [.synthetic, .static]),
        ]
        var ids: [SymbolID] = []
        for (name, kind, visibility, flags) in expected {
            let fqName = ("com.example." + name).split(separator: ".").map { ctx.interner.intern(String($0)) }
            let owner = try #require(symbols.lookup(fqName: Array(fqName.dropLast())))
            let id = try #require(symbols.lookupAll(fqName: fqName).first {
                symbols.parentSymbol(for: $0) == owner && symbols.symbol($0)?.kind == kind
            })
            let declaration = try #require(symbols.symbol(id))
            #expect(declaration.declSite == nil && declaration.visibility == visibility && declaration.flags == flags)
            #expect(declaration.name == (kind == .constructor ? symbols.symbol(owner)?.name : fqName.last))
            if kind == .function || kind == .constructor {
                #expect(kir.arena.function(for: id) != nil)
            }
            ids.append(id)
        }
        let first = try #require(ids.first)
        #expect(ids.map(\.rawValue) == (0..<expected.count).map { first.rawValue + Int32($0) })
    }

    @Test(arguments: ["canonical", "root", "short", "missing"])
    func serializerTypesUseSameSelectedSymbolAsGeneratedClass(_ tier: String) throws {
        let annotation = """
        package kotlinx.serialization
        annotation class Serializable
        """
        let canonical = """
        package kotlinx.serialization
        interface KSerializer<T>
        """
        let root = "interface KSerializer<T>"
        let short = """
        package fallback
        interface KSerializer<T>
        """
        let source = """
        package com.example
        import kotlinx.serialization.Serializable
        @Serializable class Box<T>(val item: T)
        @Serializable enum class Color { RED, GREEN }
        """
        let providers: [String]
        let expectedName: [String]?
        switch tier {
        case "canonical":
            providers = [short, root, canonical]
            expectedName = ["kotlinx", "serialization", "KSerializer"]
        case "root":
            providers = [short, root]
            expectedName = ["KSerializer"]
        case "short":
            providers = [short]
            expectedName = ["fallback", "KSerializer"]
        default:
            providers = []
            expectedName = nil
        }
        let ctx = try semaContext(from: [annotation] + providers + [source],
                                  emit: .kirDump, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        func name(_ components: [String]) -> [InternedString] {
            components.map { ctx.interner.intern($0) }
        }
        let boxName = name(["com", "example", "Box"])
        let box = try #require(symbols.lookup(fqName: boxName))
        let companion = try #require(symbols.companionObjectSymbol(for: box))
        let serializer = try #require(try findMethodSymbols(named: "serializer", inSymbol: companion, in: ctx).first)
        let signature = try #require(symbols.functionSignature(for: serializer))
        let argument = try #require(signature.parameterTypes.first)
        let generated = try #require(symbols.lookup(fqName: boxName + name(["$serializer"])))
        let color = try #require(symbols.lookup(fqName: name(["com", "example", "Color"])))
        let enumSerializer = try #require(try findMethodSymbols(named: "serializer", inSymbol: color, in: ctx).first)
        let enumSignature = try #require(symbols.functionSignature(for: enumSerializer))
        if let expectedName {
            let selected = try #require(symbols.lookup(fqName: name(expectedName)))
            #expect(symbols.directSupertypes(for: generated) == [selected])
            for type in [signature.returnType, argument, enumSignature.returnType] {
                guard case let .classType(carrier) = sema.types.kind(of: type) else {
                    Issue.record("Expected KSerializer type for \(tier)")
                    continue
                }
                #expect(carrier.classSymbol == selected)
                #expect(carrier.nullability == .nonNull)
                #expect(carrier.args.count == 1)
                guard case .invariant = carrier.args.first else {
                    Issue.record("Expected invariant serializer argument for \(tier)")
                    continue
                }
            }
        } else {
            #expect(symbols.directSupertypes(for: generated).isEmpty)
            #expect(signature.returnType == sema.types.anyType)
            #expect(argument == sema.types.anyType)
            #expect(enumSignature.returnType == sema.types.anyType)
        }
    }

    @Test
    func testGeneratesSerializerAndCompanion() throws {
        let ctx = try semaContext(from: [serializationStubSource, validSerializableSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "serialization plugin must not produce errors for valid @Serializable: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("User")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))

        // 1. Companion object synthesized
        let companionID = try #require(sema.symbols.companionObjectSymbol(for: classSymbol))
        let companionSym = try #require(sema.symbols.symbol(companionID))
        #expect(companionSym.kind == .object)

        // 2. serializer() on companion object
        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: companionID, in: ctx)
        #expect(serializerMethods.count == 1, "expected exactly one serializer() method on companion")
        let serializerSig = try #require(sema.symbols.functionSignature(for: serializerMethods[0]))
        #expect(serializerSig.parameterTypes.isEmpty)

        // 3. Nested $serializer class
        let genSerializerFQName = classFQName + [interner.intern("$serializer")]
        let genSerializerSym = try #require(sema.symbols.lookup(fqName: genSerializerFQName))
        #expect(sema.symbols.symbol(genSerializerSym)?.kind == .class)
    }

    @Test
    func testGeneratedSerializerReachesKIR() throws {
        let ctx = try kirContext(from: [serializationStubSource, validSerializableSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "KIR lowering must succeed: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let kir = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("User")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))
        let companionID = try #require(sema.symbols.companionObjectSymbol(for: classSymbol))

        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: companionID, in: ctx)
        #expect(serializerMethods.count == 1)
        let serializerFunc = try #require(kir.arena.function(for: serializerMethods[0]))
        #expect(serializerFunc.params.count == 1) // receiver
    }

    @Test
    func testGenericClassSerializerParameters() throws {
        let genericSource = """
        package com.example

        import kotlinx.serialization.Serializable

        @Serializable
        class Box<T>(val item: T)
        """
        let ctx = try semaContext(from: [serializationStubSource, genericSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "generic @Serializable must succeed: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("Box")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))
        let companionID = try #require(sema.symbols.companionObjectSymbol(for: classSymbol))

        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: companionID, in: ctx)
        #expect(serializerMethods.count == 1)
        let serializerSig = try #require(sema.symbols.functionSignature(for: serializerMethods[0]))
        // 1 type parameter T -> serializer(typeSerial0: KSerializer<T>) takes 1 parameter
        #expect(serializerSig.parameterTypes.count == 1)
    }

    @Test
    func testWithoutAnnotationNoSyntheticSerializer() throws {
        let plainSource = """
        package com.example

        class PlainUser(val name: String)
        """
        let ctx = try semaContext(from: [serializationStubSource, plainSource], emit: .kirDump, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("PlainUser")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))
        #expect(sema.symbols.companionObjectSymbol(for: classSymbol) == nil)
    }

    @Test
    func testUnsupportedKindErrors() throws {
        let invalidKindSource = """
        package com.example

        import kotlinx.serialization.Serializable

        @Serializable
        interface Foo

        @Serializable
        annotation class Bar
        """
        let ctx = try semaContext(from: [serializationStubSource, invalidKindSource], expecting: [.anySeverity("KSWIFTK-SEMA-0487", atLeast: true)], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        let kindErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0487" }
        #expect(kindErrors.count >= 2, "expected KSWIFTK-SEMA-0487 for interface/annotation, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
    }

    @Test
    func testInnerClassErrors() throws {
        let innerSource = """
        package com.example

        import kotlinx.serialization.Serializable

        class Outer {
            @Serializable
            inner class InnerUser(val x: Int)
        }
        """
        let ctx = try semaContext(from: [serializationStubSource, innerSource], expecting: [.anySeverity("KSWIFTK-SEMA-0488", atLeast: true)], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0488" },
            "expected KSWIFTK-SEMA-0488 for inner class, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )
    }

    @Test
    func testExistingCompanionObjectReused() throws {
        let existingCompanionSource = """
        package com.example

        import kotlinx.serialization.Serializable

        @Serializable
        class User(val name: String) {
            companion object {
                val EXISTING = 1
            }
        }
        """
        let ctx = try semaContext(from: [serializationStubSource, existingCompanionSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("User")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))
        let companionID = try #require(sema.symbols.companionObjectSymbol(for: classSymbol))

        // User-declared companion object should NOT be marked synthetic
        #expect(!sema.symbols.symbol(companionID)!.flags.contains(.synthetic))

        // But it should have the synthesized serializer()
        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: companionID, in: ctx)
        #expect(serializerMethods.count == 1)
    }

    @Test
    func serializerPublicationKeepsExistingAndGeneratedMemberFacts() throws {
        let annotationSource = """
        package kotlinx.serialization
        annotation class SerialName(val value: String)
        annotation class Transient
        """
        let source = """
        package com.example
        import kotlinx.serialization.Serializable
        import kotlinx.serialization.SerialName
        import kotlinx.serialization.Transient
        @Serializable
        class Generated(@property:SerialName("wire") val first: Int, @property:Transient val skipped: Int = 0, val last: String) {
            companion object { val existing = 1 }
        }
        @Serializable
        class Existing(@property:SerialName("名前") val first: Int, @property:Transient val skipped: Int = 0, val last: String) {
            class `$serializer`
            companion object { fun serializer(): Int = 1 }
        }
        """
        let ctx = try semaContext(from: [serializationStubSource, annotationSource, source],
                                  emit: .kirDump, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let generated = try #require(ctx.symbol("com.example.Generated"))
        let existing = try #require(ctx.symbol("com.example.Existing"))
        let generatedInfo = try #require(sema.serializationClasses[generated])
        let existingInfo = try #require(sema.serializationClasses[existing])
        for (owner, info, firstName) in [(generated, generatedInfo, "wire"), (existing, existingInfo, "名前")] {
            #expect(info.serializableProperties.map(\.serialName) == [firstName, "last"])
            #expect(info.serializableProperties.compactMap { symbols.symbol($0.symbol).map { ctx.interner.resolve($0.name) } } == ["first", "last"])
            #expect(info.serializableProperties.allSatisfy { symbols.parentSymbol(for: $0.symbol) == owner })
            #expect(info.companionObjectSymbol == symbols.companionObjectSymbol(for: owner))
            #expect(info.companionObjectSymbol != nil)
        }

        let generatedSerializer = try #require(generatedInfo.generatedSerializerClass)
        #expect(symbols.symbol(generatedSerializer)?.flags.contains(.synthetic) == true)
        #expect(symbols.parentSymbol(for: generatedSerializer) == generated)
        for member in [generatedInfo.serializerConstructor, generatedInfo.serializeMethod,
                       generatedInfo.deserializeMethod] {
            let id = try #require(member)
            #expect(symbols.parentSymbol(for: id) == generatedSerializer)
        }
        let getter = try #require(generatedInfo.descriptorGetter)
        let descriptor = try #require(symbols.accessorOwnerProperty(for: getter))
        #expect(symbols.parentSymbol(for: descriptor) == generatedSerializer)
        #expect(symbols.extensionPropertyGetterAccessor(for: descriptor) == getter)
        #expect(SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: descriptor) == getter)
        let generatedCompanionMethod = try #require(generatedInfo.companionSerializerMethod)
        #expect(symbols.parentSymbol(for: generatedCompanionMethod) == generatedInfo.companionObjectSymbol)

        let existingSerializer = try #require(ctx.symbol("com.example.Existing.$serializer"))
        #expect(existingInfo.generatedSerializerClass == existingSerializer)
        #expect(symbols.symbol(existingSerializer)?.flags.contains(.synthetic) == false)
        #expect(existingInfo.serializerConstructor == nil)
        #expect(existingInfo.descriptorGetter == nil)
        #expect(existingInfo.serializeMethod == nil)
        #expect(existingInfo.deserializeMethod == nil)
        #expect(existingInfo.companionSerializerMethod == nil)
        let existingCompanion = try #require(existingInfo.companionObjectSymbol)
        let methods = try findMethodSymbols(named: "serializer", inSymbol: existingCompanion, in: ctx)
        #expect(methods.count == 1)
        let method = try #require(methods.first)
        #expect(symbols.symbol(method)?.flags.contains(.synthetic) == false)
    }

    @Test
    func testSerializableEnumSynthesizesSerializerWithoutGeneratedClass() throws {
        let ctx = try semaContext(from: [
            enumSerializerStubSource,
            validSerializableEnumSource,
        ], includeStdlib: true)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let enumFQName = [interner.intern("com"), interner.intern("example"), interner.intern("Color")]
        let enumSymbol = try #require(sema.symbols.lookup(fqName: enumFQName))

        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: enumSymbol, in: ctx)
        #expect(serializerMethods.count == 1, "expected a static serializer() on the enum class")
        #expect(sema.symbols.symbol(serializerMethods[0])?.flags.contains(.static) == true)
        #expect(
            sema.symbols.lookup(fqName: enumFQName + [interner.intern("$serializer")]) == nil,
            "enum serialization should use the runtime enum serializer factory, not a generated $serializer class"
        )
    }

    @Test
    func testSerializableEnumSerializerReachesKIR() throws {
        let ctx = try kirContext(from: [
            enumSerializerStubSource,
            validSerializableEnumSource,
        ], includeStdlib: true)
        let kir = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let enumFQName = [interner.intern("com"), interner.intern("example"), interner.intern("Color")]
        let enumSymbol = try #require(sema.symbols.lookup(fqName: enumFQName))

        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: enumSymbol, in: ctx)
        #expect(serializerMethods.count == 1)
        let serializerFunc = try #require(kir.arena.function(for: serializerMethods[0]))
        #expect(serializerFunc.params.isEmpty)
        let callsEnumFactory = serializerFunc.body.contains { instruction in
            guard case let .call(
                symbol: _,
                callee: callee,
                arguments: _,
                result: _,
                canThrow: _,
                thrownResult: _,
                isSuperCall: _,
                qualifiedSuperType: _
            ) = instruction else {
                return false
            }
            return interner.resolve(callee) == "createSimpleEnumSerializer"
        }
        #expect(callsEnumFactory, "enum serializer() should call kotlinx.serialization.internal.createSimpleEnumSerializer")
    }

    @Test
    func testAdditionalAnnotationConfig() throws {
        let customSource = """
        package com.example

        annotation class MySerializable

        @MySerializable
        class CustomUser(val id: Int)
        """
        let customFlag = "plugin:org.jetbrains.kotlinx.serialization:additionalAnnotation=com.example.MySerializable"
        let ctx = try semaContext(from: [serializationStubSource, customSource], emit: .kirDump, frontendFlags: [customFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern("CustomUser")]
        let classSymbol = try #require(sema.symbols.lookup(fqName: classFQName))
        let companionID = try #require(sema.symbols.companionObjectSymbol(for: classSymbol))

        let serializerMethods = try findMethodSymbols(named: "serializer", inSymbol: companionID, in: ctx)
        #expect(serializerMethods.count == 1)
    }
}
#endif

@Suite
struct SerializerMaskPlannerTests {
    private func plan(count: Int, defaults: [Bool]) -> JVMSerializationPlan {
        let elements = (0 ..< count).map { index in
            JVMSerialElement(
                propertyName: "p\(index)",
                serialName: "p\(index)",
                kind: .int,
                isNullable: false,
                defaultValue: defaults[index] ? .null : nil
            )
        }
        return JVMSerializationPlan(
            serialName: "Example",
            elements: elements,
            serializerSymbol: SymbolID(rawValue: 1),
            companionSymbol: SymbolID(rawValue: 2),
            companionIsSynthetic: true
        )
    }

    @Test
    func boundariesZeroOneAndThirtyOneElements() {
        let zero = plan(count: 0, defaults: []).leanMasks
        #expect(zero.all == 0 && zero.optional == 0 && zero.required == 0)
        let oneRequired = plan(count: 1, defaults: [false]).leanMasks
        #expect(oneRequired.all == 1 && oneRequired.optional == 0 && oneRequired.required == 1)
        let oneOptional = plan(count: 1, defaults: [true]).leanMasks
        #expect(oneOptional.all == 1 && oneOptional.optional == 1 && oneOptional.required == 0)
        let thirtyOne = plan(count: 31, defaults: (0 ..< 31).map { $0 % 2 == 0 }).leanMasks
        #expect(thirtyOne.all == 0x7FFF_FFFF)
        #expect(thirtyOne.optional == 0x5555_5555)
        #expect(thirtyOne.required == 0x2AAA_AAAA)
        #expect(thirtyOne.optional & thirtyOne.required == 0)
        #expect(thirtyOne.optional &+ thirtyOne.required == thirtyOne.all)
    }

    @Test
    func allRequiredAndAllOptionalCoverage() {
        let allRequired = plan(count: 7, defaults: [Bool](repeating: false, count: 7)).leanMasks
        #expect(allRequired.optional == 0 && allRequired.required == allRequired.all)
        let allOptional = plan(count: 7, defaults: [Bool](repeating: true, count: 7)).leanMasks
        #expect(allOptional.optional == allOptional.all && allOptional.required == 0)
    }
}
