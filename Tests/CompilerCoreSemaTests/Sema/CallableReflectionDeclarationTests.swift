@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KParameterMetadataSourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI], [false, true])
    func metadataUsesLinkedPropertyGetters(target: TargetTriple, bundledSource: Bool) throws {
        let path = "kparameter-metadata-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.reflect.KParameter
        import kotlin.reflect.KType

        fun readName(value: KParameter): String? = value.name
        fun readSafeName(value: KParameter?): String? = value?.name
        fun readIndex(value: KParameter): Int = value.index
        fun readSafeIndex(value: KParameter?): Int? = value?.index
        fun readType(value: KParameter): KType = value.type
        fun readSafeType(value: KParameter?): KType? = value?.type
        fun readOptional(value: KParameter): Boolean = value.isOptional
        fun readSafeOptional(value: KParameter?): Boolean? = value?.isOptional
        fun readVararg(value: KParameter): Boolean = value.isVararg
        fun readSafeVararg(value: KParameter?): Boolean? = value?.isVararg
        fun readKind(value: KParameter): KParameter.Kind = value.kind
        fun readSafeKind(value: KParameter?): KParameter.Kind? = value?.kind
        fun provideParameter(value: KParameter): KParameter = value
        fun readIndexFromCall(value: KParameter): Int = provideParameter(value).index
        """.utf8))
        if bundledSource {
            let inputs = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm)
            for file in ["KParameter.kt", "KAnnotatedElement.kt"] {
                let input = try #require(inputs.first { $0.path == "__bundled_kotlin/reflect/\(file)" })
                _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
        }
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KParameterMetadataSourceOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let kType = try #require(context.symbol("kotlin.reflect.KType"))
        let kind = try #require(context.symbol("kotlin.reflect.KParameter.Kind"))
        let kTypeType = sema.types.make(.classType(ClassType(classSymbol: kType, args: [], nullability: .nonNull)))
        let kindType = sema.types.make(.classType(ClassType(classSymbol: kind, args: [], nullability: .nonNull)))
        let cases: [(name: String, suffix: String, link: String, type: TypeID)] = [
            ("name", "Name", "__kk_kparameter_get_name", sema.types.makeNullable(sema.types.stringType)),
            ("index", "Index", "__kk_kparameter_get_index", sema.types.intType),
            ("type", "Type", "__kk_kparameter_get_type", kTypeType),
            ("isOptional", "Optional", "__kk_kparameter_is_optional", sema.types.booleanType),
            ("isVararg", "Vararg", "__kk_kparameter_is_vararg", sema.types.booleanType),
            ("kind", "Kind", "__kk_kparameter_get_kind", kindType),
        ]
        let kir = try #require(context.kir)
        for testCase in cases {
            let id = try #require(sema.symbols.lookup(fqName: ["kotlin", "reflect", "KParameter", testCase.name].map(context.interner.intern)))
            let property = try #require(sema.symbols.symbol(id))
            if bundledSource {
                let file = try #require(sema.symbols.sourceFileID(for: id))
                #expect(manager.origin(of: file) == .bundledStdlib)
            } else {
                #expect(property.flags.contains(.synthetic))
            }
            #expect(sema.symbols.propertyType(for: id) == testCase.type)
            #expect(sema.symbols.externalLinkName(for: id) == testCase.link)
            let encoder = MetadataEncoder()
            let record = encoder.buildRecord(
                for: property, symbols: sema.symbols, types: sema.types, moduleName: "Stdlib", interner: context.interner
            )
            let imported = try #require(MetadataDecoder().decode(encoder.serializeCompactIndexed([record])).first)
            if testCase.name == "name" {
                #expect(record.typeSignature == "Q<Lkotlin_String;>")
                let textRecord = try #require(MetadataDecoder().decode(encoder.serialize([record])).first)
                #expect(textRecord.typeSignature == record.typeSignature)
                #expect(textRecord.externalLinkName == testCase.link)
            }
            #expect(imported.typeSignature == record.typeSignature)
            #expect(imported.externalLinkName == testCase.link)

            var functionNames = ["read" + testCase.suffix, "readSafe" + testCase.suffix]
            if testCase.name == "index" {
                functionNames.append("readIndexFromCall")
            }
            for functionName in functionNames {
                let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                    guard case let .function(function) = declaration,
                          function.name == context.interner.intern(functionName) else { return nil }
                    return function
                }.first)
                let calls = function.body.filter { instruction in
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                    return symbol == id && callee == context.interner.intern(testCase.link) && arguments.count == 1 && !canThrow
                }
                #expect(calls.count == 1, "One declaration-backed getter in \(functionName)")
                if functionName == "readIndexFromCall" {
                    let provider = try #require(context.symbol("provideParameter"))
                    #expect(function.body.filter {
                        if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == provider }
                        return false
                    }.count == 1)
                }
            }
        }
    }
}

@Suite
struct KMutablePropertySetterOwnershipTests {
    @Test(arguments: ["indexed", "imported", "partial", "bootstrap"])
    func inheritedPropertyDoesNotTriggerSyntheticSetter(shape: String) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let phase = DataFlowSemaPhase()
        let base = ["kotlin", "reflect", "KMutableProperty"].map(interner.intern)
        let setter = base + [interner.intern("Setter")]
        let functionPath = ["kotlin", "Function", "Function1"].map(interner.intern)
        func define(_ path: [InternedString], flags: SymbolFlags = []) -> SymbolID {
            symbols.define(kind: .interface, name: path[path.count - 1],
                fqName: path, declSite: nil, visibility: .public, flags: flags)
        }
        let function = define(functionPath)
        var importedSetter: SymbolID?
        var inheritedFunction: SymbolID?
        if shape == "imported" {
            let owner = define(base, flags: [.importedLibrary])
            let nested = define(setter, flags: [.importedLibrary])
            symbols.setParentSymbol(owner, for: nested)
            importedSetter = nested
            let inherited = define(["kotlin", "reflect", "KFunction"].map(interner.intern),
                                   flags: [.importedLibrary])
            inheritedFunction = inherited
            symbols.setDirectSupertypes([inherited], for: nested)
            types.setNominalDirectSupertypes([inherited], for: nested)
        }
        let nominals: Set<[InternedString]> = shape == "indexed" ? [base, setter] : shape == "partial" ? [base] : []
        let index = BundledDeclarationIndex(nominalFQNames: nominals)
        #expect(!index.contains(ownerFQName: setter, name: interner.intern("property"), arity: 0))

        phase.registerSyntheticPropertyInterfaceStubs(
            symbols: symbols, types: types, interner: interner, bundledIndex: index
        )
        if shape == "indexed" {
            #expect(symbols.lookup(fqName: setter) == nil)
            #expect(symbols.lookup(fqName: base + [interner.intern("setter")]) == nil)
        } else if shape == "imported" {
            let nested = try #require(importedSetter)
            let inherited = try #require(inheritedFunction)
            #expect(symbols.lookup(fqName: setter) == nested)
            #expect(symbols.directSupertypes(for: nested) == [inherited])
            #expect(types.directNominalSupertypes(for: nested) == [inherited])
            #expect(symbols.lookup(fqName: base + [interner.intern("setter")]) == nil)
        } else {
            let nested = try #require(symbols.lookup(fqName: setter))
            #expect(symbols.directSupertypes(for: nested).contains(function))
            #expect(symbols.lookup(fqName: base + [interner.intern("setter")]) != nil)
        }
    }
}

@Suite
struct KProperty2SourceOwnershipTests {
    @Test func twoReceiverInterfacesUseOrdinaryDeclarations() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KProperty2
        import kotlin.reflect.KMutableProperty2

        fun read(p: KProperty2<String, Int, Boolean>): Boolean = p.get("x", 1)
        fun invoke(p: KProperty2<String, Int, Boolean>): Boolean = p("x", 1)
        fun write(p: KMutableProperty2<String, Int, Boolean>) { p.set("x", 1, true) }
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/KProperty.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let reflect = ["kotlin", "reflect"].map(ctx.interner.intern)
        for (name, member) in [("KProperty2", "get"), ("KMutableProperty2", "set")] {
            let fqName = reflect + [ctx.interner.intern(name)]
            let nominals = sema.symbols.lookupAll(fqName: fqName)
            #expect(nominals.count == 1)
            let nominal = try #require(nominals.first)
            #expect(sema.symbols.isSourceBackedSymbol(nominal))
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            #expect(sema.types.nominalTypeParameterSymbols(for: nominal).count == 3)
            let function = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(member)]))
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == function })
        }
    }

    @Test func noStdlibDoesNotInventTwoReceiverReflectionTypes() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KProperty2
        import kotlin.reflect.KMutableProperty2
        fun probe(p: KProperty2<String, Int, Boolean>, m: KMutableProperty2<String, Int, Boolean>) {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let reflect = ["kotlin", "reflect"].map(ctx.interner.intern)
        for name in ["KProperty2", "KMutableProperty2"] {
            #expect(sema.symbols.lookupAll(fqName: reflect + [ctx.interner.intern(name)]).isEmpty)
        }
        // Compiler-required callable reference arities continue to exist bare.
        for name in ["KProperty0", "KProperty1", "KMutableProperty0", "KMutableProperty1"] {
            #expect(sema.symbols.lookup(fqName: reflect + [ctx.interner.intern(name)]) != nil)
        }
    }
}

@Suite
struct KCallableBootstrapCallTests {
    @Test
    func bootstrapCallableOwnsVarargMappingAndRejectsInvalidArguments() throws {
        let context = makeContextFromSource("""
        import kotlin.reflect.KFunction

        fun positional(fn: KFunction<Int>): Int = fn.call(42, "argument")
        fun nullable(fn: KFunction<Int>?): Int? = fn?.call(42)
        fun spread(fn: KFunction<Int>, values: Array<Any?>): Int = fn.call(*values)
        fun empty(fn: KFunction<Int>): Int = fn.call()
        fun badLabel(fn: KFunction<Int>) = fn.call(wrong = 42)
        fun badSpread(fn: KFunction<Int>) = fn.call(*42)
        """, includeStdlib: false)
        try runSema(context)
        let lines = Set(context.errorDiagnostics.compactMap { diagnostic -> Int? in
            guard let location = diagnostic.primaryRange?.start,
                  context.sourceManager.origin(of: location.file) == .user
            else { return nil }
            return context.sourceManager.lineColumn(of: location).line
        })
        #expect(lines == [7, 8])

        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let fqName = ["kotlin", "reflect", "KCallable", "call"].map(context.interner.intern)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == context.interner.intern("call")
            default:
                return false
            }
        }
        #expect(calls.count == 6)
        let bindings = calls.compactMap { sema.bindings.callBinding(for: $0) }
        #expect(bindings.count == 4)
        #expect(bindings.map(\.parameterMapping.count).sorted() == [0, 1, 1, 2])
        for binding in bindings {
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == fqName)
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.valueParameterIsVararg == [true])
            #expect(binding.parameterMapping.values.allSatisfy { $0 == 0 })
        }
    }


    @Test
    func nativeCallableDispatchPacksVarargAndPreservesThrowingABI() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        fun positional(fn: KFunction<Int>): Int = fn.call(42, "argument")
        fun nullable(fn: KFunction<Int>?): Int? = fn?.call(42)
        fun spread(fn: KCallable<Int>, values: Array<Any?>): Int = fn.call(*values)
        fun empty(fn: KCallable<Int>): Int = fn.call()
        """)
        let sema = try #require(context.sema)
        let fqName = ["kotlin", "reflect", "KCallable", "call"].map(context.interner.intern)
        let declaration = try #require(sema.symbols.lookup(fqName: fqName))
        let kir = try #require(context.kir)
        for name in ["positional", "nullable", "spread", "empty"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: context.interner)
            let invocations = body.compactMap { instruction -> KIRDispatchKind? in
                guard case let .virtualCall(symbol, _, _, arguments, _, true, _, dispatch) = instruction,
                      symbol == declaration else { return nil }
                #expect(arguments.count == 1, "One packed vararg operand: \(name)")
                return dispatch
            }
            let dispatch = try #require(invocations.first, "Missing throwing callable invocation: \(name)")
            #expect(invocations.count == 1)
            if case let .itableDynamic(_, slot) = dispatch {
                #expect(slot == 0)
            } else {
                Issue.record("Expected KCallable interface dispatch: \(name)")
            }
        }
    }

    @Test
    func userImplementationOverridesTheBootstrapDeclaration() throws {
        let context = try kirContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KType
        class UserCallable(override val returnType: KType) : KCallable<Int> {
            override val name: String get() = "user"
            override fun call(vararg args: Any?): Int = 42
        }
        fun dispatch(value: KCallable<Int>): Int = value.call("argument")
        """)
        let sema = try #require(context.sema)
        let target = try #require(context.symbol("UserCallable.call"))
        let owner = try #require(context.symbol("kotlin.reflect.KCallable"))
        let declaration = try #require(context.symbol("kotlin.reflect.KCallable.call"))
        let nominal = try #require(context.symbol("UserCallable"))
        let layout = try #require(sema.symbols.nominalLayout(for: nominal))
        #expect(layout.itableSlots[owner] != nil)
        #expect(target != declaration)
        let kir = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "dispatch", in: kir, interner: context.interner)
        #expect(body.contains {
            if case let .virtualCall(symbol, _, _, _, _, true, _, _) = $0 { return symbol == declaration }
            return false
        })
    }
}
