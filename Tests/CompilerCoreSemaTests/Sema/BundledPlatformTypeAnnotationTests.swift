@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledPlatformTypeAnnotationTests {
    private let marker = """
        package kotlin.internal
        @Target(AnnotationTarget.TYPE)
        @Retention(AnnotationRetention.BINARY)
        internal annotation class KsPlatformType
        """

    private func context(
        bundled: String,
        user: String = "fun anchor() {}",
        trustedMarker: Bool = true
    ) throws -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["client.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "client.kt", contents: Data(user.utf8))
        if trustedMarker {
            let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
                $0.path == "__bundled_kotlin/internal/Annotations.kt"
            })
            _ = ctx.sourceManager.addFile(
                path: source.path, contents: source.contents, origin: .bundledStdlib
            )
        } else {
            // A user-declared canonical-spelling marker may never confer trust.
            _ = ctx.sourceManager.addFile(path: "marker.kt", contents: Data(marker.utf8))
        }
        _ = ctx.sourceManager.addFile(
            path: "flexible.kt", contents: Data(bundled.utf8), origin: .bundledStdlib
        )
        return ctx
    }

    private func signature(
        _ name: String, in ctx: CompilationContext
    ) throws -> FunctionSignature {
        let sema = try #require(ctx.sema)
        let id = try #require(ctx.symbol(name))
        return try #require(sema.symbols.functionSignature(for: id))
    }

    private func checkCallableTypes(in ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let ctor = try signature("flexible.Flexible.<init>", in: ctx)
        let read = try signature("flexible.Flexible.read", in: ctx)
        let write = try signature("flexible.Flexible.write", in: ctx)
        let strict = try signature("flexible.Flexible.strict", in: ctx)
        let prop = try #require(ctx.symbol("flexible.Flexible.value"))
        let propertyType = try #require(sema.symbols.propertyType(for: prop))
        #expect(ctor.parameterTypes.map { sema.types.nullability(of: $0) } == [.platformType])
        #expect(sema.types.nullability(of: read.returnType) == .platformType)
        #expect(write.parameterTypes.map { sema.types.nullability(of: $0) } == [.platformType])
        #expect(sema.types.nullability(of: propertyType) == .platformType)
        #expect(sema.types.nullability(of: strict.returnType) == .nonNull)
        guard case let .typeParam(parameter) = sema.types.kind(of: read.returnType) else {
            Issue.record("Flexible return lost its nominal type parameter")
            return
        }
        let owner = try #require(ctx.symbol("flexible.Flexible"))
        #expect(sema.types.nominalTypeParameterSymbols(for: owner) == [parameter.symbol])
        for (name, outer, inner) in [
            ("outer", Nullability.platformType, Nullability.nonNull),
            ("inner", .nullable, .platformType),
            ("both", .platformType, .platformType),
        ] {
            let result = try signature("flexible.Flexible." + name, in: ctx).returnType
            guard case let .classType(nominal) = sema.types.kind(of: result) else {
                Issue.record("Expected a parameterized return for \(name)")
                continue
            }
            #expect(nominal.nullability == outer)
            let argument = sema.types.make(.typeParam(TypeParamType(symbol: parameter.symbol, nullability: inner)))
            #expect(nominal.args == [.in(argument)])
        }
    }

    @Test
    func sourceAndCurrentCompactMetadataPreserveFlexibleTypeParameter() throws {
        let ctx = try context(bundled: """
            package flexible
            import kotlin.internal.KsPlatformType as FlexibleT
            interface Sink<T>
            abstract class Flexible<T>(initial: @FlexibleT T) {
                abstract fun outer(): @FlexibleT Sink<in T>
                abstract fun inner(): Sink<in @FlexibleT T>?
                abstract fun both(): @FlexibleT Sink<in @FlexibleT T>
                abstract fun read(): @FlexibleT T
                abstract fun write(value: @FlexibleT T): Unit
                abstract var value: @FlexibleT T
                abstract fun strict(): T
            }
            """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkCallableTypes(in: ctx)
        let sema = try #require(ctx.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "FlexibleProducer",
            interner: ctx.interner, functionLinkNames: [:],
            includeNonPublic: false, includeSynthetic: false
        )
        let metadata = encoder.serializeCompactIndexed(records)
        let decoded = MetadataDecoder().decode(metadata)
        for name in ["<init>", "read", "write", "value", "inner", "both"] {
            let record = try #require(decoded.first { $0.fqName == "flexible.Flexible." + name })
            #expect(record.typeSignature?.contains("P<T") == true)
        }
        let library = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        defer { try? FileManager.default.removeItem(at: library) }
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"FlexibleProducer","metadata":"metadata.bin"}"#
            .write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: library.appendingPathComponent("metadata.bin"))
        try withTemporaryFile(contents: """
            import flexible.Flexible
            fun keep(value: Flexible<String>): Flexible<String> = value
            """) { path in
                let imported = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
                try runSema(imported)
                try #require(!imported.diagnostics.hasError, "\(imported.diagnostics.diagnostics)")
                try checkCallableTypes(in: imported)
            }
    }

    @Test
    func markerIsNotAvailableToClientOrBodyTypeUses() throws {
        let ctx = try context(bundled: """
            package flexible
            import kotlin.internal.KsPlatformType
            fun <T> body(x: T) {
                val local: @KsPlatformType T = x
            }
            """, user: """
            package client
            import kotlin.internal.KsPlatformType
            interface Sink<T>
            fun <T> unauthorized(x: @KsPlatformType T): T = x
            fun <T> projected(x: Sink<T>): @KsPlatformType Sink<in @KsPlatformType T> = x
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0007" }.count == 4)
        let sema = try #require(ctx.sema)
        let sig = try signature("client.unauthorized", in: ctx)
        #expect(sig.parameterTypes.map { sema.types.nullability(of: $0) } == [.nonNull])
        let projected = try signature("client.projected", in: ctx)
        guard case let .classType(nominal) = sema.types.kind(of: projected.returnType),
              case let .in(argument) = nominal.args.first else {
            Issue.record("Expected a projected return type")
            return
        }
        #expect(nominal.nullability == .nonNull)
        #expect(sema.types.nullability(of: argument) == .nonNull)
    }

    @Test
    func bundledLocalFunctionAndClassSignaturesCannotUseMarker() throws {
        let ctx = try context(bundled: """
            package flexible
            import kotlin.internal.KsPlatformType
            fun <T> body(x: T) {
                fun local(y: @KsPlatformType T): @KsPlatformType T = y
                class Local<U>(x: @KsPlatformType U) {
                    val value: @KsPlatformType U = x
                    fun read(): @KsPlatformType U = value
                }
                val objectValue = object {
                    fun readObject(): @KsPlatformType T = x
                }
                local(Local(objectValue.readObject()).read())
            }
            """)
        try runSema(ctx)
        let rejected = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0007" }
        #expect(rejected.count == 6, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        var checked: Set<String> = []
        for symbol in sema.symbols.allSymbols() {
            guard let range = symbol.declSite,
                  ctx.sourceManager.path(of: range.start.file) == "flexible.kt" else { continue }
            let name = interner.resolve(symbol.name)
            if ["local", "read", "readObject", "<init>"].contains(name),
               let sig = sema.symbols.functionSignature(for: symbol.id) {
                checked.insert(name)
                #expect(sema.types.nullability(of: sig.returnType) == .nonNull)
                #expect(sig.parameterTypes.allSatisfy { sema.types.nullability(of: $0) == .nonNull })
            } else if name == "value", symbol.kind == .property,
                      let type = sema.symbols.propertyType(for: symbol.id) {
                checked.insert(name)
                #expect(sema.types.nullability(of: type) == .nonNull)
            }
        }
        #expect(checked == ["local", "read", "readObject", "<init>", "value"])
    }

    @Test
    func primitiveUnparameterizedAndNullableUsesRemainStrict() throws {
        let ctx = try context(bundled: """
            package flexible
            import kotlin.internal.KsPlatformType
            class Plain
            abstract class Bad<T> {
                abstract fun nominal(): @KsPlatformType Int
                abstract fun plain(): @KsPlatformType Plain
                abstract fun nullableClass(): @KsPlatformType Bad<T>?
                abstract fun nullable(): @KsPlatformType T?
                abstract fun nullableString(): @KsPlatformType String?
                abstract fun nullableAny(): @KsPlatformType Any?
            }
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-PLATFORM-TYPE-ANNOTATION" }.count == 6)
        let sema = try #require(ctx.sema)
        let plain = try signature("flexible.Bad.plain", in: ctx)
        let nullableClass = try signature("flexible.Bad.nullableClass", in: ctx)
        #expect(sema.types.nullability(of: plain.returnType) == .nonNull)
        #expect(sema.types.nullability(of: nullableClass.returnType) == .nullable)
        let nominal = try signature("flexible.Bad.nominal", in: ctx)
        #expect(sema.types.nullability(of: nominal.returnType) == .nonNull)
        for name in ["nullable", "nullableString", "nullableAny"] {
            let nullable = try signature("flexible.Bad." + name, in: ctx)
            #expect(sema.types.nullability(of: nullable.returnType) == .nullable)
        }
    }

    @Test
    func existingBareJavaAndKotlinAtomicReferenceSignaturesStayDistinct() throws {
        let ctx = makeCompilationContext(inputs: ["client.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "client.kt", contents: Data("fun anchor() {}".utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for (owner, expected) in [
            ("java.util.concurrent.atomic.AtomicReference", Nullability.platformType),
            ("kotlin.concurrent.AtomicReference", Nullability.nonNull),
        ] {
            let ctor = try signature(owner + ".<init>", in: ctx)
            let read = try signature(owner + ".load", in: ctx)
            #expect(ctor.parameterTypes.map { sema.types.nullability(of: $0) } == [expected])
            #expect(sema.types.nullability(of: read.returnType) == expected)
        }
    }

    @Test
    func shortNameLookalikeIsOrdinaryAnnotation() throws {
        let ctx = try context(bundled: """
            package flexible
            @Target(AnnotationTarget.TYPE)
            annotation class KsPlatformType
            abstract class Bad<T> {
                abstract fun read(): @KsPlatformType T
            }
            """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let sig = try signature("flexible.Bad.read", in: ctx)
        #expect(sema.types.nullability(of: sig.returnType) == .nonNull)
    }

    @Test
    func untrustedCanonicalMarkerDoesNotAuthorizeFlexibleType() throws {
        let ctx = try context(bundled: """
            package flexible
            import kotlin.internal.KsPlatformType
            abstract class Bad<T> {
                abstract fun read(): @KsPlatformType T
            }
            """, trustedMarker: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0007" })
        let sema = try #require(ctx.sema)
        let sig = try signature("flexible.Bad.read", in: ctx)
        #expect(sema.types.nullability(of: sig.returnType) == .nonNull)
    }
}
