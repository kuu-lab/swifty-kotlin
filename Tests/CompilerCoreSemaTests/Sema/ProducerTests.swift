@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

// Scratch proposal only. Not type-checked or executed.
#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ProducerSetterMetadataRoundTripTests {
    // Use the actual producer layout and MetadataEncoder, not fabricated
    // public-property-key metadata. Both wire encodings must import it.
    @Test(arguments: [false, true], [false, true])
    func actualProducerStorageSurvivesExportAndConsumerWrites(
        includeNonPublic: Bool, indexed: Bool
    ) throws {
        let producer = try kirContext(from: """
        package fixture
        open class Base {
            var inherited: Int = 1
                set(v) { field = v * 2 }
            private var baseHidden: Int = 0
                set(v) { field = v }
        }
        class Box : Base() {
            var value: Int = 0
                set(v) { field = v * 2 }
            var optional: Int? = null
                set(v) { field = v }
            var plain: Int = 0
            val computed: Int get() = 42
            val storedGetter: Int = 2
                get() = field + 1
            internal var internalValue: Int = 1
                set(v) { field = v }
            private var hidden: Int = 1
                set(v) { field = v }
        }
        """, moduleName: "SetterProducer", includeStdlib: true)
        #expect(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let producerModule = try #require(producer.kir)
        let emittedFunctions = Set(producerModule.arena.declarations.compactMap { declaration -> SymbolID? in
            if case let .function(function) = declaration { return function.symbol }
            return nil
        })
        var links: [SymbolID: String] = [:]
        for property in producerSema.symbols.allSymbols() where property.kind == .property {
            let fqName = property.fqName.map(producer.interner.resolve).joined(separator: ".")
            guard fqName.hasPrefix("fixture.") else { continue }
            let getter = producerSema.symbols.extensionPropertyGetterAccessor(for: property.id)
                ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property.id)
            let setter = producerSema.symbols.extensionPropertySetterAccessor(for: property.id)
                ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property.id)
            // Do not invent default getters: only functions emitted by the
            // real producer may have external links in this metadata-only test.
            if emittedFunctions.contains(getter) { links[getter] = fqName.replacingOccurrences(of: ".", with: "_") + "_get" }
            if emittedFunctions.contains(setter) { links[setter] = fqName.replacingOccurrences(of: ".", with: "_") + "_set" }
        }
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: producerSema.symbols, types: producerSema.types,
            moduleName: "SetterProducer", interner: producer.interner,
            functionLinkNames: links, includeNonPublic: includeNonPublic
        ).filter { $0.fqName.hasPrefix("fixture.") }

        for ownerName in ["Base", "Box"] {
            let owner = try #require(producerSema.symbols.lookup(
                fqName: ["fixture", ownerName].map(producer.interner.intern)
            ))
            let layout = try #require(producerSema.symbols.nominalLayout(for: owner))
            let record = try #require(records.first { $0.fqName == "fixture." + ownerName })
            let offsets = try decodeOffsets(record.fieldOffsets)
            #expect(record.declaredFieldCount == layout.instanceFieldCount)
            #expect(record.declaredInstanceSizeWords == layout.instanceSizeWords)
            #expect(offsets.count <= layout.instanceFieldCount)
            #expect(Set(offsets.values).count == offsets.count)
            #expect(!offsets.keys.contains { $0.contains(".$backing_") })
        }
        let producerValue = try #require(producerSema.symbols.lookup(
            fqName: ["fixture", "Box", "value"].map(producer.interner.intern)
        ))
        let producerValueField = try #require(producerSema.symbols.backingFieldSymbol(for: producerValue))
        let producerBox = try #require(producerSema.symbols.parentSymbol(for: producerValue))
        let producerBoxLayout = try #require(producerSema.symbols.nominalLayout(for: producerBox))
        let valueOffset = try #require(producerBoxLayout.fieldOffsets[producerValueField])
        #expect(producerBoxLayout.fieldOffsets[producerValue] == nil,
                "The real source layout must still use its backing-field key")
        let boxRecord = try #require(records.first { $0.fqName == "fixture.Box" })
        let boxOffsets = try decodeOffsets(boxRecord.fieldOffsets)
        #expect(boxOffsets["fixture.Box.value"] == valueOffset)
        #expect(boxOffsets["fixture.Base.inherited"] != nil)
        #expect(boxOffsets["fixture.Box.storedGetter"] != nil)
        #expect(boxOffsets["fixture.Box.computed"] == nil,
                "Computed getter-only properties must not acquire storage")
        let valueRecord = try #require(records.first { $0.fqName == "fixture.Box.value" })
        #expect(valueRecord.propertyGetterExternalLinkName == nil)
        #expect(valueRecord.propertySetterExternalLinkName == "fixture_Box_value_set")
        for (name, visibility) in [("hidden", Visibility.private), ("internalValue", Visibility.internal)] {
            let record = records.first { $0.fqName == "fixture.Box." + name }
            #expect((record != nil) == includeNonPublic)
            if includeNonPublic { #expect(record?.visibility == visibility) }
        }
        let backingSymbol = try #require(producerSema.symbols.symbol(producerValueField))
        let backingName = backingSymbol.fqName.map(producer.interner.resolve).joined(separator: ".")
        #expect(records.contains { $0.fqName == backingName } == includeNonPublic,
                "Private backing records retain the existing visibility policy")

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = """
        {"formatVersion":1,"moduleName":"SetterProducer","metadata":"metadata.bin"}
        """
        try manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let metadata = indexed ? encoder.serializeIndexed(records) : encoder.serialize(records)
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let consumerSource = """
        fun fixture.Box.bare() { value += 1; value--; optional = null; inherited += 1; plain += 1 }
        fun fixture.Box.read(): Int = value
        fun fixture.Box.readOptional(): Int? = optional
        fun fixture.Box.computedRead(): Int = computed
        fun fixture.Box.storedGetterRead(): Int = storedGetter
        """
        try withTemporaryFile(contents: consumerSource) { path in
            let consumer = makeCompilationContext(
                inputs: [path], moduleName: "SetterConsumer", searchPaths: [directory.path],
                                                              includeStdlib: true
            )
            try runToKIR(consumer)
            #expect(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
            let sema = try #require(consumer.sema)
            let module = try #require(consumer.kir)
            let body = try findKIRFunctionBody(named: "bare", in: module, interner: consumer.interner)
            for (ownerName, propertyName, expectedCalls) in [("Box", "value", 2), ("Box", "optional", 1), ("Base", "inherited", 1)] {
                let property = try #require(sema.symbols.lookup(
                    fqName: ["fixture", ownerName, propertyName].map(consumer.interner.intern)
                ))
                let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
                let owner = try #require(sema.symbols.parentSymbol(for: property))
                let layout = try #require(sema.symbols.nominalLayout(for: owner))
                #expect(layout.fieldOffsets[property] != nil,
                        "The consumer must read stored properties by their exported property keys")
                #expect(countCalls(to: setter, in: body) == expectedCalls)
            }
            let importedPlain = try #require(consumer.symbol("fixture.Box.plain"))
            #expect(sema.symbols.extensionPropertySetterAccessor(for: importedPlain) == nil)
            #expect(body.contains { instruction in
                if case let .call(_, callee, _, _, _, _, _, _) = instruction {
                    return consumer.interner.resolve(callee) == "kk_array_set"
                }
                return false
            }, "The default stored var must retain direct storage writes")
            for ownerName in ["Base", "Box"] {
                let importedOwner = try #require(sema.symbols.lookup(
                    fqName: ["fixture", ownerName].map(consumer.interner.intern)
                ))
                let importedLayout = try #require(sema.symbols.nominalLayout(for: importedOwner))
                let sourceOwner = try #require(producerSema.symbols.lookup(
                    fqName: ["fixture", ownerName].map(producer.interner.intern)
                ))
                let sourceLayout = try #require(producerSema.symbols.nominalLayout(for: sourceOwner))
                #expect(importedLayout.instanceFieldCount == sourceLayout.instanceFieldCount)
                #expect(importedLayout.instanceSizeWords == sourceLayout.instanceSizeWords)
                #expect(Set(importedLayout.fieldOffsets.values).count == importedLayout.fieldOffsets.count)
            }
            for name in ["read", "readOptional"] {
                let readBody = try findKIRFunctionBody(named: name, in: module, interner: consumer.interner)
                #expect(readBody.contains { instruction in
                    if case let .call(_, callee, _, _, _, _, _, _) = instruction {
                        return consumer.interner.resolve(callee) == "kk_array_get_inbounds"
                    }
                    return false
                })
            }
            for (propertyName, functionName) in [("computed", "computedRead"), ("storedGetter", "storedGetterRead")] {
                let property = try #require(sema.symbols.lookup(
                    fqName: ["fixture", "Box", propertyName].map(consumer.interner.intern)
                ))
                let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
                let readBody = try findKIRFunctionBody(named: functionName, in: module, interner: consumer.interner)
                #expect(countCalls(to: getter, in: readBody) == 1,
                        "A canonical storage key must not replace an existing custom getter")
            }
        }
        // Serialization must not mutate the producer's storage layout.
        #expect(producerSema.symbols.nominalLayout(for: producerBox)?.fieldOffsets[producerValueField] == valueOffset)
        #expect(producerSema.symbols.nominalLayout(for: producerBox)?.fieldOffsets[producerValue] == nil)
    }

    @Test func canonicalStorageKeysPreserveSelectionInheritanceAndOffsetZero() {
        let symbols = SymbolTable()
        let interner = StringInterner()
        func define(_ name: String, kind: SymbolKind, owner: SymbolID?, visibility: Visibility) -> SymbolID {
            let prefix = owner.flatMap { symbols.symbol($0)?.fqName } ?? [interner.intern("fixture")]
            let id = symbols.define(kind: kind, name: interner.intern(name), fqName: prefix + [interner.intern(name)],
                                    declSite: nil, visibility: visibility, flags: [])
            if let owner { symbols.setParentSymbol(owner, for: id) }
            return id
        }
        let base = define("Base", kind: .class, owner: nil, visibility: .public)
        let box = define("Box", kind: .class, owner: nil, visibility: .public)
        let value = define("value", kind: .property, owner: base, visibility: .public)
        let valueField = define("$backing_value", kind: .backingField, owner: base, visibility: .private)
        symbols.setBackingFieldSymbol(valueField, for: value)
        let plain = define("plain", kind: .property, owner: box, visibility: .public)
        let hidden = define("hidden", kind: .property, owner: box, visibility: .private)
        let hiddenField = define("$backing_hidden", kind: .backingField, owner: box, visibility: .private)
        symbols.setBackingFieldSymbol(hiddenField, for: hidden)
        let internalValue = define("internalValue", kind: .property, owner: box, visibility: .internal)
        let internalField = define("$backing_internalValue", kind: .backingField, owner: box, visibility: .private)
        symbols.setBackingFieldSymbol(internalField, for: internalValue)
        let computed = define("computed", kind: .property, owner: box, visibility: .public)
        let raw = define("raw", kind: .field, owner: box, visibility: .public)
        let offsets = [valueField: 0, plain: 1, hiddenField: 2, internalField: 3, raw: 4]
        let encoder = MetadataEncoder()
        #expect(encoder.serializeFieldOffsets(offsets, symbols: symbols, interner: interner,
                                             includedSymbolIDs: [base, box, value, plain, computed, raw])
                == "fixture.Base.value@0,fixture.Box.plain@1,fixture.Box.raw@4")
        let all = Set(symbols.allSymbols().map(\.id))
        let expectedAll = "fixture.Base.value@0,fixture.Box.plain@1,fixture.Box.hidden@2,fixture.Box.internalValue@3,fixture.Box.raw@4"
        #expect(encoder.serializeFieldOffsets(offsets, symbols: symbols, interner: interner,
                                             includedSymbolIDs: all) == expectedAll)
        #expect(encoder.serializeFieldOffsets(offsets, symbols: symbols, interner: interner) == expectedAll)
        // A property excluded from the record set cannot become a layout key.
        #expect(encoder.serializeFieldOffsets([valueField: 0], symbols: symbols, interner: interner,
                                             includedSymbolIDs: [valueField]) == "fixture.Base.$backing_value@0")
        #expect(offsets[valueField] == 0)
        #expect(offsets[value] == nil)
    }

    private func decodeOffsets(_ text: String?) throws -> [String: Int] {
        var result: [String: Int] = [:]
        for component in (text ?? "").split(separator: ",") {
            let pair = component.split(separator: "@", maxSplits: 1)
            #expect(pair.count == 2)
            let key = String(try #require(pair.first))
            let rawValue = try #require(pair.last)
            let value = try #require(Int(String(rawValue)))
            #expect(result[key] == nil, "Metadata must contain only one entry per canonical field name")
            result[key] = value
        }
        return result
    }

    private func countCalls(to symbol: SymbolID, in body: [KIRInstruction]) -> Int {
        body.filter { instruction in
            if case let .call(target, _, _, _, _, _, _, _) = instruction { return target == symbol }
            return false
        }.count
    }
}
#endif

@Suite(.serialized)
struct ProducerFlowBuilderInferenceTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test(arguments: [false, true])
    func receiverMembersInferTypesAndPreserveSelectedLauncherABI(fromSource: Bool) throws {
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kotlinx_coroutines_flow_builder_inference.kt"), encoding: .utf8)
        let context = try frontend([source, """
        package shadow
        class LocalSink<T> { fun put(value: T) {} }
        fun <T> channelFlow(block: LocalSink<T>.() -> Unit): T = null as T
        fun checkShadow() { val result = channelFlow { put(1) }; val typed: Int = result }
        fun checkQualifiedShadow() {
            val channelFlow = 0
            val result = kotlinx.coroutines.flow.channelFlow { send(9) }
            val typed: kotlinx.coroutines.flow.Flow<Int> = result
        }
        """, """
        package evidence
        class Text(val value: String)
        open class Slot<T> { fun get(): T = null as T; fun put(value: T) {} }
        class IntSlot : Slot<Int>()
        fun <T> build(block: Slot<T>.() -> Unit): T = null as T
        fun <T> concrete(block: IntSlot.(Slot<T>) -> Unit): T = null as T
        fun checkEvidence() {
            val monomorphic = build { Text(get()) }
            val string: String = monomorphic
            val inherited = concrete { this.put(it.get()) }
            val integer: Int = inherited
        }
        """, """
        package reviewed
        class Sink<T> {
            fun put(value: T) {}
            fun addAll(vararg values: T) {}
        }
        fun <T> buildSeed(seed: T, block: Sink<T>.() -> Unit): Sink<T> = Sink<T>().apply(block)
        fun <T> build(block: Sink<T>.() -> Unit): Sink<T> = Sink<T>().apply(block)
        fun checkLiteral() { val x = buildSeed<Long>(1) { put(2) }; val typed: Sink<Long> = x }
        fun checkSpread() { val x = build { addAll(*arrayOf(1, 2)) }; val typed: Sink<Int> = x }
        fun checkNamed() { val x = build { addAll(values = arrayOf(1, 2)) }; val typed: Sink<Int> = x }
        """, """
        package constructorprobe
        class Box<U>(val initial: U, block: (U) -> Unit) { init { block(initial) } }
        class Sink<T> { fun put(value: T) {} }
        fun <T> build(block: Sink<T>.() -> Unit): Sink<T> = Sink<T>().apply(block)
        fun check() { val x = build { put(1); Box(1) { v -> val typed: Int = v } }; val typed: Sink<Int> = x }
        """], fromSource: fromSource)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let expected: [(String, TypeID)] = [
            ("inferredInts", sema.types.intType), ("inferredStrings", sema.types.stringType),
            ("inferredNullable", sema.types.makeNullable(sema.types.intType)),
            ("inferredQualified", sema.types.intType), ("inferredAlias", sema.types.intType),
            ("inferredCallbackAlias", sema.types.stringType), ("inferredPackage", sema.types.intType),
            ("explicitPackage", sema.types.longType),
            ("inferredLatest", sema.types.stringType), ("explicitLong", sema.types.longType),
            ("inferredSlot", sema.types.stringType), ("inferredDerived", sema.types.intType),
            ("inferredUnrelatedReceiver", sema.types.intType),
            ("inferredMember", sema.types.stringType),
        ]
        for (name, element) in expected {
            let symbol = try #require(sema.symbols.lookup(fqName: [context.interner.intern(name)]))
            let result = try #require(sema.symbols.functionSignature(for: symbol)).returnType
            guard case let .classType(nominal) = sema.types.kind(of: result) else {
                Issue.record("\(name): expected generic nominal result, got \(sema.types.renderType(result))")
                continue
            }
            #expect(nominal.args == [.invariant(element)], "\(name): \(sema.types.renderType(result))")
        }
        let ast = try #require(context.ast)
        var producerCount = 0
        var shadowCount = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context), let binding = sema.bindings.callBinding(for: id),
                  let chosen = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            let name = chosen.fqName.map(context.interner.resolve).joined(separator: ".")
            guard name == "kotlinx.coroutines.flow.channelFlow" || name == "kotlinx.coroutines.flow.callbackFlow"
                || name == "shadow.channelFlow"
            else { continue }
            let arguments: [CallArgument]
            switch expression {
            case let .call(_, _, args, _), let .memberCall(_, _, _, args, _): arguments = args
            default: continue
            }
            let lambda = try #require(arguments.first { ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }).expr
            if name == "shadow.channelFlow" {
                shadowCount += 1
                #expect(!sema.bindings.isCoroutineLauncherLambdaExpr(lambda))
            } else {
                producerCount += 1
                #expect(sema.bindings.isCoroutineLauncherLambdaExpr(lambda), "\(name) lost launcher slots")
            }
        }
        #expect(producerCount == 14)
        #expect(shadowCount == 1)
    }

    @Test(arguments: [false, true])
    func samePackageUserOverloadKeepsRegularReceiverABI(fromSource: Bool) throws {
        let context = try frontend(["""
        package kotlinx.coroutines.flow
        class LocalSink<T> { fun put(value: T) {} }
        fun <T> channelFlow(seed: T, block: LocalSink<T>.() -> Unit): T = seed
        """, """
        import kotlinx.coroutines.flow.channelFlow
        fun checkOverload() { val result: Int = channelFlow(1) { put(2) } }
        """], fromSource: fromSource)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var checked = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context), case let .call(_, _, args, _) = expression,
                  let binding = sema.bindings.callBinding(for: id),
                  sema.symbols.symbol(binding.chosenCallee)?.name == context.interner.intern("channelFlow")
            else { continue }
            let lambda = try #require(args.first { ast.arena.expr($0.expr)?.isLambdaOrCallableRef == true }).expr
            #expect(!sema.bindings.isCoroutineLauncherLambdaExpr(lambda))
            #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            checked += 1
        }
        #expect(checked == 1)
    }

    @Test(arguments: [false, true])
    func memberShadowedByInapplicableSignatureKeepsExtensionBinding(fromSource: Bool) throws {
        let context = try frontend(["""
        package regression
        interface CancelHandler {
            fun invoke(cause: Throwable?)
        }
        interface SelectChannel<T> {
            fun invokeOnCancellation(handler: (cause: Throwable?) -> Unit)
        }
        fun <T> SelectChannel<T>.invokeOnCancellation(handler: CancelHandler) {}
        fun <T> withSelect(block: (SelectChannel<T>) -> Unit) {}
        class SelectImpl : CancelHandler {
            override fun invoke(cause: Throwable?) {}
            fun wait() {
                withSelect<Unit> { cont ->
                    cont.invokeOnCancellation(this)
                }
            }
        }
        """], fromSource: fromSource)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func absentEvidenceAndIncompatibleValuesRemainErrors(fromSource: Bool) throws {
        let probes: [(String, String)] = [
            ("val bad = channelFlow {}", "KSWIFTK-SEMA-INFER"),
            ("val bad = kotlinx.coroutines.flow.channelFlow {}", "KSWIFTK-SEMA-INFER"),
            ("val bad = callbackFlow { close() }", "KSWIFTK-SEMA-INFER"),
            ("val bad = flowOf(1).transformLatest {}", "KSWIFTK-SEMA-INFER"),
            ("val bad = buildSlot {}", "KSWIFTK-SEMA-INFER"),
            ("val bad = buildSlot { unrelated(1) }", "KSWIFTK-SEMA-INFER"),
            ("val other = Slot<String>(); val bad = buildSlot { other.put(\"other\") }", "KSWIFTK-SEMA-INFER"),
            ("val bad = buildSlot { val other = Slot(\"other\") }", "KSWIFTK-SEMA-INFER"),
            ("val bad: Flow<Int> = channelFlow { send(\"wrong\") }", "KSWIFTK-SEMA-0473"),
            ("val bad = callbackFlow<Int> { trySend(\"wrong\"); close() }", "KSWIFTK-SEMA-0473"),
            ("val bad = kotlinx.coroutines.flow.callbackFlow<Int> { trySend(\"wrong\"); close() }", "KSWIFTK-SEMA-0473"),
            ("val bad: Flow<Int> = kotlinx.coroutines.flow.channelFlow { send(\"wrong\") }", "KSWIFTK-SEMA-0473"),
            ("val bad: Flow<Int> = channelFlow { send(null) }", "KSWIFTK-SEMA-0473"),
            ("val bad: Flow<String> = flowOf(1).transformLatest { emit(it) }", "KSWIFTK-SEMA-0473"),
            ("val bad: Slot<Int> = buildSlot { put(\"wrong\") }", "KSWIFTK-SEMA-0473"),
            ("val bad = Slot<Int>().apply { put<String>(1) }", "KSWIFTK-SEMA-0002"),
        ]
        let sources = probes.enumerated().map { index, probe in
            """
            package probe\(index)
            import kotlinx.coroutines.flow.*
            class Slot<T>(val initial: T? = null) {
                fun put(value: T) {}
                fun <U> unrelated(value: U) {}
            }
            fun <T> buildSlot(block: Slot<T>.() -> Unit): Slot<T> = Slot<T>().apply(block)
            fun bad() { \(probe.0) }
            """
        }
        let context = try frontend(sources, fromSource: fromSource)
        for (index, probe) in probes.enumerated() {
            let file = try #require(context.sourceManager.fileID(forPath: inputPath(index)))
            let body = try #require(sources[index].range(of: probe.0))
            let bodyStart = sources[index].utf8.distance(from: sources[index].utf8.startIndex, to: body.lowerBound)
            let bodyEnd = sources[index].utf8.distance(from: sources[index].utf8.startIndex, to: body.upperBound)
            #expect(context.diagnostics.diagnostics.contains {
                guard $0.severity == .error, $0.code == probe.1, let range = $0.primaryRange else { return false }
                return range.start.file == file && range.start.offset >= bodyStart && range.end.offset <= bodyEnd
            }, "\(probe.0): \(context.diagnostics.diagnostics)")
        }
    }

    private func inputPath(_ index: Int) -> String { "/tmp/producer-flow-builder-\(index).kt" }

    private func frontend(_ sources: [String], fromSource: Bool) throws -> CompilationContext {
        let inputs = sources.indices.map(inputPath)
        let stdlib: String?
        if fromSource { stdlib = nil } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "ProducerFlowBuilderInference", inputs: inputs, outputPath: "/tmp/producer-flow-builder",
            emit: .kirDump, target: defaultTargetTriple(), stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: Dictionary(uniqueKeysWithValues: zip(inputs, sources.map { Data($0.utf8) }))).context
    }
}
