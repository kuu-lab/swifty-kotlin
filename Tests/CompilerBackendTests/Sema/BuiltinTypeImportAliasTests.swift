@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BuiltinTypeImportAliasTests {
    private static let sources: [(String, String)] = [
        ("Types.kt", """
            package aliasdemo
            import kotlin.String as TextResult
            import kotlin.Int as Count
            import kotlin.Boolean as Truth
            import kotlin.Char as Rune
            import shadow.String as UserText
            import shadow.Int as UserCount
            fun aliased(value: TextResult): TextResult = value
            fun qualified(value: kotlin.String): kotlin.String = value
            fun nullable(value: TextResult?): TextResult? = value
            fun intAlias(value: Count): Count = value
            fun boolAlias(value: Truth): Truth = value
            fun charAlias(value: Rune): Rune = value
            fun userText(value: UserText): UserText = value
            fun userCount(value: UserCount): UserCount = value
            fun localAlias(value: kotlin.String): kotlin.String {
                val aliasLocal: TextResult = value
                val nullableLocal: TextResult? = aliasLocal
                return nullableLocal!!
            }
            fun <TextResult> rigid(value: TextResult): TextResult = value
            interface Holder<T>
            class AliasedHolder : Holder<TextResult>
            class QualifiedHolder : Holder<kotlin.String>
            """),
        ("Direct.kt", """
            package aliasdemo
            fun direct(value: String): String = value
            fun intDirect(value: Int): Int = value
            fun boolDirect(value: Boolean): Boolean = value
            fun charDirect(value: Char): Char = value
            class DefaultHolder : Holder<String>
            """),
        ("Cross.kt", """
            package cross
            import kotlin.String as Int
            import kotlin.Int as String
            fun text(value: Int): Int = value
            fun count(value: String): String = value
            fun localCross(value: kotlin.String): kotlin.String {
                val crossLocal: Int = value
                return crossLocal
            }
            """),
        ("Shadow.kt", """
            package shadow
            class String
            class Int
            """),
        ("UserAlias.kt", """
            package useralias
            import shadow.String as Int
            fun userNamedInt(value: Int): Int = value
            """),
    ]

    private func addSources(to ctx: CompilationContext) {
        for (name, source) in Self.sources {
            _ = ctx.sourceManager.addFile(path: "/virtual/\(name)", contents: Data(source.utf8))
        }
    }

    private func expectedRows(_ ctx: CompilationContext, sema: SemaModule) throws -> [(String, TypeID)] {
        let userString = try #require(ctx.symbol("shadow.String"))
        let userInt = try #require(ctx.symbol("shadow.Int"))
        let userStringType = sema.types.make(.classType(ClassType(classSymbol: userString)))
        let userIntType = sema.types.make(.classType(ClassType(classSymbol: userInt)))
        return [
            ("aliasdemo.aliased", sema.types.stringType),
            ("aliasdemo.direct", sema.types.stringType),
            ("aliasdemo.qualified", sema.types.stringType),
            ("aliasdemo.nullable", sema.types.makeNullable(sema.types.stringType)),
            ("aliasdemo.intAlias", sema.types.intType),
            ("aliasdemo.intDirect", sema.types.intType),
            ("aliasdemo.boolAlias", sema.types.booleanType),
            ("aliasdemo.boolDirect", sema.types.booleanType),
            ("aliasdemo.charAlias", sema.types.charType),
            ("aliasdemo.charDirect", sema.types.charType),
            ("aliasdemo.userText", userStringType),
            ("aliasdemo.userCount", userIntType),
            ("aliasdemo.localAlias", sema.types.stringType),
            ("cross.text", sema.types.stringType),
            ("cross.count", sema.types.intType),
            ("cross.localCross", sema.types.stringType),
            ("useralias.userNamedInt", userStringType),
        ]
    }

    private func verifyHeaders(_ ctx: CompilationContext, includeKIR: Bool) throws {
        let sema = try #require(ctx.sema)
        for (name, expected) in try expectedRows(ctx, sema: sema) {
            let symbol = try #require(ctx.symbol(name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.parameterTypes == [expected], "\(name) actual \(signature.parameterTypes.map(sema.types.kind(of:))), expected \(sema.types.kind(of: expected))")
            #expect(signature.returnType == expected, "\(name) actual \(sema.types.kind(of: signature.returnType)), expected \(sema.types.kind(of: expected))")
            if includeKIR {
                let module = try #require(ctx.kir)
                let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == symbol })
                #expect(function.params.map(\.type) == [expected], "\(name)")
                #expect(function.returnType == expected, "\(name)")
            }
        }
        let rigid = try #require(ctx.symbol("aliasdemo.rigid"))
        let rigidSig = try #require(sema.symbols.functionSignature(for: rigid))
        let rigidBinder = try #require(rigidSig.typeParameterSymbols.first)
        let rigidType = sema.types.make(.typeParam(TypeParamType(symbol: rigidBinder)))
        #expect(rigidSig.returnType == rigidType)
        #expect(rigidSig.parameterTypes == [rigidType])
    }

    @Test
    func sourceHeaderLocalAndKIRUseResolvedBuiltinIdentity() throws {
        let ctx = makeCompilationContext(inputs: Self.sources.map { "/virtual/" + $0.0 }, includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        addSources(to: ctx)
        try runSema(ctx)
        try verifyHeaders(ctx, includeKIR: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = Set<String>()
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, _, _, _, _) = ast.arena.expr(id) else { continue }
            let spelling = ctx.interner.resolve(name)
            guard ["aliasLocal", "nullableLocal", "crossLocal"].contains(spelling) else { continue }
            let symbol = try #require(sema.bindings.identifierSymbol(for: id))
            let actual = try #require(sema.symbols.propertyType(for: symbol))
            let expected = spelling == "nullableLocal" ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType
            #expect(actual == expected, "\(spelling): \(sema.types.kind(of: actual))")
            checked.insert(spelling)
        }
        #expect(checked == ["aliasLocal", "nullableLocal", "crossLocal"])
        let holder = try #require(ctx.symbol("aliasdemo.Holder"))
        for name in ["AliasedHolder", "QualifiedHolder", "DefaultHolder"] {
            let child = try #require(ctx.symbol("aliasdemo." + name))
            let args = sema.types.nominalSupertypeTypeArgs(for: child, supertype: holder)
            #expect(args == [.invariant(sema.types.stringType)], "\(name): \(args)")
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.code))")
        try BuildKIRPhase().run(ctx)
        try verifyHeaders(ctx, includeKIR: true)
    }

    @Test
    func realProjectArtifactKeepsCanonicalAliasedSignatures() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("BuiltinAliases.kklib")
        let producer = makeCompilationContext(inputs: Self.sources.map { "/virtual/" + $0.0 }, moduleName: "BuiltinAliases",
            emit: .library, outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
        addSources(to: producer)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics.map(\.code))")
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
        for (alias, direct) in [("aliased", "direct"), ("intAlias", "intDirect"), ("boolAlias", "boolDirect"), ("charAlias", "charDirect")] {
            let aliasRecord = try #require(records.first { $0.fqName == "aliasdemo." + alias && $0.kind == .function })
            let directRecord = try #require(records.first { $0.fqName == "aliasdemo." + direct && $0.kind == .function })
            #expect(aliasRecord.typeSignature == directRecord.typeSignature, "\(alias), \(String(describing: aliasRecord.typeSignature)), \(String(describing: directRecord.typeSignature))")
        }
        let path = "/virtual/Consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = consumer.sourceManager.addFile(path: path, contents: Data("""
            import aliasdemo.aliased
            import aliasdemo.intAlias
            fun text(): String = aliased("value")
            fun number(): Int = intAlias(2)
            """.utf8))
        try runToKIR(consumer)
        try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics.map(\.code))")
        try verifyHeaders(consumer, includeKIR: false)
        let sema = try #require(consumer.sema)
        for (name, type) in [("aliasdemo.aliased", sema.types.stringType), ("aliasdemo.intAlias", sema.types.intType)] {
            let callee = try #require(consumer.symbol(name))
            let module = try #require(consumer.kir)
            let function = try #require(findAllKIRFunctions(in: module).first { consumer.interner.resolve($0.name) == (name.hasSuffix("aliased") ? "text" : "number") })
            #expect(function.returnType == type)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == callee
            })
        }
    }
}
