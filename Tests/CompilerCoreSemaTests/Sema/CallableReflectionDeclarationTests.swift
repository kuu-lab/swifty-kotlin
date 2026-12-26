@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KParameterNameSourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI], [false, true])
    func nameUsesLinkedNullablePropertyGetter(target: TargetTriple, bundledSource: Bool) throws {
        let path = "kparameter-name-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.reflect.KParameter

        fun readName(value: KParameter): String? = value.name
        fun readSafeName(value: KParameter?): String? = value?.name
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
                moduleName: "KParameterNameSourceOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let id = try #require(sema.symbols.lookup(fqName: ["kotlin", "reflect", "KParameter", "name"].map(context.interner.intern)))
        let property = try #require(sema.symbols.symbol(id))
        let link = "__kk_kparameter_get_name"
        if bundledSource {
            let file = try #require(sema.symbols.sourceFileID(for: id))
            #expect(manager.origin(of: file) == .bundledStdlib)
        } else {
            #expect(property.flags.contains(.synthetic))
        }
        #expect(sema.symbols.propertyType(for: id) == sema.types.makeNullable(sema.types.stringType))
        #expect(sema.symbols.externalLinkName(for: id) == link)
        let record = MetadataEncoder().buildRecord(
            for: property, symbols: sema.symbols, types: sema.types, moduleName: "Stdlib", interner: context.interner
        )
        let imported = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(record.typeSignature == "Q<Lkotlin_String;>")
        #expect(imported.typeSignature == record.typeSignature)
        #expect(imported.externalLinkName == link)

        let kir = try #require(context.kir)
        for functionName in ["readName", "readSafeName"] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(functionName) else { return nil }
                return function
            }.first)
            let calls = function.body.filter { instruction in
                guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return symbol == id && callee == context.interner.intern(link) && arguments.count == 1 && !canThrow
            }
            #expect(calls.count == 1)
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
