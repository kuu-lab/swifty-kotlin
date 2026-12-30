@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalClassSuperConstructorOuterCaptureTests {
    /// KUU-3226 (JetBrains kt4174): a local class's superclass constructor
    /// arguments are evaluated inside its generated `<init>` — an independent
    /// KIR function — so a bare reference to an enclosing-class member must
    /// record the outer receiver as captured, or `<init>` reads the member
    /// off its own (uninitialized) receiver and produces `null`.
    @Test
    func superConstructorArgumentCapturesMutableOuterReceiver() throws {
        let ctx = try makeContext(
            """
            open class C(val value: String)
            class B(var x: String) {
                fun box(): String {
                    class Y : C(x) {}
                    return Y().value
                }
            }
            """,
            useLibrary: true
        )
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Local super ctor arg on outer member should resolve: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localClass = try classSymbol(named: "Y", sema: sema, interner: ctx.interner)

        // The bare `x` must resolve through the enclosing `this` receiver so
        // capture analysis records it (before the fix the ref bound straight
        // to `B.x` via scope, no receiver mark — and nothing was captured).
        let xRef = try #require(superConstructorArgumentNameRef(
            localClass: localClass, sema: sema, ast: ast
        ))
        let outerReceiver = try #require(
            sema.bindings.implicitReceiverOuterReceiver(for: xRef)
        )
        // The marked receiver is the enclosing class's `this` (its synthetic
        // receiver parameter symbol — absent from the symbol table by
        // design), not the local class's own.
        #expect(outerReceiver != localClass)

        // And that receiver must be a captured field on the local class.
        let captures = sema.bindings.objectLiteralCaptureSymbols(for: localClass)
        #expect(captures.contains(outerReceiver))
        #expect(sema.symbols.nominalLayout(for: localClass)?.fieldOffsets[outerReceiver] != nil)
        #expect(sema.bindings.capturedLocalType(for: outerReceiver) != nil)
    }

    /// Same capture path for a labeled `this@Outer` reference inside the
    /// superclass constructor argument (the label resolves against the kept
    /// enclosing receiver entries even with `implicitReceiverType` nil).
    @Test
    func superConstructorArgumentCapturesQualifiedOuterThis() throws {
        let ctx = try makeContext(
            """
            open class C(val value: String)
            class B(val x: String) {
                fun box(): String {
                    class Y : C(this@B.x) {}
                    return Y().value
                }
            }
            """,
            useLibrary: true
        )
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "this@Outer in a local super ctor arg should resolve: \(errors)")

        let sema = try #require(ctx.sema)
        let outerClass = try classSymbol(named: "B", sema: sema, interner: ctx.interner)
        let localClass = try classSymbol(named: "Y", sema: sema, interner: ctx.interner)

        let captures = sema.bindings.objectLiteralCaptureSymbols(for: localClass)
        #expect(captures.contains(outerClass))
        #expect(sema.symbols.nominalLayout(for: localClass)?.fieldOffsets[outerClass] != nil)
    }

    private func makeContext(_ source: String, useLibrary: Bool) throws -> CompilationContext {
        if useLibrary {
            TestStdlibCache.shared.prepare()
        }
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: true,
            stdlibLibraryPath: useLibrary ? CompilerOptions.defaultStdlibLibraryPath : nil
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func classSymbol(
        named name: String,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> SymbolID {
        try #require(sema.symbols.symbols(ofKind: .class).first { symbol in
            sema.symbols.symbol(symbol).map { interner.resolve($0.name) == name } ?? false
        })
    }

    /// Finds the bare `x` name-reference inside `class Y : C(x)`'s superclass
    /// constructor arguments by walking the class decl registered for the
    /// local class symbol.
    private func superConstructorArgumentNameRef(
        localClass: SymbolID,
        sema: SemaModule,
        ast: ASTModule
    ) -> ExprID? {
        for file in ast.files {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl
                else { continue }
                for memberFunctionID in classDecl.memberFunctions {
                    guard let memberDecl = ast.arena.decl(memberFunctionID),
                          case let .funDecl(functionDecl) = memberDecl,
                          case let .block(statements, _) = functionDecl.body
                    else { continue }
                    for statement in statements {
                        guard let expr = ast.arena.expr(statement),
                              case let .localNominalDecl(nestedDeclID, _) = expr,
                              sema.bindings.declSymbol(for: nestedDeclID) == localClass,
                              let nestedDecl = ast.arena.decl(nestedDeclID),
                              case let .classDecl(nestedClass) = nestedDecl,
                              let argExpr = nestedClass.superTypeEntries
                                  .flatMap(\.constructorArgs).map(\.expr).first,
                              let arg = ast.arena.expr(argExpr),
                              case .nameRef = arg
                        else { continue }
                        return argExpr
                    }
                }
            }
        }
        return nil
    }
}

@Suite
struct LocalNestedInnerClassConstructorTests {
    @Test
    func localOwnerInstanceResolvesInnerConstructor() throws {
        let ctx = makeContextFromSource("""
        fun localInner(): Int {
            class Owner {
                inner class Child { fun value() = 1 }
            }
            return Owner().Child().value()
        }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "Child", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let innerClass = try #require(sema.symbols.parentSymbol(for: binding.chosenCallee))

        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true)
        #expect(!sema.bindings.isTypeQualifiedConstructorCallExpr(call))
    }

    @Test
    func localInnerClassInheritsMembersFromLocalSuperclass() throws {
        let ctx = makeContextFromSource("""
        fun String.bar(): String {
            open class Local { fun result() = this@bar }
            class Owner { inner class Child : Local() }
            return Owner().Child().result()
        }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let constructorCall = try #require(memberCallExprIDs(named: "Child", in: ast, interner: ctx.interner).first)
        let constructorBinding = try #require(sema.bindings.callBinding(for: constructorCall))
        let innerClass = try #require(sema.symbols.parentSymbol(for: constructorBinding.chosenCallee))
        #expect(sema.symbols.symbol(innerClass)?.flags.contains(.innerClass) == true)

        let inheritedCall = try #require(memberCallExprIDs(named: "result", in: ast, interner: ctx.interner).first)
        let inheritedBinding = try #require(sema.bindings.callBinding(for: inheritedCall))
        #expect(sema.symbols.symbol(inheritedBinding.chosenCallee)?.kind == .function)
        let inheritedOwner = try #require(sema.symbols.parentSymbol(for: inheritedBinding.chosenCallee))
        #expect(sema.symbols.symbol(inheritedOwner)?.name == ctx.interner.intern("Local"))
    }

    @Test
    func localInnerClassCapturesEnclosingMemberReceiver() throws {
        let ctx = makeContextFromSource("""
        class Host {
            val a = 1
            fun calculate(): Int {
                class Owner {
                    val b = 2
                    inner class Child {
                        val c = 3
                        fun value() = this@Host.a + this@Owner.b + this.c
                    }
                }
                return Owner().Child().value()
            }
        }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let host = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Host")
        })
        let owner = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Owner")
        })
        let ast = try #require(ctx.ast)
        let calculate = try #require(sema.symbols.allSymbols().first {
            $0.kind == .function && $0.name == ctx.interner.intern("calculate")
                && sema.symbols.parentSymbol(for: $0.id) == host.id
        })
        let hostThis = try #require(firstExprID(in: ast) { _, expr in
            guard case let .thisRef(label, _) = expr else { return false }
            return label == host.name
        })
        let receiver = try #require(sema.bindings.identifierSymbol(for: hostThis))
        #expect(receiver == SyntheticSymbolScheme.receiverParameterSymbol(for: calculate.id))
        #expect(SyntheticSymbolScheme.receiverParameterOwner(for: receiver) == calculate.id)
        #expect(sema.bindings.objectLiteralCaptureSymbols(for: owner.id).contains(receiver))
        let capturedType = try #require(sema.bindings.capturedLocalType(for: receiver))
        #expect(sema.bindings.exprType(for: hostThis) == capturedType)
        guard case let .classType(capturedClass) = sema.types.kind(of: capturedType) else {
            Issue.record("Expected the captured enclosing receiver to have a class type")
            return
        }
        #expect(capturedClass.classSymbol == host.id)
        #expect(capturedClass.nullability == .nonNull)
        #expect(sema.symbols.nominalLayout(for: owner.id)?.fieldOffsets[receiver] != nil)
    }

    @Test
    func localSubclassPropagatesSuperclassCaptures() throws {
        let ctx = makeContextFromSource("""
        fun String.bar(): String {
            open class Local { fun result() = this@bar }
            class Owner { inner class Inner : Local() }
            return Owner().Inner().result()
        }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let local = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Local")
        })
        let inner = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Inner")
        })
        let extensionFunction = try #require(sema.symbols.allSymbols().first {
            $0.kind == .function && $0.name == ctx.interner.intern("bar")
        })
        let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: extensionFunction.id)
        #expect(sema.bindings.objectLiteralCaptureSymbols(for: local.id).contains(receiver))
        #expect(sema.bindings.objectLiteralCaptureSymbols(for: inner.id).contains(receiver))
    }
}

@Suite
struct LocalClassTypeParameterTests {
    private func context(_ source: String) throws -> CompilationContext {
        var result: CompilationContext?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            result = ctx
        }
        return try #require(result)
    }

    @Test
    func registersLocalClassTypeParametersForHeadersAndConstructors() throws {
        let ctx = try context("""
        open class Base
        class Child : Base()
        interface Source<out T>

        fun <Outer> make(outer: Outer): Source<Base> {
            class Local<out T : Base>(val value: T, val outer: Outer) : Source<T> {
                fun identity(other: T): T = other
                fun capture(): Outer = outer
            }
            val narrow: Local<Child> = Local(Child(), outer)
            val child: Child = narrow.identity(Child())
            val captured: Outer = narrow.capture()
            val widened: Source<Base> = narrow
            return widened
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let local = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Local")
        })
        let typeParameters = sema.types.nominalTypeParameterSymbols(for: local.id)
        #expect(typeParameters.count == 1)
        #expect(sema.types.nominalTypeParameterVariances(for: local.id) == [.out])

        let constructor = try #require(sema.symbols.lookupAll(
            fqName: local.fqName + [ctx.interner.intern("<init>")]
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(signature.typeParameterSymbols == typeParameters)
        #expect(signature.classTypeParameterCount == 1)
        #expect(signature.parameterTypes.count == 2)

        let outer = try #require(sema.symbols.allSymbols().first {
            $0.kind == .typeParameter && $0.name == ctx.interner.intern("Outer")
        })
        #expect(sema.types.kind(of: signature.parameterTypes[1]) == .typeParam(TypeParamType(
            symbol: outer.id, nullability: .nonNull
        )))
    }

    @Test
    func preservesLocalNongenericAndTopLevelGenericClasses() throws {
        let ctx = try context("""
        class TopLevel<T>(val value: T)

        fun make(input: String): String {
            class Local(val value: String)
            val local = Local(input)
            val topLevel: TopLevel<String> = TopLevel(local.value)
            return topLevel.value
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        class Base
        class Unrelated
        fun sample() {
            class Local<T : Base>(val value: T)
            val invalid: Local<Unrelated> = Local(Unrelated())
        }
        """,
        """
        open class Base
        class Child : Base()
        fun sample() {
            class Local<out T : Base>(val value: T)
            val broad: Local<Base> = Local(Base())
            val invalid: Local<Child> = broad
        }
        """,
    ])
    func rejectsLocalClassBoundAndVarianceViolations(_ source: String) throws {
        let ctx = try context(source)
        #expect(ctx.diagnostics.hasError, "Expected the invalid local generic use to be rejected.")
    }

    @Test
    func keepsCapturedOuterTypeParametersLexical() throws {
        let ctx = try context("""
        fun <Outer> make(outer: Outer): Outer {
            class Local<T>(val value: T, val captured: Outer) {
                fun capture(): Outer = captured
            }
            return Local("local", outer).capture()
        }

        val leak: Outer? = null
        """)
        let unresolved = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0025")
        #expect(unresolved.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(unresolved.first?.message == "Unresolved type 'Outer'.")
    }

    @Test
    func infersLocalConstructorReferenceThroughGenericHigherOrderCall() throws {
        let ctx = try context("""
        open class Base<T>(val value: T)

        fun <T1, T2, R> apply(first: T1, second: T2, make: (T1, T2) -> R): R = make(first, second)

        fun <Outer> create(value: Outer): Base<Outer> {
            class Local<T>(item: T, val captured: Outer) : Base<T>(item)
            return apply(value, value, ::Local)
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct LocalClassVtableLayoutTests {
    /// A local `open`/`abstract` class must give its own methods vtable slots
    /// and grow `vtableSize`, and a local subclass' `override` must reuse the
    /// inherited slot. Without this, calls through a base-typed reference are
    /// lowered as direct calls to the base implementation.
    @Test
    func localOpenAndAbstractClassesGetVtableSlots() throws {
        let source = """
        package localvt

        fun main() {
            open class LBase(val b: Int) { open fun d() = "LBase$b"; fun plain() = 1 }
            class LDer : LBase(9) { override fun d() = "LDer" }
            abstract class Shape { abstract fun area(): Int }
            class Sq(val s: Int) : Shape() { override fun area() = s * s }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let interner = ctx.interner

        func localClass(_ name: String) throws -> SymbolID {
            try #require(symbols.symbols(ofKind: .class).first {
                symbols.symbol($0).map { interner.resolve($0.name) == name } ?? false
            })
        }
        func method(_ name: String, in owner: SymbolID) throws -> SymbolID {
            let ownerFQName = try #require(symbols.symbol(owner)).fqName
            return try #require(symbols.children(ofFQName: ownerFQName).first {
                guard let sym = symbols.symbol($0) else { return false }
                return sym.kind == .function && interner.resolve(sym.name) == name
            })
        }

        let base = try localClass("LBase")
        let derived = try localClass("LDer")
        let baseLayout = try #require(symbols.nominalLayout(for: base))
        let derivedLayout = try #require(symbols.nominalLayout(for: derived))
        let baseD = try method("d", in: base)
        let derivedD = try method("d", in: derived)
        let basePlain = try method("plain", in: base)

        let baseSlot = try #require(baseLayout.vtableSlots[baseD])
        #expect(baseLayout.vtableSlots[basePlain] != nil)
        #expect(baseLayout.vtableSlots[basePlain] != baseSlot)
        #expect(baseLayout.vtableSize >= 2)
        #expect(derivedLayout.vtableSlots[derivedD] == baseSlot)
        #expect(derivedLayout.vtableSize >= baseLayout.vtableSize)

        let shape = try localClass("Shape")
        let sq = try localClass("Sq")
        let shapeArea = try method("area", in: shape)
        let sqArea = try method("area", in: sq)
        let areaSlot = try #require(symbols.nominalLayout(for: shape)?.vtableSlots[shapeArea])
        #expect(symbols.nominalLayout(for: sq)?.vtableSlots[sqArea] == areaSlot)
    }
}
