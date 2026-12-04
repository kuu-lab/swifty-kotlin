#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct NameManglerTests {

    @Test
    func testMangleProducesKKPrefix() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("foo"),
            fqName: [interner.intern("foo")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: intType),
            for: sym
        )

        let result = try mangler.mangle(
            moduleName: "TestModule",
            symbol: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.hasPrefix("_KK_TestModule__"))
    }

    @Test
    func testMangleWithExplicitSignature() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("bar"),
            fqName: [interner.intern("bar")],
            declSite: nil,
            visibility: .public
        )

        let result = try mangler.mangle(
            moduleName: "M",
            symbol: #require(symbols.symbol(sym)),
            signature: "SIG",
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.hasPrefix("_KK_M__"))
        #expect(result.contains("__F__SIG__"))
    }

    @Test
    func testMangleIsDeterministic() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("f"),
            fqName: [interner.intern("f")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: intType),
            for: sym
        )

        let r1 = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            symbols: symbols, types: types, nameResolver: { interner.resolve($0) }
        )
        let r2 = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            symbols: symbols, types: types, nameResolver: { interner.resolve($0) }
        )
        #expect(r1 == r2)
    }

    @Test
    func testMangleContainsHashSuffix() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("test"),
            fqName: [interner.intern("test")],
            declSite: nil,
            visibility: .public
        )

        let result = try mangler.mangle(
            moduleName: "M",
            symbol: #require(symbols.symbol(sym)),
            signature: "_",
            nameResolver: { interner.resolve($0) }
        )
        let parts = result.split(separator: "_").filter { !$0.isEmpty }
        let lastPart = try String(#require(parts.last))
        #expect(lastPart.count == 8)
        let hasOnlyHexDigits = lastPart.allSatisfy { $0.isHexDigit }
        #expect(hasOnlyHexDigits)
    }

    @Test
    func testMangleKindCodeForFunction() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("fn"),
            fqName: [interner.intern("fn")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__F__"))
    }

    @Test
    func testMangleKindCodeForClass() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .class,
            name: interner.intern("MyClass"),
            fqName: [interner.intern("MyClass")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__C__"))
    }

    @Test
    func testMangleKindCodeForConstructor() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .constructor,
            name: interner.intern("init"),
            fqName: [interner.intern("MyClass"), interner.intern("init")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__K__"))
    }

    @Test
    func testMangleKindCodeForProperty() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .property,
            name: interner.intern("prop"),
            fqName: [interner.intern("prop")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__P__"))
    }

    @Test
    func testMangleKindCodeForObject() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .object,
            name: interner.intern("Obj"),
            fqName: [interner.intern("Obj")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__O__"))
    }

    @Test
    func testMangleKindCodeForInterface() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .interface,
            name: interner.intern("I"),
            fqName: [interner.intern("I")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__I__"))
    }

    @Test
    func testMangleKindCodeForEnumClass() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .enumClass,
            name: interner.intern("E"),
            fqName: [interner.intern("E")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__E__"))
    }

    @Test
    func testMangleKindCodeForTypeAlias() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .typeAlias,
            name: interner.intern("TA"),
            fqName: [interner.intern("TA")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__T__"))
    }

    @Test
    func testMangleGetterDeclKindOverridesKindCode() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .property,
            name: interner.intern("p"),
            fqName: [interner.intern("p")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", declKind: .getter,
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__G__"))
    }

    @Test
    func testMangleSetterDeclKindOverridesKindCode() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()

        let sym = symbols.define(
            kind: .property,
            name: interner.intern("p"),
            fqName: [interner.intern("p")],
            declSite: nil,
            visibility: .public
        )
        let result = try mangler.mangle(
            moduleName: "M", symbol: #require(symbols.symbol(sym)),
            signature: "_", declKind: .setter,
            nameResolver: { interner.resolve($0) }
        )
        #expect(result.contains("__S__"))
    }

    @Test
    func testMangledSignatureForFunctionWithSignature() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("add"),
            fqName: [interner.intern("add")],
            declSite: nil,
            visibility: .public
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType, intType], returnType: intType),
            for: sym
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(sig.contains("I"))
    }

    @Test
    func testEncodeTypeUnboxesValueClassToUnderlyingType() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)

        let meterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nonNull)))
        let encoded = mangler.encodeType(meterType, symbols: symbols, types: types, nameResolver: { interner.resolve($0) })
        #expect(encoded == "VC<I>", "Non-null value class should encode as VC<underlying>")
    }

    @Test
    func testEncodeTypeNullableValueClassNotUnboxed() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)

        let nullableMeterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nullable)))
        let encoded = mangler.encodeType(nullableMeterType, symbols: symbols, types: types, nameResolver: { interner.resolve($0) })
        #expect(encoded.contains("Meter"))
    }

    @Test
    func testMangledSignatureForFunctionWithValueClassParam() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let meterSym = symbols.define(
            kind: .class,
            name: interner.intern("Meter"),
            fqName: [interner.intern("Meter")],
            declSite: nil,
            visibility: .public,
            flags: [.valueType]
        )
        let intType = types.make(.primitive(.int, .nonNull))
        symbols.setValueClassUnderlyingType(intType, for: meterSym)
        let meterType = types.make(.classType(ClassType(classSymbol: meterSym, args: [], nullability: .nonNull)))

        let fnSym = symbols.define(
            kind: .function,
            name: interner.intern("measure"),
            fqName: [interner.intern("measure")],
            declSite: nil,
            visibility: .public
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [meterType], returnType: intType),
            for: fnSym
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(fnSym)),
            symbols: symbols,
            types: types,
            nameResolver: { interner.resolve($0) }
        )
        #expect(sig.contains("VC<I>"), "Mangled signature should contain VC<underlying> for value class param")
    }

    @Test
    func testMangledSignatureForFunctionWithoutSignatureReturnsUnderscore() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let sym = symbols.define(
            kind: .function,
            name: interner.intern("noSig"),
            fqName: [interner.intern("noSig")],
            declSite: nil,
            visibility: .public
        )

        let sig = try mangler.mangledSignature(
            for: #require(symbols.symbol(sym)),
            symbols: symbols,
            types: types
        )
        #expect(sig == "_")
    }

    private func legacyMangle(
        moduleName: String,
        components: [String],
        kindCode: String,
        signature: String
    ) -> String {
        let fqPart = components.map { "\($0.count)\($0)" }.joined(separator: "_")
        let base = "_KK_\(moduleName)__\(fqPart)__\(kindCode)__\(signature)"
        let prime: UInt32 = 16_777_619
        var hash: UInt32 = 2_166_136_261
        for byte in base.utf8 {
            hash ^= UInt32(byte)
            hash &*= prime
        }
        return "\(base)__\(String(format: "%08x", hash))"
    }

    private func definedSymbol(
        _ kind: SymbolKind,
        fqName: [String],
        interner: StringInterner,
        symbols: SymbolTable
    ) throws -> SemanticSymbol {
        let id = symbols.define(
            kind: kind,
            name: interner.intern(fqName.last ?? ""),
            fqName: fqName.map { interner.intern($0) },
            declSite: nil,
            visibility: .public
        )
        return try #require(symbols.symbol(id))
    }

    @Test
    func testLeanManglingByteMatchesLegacyForGetterSetterAndUnicodeNames() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let cases: [(SymbolKind, [String], MangledDeclKind, String, String)] = [
            (.property, ["p"], .getter, "_", "G"),
            (.property, ["p"], .setter, "_", "S"),
            (.function, ["a1_", "e\u{0301}", "_2"], .automatic, "F0<I>", "F"),
        ]
        for (kind, fqName, declKind, signature, kindCode) in cases {
            let symbol = try definedSymbol(kind, fqName: fqName, interner: interner, symbols: symbols)
            let result = mangler.mangle(
                moduleName: "M_1",
                symbol: symbol,
                signature: signature,
                declKind: declKind,
                nameResolver: { interner.resolve($0) }
            )
            #expect(result == legacyMangle(
                moduleName: "M_1",
                components: fqName,
                kindCode: kindCode,
                signature: signature
            ))
        }
    }

    @Test
    func testLeanManglingByteMatchesLegacyForSameNameDifferentSignatures() throws {
        let mangler = NameMangler()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let symbol = try definedSymbol(.function, fqName: ["same"], interner: interner, symbols: symbols)
        let first = mangler.mangle(
            moduleName: "M", symbol: symbol, signature: "F0<I>",
            nameResolver: { interner.resolve($0) }
        )
        let second = mangler.mangle(
            moduleName: "M", symbol: symbol, signature: "F0<J>",
            nameResolver: { interner.resolve($0) }
        )
        #expect(first != second)
        #expect(first == legacyMangle(moduleName: "M", components: ["same"], kindCode: "F", signature: "F0<I>"))
        #expect(second == legacyMangle(moduleName: "M", components: ["same"], kindCode: "F", signature: "F0<J>"))
    }
}
#endif
