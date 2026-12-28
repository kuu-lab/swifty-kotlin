@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FactoryClassifierResolutionTests {

    @Test
    func nominalPathTiersDistinguishRootNamedAndAliasedImports() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let arena = ASTArena()
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let range = makeRange(file: FileID(rawValue: 0), start: 1, end: 2)

        func define(_ path: [String], flags: SymbolFlags = []) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(kind: .class, name: fqName[fqName.count - 1], fqName: fqName,
                                  declSite: nil, visibility: .public, flags: flags)
        }
        let root = define(["Outer", "Entry"])
        let defaultEntry = define(["kotlin", "collections", "Outer", "Entry"])
        let wildcardEntry = define(["wild", "Outer", "Entry"])
        let aliasEntry = define(["other", "Container", "Entry"])
        let namedEntry = define(["client", "Outer", "Entry"])
        let rootShort = define(["Marker"])
        let wildcardShort = define(["wild", "Marker"])
        let aliasShort = define(["other", "Renamed"])
        _ = define(["SyntheticMarker"], flags: [.synthetic])
        let wildcardSynthetic = define(["wild", "SyntheticMarker"])

        let wildcardPackage = interner.intern("wild")
        _ = symbols.define(kind: .package, name: wildcardPackage, fqName: [wildcardPackage],
                           declSite: nil, visibility: .public)
        let memberImport = ImportDecl(range: range, path: [wildcardPackage])
        let wildcard = ImportDecl(range: range, path: [wildcardPackage], isWildcard: true)
        let alias = ImportDecl(range: range, path: ["other", "Container"].map(interner.intern),
                               alias: interner.intern("Outer"))
        let shortAlias = ImportDecl(range: range, path: ["other", "Renamed"].map(interner.intern),
                                    alias: interner.intern("Marker"))
        let phase = DataFlowSemaPhase()
        func resolve(_ path: [String], package: [String]?, imports: [ImportDecl]) -> SymbolID? {
            let ref = arena.appendTypeRef(.named(path: path.map(interner.intern), args: [], nullable: false))
            guard let type = phase.resolveTypeRef(
                ref, ast: ast, symbols: symbols, types: sema.types, interner: interner,
                currentPackageFQName: package?.map(interner.intern), imports: imports
            ), case let .classType(nominal) = sema.types.kind(of: type) else { return nil }
            return nominal.classSymbol
        }

        #expect(resolve(["Outer", "Entry"], package: [], imports: [wildcard]) == root)
        #expect(resolve(["Outer", "Entry"], package: nil, imports: [wildcard]) == root)
        #expect(resolve(["Outer", "Entry"], package: ["client"], imports: [wildcard]) == namedEntry)
        #expect(resolve(["Outer", "Entry"], package: ["elsewhere"], imports: [wildcard]) == wildcardEntry)
        #expect(resolve(["Outer", "Entry"], package: ["elsewhere"], imports: [memberImport]) == wildcardEntry)
        #expect(resolve(["Outer", "Entry"], package: ["elsewhere"], imports: []) == defaultEntry)
        #expect(resolve(["Outer", "Entry"], package: ["client"], imports: [wildcard, alias]) == aliasEntry)
        #expect(resolve(["Marker"], package: [], imports: [wildcard]) == rootShort)
        #expect(resolve(["Marker"], package: nil, imports: [wildcard]) == wildcardShort)
        #expect(resolve(["Marker"], package: [], imports: [wildcard, shortAlias]) == aliasShort)
        #expect(resolve(["SyntheticMarker"], package: [], imports: [wildcard]) == wildcardSynthetic)
    }
    @Test(arguments: ["wildcard", "explicit"], [(false, false), (false, true), (true, false), (true, true)])
    func importedTypeAnnotationsIgnorePackageFactoryOrder(
        importKind: String, placement: (factoryFirst: Bool, separateFile: Bool)
    ) throws {
        let (factoryFirst, separateFile) = placement
        let importLine = importKind == "wildcard" ? "import lib.*" : "import lib.Thing\nimport lib.Impl"
        let factory = "public fun Thing(x: Int = 0): Impl = Impl()"
        let uses = """
        public fun useType(t: Thing) {}
        public fun Thing.ext() {}
        public fun makeIt(): Thing = Thing()
        """
        let header = "package app\n\(importLine)\n"
        let declarations = "package lib\npublic interface Thing\npublic class Impl : Thing"
        let ordered = factoryFirst ? [factory, uses] : [uses, factory]
        let sources = separateFile
            ? [declarations] + ordered.map { header + $0 }
            : [declarations, header + ordered.joined(separator: "\n")]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let thing = try #require(ctx.symbol("lib.Thing"))
            for name in ["useType", "ext", "makeIt"] {
                let function = try #require(sema.symbols.lookup(
                    fqName: ["app", name].map(ctx.interner.intern)
                ))
                let signature = try #require(sema.symbols.functionSignature(for: function))
                let type: TypeID
                switch name {
                case "useType": type = try #require(signature.parameterTypes.first)
                case "ext": type = try #require(signature.receiverType)
                default: type = signature.returnType
                }
                guard case let .classType(nominal) = sema.types.kind(of: type) else {
                    Issue.record("Expected imported Thing in \(name)")
                    continue
                }
                #expect(nominal.classSymbol == thing)
            }
            let ast = try #require(ctx.ast)
            let usesPath = paths[separateFile && factoryFirst ? 2 : 1]
            let call = try #require(firstExprID(in: ast, path: usesPath, ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
                return name == ctx.interner.intern("Thing")
            })
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.kind == .function)
            #expect(callee.fqName == ["app", "Thing"].map(ctx.interner.intern))
        }
    }

    @Test(arguments: [false, true])
    func sameNamedFactoryDoesNotMakeInstanceMembersStatic(factoryFirst: Bool) throws {
        let classifier = "class Foo(val x: Int) { fun tag() = x }"
        let factory = "fun Foo() = 0"
        let declarations = factoryFirst ? factory + "\n" + classifier : classifier + "\n" + factory
        let ctx = try semaContext(from: "package dup\n" + declarations + "\nfun invalid() = dup.Foo.tag()", expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["wildcard", "explicit", "alias", "default"])
    func qualifiedClassifierSurvivesSameNamedFunctions(importKind: String) throws {
        let importedPackage = importKind == "default" ? "kotlin" : "selected"
        let typeName = importKind == "alias" ? "Chosen" : "Sink"
        let importLine: String
        switch importKind {
        case "wildcard": importLine = "import selected.*"
        case "explicit": importLine = "import selected.Sink"
        case "alias": importLine = "import selected.Sink as Chosen"
        default: importLine = ""
        }
        let sources = [
            "package competing\ninterface Sink { class Nested }",
            """
            package \(importedPackage)
            interface Sink {
                class Nested
                class WithArg(val value: Int)
                companion object { fun marker(): Int = 13 }
            }
            """,
            """
            package pkg
            \(importLine)
            fun \(typeName)(): Int = 7
            fun create(): \(typeName).Nested = \(typeName).Nested()
            fun withArg(): \(typeName).WithArg = \(typeName).WithArg(42)
            fun companion(): Int = \(typeName).marker()
            fun factory(): Int = \(typeName)()
            fun localFunction(): \(typeName).Nested {
                fun \(typeName)(): Int = 8
                return \(typeName).Nested()
            }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sink = try #require(sema.symbols.lookup(
            fqName: [importedPackage, "Sink"].map { ctx.interner.intern($0) }
        ))
        let memberCalls = allExprIDs(in: ast, path: ctx.inputPath(2), ctx: ctx) { _, expr in
            if case .memberCall = expr { return true }
            return false
        }
        #expect(memberCalls.count == 4)
        for call in memberCalls {
            guard case let .memberCall(receiver, name, _, _, _) = ast.arena.expr(call) else { continue }
            #expect(sema.bindings.identifierSymbol(for: receiver) == sink)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let memberName = ctx.interner.resolve(name)
            if memberName == "marker" {
                #expect(sema.symbols.parentSymbol(for: callee.id) == sema.symbols.companionObjectSymbol(for: sink))
            } else {
                #expect(callee.kind == .constructor)
                #expect(callee.fqName.map { ctx.interner.resolve($0) } == [importedPackage, "Sink", memberName, "<init>"])
            }
        }
        let factoryCall = try #require(firstExprID(in: ast, path: ctx.inputPath(2), ctx: ctx) { _, expr in
            if case .call = expr { return true }
            return false
        })
        let factoryBinding = try #require(sema.bindings.callBinding(for: factoryCall))
        let factory = try #require(sema.symbols.symbol(factoryBinding.chosenCallee))
        #expect(factory.kind == .function)
        #expect(factory.fqName.map { ctx.interner.resolve($0) } == ["pkg", typeName])
    }

    @Test(arguments: ["parameter", "local", "property", "member", "callable"])
    func valuesStillShadowImportedClassifier(shadowKind: String) throws {
        let use: String
        switch shadowKind {
        case "parameter": use = "fun use(Sink: Value): Int = Sink.Nested()"
        case "local": use = "fun use(): Int { val Sink = Value(); return Sink.Nested() }"
        case "property": use = "val Sink = Value()\nfun use(): Int = Sink.Nested()"
        case "member": use = "class Owner(val Sink: Value) { fun use(): Int = Sink.Nested() }"
        default: use = "fun use(): Int { val Sink: () -> Int = { 5 }; return Sink.invoke() }"
        }
        let sources = [
            "package selected\ninterface Sink { class Nested }",
            """
            package pkg
            import selected.*
            fun Sink(): Int = 7
            class Value { fun Nested(): Int = 21 }
            \(use)
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(1), ctx: ctx) { _, expr in
            if case .memberCall = expr { return true }
            return false
        })
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        if shadowKind != "callable" {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.kind == .function)
            #expect(callee.fqName.map { ctx.interner.resolve($0) } == ["pkg", "Value", "Nested"])
        }
    }

    @Test
    func nonCallableValueDoesNotFallBackToNestedConstructor() throws {
        let sources = [
            "package selected\ninterface Sink { class Nested }",
            """
            package pkg
            import selected.*
            fun Sink(): Int = 7
            fun use(Sink: Int) = Sink.Nested()
            """,
        ]
        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(1), ctx: ctx) { _, expr in
            if case .memberCall = expr { return true }
            return false
        })
        #expect(sema.bindings.callBinding(for: call) == nil)
    }

    @Test
    func samePackageQualifierStillShadowsWildcardImport() throws {
        let sources = [
            "package selected\ninterface Sink { class Nested }",
            """
            package pkg
            import selected.*
            interface Sink { class Nested }
            fun Sink(): Int = 7
            fun create(): Sink.Nested = Sink.Nested()
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(1), ctx: ctx) { _, expr in
            if case .memberCall = expr { return true }
            return false
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName.map { ctx.interner.resolve($0) } == ["pkg", "Sink", "Nested", "<init>"])
    }

    @Test(arguments: ["wildcard", "explicit", "alias", "default"])
    func importedClassifierSurvivesSameNamedPackageFactory(importKind: String) throws {
        let importedPackage = importKind == "default" ? "kotlin" : "selected"
        let typeName = importKind == "alias" ? "Chosen" : "Sink"
        let importLine: String
        switch importKind {
        case "wildcard": importLine = "import selected.*"
        case "explicit": importLine = "import selected.Sink\nimport selected.Buffer"
        case "alias": importLine = "import selected.Sink as Chosen\nimport selected.Buffer"
        default: importLine = ""
        }
        let sources = [
            """
            package competing
            interface Sink { class Nested }
            """,
            """
            package \(importedPackage)
            interface Sink {
                fun marker(): Int
                class Nested
            }
            class Buffer : Sink {
                override fun marker(): Int = 7
            }
            """,
            """
            package pkg
            \(importLine)
            fun \(typeName)(): Buffer = Buffer()
            fun \(typeName)(value: Int): Buffer = Buffer()
            fun \(typeName).preview(): Int = marker()
            fun sameFile(value: \(typeName)): \(typeName) = value
            """,
            """
            package pkg
            \(importLine)
            fun use(value: \(typeName), nestedValue: \(typeName).Nested): Int {
                val typed: \(typeName) = value
                val casted = value as \(typeName)
                val nested: \(typeName).Nested = nestedValue
                return typed.marker() + casted.marker() + \(typeName)().marker()
            }
            fun nested(value: \(typeName).Nested): \(typeName).Nested = value
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let sink = try #require(sema.symbols.lookup(
            fqName: [importedPackage, "Sink"].map { ctx.interner.intern($0) }
        ))
        let nested = try #require(sema.symbols.lookup(
            fqName: [importedPackage, "Sink", "Nested"].map { ctx.interner.intern($0) }
        ))
        for name in ["sameFile", "use", "preview", "nested"] {
            let function = try #require(sema.symbols.lookupAll(
                fqName: ["pkg", name].map { ctx.interner.intern($0) }
            ).first)
            let signature = try #require(sema.symbols.functionSignature(for: function))
            let type = try #require(name == "preview" ? signature.receiverType : signature.parameterTypes.first)
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected imported classifier in \(name)")
                continue
            }
            #expect(nominal.classSymbol == (name == "nested" ? nested : sink))
        }
    }

    @Test(arguments: ["wildcard", "explicit"])
    func importedClassifierResolvesAcrossAllTypePositions(importKind: String) throws {
        let importLine = importKind == "wildcard"
            ? "import lib.*"
            : "import lib.Thing\nimport lib.Impl\nimport lib.Box"
        let sources = [
            """
            package lib
            public interface Thing
            public class Impl : Thing
            public class Box<T>(val value: T)
            """,
            """
            package app
            \(importLine)

            public fun Thing(x: Int = 0): Impl = Impl()
            public fun f1(t: Thing?) {}
            public fun f2(t: Box<Thing>) {}
            public fun f3(cb: (Thing) -> Unit) {}
            public fun <T : Thing> f4(t: T) {}
            public fun f5(t: Thing = Thing()) {}
            public typealias Alias = Thing
            public fun f6(a: Alias) {}
            public class Sub : Thing
            public object Obj : Thing
            public fun f7(x: Any): Thing? = if (x is Thing) x else null
            public fun f8(x: Any): Thing = x as Thing
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let thing = try #require(ctx.symbol("lib.Thing"))
        let box = try #require(ctx.symbol("lib.Box"))
        func signature(of name: String) throws -> FunctionSignature {
            let function = try #require(sema.symbols.lookup(
                fqName: ["app", name].map(ctx.interner.intern)
            ))
            return try #require(sema.symbols.functionSignature(for: function))
        }
        func expectThing(_ type: TypeID, _ label: String) {
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected imported Thing in \(label)")
                return
            }
            #expect(nominal.classSymbol == thing)
        }
        expectThing(try signature(of: "f1").parameterTypes[0], "f1")
        guard case let .classType(boxNominal) = sema.types.kind(
            of: try signature(of: "f2").parameterTypes[0]
        ), boxNominal.classSymbol == box, case let .invariant(boxArg) = boxNominal.args.first else {
            Issue.record("Expected Box<Thing> in f2")
            return
        }
        expectThing(boxArg, "f2 Box<T> argument")
        guard case let .functionType(functionType) = sema.types.kind(
            of: try signature(of: "f3").parameterTypes[0]
        ), let functionParam = functionType.params.first else {
            Issue.record("Expected (Thing) -> Unit in f3")
            return
        }
        expectThing(functionParam, "f3 function type parameter")
        expectThing(
            try #require(try signature(of: "f4").typeParameterUpperBounds.first ?? nil),
            "f4 type parameter bound"
        )
        expectThing(try signature(of: "f5").parameterTypes[0], "f5")
        expectThing(try signature(of: "f6").parameterTypes[0], "f6 typealias")
        for name in ["Sub", "Obj"] {
            let nominal = try #require(sema.symbols.lookup(
                fqName: ["app", name].map(ctx.interner.intern)
            ))
            #expect(
                sema.symbols.directSupertypes(for: nominal).contains(thing),
                "Expected lib.Thing supertype on \(name)"
            )
        }
    }

    @Test(arguments: ["wildcard", "explicit"])
    func sameNamedPackagePropertyDoesNotShadowImportedClassifier(importKind: String) throws {
        let importLine = importKind == "wildcard" ? "import lib.*" : "import lib.Thing\nimport lib.Impl"
        let sources = [
            """
            package lib
            public interface Thing
            public class Impl : Thing
            """,
            """
            package app
            \(importLine)

            public val Thing: Impl get() = Impl()
            public fun useType(t: Thing) {}
            public fun Thing.ext() {}
            public fun makeIt(): Thing = Thing
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let thing = try #require(ctx.symbol("lib.Thing"))
        for name in ["useType", "ext", "makeIt"] {
            let function = try #require(sema.symbols.lookup(
                fqName: ["app", name].map(ctx.interner.intern)
            ))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            let type: TypeID
            switch name {
            case "useType": type = try #require(signature.parameterTypes.first)
            case "ext": type = try #require(signature.receiverType)
            default: type = signature.returnType
            }
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected imported Thing in \(name)")
                continue
            }
            #expect(nominal.classSymbol == thing)
        }
    }

    @Test
    func samePackageClassifierStillShadowsWildcardImport() throws {
        let sources = [
            "package imported\ninterface Sink",
            """
            package pkg
            import imported.*
            interface Sink { fun marker(): Int }
            class Buffer : Sink { override fun marker(): Int = 9 }
            fun Sink(): Buffer = Buffer()
            fun use(value: Sink): Int {
                val typed: Sink = value
                return typed.marker()
            }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let sink = try #require(sema.symbols.lookupAll(
            fqName: ["pkg", "Sink"].map { ctx.interner.intern($0) }
        ).first { sema.symbols.symbol($0)?.kind == .interface })
        let use = try #require(sema.symbols.lookup(
            fqName: ["pkg", "use"].map { ctx.interner.intern($0) }
        ))
        let signature = try #require(sema.symbols.functionSignature(for: use))
        guard case let .classType(parameter) = sema.types.kind(of: signature.parameterTypes[0]) else {
            Issue.record("Expected same-package classifier")
            return
        }
        #expect(parameter.classSymbol == sink)
    }

    @Test(arguments: [false, true])
    func explicitImportClassifierShadowsSamePackageClassifier(separateFile: Bool) throws {
        // Kotlin resolves an explicit (single-type) import ahead of same-package
        // classifier declarations, so `Sink` in the importing file must be
        // lib.Sink even though package pkg declares its own Sink (KUU-1423).
        let declarations = """
        package lib
        interface Sink { fun marker(): Int }
        """
        let uses = """
        class Buffer : Sink { override fun marker(): Int = 9 }
        fun use(value: Sink): Int {
            val typed: Sink = value
            return typed.marker()
        }
        fun check(x: Any): Boolean = x is Sink
        fun make(): Sink = Buffer()
        """
        let sources = separateFile
            ? [declarations,
               "package pkg\ninterface Sink { fun other(): Int }",
               "package pkg\nimport lib.Sink\n" + uses]
            : [declarations,
               "package pkg\nimport lib.Sink\ninterface Sink { fun other(): Int }\n" + uses]

        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let sink = try #require(sema.symbols.lookup(
            fqName: ["lib", "Sink"].map { ctx.interner.intern($0) }
        ))
        func signature(of name: String) throws -> FunctionSignature {
            let function = try #require(sema.symbols.lookup(
                fqName: ["pkg", name].map { ctx.interner.intern($0) }
            ))
            return try #require(sema.symbols.functionSignature(for: function))
        }
        func expectSink(_ type: TypeID, _ label: String) {
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected imported Sink in \(label)")
                return
            }
            #expect(nominal.classSymbol == sink, "Expected lib.Sink in \(label)")
        }
        expectSink(try signature(of: "use").parameterTypes[0], "use parameter")
        expectSink(try signature(of: "make").returnType, "make return type")
        let buffer = try #require(sema.symbols.lookup(
            fqName: ["pkg", "Buffer"].map { ctx.interner.intern($0) }
        ))
        #expect(
            sema.symbols.directSupertypes(for: buffer).contains(sink),
            "Expected lib.Sink supertype on Buffer"
        )
    }
}

extension FactoryClassifierResolutionTests {
    @Test
    func relativeNominalFallbackAndInvisibleAccessKeepTheirOriginalPriority() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let arena = ASTArena()
        let packageName = interner.intern("client")
        let normalFile = FileID(rawValue: 0)
        let suppressedFile = FileID(rawValue: 1)
        let files = [
            ASTFile(fileID: normalFile, packageFQName: [packageName], imports: [],
                    topLevelDecls: [], scriptBody: []),
            ASTFile(fileID: suppressedFile, packageFQName: [packageName], imports: [],
                    topLevelDecls: [], scriptBody: [],
                    annotations: [AnnotationNode(name: "Suppress", arguments: ["INVISIBLE_REFERENCE"])]),
        ]
        let ast = ASTModule(files: files, arena: arena, declarationCount: 0, tokenCount: 0)
        func define(_ path: [String], visibility: Visibility = .public, flags: SymbolFlags = []) -> SymbolID {
            let fqName = path.map(interner.intern)
            return symbols.define(kind: .class, name: fqName[fqName.count - 1], fqName: fqName,
                                  declSite: nil, visibility: visibility, flags: flags)
        }
        let own = define(["client", "Owner", "Local"])
        let importedLocal = define(["lib", "Local"])
        let importedFallback = define(["lib", "Fallback"])
        let hidden = define(["lib", "Hidden"], visibility: .internal, flags: [.importedLibrary])
        let visible = define(["client", "Hidden"])
        _ = define(["lib", "OnlyHidden"], visibility: .internal, flags: [.importedLibrary])
        let range = makeRange(file: normalFile, start: 1, end: 2)
        let imports = ["Local", "Fallback", "Hidden", "OnlyHidden"].map {
            ImportDecl(range: range, path: ["lib", $0].map(interner.intern))
        }
        let owner = ["client", "Owner"].map(interner.intern)
        let phase = DataFlowSemaPhase()
        func resolve(_ path: [String], relative: [InternedString]?, file: FileID,
                     diagnostics: DiagnosticEngine) -> TypeID? {
            let ref = arena.appendTypeRef(.named(path: path.map(interner.intern), args: [], nullable: false))
            return phase.resolveTypeRef(
                ref, ast: ast, symbols: symbols, types: sema.types, interner: interner,
                relativeOwnerFQName: relative, currentPackageFQName: [packageName], imports: imports,
                diagnostics: diagnostics, usageRange: makeRange(file: file, start: 1, end: 2)
            )
        }
        func selected(_ path: [String], relative: [InternedString]?, file: FileID = FileID(rawValue: 0)) -> SymbolID? {
            guard let type = resolve(path, relative: relative, file: file, diagnostics: DiagnosticEngine()),
                  case let .classType(nominal) = sema.types.kind(of: type) else { return nil }
            return nominal.classSymbol
        }

        #expect(selected(["Local"], relative: owner) == own)
        #expect(selected(["Local"], relative: nil) == importedLocal)
        #expect(selected(["Fallback"], relative: owner) == importedFallback)
        #expect(selected(["Fallback"], relative: nil) == importedFallback)
        #expect(selected(["Hidden"], relative: owner, file: normalFile) == visible)
        #expect(selected(["Hidden"], relative: owner, file: suppressedFile) == hidden)

        let inaccessible = DiagnosticEngine()
        #expect(resolve(["OnlyHidden"], relative: owner, file: normalFile, diagnostics: inaccessible) == sema.types.errorType)
        #expect(inaccessible.diagnostics.map(\.code) == ["KSWIFTK-SEMA-0044"])
        let qualifiedMiss = DiagnosticEngine()
        #expect(resolve(["MissingOwner", "Fallback"], relative: owner, file: normalFile,
                        diagnostics: qualifiedMiss) == sema.types.errorType)
        #expect(qualifiedMiss.diagnostics.map(\.code) == ["KSWIFTK-SEMA-0025"])
    }
}
