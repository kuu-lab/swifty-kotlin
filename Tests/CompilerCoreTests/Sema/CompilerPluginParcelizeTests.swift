#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// Built-in compiler plugins (`org.jetbrains.kotlin.parcelize`):
/// The Parcelize plugin synthesizes `describeContents(): Int` and
/// `writeToParcel(dest: Parcel, flags: Int): Unit` on `@Parcelize` classes
/// that implement `android.os.Parcelable`.
@Suite
struct CompilerPluginParcelizeTests {

    private let parcelableStubSource = """
    package android.os

    interface Parcelable
    class Parcel
    """

    private let parcelizeStubSource = """
    package kotlinx.parcelize

    annotation class Parcelize
    """

    private let validParcelizeSource = """
    package com.example

    import android.os.Parcelable
    import android.os.Parcel
    import kotlinx.parcelize.Parcelize

    @Parcelize
    class User(val name: String, val age: Int) : Parcelable
    """

    private func findMethodSymbols(
        named name: String,
        className: String = "User",
        in ctx: CompilationContext
    ) throws -> [SymbolID] {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = [
            interner.intern("com"), interner.intern("example"), interner.intern(className),
        ]
        guard let classSymbol = sema.symbols.lookup(fqName: classFQName) else {
            return []
        }
        let targetName = interner.intern(name)
        return sema.symbols.lookupAll(fqName: classFQName + [targetName]).filter {
            sema.symbols.parentSymbol(for: $0) == classSymbol
                && sema.symbols.symbol($0)?.kind == .function
        }
    }

    @Test
    func genericNestedPluginMembersKeepOwnTypeArguments() throws {
        let serialization = """
        package kotlinx.serialization
        annotation class Serializable
        interface KSerializer<T>
        """
        let source = """
        package com.example
        import android.os.Parcelable
        import kotlinx.parcelize.Parcelize
        import kotlinx.serialization.Serializable
        class Outer<T> {
            @Serializable class Serial<A, B>(val first: A, val second: B)
            @Parcelize class Parcelled<A, B>(val first: A, val second: B) : Parcelable
        }
        """
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, serialization, source],
                                  emit: .kirDump, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let types = sema.types
        let outer = try #require(ctx.symbol("com.example.Outer"))
        let serial = try #require(ctx.symbol("com.example.Outer.Serial"))
        let parcelled = try #require(ctx.symbol("com.example.Outer.Parcelled"))
        #expect(types.nominalTypeParameterSymbols(for: outer).count == 1)
        func checkType(_ type: TypeID, nominal: SymbolID, parameters: [SymbolID]) {
            guard case let .classType(klass) = types.kind(of: type) else {
                Issue.record("Expected a nominal self type")
                return
            }
            #expect(klass.classSymbol == nominal)
            #expect(klass.enclosingTypeArgs.isEmpty)
            #expect(klass.nullability == .nonNull)
            #expect(klass.args.count == parameters.count)
            for (arg, expected) in zip(klass.args, parameters) {
                guard case let .invariant(argType) = arg,
                      case let .typeParam(param) = types.kind(of: argType) else {
                    Issue.record("Expected invariant declared type parameter")
                    continue
                }
                #expect(param.symbol == expected)
            }
        }
        let serialParameters = types.nominalTypeParameterSymbols(for: serial)
        #expect(serialParameters.count == 2)
        let serialInfo = try #require(sema.serializationClasses[serial])
        let serializer = try #require(serialInfo.generatedSerializerClass)
        let ctor = try #require(serialInfo.serializerConstructor)
        let ctorSignature = try #require(symbols.functionSignature(for: ctor))
        #expect(ctorSignature.typeParameterSymbols == serialParameters)
        #expect(ctorSignature.classTypeParameterCount == 2)
        checkType(ctorSignature.returnType, nominal: serializer, parameters: serialParameters)
        let companionSerializer = try #require(serialInfo.companionSerializerMethod)
        let companionSignature = try #require(symbols.functionSignature(for: companionSerializer))
        #expect(companionSignature.typeParameterSymbols == serialParameters)
        #expect(companionSignature.parameterTypes.count == 2)
        guard case let .classType(serializerType) = types.kind(of: companionSignature.returnType),
              case let .invariant(serialType)? = serializerType.args.first else {
            Issue.record("Expected KSerializer<Serial<A, B>>")
            return
        }
        checkType(serialType, nominal: serial, parameters: serialParameters)

        let parcelParameters = types.nominalTypeParameterSymbols(for: parcelled)
        #expect(parcelParameters.count == 2)
        let parcelInfo = try #require(sema.parcelizeClasses[parcelled])
        let desc = try #require(parcelInfo.describeContentsMethod)
        let descSignature = try #require(symbols.functionSignature(for: desc))
        #expect(descSignature.typeParameterSymbols == parcelParameters)
        #expect(descSignature.classTypeParameterCount == 2)
        checkType(try #require(descSignature.receiverType), nominal: parcelled, parameters: parcelParameters)
        let create = try #require(parcelInfo.createFromParcelMethod)
        let createSignature = try #require(symbols.functionSignature(for: create))
        #expect(createSignature.typeParameterSymbols == parcelParameters)
        checkType(createSignature.returnType, nominal: parcelled, parameters: parcelParameters)
    }

    @Test
    func annotatedGenericInnerClassesRemainUnsupported() throws {
        let serialization = """
        package kotlinx.serialization
        annotation class Serializable
        interface KSerializer<T>
        """
        let source = """
        package com.example
        import android.os.Parcelable
        import kotlinx.parcelize.Parcelize
        import kotlinx.serialization.Serializable
        class Outer<T> {
            @Serializable inner class Serial<A>(val value: A)
            @Parcelize inner class Parcelled<A>(val value: A) : Parcelable
        }
        """
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, serialization, source],
                                  expecting: [.anySeverity("KSWIFTK-SEMA-0486", atLeast: true),
                                              .anySeverity("KSWIFTK-SEMA-0488", atLeast: true)],
                                  emit: .kirDump, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.serializationClasses[try #require(ctx.symbol("com.example.Outer.Serial"))] == nil)
        #expect(sema.parcelizeClasses[try #require(ctx.symbol("com.example.Outer.Parcelled"))] == nil)
    }

    @Test
    func testGeneratesDescribeContentsAndWriteToParcel() throws {
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, validParcelizeSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(2), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "parcelize plugin must not produce errors for valid @Parcelize: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let descMethods = try findMethodSymbols(named: "describeContents", in: ctx)
        #expect(descMethods.count == 1, "expected exactly one describeContents method")

        let writeMethods = try findMethodSymbols(named: "writeToParcel", in: ctx)
        #expect(writeMethods.count == 1, "expected exactly one writeToParcel method")

        let sema = try #require(ctx.sema)
        let descSig = try #require(sema.symbols.functionSignature(for: descMethods[0]))
        #expect(descSig.parameterTypes.isEmpty)
        #expect(descSig.returnType == sema.types.intType)

        let writeSig = try #require(sema.symbols.functionSignature(for: writeMethods[0]))
        #expect(writeSig.parameterTypes.count == 2)
        #expect(writeSig.returnType == sema.types.unitType)
    }

    @Test
    func testGeneratedMethodsReachKIR() throws {
        let ctx = try kirContext(from: [parcelableStubSource, parcelizeStubSource, validParcelizeSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(2), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "KIR lowering must succeed: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let kir = try #require(ctx.kir)
        let descMethods = try findMethodSymbols(named: "describeContents", in: ctx)
        #expect(descMethods.count == 1)
        let descFunc = try #require(kir.arena.function(for: descMethods[0]))
        // describeContents returns 0
        let hasZeroConst = descFunc.body.contains { instr in
            if case let .constValue(_, val) = instr, val == .intLiteral(0) {
                return true
            }
            return false
        }
        #expect(hasZeroConst, "describeContents must emit constValue 0")

        let writeMethods = try findMethodSymbols(named: "writeToParcel", in: ctx)
        #expect(writeMethods.count == 1)
        let writeFunc = try #require(kir.arena.function(for: writeMethods[0]))
        #expect(writeFunc.body.contains { $0 == .returnUnit }, "writeToParcel must emit returnUnit")

        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("com.example.User"))
        for (function, symbol, name, parameterCount, returnType) in [
            (descFunc, descMethods[0], "describeContents", 1, sema.types.intType),
            (writeFunc, writeMethods[0], "writeToParcel", 3, sema.types.unitType),
        ] {
            #expect(function.symbol == symbol)
            #expect(ctx.interner.resolve(function.name) == name)
            #expect(function.params.count == parameterCount)
            #expect(function.returnType == returnType)
            #expect(!function.isSuspend)
            #expect(!function.isInline)
            #expect(!function.isInlineOnly)
            #expect(!function.isTailrec)
            #expect(function.sourceRange == nil)
            #expect(function.instructionLocations.count == function.body.count)
            #expect(function.instructionLocations.allSatisfy { $0 == nil })

            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(function.params.map(\.type) == [signature.receiverType ?? sema.types.anyType] + signature.parameterTypes)
        }
        #expect(descFunc.params.first?.symbol == owner)
    }

    @Test
    func testWithoutAnnotationNoSyntheticMethods() throws {
        let plainSource = """
        package com.example

        import android.os.Parcelable

        class User(val name: String, val age: Int) : Parcelable
        """
        let ctx = try semaContext(from: [parcelableStubSource, plainSource], emit: .kirDump, includeStdlib: true)
        let descMethods = try findMethodSymbols(named: "describeContents", in: ctx)
        #expect(descMethods.isEmpty)
        let writeMethods = try findMethodSymbols(named: "writeToParcel", in: ctx)
        #expect(writeMethods.isEmpty)
    }

    @Test
    func testIndirectAndSimpleNameParcelableGenerateMethods() throws {
        let source = """
        package com.example

        import kotlinx.parcelize.Parcelize

        interface Parcelable
        interface BaseParcelable : android.os.Parcelable

        @Parcelize
        class IndirectUser(val x: Int) : BaseParcelable

        @Parcelize
        class SimpleUser(val x: Int) : Parcelable
        """
        try withTemporaryFiles(contents: [parcelableStubSource, parcelizeStubSource, source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .kirDump, includeStdlib: false)
            try runSema(ctx)
            let errors = diagnosticsForPath(paths[2], in: ctx).filter { $0.severity == .error }
            #expect(errors.isEmpty, "unexpected errors: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
            #expect(try findMethodSymbols(named: "writeToParcel", className: "IndirectUser", in: ctx).count == 1)
            #expect(try findMethodSymbols(named: "writeToParcel", className: "SimpleUser", in: ctx).count == 1)
        }
    }

    @Test
    func testMissingParcelableSupertypeErrors() throws {
        let missingSuperSource = """
        package com.example

        import kotlinx.parcelize.Parcelize

        interface Parcelable

        @Parcelize
        class User(val name: String, val age: Int)
        """
        let ctx = try semaContext(from: [parcelizeStubSource, missingSuperSource], expecting: [.anySeverity("KSWIFTK-SEMA-0484", atLeast: true)], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0484" },
            "expected KSWIFTK-SEMA-0484 for missing Parcelable supertype, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )
    }

    @Test
    func testUnsupportedKindErrors() throws {
        let invalidKindSource = """
        package com.example

        import android.os.Parcelable
        import kotlinx.parcelize.Parcelize

        @Parcelize
        interface Foo : Parcelable

        @Parcelize
        enum class Bar : Parcelable { A, B }
        """
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, invalidKindSource], expecting: [.anySeverity("KSWIFTK-SEMA-0485", atLeast: true)], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(2), in: ctx).filter { $0.severity == .error }
        let kindErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0485" }
        #expect(kindErrors.count >= 2, "expected KSWIFTK-SEMA-0485 for non-class declarations, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")
    }

    @Test
    func testInnerClassErrors() throws {
        let innerSource = """
        package com.example

        import android.os.Parcelable
        import kotlinx.parcelize.Parcelize

        class Outer {
            @Parcelize
            inner class InnerUser(val x: Int) : Parcelable
        }
        """
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, innerSource], expecting: [.anySeverity("KSWIFTK-SEMA-0486", atLeast: true)], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(2), in: ctx).filter { $0.severity == .error }
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0486" },
            "expected KSWIFTK-SEMA-0486 for inner class, got: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
        )
    }

    @Test
    func testUserDeclaredMethodSkipped() throws {
        let userDeclaredSource = """
        package com.example

        import android.os.Parcelable
        import android.os.Parcel
        import kotlinx.parcelize.Parcelize

        @Parcelize
        class User(val name: String) : Parcelable {
            fun describeContents(): Int = 42
        }
        """
        let ctx = try semaContext(from: [parcelableStubSource, parcelizeStubSource, userDeclaredSource], emit: .kirDump, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(2), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "errors: \(errors.map { "\($0.code): \($0.message)" }.joined(separator: " | "))")

        let descMethods = try findMethodSymbols(named: "describeContents", in: ctx)
        #expect(descMethods.count == 1)
        let sema = try #require(ctx.sema)
        // The method should be the user-declared one, not synthetic
        #expect(!sema.symbols.symbol(descMethods[0])!.flags.contains(.synthetic))

        // writeToParcel should still be synthesized
        let writeMethods = try findMethodSymbols(named: "writeToParcel", in: ctx)
        #expect(writeMethods.count == 1)
        #expect(sema.symbols.symbol(writeMethods[0])!.flags.contains(.synthetic))
    }

    @Test
    func testAdditionalAnnotationConfig() throws {
        let customSource = """
        package com.example

        import android.os.Parcelable

        annotation class MyCustomParcelize

        @MyCustomParcelize
        class CustomUser(val id: Int) : Parcelable
        """
        let customFlag = "plugin:org.jetbrains.kotlin.parcelize:additionalAnnotation=com.example.MyCustomParcelize"
        let ctx = try semaContext(from: [parcelableStubSource, customSource], emit: .kirDump, frontendFlags: [customFlag], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(1), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty)

        let descMethods = try findMethodSymbols(named: "describeContents", className: "CustomUser", in: ctx)
        #expect(descMethods.count == 1)
        let writeMethods = try findMethodSymbols(named: "writeToParcel", className: "CustomUser", in: ctx)
        #expect(writeMethods.count == 1)
    }
}

@Suite
struct CompilerPluginParcelizeSerializationBodiesTests {
    @Test
    func parcelizeSynthesizesCreatorAndFieldWriteReadInKIR() throws {

        let androidStub = """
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

        let parcelizeStub = """
        package kotlinx.parcelize

        annotation class Parcelize
        annotation class IgnoredOnParcel
        """

        let userSource = """
        package com.example

        import android.os.Parcel
        import android.os.Parcelable
        import kotlinx.parcelize.IgnoredOnParcel
        import kotlinx.parcelize.Parcelize

        @Parcelize
        class Item(val name: String, val qty: Int) : Parcelable {
            @IgnoredOnParcel
            val cached: Int = 99
        }

        fun roundTrip(p: Parcel, item: Item): Item {
            item.writeToParcel(p, 0)
            val created: Item = Item.CREATOR.createFromParcel(p)
            val arr = Item.CREATOR.newArray(2)
            return created
        }
        """

        let ctx = try kirContext(from: [androidStub, parcelizeStub, userSource], emit: .kirDump, includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map(\.message))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let itemSym = try #require(ctx.symbol("com.example.Item"))
        let info = try #require(sema.parcelizeClasses[itemSym])
        #expect(info.properties.count == 2)
        #expect(info.creatorObjectSymbol != nil)
        #expect(info.createFromParcelMethod != nil)
        #expect(info.newArrayMethod != nil)

        let module = try #require(ctx.kir)
        let createSym = try #require(info.createFromParcelMethod)
        let createFunc = try #require(module.arena.function(for: createSym))
        let hasObjectNew = createFunc.body.contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                return interner.resolve(callee) == "kk_object_new"
            }
            return false
        }
        #expect(hasObjectNew)

        let writeSym = try #require(info.writeToParcelMethod)
        let writeFunc = try #require(module.arena.function(for: writeSym))
        let layout = try #require(sema.symbols.nominalLayout(for: itemSym))
        let expectedOffsets = try info.properties.map { property -> Int64 in
            let backing = sema.symbols.backingFieldSymbol(for: property) ?? property
            return Int64(try #require(layout.fieldOffsets[backing] ?? layout.fieldOffsets[property]))
        }
        let expectedFieldTypes = info.properties.map {
            sema.symbols.propertyType(for: $0) ?? sema.types.anyType
        }

        func fieldAccesses(_ function: KIRFunction, named name: String, arity: Int) throws -> [(Int64, TypeID)] {
            var accesses: [(Int64, TypeID)] = []
            for (index, instruction) in function.body.enumerated() {
                guard case let .call(_, callee, arguments, result, canThrow, _, _, _) = instruction,
                      interner.resolve(callee) == name
                else { continue }
                #expect(!canThrow)
                #expect(arguments.count == arity)
                guard index > 0, arguments.count == arity,
                      case let .constValue(offsetExpr, .intLiteral(offset)) = function.body[index - 1]
                else {
                    Testing.Issue.record("Expected field access immediately after its offset constant")
                    continue
                }
                #expect(arguments[1] == offsetExpr)
                #expect(module.arena.exprType(offsetExpr) == sema.types.intType)
                let resultExpr = try #require(result)
                let resultType = try #require(module.arena.exprType(resultExpr))
                accesses.append((offset, resultType))
            }
            return accesses
        }

        let loads = try fieldAccesses(writeFunc, named: "kk_array_get_inbounds", arity: 2)
        let stores = try fieldAccesses(createFunc, named: "kk_array_set", arity: 3)
        #expect(loads.map(\.0) == expectedOffsets)
        #expect(loads.map(\.1) == expectedFieldTypes)
        #expect(stores.map(\.0) == expectedOffsets)
        #expect(stores.map(\.1) == expectedOffsets.map { _ in sema.types.anyType })
    }

    @Test(arguments: [false, true])
    func parcelMethodTagsKeepOrderedNamesAndOriginalArities(hasParcelableWrite: Bool) throws {
        let optionalWrite = hasParcelableWrite ? "abstract fun writeParcelable(v: Parcelable, flags: Int)" : ""
        let androidStub = """
        package android.os

        interface Parcelable {
            interface Creator<T> {
                fun createFromParcel(parcel: Parcel): T
                fun newArray(size: Int): Array<T?>
            }
        }

        abstract class Parcel {
            abstract fun writeString(v: String)
            abstract fun writeInt(v: Int)
            abstract fun writeLong(v: Long)
            abstract fun writeFloat(v: Float)
            abstract fun writeDouble(v: Double)
            \(optionalWrite)
            abstract fun writeValue(v: Any)
            abstract fun readString(): String
            abstract fun readInt(): Int
            abstract fun readLong(): Long
            abstract fun readFloat(): Float
            abstract fun readDouble(): Double
            abstract fun readParcelable(loader: Any?): Parcelable
        }
        """
        let parcelizeStub = """
        package kotlinx.parcelize

        annotation class Parcelize
        """
        let source = """
        package com.example

        import android.os.Parcelable
        import kotlinx.parcelize.Parcelize

        @Parcelize
        class ParcelFields(val text: String, val number: Int, val wide: Long, val single: Float,
                           val double: Double, val nested: Parcelable) : Parcelable
        """
        let ctx = try kirContext(from: [androidStub, parcelizeStub, source], emit: .kirDump, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let owner = try #require(ctx.symbol("com.example.ParcelFields"))
        let info = try #require(sema.parcelizeClasses[owner])
        let writeSymbol = try #require(info.writeToParcelMethod)
        let readSymbol = try #require(info.createFromParcelMethod)
        let write = try #require(module.arena.function(for: writeSymbol))
        let read = try #require(module.arena.function(for: readSymbol))

        func parcelCalls(_ function: KIRFunction, prefix: String) -> [(String, Int)] {
            function.body.compactMap { instruction in
                switch instruction {
                case let .virtualCall(_, callee, _, arguments, _, _, _, _):
                    let name = ctx.interner.resolve(callee)
                    return name.hasPrefix(prefix) ? (name, arguments.count) : nil
                case let .call(_, callee, arguments, _, _, _, _, _):
                    let name = ctx.interner.resolve(callee)
                    return name.hasPrefix(prefix) ? (name, arguments.count - 1) : nil
                default: return nil
                }
            }
        }
        let writes = parcelCalls(write, prefix: "write")
        #expect(writes.map { $0.0 } == ["writeString", "writeInt", "writeLong", "writeFloat", "writeDouble",
                                        hasParcelableWrite ? "writeParcelable" : "writeValue"])
        #expect(writes.map { $0.1 } == [1, 1, 1, 1, 1, hasParcelableWrite ? 2 : 1])
        let reads = parcelCalls(read, prefix: "read")
        #expect(reads.map { $0.0 } == ["readString", "readInt", "readLong", "readFloat", "readDouble", "readParcelable"])
        #expect(reads.map { $0.1 } == [0, 0, 0, 0, 0, 1])
    }

    @Test
    func serializationSynthesizesKSerializerMembersAndRespectsSerialNameAndTransient() throws {
        let userSource = """
        package com.example

        import kotlinx.serialization.SerialName
        import kotlinx.serialization.Serializable
        import kotlinx.serialization.Transient

        @Serializable
        class Account(
            @SerialName("user_id")
            val id: Int,
            val label: String,
            val booleanValue: Boolean,
            val byteValue: Byte,
            val charValue: Char,
            val shortValue: Short,
            val longValue: Long,
            val floatValue: Float,
            val doubleValue: Double,
            @Transient
            val secret: String = "hidden"
        )

        fun inspectSerializer(): Int {
            val s = Account.serializer()
            return s.descriptor.elementsCount
        }
        """

        let ctx = try kirContext(from: [userSource], emit: .kirDump, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map(\.message))")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let accountSym = try #require(ctx.symbol("com.example.Account"))
        let info = try #require(sema.serializationClasses[accountSym])
        #expect(info.serializableProperties.map(\.serialName) == [
            "user_id", "label", "booleanValue", "byteValue", "charValue",
            "shortValue", "longValue", "floatValue", "doubleValue",
        ])
        #expect(info.descriptorGetter != nil)
        #expect(info.serializeMethod != nil)
        #expect(info.deserializeMethod != nil)

        let module = try #require(ctx.kir)
        let generatedSerializer = try #require(info.generatedSerializerClass)
        let nominal = try #require(module.arena.declarations.compactMap { decl -> KIRNominalType? in
            guard case let .nominalType(type) = decl, type.symbol == generatedSerializer else { return nil }
            return type
        }.first)
        let expectedMembers = [
            try #require(info.descriptorGetter),
            try #require(info.serializeMethod),
            try #require(info.deserializeMethod),
        ]
        let registeredMembers = nominal.memberDecls.compactMap { id -> SymbolID? in
            guard case let .function(function)? = module.arena.decl(id) else { return nil }
            return function.symbol
        }
        #expect(registeredMembers.filter { expectedMembers.contains($0) } == expectedMembers)
        for member in expectedMembers {
            let definitions = module.arena.declarations.filter { decl in
                if case let .function(function) = decl { return function.symbol == member }
                return false
            }
            #expect(definitions.count == 1)
        }
        let serializeSym = try #require(info.serializeMethod)
        let serializeFunc = try #require(module.arena.function(for: serializeSym))
        let checkedDescriptorSymbol = try #require(info.descriptorGetter)
        let checkedDescriptor = try #require(module.arena.function(for: checkedDescriptorSymbol))
        let checkedDeserializeSymbol = try #require(info.deserializeMethod)
        let checkedDeserialize = try #require(module.arena.function(for: checkedDeserializeSymbol))
        let descriptorCalls = checkedDescriptor.body.compactMap { instruction -> (args: [KIRExprID], result: KIRExprID)? in
            guard case let .call(symbol, callee, args, result, canThrow, _, _, _) = instruction,
                  interner.resolve(callee) == "<init>",
                  let result
            else { return nil }
            #expect(symbol != nil)
            #expect(!canThrow)
            if let receiver = args.first {
                #expect(result != receiver)
                #expect(module.arena.exprType(result) == module.arena.exprType(receiver))
            }
            return (args, result)
        }
        #expect(descriptorCalls.map { $0.args.count } ==
            [2] + Array(repeating: 3, count: info.serializableProperties.count) + [6])
        let finalDescriptorReceiver = try #require(descriptorCalls.last?.args.first)
        #expect(checkedDescriptor.body.last == .returnValue(finalDescriptorReceiver))

        let checkedDescriptorType = sema.symbols.functionSignature(for: checkedDescriptorSymbol)?.returnType ?? sema.types.anyType
        for function in [serializeFunc, checkedDeserialize] {
            let getterCalls = function.body.compactMap { instruction -> KIRExprID? in
                guard case let .call(symbol, callee, args, result, canThrow, _, _, _) = instruction,
                      symbol == checkedDescriptorSymbol
                else { return nil }
                #expect(interner.resolve(callee) == "<get-descriptor>")
                #expect(args.count == 1)
                #expect(!canThrow)
                return result
            }
            #expect(getterCalls.count == 1)
            for result in getterCalls {
                #expect(module.arena.exprType(result) == checkedDescriptorType)
            }
        }

        let callsBeginStructure = serializeFunc.body.contains {
            if case let .virtualCall(_, callee, _, _, _, _, _, _) = $0 {
                return interner.resolve(callee) == "beginStructure"
            }
            return false
        }
        #expect(callsBeginStructure)

        let descriptorSymbol = try #require(info.descriptorGetter)
        let deserializeSymbol = try #require(info.deserializeMethod)
        let descriptor = try #require(module.arena.function(for: descriptorSymbol))
        let deserialize = try #require(module.arena.function(for: deserializeSymbol))
        let names = ["Int", "String", "Boolean", "Byte", "Char", "Short", "Long", "Float", "Double"]
        let kinds = try names.map {
            try #require(ctx.symbol("kotlinx.serialization.descriptors.PrimitiveKind.\($0.uppercased())"))
        }

        let kindLoads = descriptor.body.compactMap { instruction -> SymbolID? in
            if case let .loadGlobal(_, symbol) = instruction, kinds.contains(symbol) {
                return symbol
            }
            return nil
        }
        #expect(kindLoads == kinds)

        func elementNames(_ function: KIRFunction, prefix: String) -> [String] {
            function.body.compactMap { instruction in
                let name: String
                switch instruction {
                case let .virtualCall(_, callee, _, _, _, _, _, _):
                    name = ctx.interner.resolve(callee)
                case let .call(_, callee, _, _, _, _, _, _):
                    name = ctx.interner.resolve(callee)
                default:
                    return nil
                }
                return name.hasPrefix(prefix) && name.hasSuffix("Element") ? name : nil
            }
        }
        #expect(elementNames(serializeFunc, prefix: "encode") == names.map { "encode\($0)Element" })
        #expect(elementNames(deserialize, prefix: "decode") == names.map { "decode\($0)Element" })
    }
}
#endif
