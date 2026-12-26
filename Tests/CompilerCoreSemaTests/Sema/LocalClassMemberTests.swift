@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalClassInterfaceDelegationTests {
    @Test
    func localClassDelegationSatisfiesInheritedAbstractMembers() throws {
        let ctx = try semaContext(from: """
        interface Callback { fun foo() }
        interface SuccessCallback<in T> { fun onSuccess(value: T) }
        interface MaybeCallbacks<in T> : SuccessCallback<T>, Callback
        interface Disposable
        interface Observer<in T> { fun onSubscribe(disposable: Disposable) }
        interface MaybeObserver<in T> : Observer<T>, MaybeCallbacks<T>

        fun <T> original(emitter: MaybeCallbacks<T>) {
            class OuterLocal<U> : MaybeObserver<T>, Callback by emitter {
                override fun onSubscribe(disposable: Disposable) {}
                override fun onSuccess(value: T) {
                    class InnerLocal : MaybeObserver<T>, Observer<T> by this, MaybeCallbacks<T> by emitter {}
                }
            }
        }

        interface P { fun f(): String }
        interface Parent<T> { fun read(): T }
        interface Child<T> : Parent<T>
        interface Required { fun missing(): Int }
        object Delegate : P { override fun f() = "OK" }
        object ParentDelegate : Child<String> { override fun read() = "value" }

        fun call(): String {
            val delegate = Delegate
            class DelegatingLocal : P by delegate, Child<String> by ParentDelegate
            return DelegatingLocal().f() + DelegatingLocal().read()
        }

        fun explicitOverride(delegate: P): String {
            class ExplicitLocal : P by delegate { override fun f() = "override" }
            return ExplicitLocal().f()
        }

        fun incomplete(delegate: P) {
            class Partial : P by delegate, Required
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-ABSTRACT", atLeast: true)], includeStdlib: true)

        let abstractErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-ABSTRACT")
        #expect(abstractErrors.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(abstractErrors.first?.message.contains("missing") == true)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func localClass(named name: String) -> (DeclID, ClassDecl, SymbolID)? {
            for declID in ast.arena.exprs.compactMap({ expr -> DeclID? in
                guard case let .localNominalDecl(declID, _) = expr else { return nil }
                return declID
            }) {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl,
                      ctx.interner.resolve(classDecl.name) == name,
                      let symbol = sema.bindings.declSymbols[declID]
                else {
                    continue
                }
                return (declID, classDecl, symbol)
            }
            return nil
        }

        for (name, expectedDelegations, expectedForwarders) in [
            ("OuterLocal", 1, 1),
            ("InnerLocal", 2, 3),
            ("DelegatingLocal", 2, 2),
            ("ExplicitLocal", 1, 0),
            ("Partial", 1, 1),
        ] {
            let (_, classDecl, symbol) = try #require(localClass(named: name))
            let interfaces = sema.symbols.delegatedInterfaces(forClass: symbol)
            #expect(interfaces.count == expectedDelegations, "\(name): \(interfaces)")
            #expect(
                sema.symbols.classDelegationForwardingMethodSymbols(forClass: symbol).count == expectedForwarders,
                "\(name)"
            )
            for entry in classDecl.superTypeEntries where entry.delegateExpression != nil {
                let interface = try #require(interfaces.first {
                    sema.symbols.classDelegationExpr(forClass: symbol, interface: $0) == entry.delegateExpression
                })
                let field = try #require(sema.symbols.classDelegationField(forClass: symbol, interface: interface))
                #expect(sema.bindings.exprType(for: try #require(entry.delegateExpression)) != nil)
                #expect(sema.symbols.nominalLayout(for: symbol)?.fieldOffsets[field] != nil)
            }
        }

        #expect(ctx.errorDiagnostics.count == 1)
    }
}

@Suite
struct LocalClassPrimitiveVarargPropertyTests {
    private func check(_ source: String, fromSource: Bool) throws -> CompilationContext {
        if !fromSource { TestStdlibCache.shared.prepare() }
        let context = makeContextFromSources([
            source,
            "package shadowed\nclass Int",
        ], includeStdlib: true, allowDefaultStdlibLibrary: !fromSource)
        if fromSource {
            #expect(context.options.stdlibLibraryPath == nil && context.options.includeStdlib)
        } else {
            _ = try #require(context.options.stdlibLibraryPath)
        }
        try runSema(context)
        #expect(context.errorDiagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
        return context
    }

    @Test
    func primitiveAliasesAndReferenceControlsRetainTheirArrayTypes() throws {
        let primitives = ["Boolean", "Byte", "Short", "Int", "Long", "Char", "Float", "Double",
                          "UByte", "UShort", "UInt", "ULong"]
        let declarations = primitives.map { type in
            "class \(type)Holder(vararg val values: \(type)) { fun read(): \(type)Array = values }"
        }.joined(separator: "\n")
        let context = try check("""
        @file:OptIn(ExperimentalUnsignedTypes::class)
        import shadowed.Int as UserInt
        typealias Count = Int
        typealias Tag = ULong
        fun host() {
            \(declarations)
            class Aliased(vararg var counts: Count) {
                constructor(text: String) : this()
                fun read(): IntArray = counts
            }
            class UnsignedAlias(vararg val tags: Tag) { fun read(): ULongArray = tags }
            class References(vararg val words: String) { fun read(): Array<out String> = words }
            class Nullable(vararg val numbers: Int?) { fun read(): Array<out Int?> = numbers }
            class NullableUnsigned(vararg val tags: ULong?) { fun read(): Array<out ULong?> = tags }
            class Nominal(vararg val values: UserInt) { fun read(): Array<out UserInt> = values }
        }
        """, fromSource: false)
        let sema = try #require(context.sema)
        let expected = Dictionary(uniqueKeysWithValues: primitives.map { ($0 + "Holder", $0 + "Array") })
            .merging(["Aliased": "IntArray", "UnsignedAlias": "ULongArray", "References": "Array",
                      "Nullable": "Array", "NullableUnsigned": "Array", "Nominal": "Array"]) { _, new in new }
        for (ownerName, arrayName) in expected {
            let owner = try #require(sema.symbols.allSymbols().first {
                $0.kind == .class && context.interner.resolve($0.name) == ownerName
            })
            let property = try #require(sema.symbols.allSymbols().first {
                $0.kind == .property && sema.symbols.parentSymbol(for: $0.id) == owner.id
            })
            let type = try #require(sema.symbols.propertyType(for: property.id))
            guard case let .classType(array) = sema.types.kind(of: type) else {
                Issue.record("Expected array property for \(ownerName)")
                continue
            }
            #expect(context.interner.resolve(sema.symbols.symbol(array.classSymbol)?.name ?? owner.name) == arrayName)
            #expect(array.args.count == (arrayName == "Array" ? 1 : 0))
            if ownerName == "Nominal" {
                let classifier = try #require(sema.symbols.lookup(fqName: ["shadowed", "Int"].map(context.interner.intern)))
                let element = sema.types.make(.classType(ClassType(classSymbol: classifier)))
                #expect(array.args == [.out(element)])
            }
            if arrayName != "Array" {
                let constructor = try #require(sema.symbols.allSymbols().first {
                    $0.kind == .constructor && sema.symbols.parentSymbol(for: $0.id) == owner.id
                        && sema.symbols.functionSignature(for: $0.id)?.valueParameterIsVararg.first == true
                })
                let signature = try #require(sema.symbols.functionSignature(for: constructor.id))
                #expect(signature.valueParameterIsVararg == [true])
                guard case .primitive(_, .nonNull) = sema.types.kind(of: signature.parameterTypes[0]) else {
                    Issue.record("The constructor signature must retain its primitive element type")
                    continue
                }
            }
        }
        #expect(context.diagnostics.diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func primitivePropertyCannotBeUsedAsAGenericArray() throws {
        TestStdlibCache.shared.prepare()
        let context = makeContextFromSource("""
        fun host() {
            class Holder(vararg val values: Int)
            val wrong: Array<out Int> = Holder(1).values
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try #require(context.options.stdlibLibraryPath)
        try runSema(context)
        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "\(context.diagnostics.diagnostics)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0468", "\(errors)")
        #expect(errors.first?.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line == 3 } == true)
    }

    @Test
    func unsignedVarargConsentMatrix() throws {
        let cases = [("", 1), ("property:OptIn", 1), ("OptIn", 0), ("param:OptIn", 0), ("file:OptIn", 0)]
        let sources = cases.enumerated().map { index, entry in
            let annotation = entry.0
            let consent = annotation.isEmpty || annotation == "file:OptIn"
                ? "" : "@\(annotation)(ExperimentalUnsignedTypes::class) "
            let fileConsent = annotation == "file:OptIn" ? "@file:OptIn(ExperimentalUnsignedTypes::class)\n" : ""
            return """
            \(fileConsent)package consentprobe\(index)
            fun host() {
                class Holder(\(consent)vararg val tags: ULong)
            }
            """
        }
        TestStdlibCache.shared.prepare()
        let context = makeContextFromSources(sources, includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try #require(context.options.stdlibLibraryPath)
        try runSema(context)
        #expect(context.errorDiagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnostics.diagnostics.count == 2, "\(context.diagnostics.diagnostics)")
        for (index, entry) in cases.enumerated() {
            let file = try #require(context.sourceManager.fileID(forPath: context.options.inputs[index]))
            let diagnostics = context.diagnostics.diagnostics.filter { $0.primaryRange?.start.file == file }
            #expect(diagnostics.count == entry.1, "\(entry.0): \(diagnostics)")
            #expect(diagnostics.allSatisfy {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
                    && $0.message.contains("kotlin.ExperimentalUnsignedTypes")
                    && $0.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line == 3 } == true
            }, "\(diagnostics)")
        }
    }
}

@Suite
struct LocalClassGenericCallInferenceTests {
    @Test
    func localClassIsInferredAsGenericCallTypeArgument() throws {
        let source = """
        fun <T> identity(value: T): T = value

        fun box(): Any {
            class Local
            return identity(Local())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let identityCall = try #require(sema.bindings.callBindings.values.first { binding in
            guard let function = sema.symbols.symbol(binding.chosenCallee) else {
                return false
            }
            return ctx.interner.resolve(function.name) == "identity"
        })
        let inferredType = try #require(identityCall.substitutedTypeArguments.first)
        guard case let .classType(classType) = sema.types.kind(of: inferredType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected identity to infer the local class as its type argument.")
            return
        }
        #expect(ctx.interner.resolve(classSymbol.name) == "Local")
    }
}

@Suite
struct LocalDataClassTests {
    @Test
    func testExplicitComponentNCallsAreVisible() throws {
        let source = """
        fun main() {
            data class Local(val i: Int, val text: String)
            val value = Local(1, "a")
            println(value.component1())
            println(value.component2())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Local")
        })
        for name in ["component1", "component2"] {
            let component = try #require(sema.symbols.lookupAll(
                fqName: owner.fqName + [ctx.interner.intern(name)]
            ).compactMap { sema.symbols.symbol($0) }.first { $0.kind == .function })
            #expect(component.visibility == .public, "\(name) should be public on a local data class")
        }
    }

    @Test
    func testSyntheticHeadersAndConstructorProperties() throws {
        let source = """
        fun main() {
            data class Local(val i: Int) { val extra = 9 }
            val value = Local(1).copy(i = 2)
            val (i) = value
            println(value.toString())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.name == ctx.interner.intern("Local")
        })
        #expect(owner.flags.contains(.dataType))
        for name in ["equals", "hashCode", "toString", "copy", "component1"] {
            let members = sema.symbols.lookupAll(fqName: owner.fqName + [ctx.interner.intern(name)])
                .compactMap { sema.symbols.symbol($0) }.filter { $0.kind == .function }
            #expect(members.count == 1, "\(name): expected one synthetic member")
            #expect(members.first?.flags.contains(.synthetic) == true)
        }
        let property = try #require(sema.symbols.lookup(fqName: owner.fqName + [ctx.interner.intern("i")]))
        #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == false)
        #expect(sema.symbols.nominalLayout(for: owner.id)?.fieldOffsets[property] != nil)
    }
}

@Suite
struct LocalOperatorDelegateTests {
    private func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [false, true])
    func localOperatorIsSelectedOverOuterExtension(includeOuter: Bool) throws {
        let outer = includeOuter
            ? "operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 1"
            : ""
        let ctx = makeContext("""
        import kotlin.reflect.KProperty
        class ValueDelegate
        \(outer)
        fun main() {
            operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 2
            val answer by ValueDelegate()
            val result: Int = answer
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localIndex = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let localID = ExprID(rawValue: Int32(localIndex))
        let local = try #require(sema.bindings.identifierSymbol(for: localID))
        #expect(ast.arena.isOperatorFunction(localID))
        #expect(sema.symbols.symbol(local)?.flags.contains(.operatorFunction) == true)
        let propertyIndex = try #require(ast.arena.exprs.indices.first {
            if case let .localDecl(name, _, _, _, isDelegated, _, _) = ast.arena.exprs[$0] {
                return isDelegated && name == ctx.interner.intern("answer")
            }
            return false
        })
        let propertyID = ExprID(rawValue: Int32(propertyIndex))
        let property = try #require(sema.bindings.identifierSymbol(for: propertyID))
        #expect(sema.symbols.delegateGetValueSymbol(for: property) == local)
    }

    @Test
    func nonOperatorIsAcceptedAsOrdinaryCall() throws {
        let ctx = makeContext("""
        import kotlin.reflect.KProperty
        class ValueDelegate
        fun probe(property: KProperty<*>) {
            fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 4
            val result: Int = ValueDelegate().getValue(null, property)
        }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localIndex = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let localID = ExprID(rawValue: Int32(localIndex))
        let local = try #require(sema.bindings.identifierSymbol(for: localID))
        #expect(!ast.arena.isOperatorFunction(localID))
        #expect(sema.symbols.symbol(local)?.flags.contains(.operatorFunction) == false)
        let callIndex = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] {
                return name == ctx.interner.intern("getValue")
            }
            return false
        })
        let call = ExprID(rawValue: Int32(callIndex))
        #expect(sema.bindings.identifierSymbol(for: call) == local)
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
    }

    @Test
    func nonOperatorIsRejectedAsDelegate() throws {
        let ctx = makeContext("""
        import kotlin.reflect.KProperty
        class ValueDelegate
        fun probe(property: KProperty<*>) {
            fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 4
            val result: Int = ValueDelegate().getValue(null, property)
            val answer by ValueDelegate()
        }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0103")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localIndex = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let localID = ExprID(rawValue: Int32(localIndex))
        let local = try #require(sema.bindings.identifierSymbol(for: localID))
        #expect(!ast.arena.isOperatorFunction(localID))
        #expect(sema.symbols.symbol(local)?.flags.contains(.operatorFunction) == false)
    }
}

@Suite
struct LocalNominalCaptureOwnershipIndexTests {
    @Test
    func registeredImmutablePropertiesMatchStorageScanAfterReparentingAndFlagChanges() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        func define(_ name: String, kind: SymbolKind, flags: SymbolFlags = []) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: kind, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public, flags: flags)
        }
        let owner = define("Owner", kind: .class)
        let inherited = define("Inherited", kind: .class)
        let unrelated = define("Unrelated", kind: .class)
        let interface = define("Interface", kind: .interface)
        let captured = define("captured", kind: .property)
        let mutable = define("mutable", kind: .property, flags: [.mutable])
        let inheritedProperty = define("inheritedProperty", kind: .property)
        let unrelatedProperty = define("unrelatedProperty", kind: .property)
        let interfaceProperty = define("interfaceProperty", kind: .property)
        let method = define("method", kind: .function)
        for (child, parent) in [(captured, owner), (mutable, owner), (inheritedProperty, inherited),
                                (unrelatedProperty, unrelated), (interfaceProperty, interface), (method, owner)] {
            symbols.setParentSymbol(parent, for: child)
        }
        let owners: Set<SymbolID> = [owner, inherited, interface]
        func check(_ expected: Set<SymbolID>) {
            let scan = Set(symbols.allSymbols().compactMap { symbol -> SymbolID? in
                guard symbol.kind == .property,
                      let parent = symbols.parentSymbolIfKnown(for: symbol.id),
                      owners.contains(parent), symbols.symbol(parent)?.kind == .class,
                      !symbol.flags.contains(.mutable) else { return nil }
                return symbol.id
            })
            #expect(scan == expected)
            #expect(symbols.registeredImmutableClassProperties(ownedBy: owners) == scan)
        }
        check([captured, inheritedProperty])
        symbols.setParentSymbol(unrelated, for: captured)
        symbols.removeFlags(.mutable, for: mutable)
        symbols.setParentSymbol(owner, for: unrelatedProperty)
        check([mutable, inheritedProperty, unrelatedProperty])
        #expect(symbols.registeredImmutableClassProperties(ownedBy: []).isEmpty)
    }
}
