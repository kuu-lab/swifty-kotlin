#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KIRBuildClassLoweringTests {
    @Test func testDelegatedGetterPreservesAccessorOnlyRuntimeBridge() throws {
        let ctx = try semaContext(from: """
        interface View { val size: Int get() = 0 }
        class Wrapped(delegate: View) : View by delegate
        """, includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("View.size"))
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
        sema.symbols.setExternalLinkName("__kk_list_size", for: getter)
        try BuildKIRPhase().run(ctx)
        let module = try #require(ctx.kir)
        let wrapped = try #require(ctx.symbol("Wrapped"))
        let forwardingProperty = try #require(sema.symbols.classDelegationForwardingPropertySymbols(forClass: wrapped).first)
        let forwardingGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: forwardingProperty)
        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwardingGetter })
        #expect(kirCalls(in: function.body).contains { $0.symbol == getter }, "\(function.body)")
        let bridgeCall = try #require(kirCalls(in: function.body).last { $0.symbol == getter })
        #expect(bridgeCall.result != nil)
        #expect(!function.body.contains { instruction in
            if case .virtualCall = instruction { return true }
            return false
        }, "A runtime accessor bridge must take precedence over the ordinary itable path")
    }

    @Test func testNestedGenericOverrideMatchingPreservesUnrelatedOverloads() throws {
        let ctx = try kirContext(from: """
        class Box<T>
        interface Input {
            fun <T> evaluate(value: Box<Box<T>>): Int = 1
        }
        class OverrideInput : Input {
            fun evaluate(value: String): Int = 2
            override fun <E> evaluate(value: Box<Box<E>>): Int = 3
        }
        class DefaultInput : Input {
            fun evaluate(value: String): Int = 4
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let method = ctx.interner.intern("evaluate")
        let input = ctx.interner.intern("Input")
        let interfaceMethod = try #require(sema.symbols.lookup(fqName: [input, method]))
        let overrideInput = ctx.interner.intern("OverrideInput")
        let overrideClass = try #require(sema.symbols.lookup(fqName: [overrideInput]))
        let overrideMethod = try #require(sema.symbols.lookupAll(fqName: [overrideInput, method]).first {
            sema.symbols.symbol($0)?.flags.contains(.overrideMember) == true
        })
        let defaultClass = try #require(ctx.symbol("DefaultInput"))

        #expect(kirFindOverrideMethod(for: interfaceMethod, in: overrideClass, sema: sema, interner: ctx.interner) == overrideMethod)
        #expect(kirFindOverrideMethod(for: interfaceMethod, in: defaultClass, sema: sema, interner: ctx.interner) == interfaceMethod)
    }

    @Test func testObjectDelegatedPropertyAccessUsesSynthesizedAccessors() throws {
        let ctx = try kirContext(from: """
        interface Parent { var value: Int }
        class Impl : Parent { override var value: Int = 7 }
        object Delegated : Parent by Impl() {
            fun localRead(): Int = value
            fun localWrite(newValue: Int) { value = newValue }
        }
        class Outer {
            class NestedClass { fun marker(): Int = 1 }
            interface NestedInterface { fun marker(): Int = 2 }
            object Nested : Parent by Impl() { fun marker(): Int = value }
            companion object : Parent by Impl()
        }
        fun main() {
            println(Delegated.value)
            println(Outer.Nested.value)
            println(Outer.value)
            Delegated.value = 8
            Outer.Nested.value = 9
            Outer.value = 10
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        let forwardingProperties = sema.symbols.allSymbols().filter {
            sema.symbols.classDelegationForwardingPropertyInfo(for: $0.id) != nil
        }
        let getterSymbols = Set(forwardingProperties.map {
            SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: $0.id)
        })
        let setterSymbols = Set(forwardingProperties.map {
            SyntheticSymbolScheme.propertySetterAccessorSymbol(for: $0.id)
        })
        let getters = kirCalls(in: main.body).compactMap(\.symbol).filter { getterSymbols.contains($0) }
        #expect(getters.count == 3, "Body: \(main.body)")
        let setters = kirCalls(in: main.body).compactMap(\.symbol).filter { setterSymbols.contains($0) }
        #expect(setters.count == 3)
        #expect(main.body.allSatisfy { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return true }
            return !forwardingProperties.contains { $0.name == callee }
        }, "Body: \(main.body)")
        #expect((getters + setters).allSatisfy { accessor in
            findAllKIRFunctions(in: module).contains { $0.symbol == accessor }
        })
        #expect(!forwardingProperties.isEmpty)
        for name in ["Outer.NestedClass.marker", "Outer.NestedInterface.marker", "Outer.Nested.marker"] {
            let marker = try #require(ctx.symbol(name))
            let functions = findAllKIRFunctions(in: module).filter { $0.symbol == marker }
            try #require(functions.count == 1)
            #expect(!functions[0].body.isEmpty)
        }
        let nestedMarker = try #require(ctx.symbol("Outer.Nested.marker"))
        let nestedBody = try #require(findAllKIRFunctions(in: module).first { $0.symbol == nestedMarker })
        #expect(kirCalls(in: nestedBody.body).contains { $0.symbol.map { getterSymbols.contains($0) } == true })
        for (functionName, accessorName) in [("localRead", "get"), ("localWrite", "set")] {
            let function = try findKIRFunction(named: functionName, in: module, interner: ctx.interner)
            let accessors = accessorName == "get" ? getterSymbols : setterSymbols
            #expect(kirCalls(in: function.body).contains {
                $0.symbol.map { accessors.contains($0) } == true
            })
        }
    }

    @Test func testBuildKIRPhaseThrowsInvalidInputWhenASTOrSemaMissing() {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)

        do {
            try BuildKIRPhase().run(ctx)
            Issue.record("Expected invalidInput, got no error")
        } catch let error as CompilerPipelineError {
            guard case let .invalidInput(message) = error else {
                Issue.record("Expected invalidInput, got: \(error)")
                return
            }
            #expect(message.contains("Sema phase did not run"))
        } catch {
            Issue.record("Expected CompilerPipelineError, got: \(error)")
        }
    }

    @Test(arguments: [false, true])
    func testBuildKIRPhaseEmitsWarningWhenNoFunctionsAreLowered(preexistingError: Bool) throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
        let astArena = ASTArena()
        let ast = ASTModule(
            files: [
                ASTFile(
                    fileID: FileID(rawValue: 0),
                    packageFQName: [],
                    imports: [],
                    topLevelDecls: [],
                    scriptBody: []
                ),
            ],
            arena: astArena,
            declarationCount: 0,
            tokenCount: 0
        )

        let setup = makeSemaModule()
        ctx.ast = ast
        ctx.sema = setup.ctx
        if preexistingError { ctx.diagnostics.error("KSWIFTK-TYPE-0001", "existing error", range: nil) }
        try BuildKIRPhase().run(ctx)

        let module = try #require(ctx.kir)
        #expect(module.functionCount == 0)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-KIR-0001" } == !preexistingError)
    }

    @Test func testBuildKIRPhaseProducesModuleForValidInput() throws {
        let ctx = try kirContext(from: "interface BuildKIRWarningProbeMarker {}\nfun answer(): Int = 42", includeStdlib: true)

        let module = try #require(ctx.kir)
        #expect(module.functionCount >= 1)
        #expect(module.arena.declarations.contains { if case .nominalType = $0 { return true }; return false })
        assertNoDiagnostic("KSWIFTK-KIR-0001", in: ctx)
    }

    @Test func testCompanionInitializerRegistersInterfaceMethods() throws {
        let ctx = try kirContext(from: """
        interface Factory<T> { fun create(): T }
        class Widget {
            companion object : Factory<Widget> {
                override fun create(): Widget = Widget()
            }
        }
        fun main() { val factory: Factory<Widget> = Widget; factory.create() }
        """, includeStdlib: true)

        let module = try #require(ctx.kir)
        #expect(findAllKIRFunctions(in: module).contains {
            ctx.interner.resolve($0.name).hasPrefix("__companion_init_")
        })
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func testCompanionInitializerDoesNotCallSyntheticAnyConstructor() throws {
        let source = """
        class Host {
            companion object {
                val answer: Int = 42
            }
        }
        fun main(): Int = Host.answer
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let companionInitializers = findAllKIRFunctions(in: module).filter { function in
            ctx.interner.resolve(function.name).hasPrefix("__companion_init_")
        }
        #expect(!companionInitializers.isEmpty, "Expected synthesized companion initializer")

        let hasSyntheticAnyConstructorCall = companionInitializers.contains { function in
            function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol,
                      sema.symbols.symbol(symbol)?.kind == .constructor,
                      let symbolInfo = sema.symbols.symbol(symbol)
                else {
                    return false
                }
                return symbolInfo.flags.contains(.synthetic)
                    && sema.symbols.parentSymbol(for: symbol) == sema.types.anyClassSymbol
            }
        }
        #expect(
            !hasSyntheticAnyConstructorCall,
            "Companion initializer must not call the body-less synthetic Any constructor"
        )
    }

    @Test(arguments: ["class", "interface"])
    func testStatelessCompanionHasOneSingletonAllocation(ownerKind: String) throws {
        let ctx = try kirContext(from: """
        interface TokenKey
        \(ownerKind) Host {
            companion object Key : TokenKey
        }
        fun main(): TokenKey = Host.Key
        """, includeStdlib: true)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let host = try #require(ctx.symbol("Host"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: host))
        #expect(sema.symbols.nominalLayout(for: companion)?.vtableSize == 0)
        let globals = module.arena.declarations.filter {
            if case let .global(global) = $0 { return global.symbol == companion }
            return false
        }
        #expect(globals.count == 1)
        let initializers = findAllKIRFunctions(in: module).filter { function in
            function.body.contains { instruction in
                if case let .storeGlobal(_, symbol) = instruction { return symbol == companion }
                return false
            }
        }
        #expect(initializers.count == 1)
    }

    @Test func testClassLoweringGeneratesConstructorDefaultStubForSecondaryConstructor() throws {
        let source = """
        class Box {
            constructor(value: Int = 7)
        }
        fun main() = Box()
        """

        let ctx = try kirContext(from: source, includeStdlib: false)

        let module = try #require(ctx.kir)
        let functionNames = findAllKIRFunctions(in: module).map { function in
            ctx.interner.resolve(function.name)
        }

        #expect(
            functionNames.contains(where: { $0.hasPrefix("Box") }),
            "Expected lowered Box constructor-related functions, got: \(functionNames)"
        )
    }

    @Test func testClassLoweringLowersSecondaryConstructorSuperDelegation() throws {
        let source = """
        open class Base(x: Int)
        class Child : Base {
            constructor() : super(1)
        }
        fun main() = Child()
        """

        let ctx = try kirContext(from: source, includeStdlib: false)

        let module = try #require(ctx.kir)
        let childConstructors = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.name == ctx.interner.intern("Child") ? function : nil
        }

        #expect(!childConstructors.isEmpty)
        let hasInitDelegationCall = childConstructors.contains { function in
            extractCallees(from: function.body, interner: ctx.interner).contains("<init>")
        }
        #expect(hasInitDelegationCall, "Expected <init> delegation call in Child constructors")
    }

    @Test func testClassLoweringLowersDelegatedPropertyInitializationPath() throws {
        let source = """
        import kotlin.reflect.KProperty

        class DelegateBox {
            operator fun provideDelegate(thisRef: Any?, property: KProperty<*>): DelegateBox = this
            operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = 1
        }

        class Owner {
            val value by DelegateBox()
        }

        fun main(): Int = Owner().value
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let ownerConstructor = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.name == ctx.interner.intern("Owner") ? function : nil
        }.first

        let body = try #require(ownerConstructor?.body)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("DelegateBox"), "Expected delegate constructor call, got: \(callees)")
    }

    @Test func testClassLoweringEmitsDelegationForwarderEvenWithNoDispatchTargets() throws {
        let source = """
        interface EventSink {
            fun send(message: String): Int
        }

        class Box(delegate: EventSink) : EventSink by delegate

        fun main(): Int = 0
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)

        let forwardingFunctions = findAllKIRFunctions(in: module).filter {
            !kirCalls(to: .arrayGet, in: $0.body, interner: ctx.interner).isEmpty
        }

        #expect(forwardingFunctions.count == 1, "Expected one delegation forwarder with no dispatch target match")

        let forwardingBody = forwardingFunctions[0].body
        try assertDelegationBranchShape(in: forwardingBody, returnsUnit: false)
        #expect(kirCalls(to: .abortUnreachable, in: forwardingBody, interner: ctx.interner).isEmpty)
        #expect(forwardingBody.contains { instruction in
            guard case let .virtualCall(_, callee, _, arguments, _, _, _, dispatch) = instruction,
                  case .itableDynamic = dispatch
            else { return false }
            return ctx.interner.resolve(callee) == "send" && arguments.count == 1
        }, "A downstream implementation must remain callable without a compile-time dispatch target.")
    }

    @Test func testClassLoweringResolvesDelegationDispatchByExactSignature() throws {
        let source = """
        interface ComparableInput {
            fun evaluate(value: Int): Int
        }

        class OverloadedSink : ComparableInput {
            fun evaluate(value: String): Int = 0
            override fun evaluate(value: Int): Int = 10
        }

        class Box(delegate: ComparableInput) : ComparableInput by delegate

        fun main(): Int = Box(OverloadedSink()).evaluate(1)
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)

        let sema = try #require(ctx.sema)
        let box = try #require(ctx.symbol("Box"))
        let forwarderSymbol = try #require(sema.symbols.classDelegationForwardingMethodSymbols(forClass: box).first)
        let forwarderFunction = findAllKIRFunctions(in: module).first { $0.symbol == forwarderSymbol }

        let forwardingBody = try #require(
            forwarderFunction,
            "Expected delegation forwarder for ComparableInput.evaluate()"
        ).body
        let delegateCallSymbols = delegationTargetSymbols(
            in: forwardingBody,
            interner: ctx.interner
        )

        let nonSyntheticOverrideCalls = delegateCallSymbols.compactMap { symbol -> SymbolID? in
            guard let signatureSymbol = ctx.sema?.symbols.symbol(symbol),
                  signatureSymbol.flags.contains(.overrideMember),
                  !signatureSymbol.flags.contains(.synthetic)
            else {
                return nil
            }
            return symbol
        }

        #expect(
            nonSyntheticOverrideCalls.isEmpty == false,
            "Expected delegation forwarder to call non-synthetic override target for ComparableInput.evaluate, got: \(delegateCallSymbols)"
        )
        #expect(
            delegateCallSymbols.allSatisfy { symbol in
                guard let signatureSymbol = ctx.sema?.symbols.symbol(symbol) else {
                    return false
                }
                return !signatureSymbol.flags.contains(.synthetic)
                    || ctx.sema?.symbols.classDelegationForwardingMethodInfo(for: symbol) != nil
            },
            "Expected delegation dispatch targets to be source implementations or registered forwarders, got: \(delegateCallSymbols)"
        )
    }

    @Test(arguments: [false, true])
    func testClassDelegationDispatchIncludesAnonymousOverrides(hasDefault: Bool) throws {
        let source = """
        interface Input {
            fun evaluate(value: Int): Int \(hasDefault ? "= 1" : "")
        }
        class Box(delegate: Input) : Input by delegate
        fun main(): Int {
            val offset = 7
            val input = object : Input {
                fun evaluate(value: String): Int = 0
                override fun evaluate(value: Int): Int = offset + value
            }
            return Box(input).evaluate(2)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let boxSymbol = try #require(ctx.symbol("Box"))
        let forwardingSymbol = try #require(
            sema.symbols.classDelegationForwardingMethodSymbols(forClass: boxSymbol).first
        )
        let forwarder = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwardingSymbol })
        let declaredMembers = sema.bindings.declSymbols.values.compactMap { sema.symbols.symbol($0) }.filter {
            $0.kind == .function && $0.flags.contains(.synthetic)
                && $0.name == ctx.interner.intern("evaluate")
        }
        let override = try #require(declaredMembers.first { $0.flags.contains(.overrideMember) })
        let overload = try #require(declaredMembers.first { !$0.flags.contains(.overrideMember) })
        let targets = delegationTargetSymbols(in: forwarder.body, interner: ctx.interner)

        #expect(targets.contains(override.id))
        #expect(!targets.contains(overload.id))
        try assertDelegationTargetsUseStoredDelegate(in: forwarder.body, interner: ctx.interner)
        try assertDelegationBranchShape(in: forwarder.body, returnsUnit: false)
    }

    @Test func testClassDelegationDispatchIncludesAnonymousPropertyAccessors() throws {
        let source = """
        interface Input {
            val answer: Int get() = 1
            var count: Int
        }
        class Box(delegate: Input) : Input by delegate
        fun main(): Int {
            val input = object : Input {
                override val answer: Int get() = 7
                override var count: Int = 2
            }
            val box = Box(input)
            box.count = 9
            return box.answer + box.count
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let boxSymbol = try #require(ctx.symbol("Box"))
        let forwardingProperties = sema.symbols.classDelegationForwardingPropertySymbols(forClass: boxSymbol)
        let inputSymbol = try #require(ctx.symbol("Input"))
        let declaredProperties = sema.bindings.declSymbols.values.filter {
            guard sema.bindings.isObjectLiteralPropertySymbol($0),
                  let owner = sema.symbols.parentSymbol(for: $0)
            else {
                return false
            }
            return sema.symbols.directSupertypes(for: owner).contains(inputSymbol)
        }
        #expect(declaredProperties.count == 2)

        for property in declaredProperties {
            let propertySymbol = try #require(sema.symbols.symbol(property))
            let forwardingProperty = try #require(forwardingProperties.first {
                sema.symbols.symbol($0)?.name == propertySymbol.name
            })
            var accessorPairs = [(
                SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: forwardingProperty),
                SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            )]
            if propertySymbol.flags.contains(.mutable) {
                accessorPairs.append((
                    SyntheticSymbolScheme.propertySetterAccessorSymbol(for: forwardingProperty),
                    SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
                ))
            }
            for (forwardingAccessor, declaredAccessor) in accessorPairs {
                let forwarder = try #require(findAllKIRFunctions(in: module).first {
                    $0.symbol == forwardingAccessor
                })
                let targets = delegationTargetSymbols(in: forwarder.body, interner: ctx.interner)
                #expect(targets.contains(declaredAccessor))
                try assertDelegationTargetsUseStoredDelegate(in: forwarder.body, interner: ctx.interner)
                try assertDelegationBranchShape(
                    in: forwarder.body, returnsUnit: forwarder.returnType == sema.types.unitType
                )
            }
        }
    }

    @Test(arguments: [false, true])
    func testInheritedGenericMethodMatchesNestedProjectedTypeParameters(covariant: Bool) throws {
        let source = """
        class Payload<\(covariant ? "out " : "")K, V>
        interface Sink<K, V> {
            fun accept(payload: Payload<out K, V>)
        }
        open class BaseSink<K, V> : Sink<K, V> {
            override fun accept(payload: Payload<\(covariant ? "" : "out ")K, V>) {}
        }
        class StringSink : BaseSink<String, Int>()
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceMethod = try #require(ctx.symbol("Sink.accept"))
        let inheritedMethod = try #require(ctx.symbol("BaseSink.accept"))
        let nominalSymbol = try #require(ctx.symbol("StringSink"))
        #expect(kirFindOverrideMethod(
            for: interfaceMethod,
            in: nominalSymbol,
            sema: sema,
            interner: ctx.interner
        ) == inheritedMethod)
    }

    @Test func testIncompatibleNestedGenericArgumentsDoNotMatch() throws {
        let source = """
        class Payload<T>
        interface Sink {
            fun accept(payload: Payload<String>)
        }
        class IntSink {
            fun accept(payload: Payload<Int>) {}
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceMethod = try #require(ctx.symbol("Sink.accept"))
        let nominalSymbol = try #require(ctx.symbol("IntSink"))
        #expect(kirFindOverrideMethod(
            for: interfaceMethod,
            in: nominalSymbol,
            sema: sema,
            interner: ctx.interner
        ) == nil)
    }

    @Test func testMapInterfaceDelegationResolvesDirectMembersAndMapDispatch() throws {
        let source = """
        class CustomMap : Map<String, Int> by mapOf("k" to 1)

        fun readMap(map: Map<String, Int>): Int {
            val value = map["k"] ?: 0
            return map.keys.size + value + if (map.isEmpty()) 1 else 0
        }

        fun main(): Int {
            val m = CustomMap()
            return readMap(m) + (m["k"] ?: 0)
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: true)

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let classSymbol = try #require(
            ctx.symbol("CustomMap")
        )

        let forwardingMethodNames = sema.symbols
            .classDelegationForwardingMethodSymbols(forClass: classSymbol)
            .compactMap { sema.symbols.symbol($0)?.name }
            .map(ctx.interner.resolve)
        #expect(forwardingMethodNames.contains("isEmpty"))
        #expect(forwardingMethodNames.contains("get"))

        let forwardingPropertyNames = sema.symbols
            .classDelegationForwardingPropertySymbols(forClass: classSymbol)
            .compactMap { sema.symbols.symbol($0)?.name }
            .map(ctx.interner.resolve)
        for propertyName in ["entries", "keys", "size", "values"] {
            #expect(forwardingPropertyNames.contains(propertyName))
        }

        let main = try findKIRFunction(named: "main", in: module, interner: ctx.interner)
        #expect(extractCallees(from: main.body, interner: ctx.interner).contains("get"))
    }

    private func assertDelegationBranchShape(
        in body: [KIRInstruction], returnsUnit: Bool
    ) throws {
        let branchLabels = body.compactMap { instruction -> Int32? in
            if case let .jumpIfEqual(_, _, target) = instruction { return target }
            return nil
        }
        let labels = body.compactMap { instruction -> Int32? in
            if case let .label(label) = instruction { return label }
            return nil
        }
        try #require(labels.count == branchLabels.count + 2)
        #expect(Array(labels.dropLast(2)) == branchLabels)
        #expect(Set(labels).count == labels.count)
        try #require(body.count >= 4)
        let endLabel = try #require(labels.last)
        guard case let .jump(jumpTarget) = body[body.count - 4],
              case let .label(returnLabel) = body[body.count - 3],
              case .endBlock = body[body.count - 1]
        else {
            Issue.record("Expected delegation jump, label, return, endBlock tail")
            return
        }
        #expect(jumpTarget == endLabel)
        #expect(returnLabel == endLabel)
        switch (returnsUnit, body[body.count - 2]) {
        case (true, .returnUnit), (false, .returnValue): break
        default: Issue.record("Delegation result slot must match the return type")
        }
    }

    private func assertDelegationTargetsUseStoredDelegate(
        in body: [KIRInstruction],
        interner: StringInterner
    ) throws {
        let delegate = try #require(
            kirCalls(to: .arrayGet, in: body, interner: interner).compactMap(\.result).first
        )
        let targets = Set(delegationTargetSymbols(in: body, interner: interner))
        #expect(!targets.isEmpty)
        for call in kirCalls(in: body) {
            guard let symbol = call.symbol, targets.contains(symbol)
            else { continue }
            #expect(call.arguments.first == delegate)
        }
    }

    private func delegationTargetSymbols(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [SymbolID] {
        let runtimeTargets = Set([KIRRuntimeFunction.arrayGet, .objectTypeID, .abortUnreachable].map {
            $0.name(in: interner)
        })
        return kirCalls(in: body).filter { !runtimeTargets.contains($0.callee) }.compactMap(\.symbol)
    }
}
#endif
