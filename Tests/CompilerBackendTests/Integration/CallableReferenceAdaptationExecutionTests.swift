import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CallableReferenceAdaptationExecutionTests {
    @Test func contextCallableReferenceRunsThroughGenericWrapper() throws {
        try compileAndRunKotlin(
            """
            context(c: String) fun ctxLen(): Int = c.length
            fun <T> withCtx(v: String, f: context(String) () -> T): T = with(v) { f() }
            fun <T> adapterIdentity(value: T): T = value
            fun interface TextAction { fun run(value: String): String }
            fun useText(action: TextAction): String = action.run("sam")
            fun main() {
                println(withCtx("hi", ::ctxLen))
                val adapted: (Int) -> Int = ::adapterIdentity
                println(adapted(3))
                println(useText(::adapterIdentity))
            }
            """,
            expectedOutput: "2\n3\nsam\n",
            moduleName: "KUU3355ContextCallableReference"
        )
    }

}

@Suite
struct OrdinaryCallableReferenceSpecificityTests {
    private static let producer = """
        package scope
        interface Left
        interface Right
        class Both: Left, Right
        interface Parent
        interface Child: Parent
        class Narrow: Child
        fun amb(x: Left): String = "left"
        fun amb(x: Right): String = "right"
        fun ambReversed(x: Right): String = "right"
        fun ambReversed(x: Left): String = "left"
        fun select(x: Parent): String = "parent"
        fun select(x: Child): String = "child"
        fun reversed(x: Child): String = "child"
        fun reversed(x: Parent): String = "parent"
        fun singleton(x: Parent): String = "singleton"
        fun <T> generic(x: T): String = "generic"
        fun defaulted(x: Narrow, suffix: String = "default"): String = suffix
        class Host { fun method(x: Narrow): String = "member" }
        """
    private static let valid = """
        package user
        import scope.*
        fun invoke(f: (Narrow) -> String): String = f(Narrow())
        fun good() = invoke(::select)
        fun reversedGood() = invoke(::reversed)
        fun singleGood() = invoke(::singleton)
        fun genericGood() = invoke(::generic)
        fun defaultGood() = invoke(::defaulted)
        fun memberGood(host: Host) = invoke(host::method)
        """
    private static let invalid = """
        package user
        import scope.*
        fun invoke(f: (Both) -> String): String = f(Both())
        fun bad() = invoke(::amb)
        fun reversedBad() = invoke(::ambReversed)
        """

    @Test
    func sourceReferencesUseOrdinarySpecificity() throws {
        let valid = try semaContext(from: [Self.producer, Self.valid], includeStdlib: false)
        try checkValid(valid)
        let invalid = try semaContext(from: [Self.producer, Self.invalid],
            expecting: [.error(atLeast: true)], includeStdlib: false)
        try checkInvalid(invalid)
    }

    @Test
    func importedReferencesUseOrdinarySpecificity() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("Specificity.kklib")
        try withTemporaryFile(contents: Self.producer) { path in
            let options = CompilerOptions(moduleName: "Specificity", inputs: [path],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.valid) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkValid(ctx)
        }
        try withTemporaryFile(contents: Self.invalid) { path in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try checkInvalid(ctx)
        }
    }

    @Test
    func constructorCallbacksPreserveBoundOwnerArguments() throws {
        let producer = """
        package scope
        class Wrapped<E>(val callback: (E) -> Unit) {
            fun send(event: E) = callback(event)
        }
        class Event<out E>(val value: E)
        class Handler<T> {
            fun consume(event: Event<T>) {}
        }
        """
        let consumer = """
        package user
        import scope.*
        class Observer<T> {
            private val implicit = Wrapped(::consume)
            private val explicit = Wrapped(this::consume)
            private val concrete = Wrapped(Handler<String>()::consume)
            private fun consume(event: Event<T>) {}
            fun submit(value: T) {
                implicit.send(Event(value))
                explicit.send(Event(value))
                concrete.send(Event("fixed"))
            }
        }
        """

        func check(library: String?) throws {
            func analyze(_ source: String) throws -> CompilationContext {
                try withTemporaryFiles(contents: library == nil ? [producer, source] : [source]) { paths in
                    let ctx = CompilerTestSupport.makeCompilationContext(
                        inputs: paths, searchPaths: library.map { [$0] } ?? [],
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    try runSema(ctx)
                    return ctx
                }
            }
            let ctx = try analyze(consumer)
            try #require(!ctx.diagnostics.hasError, "\(ctx.errorDiagnostics)")
            let sema = try #require(ctx.sema)
            func symbol(_ path: String...) throws -> SymbolID {
                try #require(sema.symbols.lookup(fqName: path.map(ctx.interner.intern)))
            }
            let owner = try symbol("user", "Observer")
            let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
            let lexicalType = sema.types.make(.typeParam(TypeParamType(symbol: parameter)))
            let event = try symbol("scope", "Event")
            let wrapped = try symbol("scope", "Wrapped")
            let member = try symbol("user", "Observer", "consume")
            let concreteMember = try symbol("scope", "Handler", "consume")
            let refs = try references(ctx)
            try #require(refs.count == 3)
            for ((id, _), property) in zip(refs, ["implicit", "explicit", "concrete"]) {
                let concrete = property == "concrete"
                let argument = concrete ? sema.types.stringType : lexicalType
                let input = sema.types.make(.classType(ClassType(classSymbol: event, args: [.invariant(argument)])))
                let result = sema.types.make(.classType(ClassType(classSymbol: wrapped, args: [.invariant(input)])))
                let value = try symbol("user", "Observer", property)
                #expect(sema.symbols.propertyType(for: value) == result)
                #expect(sema.bindings.identifierSymbol(for: id) == (concrete ? concreteMember : member))
                #expect(!sema.bindings.isUnboundCallableRef(id))
                let reference = try #require(sema.bindings.exprType(for: id))
                guard case let .functionType(callback) = sema.types.kind(of: reference) else {
                    Issue.record("Expected a bound callback for \(property)")
                    continue
                }
                #expect(callback.params == [input])
            }

            for invalid in [
                "val unbound = Wrapped(Handler<String>::consume)",
                "val wrong = Wrapped<Event<Int>>(Handler<String>()::consume)",
                "class Bad<T> { fun consume(e: Event<T>) {}\nval wrong = Wrapped<Event<Int>>(::consume) }",
                "fun bad() { Wrapped(Handler<String>()::consume).send(Event(1)) }",
                "fun <X> generic(value: X) {}\nval free = Wrapped(::generic)",
                "class Generic<T> { fun <X> consume(e: Event<X>) {}\nval free = Wrapped(::consume) }",
                """
                class Ambiguous<T> {
                    fun consume(value: Int) {}
                    fun consume(value: String) {}
                    val choice = Wrapped(::consume)
                }
                """,
            ] {
                let rejected = try analyze("package user\nimport scope.*\n\(invalid)")
                #expect(rejected.diagnostics.hasError, "\(invalid) must not be applicable")
            }
        }

        try check(library: nil)
        try withCompiledLibrary(
            source: producer, moduleName: "BoundOwner", includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            try #require(FileManager.default.fileExists(atPath: library + "/metadata.bin"))
            try check(library: library)
        }
    }

    private func references(_ ctx: CompilationContext) throws -> [(ExprID, InternedString)] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expr in
            guard case let .callableRef(_, name, _) = expr else { return nil }
            return (ExprID(rawValue: Int32(index)), name)
        }
    }

    private func checkValid(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let references = try references(ctx)
        #expect(references.count == 6)
        for (id, name) in references {
            let target = try #require(sema.bindings.identifierSymbol(for: id))
            let symbol = try #require(sema.symbols.symbol(target))
            #expect(symbol.name == name)
            let signature = try #require(sema.symbols.functionSignature(for: target))
            switch ctx.interner.resolve(name) {
            case "select", "reversed", "singleton":
                let input = try #require(signature.parameterTypes.first)
                guard case let .classType(nominal) = sema.types.kind(of: input) else {
                    Issue.record("Expected declared nominal parameter")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(nominal.classSymbol))
                #expect(ctx.interner.resolve(owner.name) == (ctx.interner.resolve(name) == "singleton" ? "Parent" : "Child"))
            case "generic": #expect(signature.typeParameterSymbols.count == 1)
            case "defaulted": #expect(signature.valueParameterHasDefaultValues == [false, true])
            case "method": #expect(signature.receiverType != nil)
            default: Issue.record("Unexpected callable reference")
            }
        }
    }

    private func checkInvalid(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let refs = try references(ctx)
        #expect(refs.count == 2)
        for (id, _) in refs {
            let range = try #require(ast.arena.exprRange(id))
            #expect(ctx.errorDiagnostics.contains { diagnostic in
                diagnostic.code == "KSWIFTK-TYPE-0001" && diagnostic.primaryRange.map(range.contains) == true
            })
        }
    }
}
