// Value model: every KIR value is an i64. Heap objects are linear-memory
// addresses; every box stores its nominal type ID at offset -16 and its
// slot count (array length / object layoutWords) at offset -8. For objects,
// slot 0 (base+0) holds the interface-dispatch map and slot 1 (base+8) the
// vtable pointer, leaving user fields at slot 2+ exactly like the native
// kk_array_get_inbounds layout. Primitive boxing is the identity while all
// values are raw i64s, and the thrown channel is a single i64 global instead
// of the trailing outThrown pointer.

import Foundation
import CompilerCore

public enum WasmEmitterError: Error, CustomStringConvertible {
    case nonLaminarControlFlow(String)
    case leanBranchDepthUnavailable(String)
    case leanVirtualCallPlanUnavailable(String)

    public var description: String {
        switch self {
        case let .nonLaminarControlFlow(name):
            "wasm emitter: non-laminar control flow in '\(name)'"
        case let .leanBranchDepthUnavailable(name):
            "wasm emitter: Lean branch-depth lookup unavailable in '\(name)'"
        case let .leanVirtualCallPlanUnavailable(name):
            "wasm emitter: Lean virtual call plan unavailable in '\(name)'"
        }
    }

    var diagnosticCode: String {
        switch self {
        case .nonLaminarControlFlow:
            "KSWIFTK-WASM-0003"
        case .leanBranchDepthUnavailable:
            "KSWIFTK-WASM-0004"
        case .leanVirtualCallPlanUnavailable:
            "KSWIFTK-WASM-0005"
        }
    }

    var diagnosticMessage: String {
        switch self {
        case .nonLaminarControlFlow:
            "wasm emission failed: \(self)"
        case .leanBranchDepthUnavailable:
            "wasm branch-depth lookup failed: \(self)"
        case .leanVirtualCallPlanUnavailable:
            "wasm virtual call planning failed: \(self)"
        }
    }
}

private enum WasmExportSelectionError: Error, CustomStringConvertible {
    case unavailable

    var description: String { "wasm emitter: Lean export selection unavailable" }
}

enum WasmStaticDataLayoutError: Error, CustomStringConvertible {
    case placement(cursor: Int64, length: Int)
    case heap(cursor: Int64)

    var description: String {
        switch self {
        case let .placement(cursor, length):
            "wasm emitter: cannot place \(length) bytes of static data at offset \(cursor)"
        case let .heap(cursor):
            "wasm emitter: cannot finalize the heap layout at static data offset \(cursor)"
        }
    }
}

public enum WasmJSClock: String, CaseIterable, Sendable {
    case monotonic = "wasm-js-monotonic-clock"
    case realtime = "wasm-js-realtime-clock"
}

enum WasmJSClockImport: String, CaseIterable {
    case monotonic = "monotonic_nanos"
    case realtime = "realtime_nanos"
    case instant = "realtime_instant"

    var requiredClock: WasmJSClock {
        self == .monotonic ? .monotonic : .realtime
    }

    var type: WasmFuncType {
        self == .instant ? WasmFuncType(params: [], results: [.i64, .i64]) : .i64Signature(0)
    }
}

public enum WasmStubReason: String, Sendable {
    case unknownCallee
    case targetUnavailable
    case hostImportUnavailable
    case invalidArity
    case implementationUnavailable
}

public struct WasmStubRecord: Equatable, Sendable {
    public let callee: String
    public let argumentCount: Int
    public let target: TargetTriple
    public let reason: WasmStubReason

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.callee != rhs.callee { return lhs.callee < rhs.callee }
        if lhs.argumentCount != rhs.argumentCount { return lhs.argumentCount < rhs.argumentCount }
        return lhs.reason.rawValue < rhs.reason.rawValue
    }

    var diagnosticSummary: String {
        let targetName = "\(target.arch)-\(target.vendor)-\(target.os)\(target.osVersion ?? "")"
        return "\(callee)/\(argumentCount) [target=\(targetName), reason=\(reason.rawValue)]"
    }
}

public struct WasmEmissionResult: Sendable {
    public let bytes: [UInt8]
    public let unresolvedCallees: [WasmStubRecord]
    public var stubbedCallees: [String] { unresolvedCallees.map(\.callee) }
    public let directlyReachedStubs: [String]
}

final class WasmModuleContext {
    let module = WasmModule()
    let kir: KIRModule
    let interner: StringInterner
    let symbols: SymbolTable?
    let types: TypeSystem?
    let isWASI: Bool
    let target: TargetTriple

    var functionIndexBySymbol: [SymbolID: Int] = [:]
    var functionIndexByNameArity: [String: Int] = [:]
    /// Helpers are keyed by `name/arity`: some runtime names overload by
    /// arity (`__kk_throwable_new` takes 0 or 1 args), and a wasm function's
    /// signature is fixed at creation, so each arity needs its own entry.
    var helperIndexByName: [String: Int] = [:]
    var stubIndexByNameArity: [String: Int] = [:]

    var globalIndexBySymbol: [SymbolID: Int] = [:]
    var paramIndexBySymbolByFunction: [SymbolID: [Int32: Int]] = [:]

    var thrownGlobal = -1
    var assertionsEnabledGlobal = -1
    var heapGlobal = -1
    var edgeHeadGlobal = -1
    var dataEndGlobal = -1
    var forceCheckedShutdownGlobal = -1

    var fdWriteImport = -1
    var procExitImport = -1

    private(set) var dataCursor: Int64 = WasmLayout.dataStart
    private(set) var dataPlacementError: WasmStaticDataLayoutError?
    var stringOffsetByLiteral: [InternedString: Int64] = [:]
    var stringHandleGlobalByLiteral: [InternedString: Int] = [:]
    var unicodeCharPropertiesOffset: Int64?

    private(set) var unresolvedCallees: [WasmStubRecord] = []
    private(set) var stubCalleeByFunctionIndex: [Int: String] = [:]
    var notes: [String] = []
    var clockTimeGetImport: Int?
    var jsClockImports: [WasmJSClockImport: Int] = [:]
    var randomGetImport: Int?
    var fdCloseImport: Int?
    var fdReadImport: Int?
    var typeEdgeEpochGlobal = -1

    init(
        kir: KIRModule, interner: StringInterner, symbols: SymbolTable?,
        types: TypeSystem?, isWASI: Bool, target: TargetTriple? = nil
    ) {
        self.kir = kir
        self.interner = interner
        self.symbols = symbols
        self.types = types
        self.isWASI = isWASI
        self.target = target ?? (isWASI ? .wasmWASI : .wasmJS)
    }

    enum WasmLayout {
        static let dataStart: Int64 = 1024
        static let iovecAddress: Int64 = 8
        static let nwrittenAddress: Int64 = 24
        static let newlineAddress: Int64 = 32
        static let typeIDOffset: Int64 = -16
        static let metaOffset: Int64 = -8
        /// String-tagged headers only: zero is uncached; +(units + 1) is
        /// proven ASCII; -(units + 1) is validated non-ASCII. The flat body,
        /// including its legacy byte-length and hash slots, is unchanged.
        static let stringUTF16CacheOffset: Int64 = metaOffset
        /// Body slot 1: the object's vtable pointer (arrays use it as
        /// element 1 — the two never collide because dispatch never runs on
        /// plain arrays).
        static let vtableSlotOffset: Int64 = 8
        // Opaque Instant payload follows the ordinary object dispatch slots.
        static let instantEpochSecondsOffset: Int64 = 16
        static let instantNanoOfSecondOffset: Int64 = 24
        static let uuidMostSignificantBitsOffset: Int64 = 16
        static let uuidLeastSignificantBitsOffset: Int64 = 24
        static let arrayTypeID: Int64 = -9_001
        static let stringTypeID: Int64 = -9_002
        static let listTypeID: Int64 = -9_010
        static let arrayListTypeID: Int64 = -9_011
        static let listIteratorTypeID: Int64 = -9_012
        // Explicit read-only ListIterator shares the forward cursor layout.
        static let bidirectionalListIteratorTypeID: Int64 = -9_046
        /// List/iterator body slot offsets (object slots 2/3/4): slot2 holds
        /// the backing array (or the list, for iterators), slot3 the element
        /// count (or iterator index), slot4 flags (or expected modCount).
        static let listArrayOffset: Int64 = 16
        static let listCountOffset: Int64 = 24
        static let listFlagsOffset: Int64 = 32
        /// `subList` view box: `{backing@16, size@24, flags@32, root@40,
        /// expectedRootMod@48, immediateParent@56}`. Backing is the root's array pointer
        /// pre-adjusted by `from*8`, so all element reads work unchanged.
        static let listViewTypeID: Int64 = -9_017
        /// `kotlinx.coroutines.NonCancellable`'s nominal tag — the same
        /// FNV-1a `stableNominalTypeID` payload the KIR initializer bodies
        /// embed, so `is` checks and itable lookups match the singleton the
        /// `kk_non_cancellable_instance` helper lazily allocates.
        static let nonCancellableTypeID: Int64 = 8_366_687_476_779_162
        static let listParentOffset: Int64 = 40
        static let listExpectedModOffset: Int64 = 48
        static let listImmediateParentOffset: Int64 = 56
        /// flags bit layout (list/set/view boxes): bit0 = readOnly,
        /// bit1 = view marker, bit2 = EnumEntries, bits 8+ = modCount (structural-mod epoch).
        static let listViewFlag: Int64 = 0x2
        static let enumEntriesListFlag: Int64 = 0x4
        static let modCountShift: Int64 = 8
        static let mapIteratorTypeID: Int64 = -9_013
        static let mutableMapIteratorTypeID: Int64 = -9_014
        /// `__kk_range_for_in_iterator` result box: `{cur@16, last@24, step@32}`.
        static let rangeForInIteratorTypeID: Int64 = -9_015
        /// `kk_function_create_N` function-value box:
        /// `{fnTableIdx@16, closure@24, arity@32, description@40}`.
        static let functionValueTypeID: Int64 = -9_016
        static let functionFnIdxOffset: Int64 = 16
        static let functionClosureOffset: Int64 = 24
        static let functionArityOffset: Int64 = 32
        static let functionDescOffset: Int64 = 40
        /// `kk_enum_box_ordinal` enum entry box: `{ordinal@16, name@24,
        /// classID@32}`.
        static let enumEntryTypeID: Int64 = -9_018
        /// Token-keyed metadata registry record produced by
        /// `$__kk_wasm_token_record`: `{token@16, s0@24, s1@32, s2@40, s3@48,
        /// enumEntries@56, castName@64, enumBoxHead@72, regHead@80}`. The s* slots are domain-local: for a
        /// typeToken record s0 caches the KClass/KTypeParameter box, s1 the
        /// value-class toString fn, s2 the enum values array; for an
        /// object-handle record s0/s1/s2 hold the toString/equals/hashCode
        /// overrides registered via `kk_object_register_*`.
        static let metaRecordTypeID: Int64 = -9_019
        static let metaRecordEnumEntriesOffset: Int64 = 56
        static let metaRecordCastNameOffset: Int64 = 64
        static let metaRecordEnumBoxHeadOffset: Int64 = 72
        /// Registration node in a record's regHead list:
        /// `{kind@16, argc@24, a0@32..a7@88, next@96}`.
        static let regEntryTypeID: Int64 = -9_020
        /// `kotlin.reflect.KClass` box: `{token@16, name@24, displayName@32,
        /// arrayComponent@40, ..., regHead@80}` — same head offset as metadata records so
        /// `reglist_add` works uniformly.
        static let kclassTypeID: Int64 = -9_021
        static let kclassArrayComponentOffset: Int64 = 40
        /// `kotlin.reflect.KType` box: `{classifier@16, args@24, nullable@32}`.
        static let ktypeTypeID: Int64 = -9_022
        /// `kotlin.reflect.KTypeProjection` box: `{type@16, variance@24}`.
        static let ktypeProjectionTypeID: Int64 = -9_023
        /// `kotlin.reflect.KTypeParameter` box:
        /// `{identity@16, name@24, variance@32, isReified@40, upperBounds@48}`.
        static let ktypeParameterTypeID: Int64 = -9_024
        /// `kotlin.reflect.KParameter` box: `{index@16, name@24, legacyType@32,
        /// flags@40, kind@48, typeToken@56, callableOwner@64,
        /// arrayComponent@72, reflectedType@80}`.
        static let kparameterTypeID: Int64 = -9_025
        static let kparameterReflectedTypeOffset: Int64 = 80
        /// `kotlin.reflect.KProperty` stub box: `{name@16, returnType@24}`.
        static let kpropertyStubTypeID: Int64 = -9_026
        /// `kotlin.reflect.KFunction` box: `{name@16, arity@24,
        /// returnType@32, flags@40, fnPtr@48, closure@56}`.
        static let kfunctionTypeID: Int64 = -9_027
        /// `kotlin.reflect.KConstructor` box: `{name@16, arity@24,
        /// returnType@32, fnPtr@40, isPrimary@48, visibility@56, kclass@64,
        /// callable@72, paramHead@80}` — paramHead reuses the regHead offset.
        static let kconstructorTypeID: Int64 = -9_028
        /// Registration-list head offset shared by metadata records, KClass
        /// boxes and KConstructor boxes (`kk_object_new(11..13)` keeps that
        /// slot free).
        static let regHeadOffset: Int64 = 80
        /// `StringBuilder` accumulator box: `{str@16}` — contents materialize
        /// through `__kk_string_concat_flat` on append.
        static let stringBuilderTypeID: Int64 = -9_029
        static let unsignedRangeIteratorTypeID: Int64 = -9_031
        // Opaque floating ranges have no user itable; the KIR runtime probes
        // recognize these representation tags and defer other objects.
        static let closedDoubleRangeTypeID: Int64 = -9_032
        static let closedFloatRangeTypeID: Int64 = -9_033
        static let openDoubleRangeTypeID: Int64 = -9_034
        static let openFloatRangeTypeID: Int64 = -9_035
        // Private handle behind java.lang.ThreadLocal's source Long field.
        static let threadLocalBoxTypeID: Int64 = -9_036
        static let intRangeBoxMarker: Int64 = -9_037
        // Private synchronous coroutine Mutex handle: held@16, owner@24.
        static let mutexBoxTypeID: Int64 = -9_044
        static let valueClassBoxMarker: Int64 = -9_030
        static let valueClassBoxMarkerOffset: Int64 = metaOffset
        static let valueClassBoxPayloadOffset: Int64 = 16
        // Private synchronous coroutine Semaphore handle: remaining@16, capacity@24.
        static let semaphoreBoxTypeID: Int64 = -9_045
        /// Data-class marker bit OR'd into a type record's s3 slot by
        /// `kk_runtime_register_data_class`; the low bits carry the
        /// `kk_runtime_register_data_class_fields` slot mask.
        static let dataClassMarkerBit: Int64 = 1 << 62
        /// Set boxes share the list layout `{array@16, count@24, flags@32}`
        /// so `kk_list_iterator` iterates them unchanged. Concrete nominal
        /// tags come from `stableNominalTypeID` so `is` checks work.
        /// Map box slots: keys@16, values@24, count@32, flags@40.
        static let mapKeysOffset: Int64 = 16
        static let mapValuesOffset: Int64 = 24
        static let mapCountOffset: Int64 = 32
        static let mapFlagsOffset: Int64 = 40
        /// Pair/MapEntry box slots: first@16, second@24, mapRef@32,
        /// mapKey@40. A nonzero mapRef makes `second` a live `map[key]` view.
        static let pairFirstOffset: Int64 = 16
        static let pairSecondOffset: Int64 = 24
        static let pairMapRefOffset: Int64 = 32
        static let pairMapKeyOffset: Int64 = 40
        /// Triple box slots: first@16, second@24, third@32.
        static let tripleFirstOffset: Int64 = 16
        static let tripleSecondOffset: Int64 = 24
        static let tripleThirdOffset: Int64 = 32
        static let vtableItablePtrOffset: Int64 = -16
        static let vtableSlots = 528
        /// itable buffer geometry: ifaceSlot-major with `itableStride` method
        /// slots per interface, up to `itableBlocks` interfaces per object.
        static let itableStride = 32
        static let itableBlocks = 16
        static let itableSlots = itableStride * itableBlocks
        static let nullSentinel: Int64 = Int64.min
    }

    func emitFunctions() -> [KIRFunction] {
        var result: [KIRFunction] = []
        for decl in kir.arena.declarations {
            guard case let .function(function) = decl, !function.isInlineOnly else { continue }
            result.append(function)
        }
        return result
    }

    func selectedOrdinarySourceFunctionIndex(symbol: SymbolID?, callee: InternedString) -> Int? {
        guard let symbol, let index = functionIndexBySymbol[symbol],
              symbols?.isUnlinkedOrdinaryTopLevelSourceFunction(symbol, named: callee) == true
        else { return nil }
        return index
    }

    func resolveCallee(
        name: String,
        symbol: SymbolID?,
        argumentCount: Int,
        argumentTypes: [TypeID?] = []
    ) -> CalleeResolution {
        // Runtime-lowered names must win over a retained source symbol: the
        // symbol can be stale bookkeeping for inline expansion while the kk_*
        // text is the real target (mirrors NativeEmitter's contract).
        // `kk_lambda_<id>` is the exception — the retained symbol *is* the
        // lowered lambda body (same carve-out as the native emitter).
        // Function-value adapters are synthesized module bodies too. Their
        // direct calls can omit a symbol, so retain name/arity resolution.
        // `kk_fn_*` is the kklib link-name form: its symbol points at the
        // klib-materialized body this module already emits, so `.direct`
        // resolution applies (unlike `kk_op_*`/`__kk_*` helper names).
        // `$` alone is too broad: module-synthesized functions like
        // `$enumOrdinalToName$<fqName>` carry a real symbol and must resolve
        // directly — only the internal `$__kk_*`/`$__` helpers are runtime.
        // The same applies to `__kk_`-prefixed *module* functions synthesized
        // by lowering (`__kk_synthetic_companion_init_`) or materialized from
        // a wasm kklib (`__kk_library_top_level_init_`): they are real decls
        // in this arena, unlike the `__kk_` runtime helper family.
        let isRuntimeName = (name.hasPrefix("kk_") || name.hasPrefix("__kk_") || name.hasPrefix("$__"))
            && !name.hasPrefix("kk_lambda_")
            && !name.hasPrefix("kk_function_value_adapter_")
            && !name.hasPrefix("kk_fn_")
            && !name.hasPrefix("__kk_synthetic_companion_init_")
            && !name.hasPrefix("__kk_library_top_level_init_")
        // Closure conversion emits a real module-owned wrapper without a
        // source semantic symbol. Require the retained wrapper symbol and
        // its exact unique name/arity to resolve to the same emitted body;
        // a runtime-shaped spelling alone does not authorize direct dispatch.
        if isRuntimeName, name.hasPrefix("kk_closure_invoke_"),
           let symbol, let index = functionIndexBySymbol[symbol],
           functionIndexByNameArity["\(name)/\(argumentCount)"] == index {
            return .direct(index)
        }
        if isRuntimeName, let symbol,
           let index = selectedOrdinarySourceFunctionIndex(symbol: symbol, callee: interner.intern(name)) {
            return .direct(index)
        }
        if !isRuntimeName,
           let symbol,
           let index = functionIndexBySymbol[symbol]
        {
            // A non-inline kklib body materialized from serialized KIR must
            // not displace a hand-written wasm helper for the same stdlib
            // function (`downTo`, `step`, range iterators, ...): those bodies
            // are only the fallback for callees that would otherwise stub.
            let shimName: String
            if !name.hasPrefix("kk_fn_"),
               let declaration = symbols?.symbol(symbol),
               declaration.kind == .function, declaration.flags.contains(.importedLibrary),
               declaration.fqName.first == interner.intern("kotlin"),
               declaration.name == interner.intern(name),
               let linkName = symbols?.externalLinkNameIfKnown(for: symbol),
               functionIndexByNameArity["\(linkName)/\(argumentCount)"] == index,
               Self.demangleKkFnName(linkName) == name
            {
                shimName = linkName
            } else {
                shimName = name
            }
            if let helper = preferredShimOverMaterializedBody(
                name: shimName, symbol: symbol, argumentCount: argumentCount, argumentTypes: argumentTypes
            ) {
                return helper
            }
            return .direct(index)
        }
        if !isRuntimeName,
           symbol == nil,
           let index = functionIndexByNameArity["\(name)/\(argumentCount)"]
        {
            return .direct(index)
        }
        if WasmRuntimeHelpers.isEmittedHelperName(name) {
            return .emittedHelper(emittedHelperIndex(for: name, argumentCount: argumentCount))
        }
        if let index = helperIndexByName["\(name)/\(argumentCount)"] {
            return .emittedHelper(index)
        }
        if let helper = stdlibIntrinsicName(symbol: symbol, argumentCount: argumentCount) {
            return .emittedHelper(emittedHelperIndex(for: helper, argumentCount: argumentCount))
        }
        if let helper = stdlibShimName(for: name, argumentTypes: argumentTypes) {
            return .emittedHelper(emittedHelperIndex(for: helper, argumentCount: argumentCount))
        }
        if let symbol, let thunk = slotThunk(for: symbol) {
            return .emittedHelper(
                emittedHelperIndex(for: thunk.helper, argumentCount: thunk.arity)
            )
        }
        if let inner = Self.demangleKkFnName(name) {
            if let index = functionIndexByNameArity["\(inner)/\(argumentCount)"] {
                return .direct(index)
            }
            if let helper = stdlibShimName(for: inner, argumentTypes: argumentTypes) {
                return .emittedHelper(
                    emittedHelperIndex(for: helper, argumentCount: argumentCount)
                )
            }
        }
        return .stub(name)
    }

    private func preferredShimOverMaterializedBody(
        name: String,
        symbol: SymbolID,
        argumentCount: Int,
        argumentTypes: [TypeID?]
    ) -> CalleeResolution? {
        let hasLinkPrefix = name.hasPrefix("kk_fn_")
        let isImportedLibrary = hasLinkPrefix && symbols?.symbol(symbol)?.flags.contains(.importedLibrary) == true
        let inner = isImportedLibrary ? Self.demangleKkFnName(name) : nil
        // Array.drop has its own ordinary snapshot implementation. The
        // generic Iterable.drop shim is not the selected Array declaration.
        if inner == "drop", argumentCount == 2, let symbols, let types,
           symbols.symbol(symbol)?.fqName.map(interner.resolve) == ["kotlin", "collections", "drop"],
           let signature = symbols.functionSignature(for: symbol),
           let receiver = signature.receiverType,
           case let .classType(owner) = types.kind(of: receiver),
           owner.nullability == .nonNull,
           symbols.symbol(owner.classSymbol)?.fqName.map(interner.resolve) == ["kotlin", "Array"],
           signature.parameterTypes == [types.intType],
           case let .classType(result) = types.kind(of: signature.returnType),
           result.nullability == .nonNull,
           symbols.symbol(result.classSymbol)?.fqName.map(interner.resolve) == ["kotlin", "collections", "List"],
           !signature.valueParameterIsVararg.contains(true)
        {
            return nil
        }
        // Materialized fixed String.split bodies own overload forwarding and
        // limit validation; the raw split shim cannot reproduce either from
        // arity alone. Keep the selected body rather than overriding it.
        if inner == "split", let symbols, let types,
           symbols.symbol(symbol)?.fqName.map(interner.resolve) == ["kotlin", "text", "split"],
           let signature = symbols.functionSignature(for: symbol),
           signature.receiverType == types.stringType,
           !signature.valueParameterIsVararg.contains(true),
           [[types.stringType], [types.stringType, types.booleanType],
            [types.stringType, types.intType],
            [types.stringType, types.booleanType, types.intType]].contains(signature.parameterTypes)
        {
            return nil
        }
        // The generic collection join helper consumes a collection box, not
        // an IntArray. Preserve its selected fixed materialized declaration.
        if inner == "joinToString", argumentCount == 4, let symbols, let types,
           symbols.symbol(symbol)?.fqName.map(interner.resolve) == ["kotlin", "collections", "joinToString"],
           let signature = symbols.functionSignature(for: symbol),
           let receiver = signature.receiverType,
           case let .classType(owner) = types.kind(of: receiver),
           owner.nullability == .nonNull,
           symbols.symbol(owner.classSymbol)?.fqName.map(interner.resolve) == ["kotlin", "IntArray"],
           signature.parameterTypes == [types.stringType, types.stringType, types.stringType],
           signature.returnType == types.stringType,
           !signature.valueParameterIsVararg.contains(true)
        {
            return nil
        }
        let probes = LeanWasmMaterializedShim.probes(
            hasLinkPrefix: hasLinkPrefix,
            isImportedLibrary: isImportedLibrary,
            innerName: inner
        )
        for probe in probes {
            let candidate: (helper: String, arity: Int)?
            switch probe {
            case .existingHelper:
                if let index = helperIndexByName["\(name)/\(argumentCount)"] {
                    return .emittedHelper(index)
                }
                continue
            case .stdlibIntrinsic:
                candidate = stdlibIntrinsicName(symbol: symbol, argumentCount: argumentCount)
                    .map { ($0, argumentCount) }
            case .linkNameShim:
                candidate = stdlibShimName(for: name, argumentTypes: argumentTypes)
                    .map { ($0, argumentCount) }
            case .innerNameShim:
                candidate = inner.flatMap { stdlibShimName(for: $0, argumentTypes: argumentTypes) }
                    .map { ($0, argumentCount) }
            case .memberThunk:
                candidate = slotThunk(for: symbol)
            }
            if let candidate {
                return .emittedHelper(emittedHelperIndex(for: candidate.helper, argumentCount: candidate.arity))
            }
        }
        return nil
    }

    static func demangleKkFnName(_ name: String) -> String? {
        LeanWasmFunctionName.demangle(name)
    }

    /// Itable registrations store a callee's table slot through
    /// `externSymbolAddress("kk_fn_…")`. When the member body never
    /// materialized, the slot would stay 0 and dispatch traps — map the
    /// demangled member name onto the emitted helper that reproduces it.
    /// Registered methods always take the receiver as arg0.
    func externLinkNameHelper(forLinkName linkName: String) -> (name: String, arity: Int)? {
        switch Self.demangleKkFnName(linkName) {
        case "isInitialized": return ("kk_lazy_is_initialized", 1)
        case "add":
            // Imported ArrayList.add(E) can be represented only by its exact
            // external address when the ordinary body did not materialize.
            // Recover that declaration, not an arbitrary demangled add (or
            // ArrayList.add(Int, E)); reuse the existing typed member thunk.
            guard let symbols, let types else { return nil }
            let path = ["kotlin", "collections", "ArrayList", "add"].map(interner.intern)
            let matches = symbols.lookupAll(fqName: path).filter { symbol in
                guard let declaration = symbols.symbol(symbol),
                      declaration.kind == .function,
                      declaration.flags.contains(.importedLibrary),
                      symbols.externalLinkNameIfKnown(for: symbol) == linkName
                else { return false }
                return true
            }
            guard matches.count == 1, let symbol = matches.first,
                  let signature = symbols.functionSignature(for: symbol),
                  signature.parameterTypes.count == 1, signature.returnType == types.booleanType,
                  let thunk = slotThunk(for: symbol)
            else { return nil }
            return (thunk.helper, thunk.arity)
        default: return nil
        }
    }

    /// Stdlib shims whose symbol doesn't survive lowering (the
    /// `<fn>$default` forwarders the default-argument expansion emits).
    /// Forwarder args are `[receiver, all-declared-params…, mask]` — the
    /// defaulted slots carry their real default values, so the helpers can
    /// ignore the trailing mask.
    private func stdlibShimName(for name: String, argumentTypes: [TypeID?]) -> String? {
        func receiverShim() -> String? {
            guard let receiver = argumentTypes.first, let receiver,
                  let types, case let .classType(owner) = types.kind(of: receiver),
                  let symbol = symbols?.symbol(owner.classSymbol)
            else { return nil }
            return selectWasmReceiverShimWithLean(
                owner: symbol.fqName.map { interner.resolve($0) },
                member: name,
                argumentCount: argumentTypes.count
            )
        }
        func isChar(_ index: Int) -> Bool {
            guard index < argumentTypes.count, let t = argumentTypes[index],
                  let types, case .primitive(.char, _) = types.kind(of: t)
            else { return false }
            return true
        }
        switch name {
        case "getValue", "get", "value", "isInitialized":
            return receiverShim()
        case "isSuccess", "isFailure", "getOrNull", "exceptionOrNull", "getOrThrow",
             "getOrDefault", "equals":
            return receiverShim()
        case "lazyOf":
            return argumentTypes.count == 1 ? "kk_lazy_of" : nil
        default:
            // Skip the scan for ordinary calls. Lean selects the actual helper.
            guard name == "joinToString" || name.hasSuffix("$default") else { return nil }
            return selectWasmStringShimWithLean(
                name: name, argumentCount: argumentTypes.count, isChar: isChar(1)
            )
        }
    }

    private func stdlibIntrinsicName(symbol: SymbolID?, argumentCount: Int) -> String? {
        // `call get`/`call set` carry synthetic *accessor* symbols that are not
        // in the plain symbol table — decode them to the backing property so
        // `arr.size` reaches the same fqName `Throwable.suppressed` uses.
        let resolvedSymbol = symbol.flatMap { sym -> SymbolID? in
            if symbols?.symbol(sym) != nil { return sym }
            return symbols?.propertySymbol(forAccessor: sym)
                ?? symbols?.accessorOwnerProperty(for: sym)
        }
        guard let resolvedSymbol, let sem = symbols?.symbol(resolvedSymbol) else {
            return nil
        }
        let symbol = resolvedSymbol
        if let link = symbols?.externalLinkName(for: symbol),
           !link.isEmpty,
           WasmRuntimeHelpers.isEmittedHelperName(link)
        {
            return link
        }
        let fq = sem.fqName.map { interner.resolve($0) }
        if ProcessInfo.processInfo.environment["KSWIFTK_WASM_TRACE_CALLEES"] != nil {
            FileHandle.standardError.write(
                "wasm-callee /\(argumentCount) fq=\(fq.joined(separator: ".")) link=\(symbols?.externalLinkName(for: symbol) ?? "-")\n".data(using: .utf8)!
            )
        }
        if fq.count >= 2, fq[0] == "kotlin" {
            var components = fq
            if components.last == "$get" || components.last == "$set" {
                components.removeLast()
            }
            let member = (components.last ?? "")
                .replacingOccurrences(of: ".$get", with: "")
                .replacingOccurrences(of: ".$set", with: "")
            if components.count >= 2, components[1] == "Throwable" {
                switch member {
                case "message":
                    return "__kk_throwable_message"
                case "cause":
                    return "__kk_throwable_cause"
                case "suppressed":
                    return "__kk_throwable_suppressedRaw"
                case "getStackTrace":
                    return "__kk_throwable_rawStackFrames"
                default: break
                }
            }
            if components.count == 3, components[1] == "Array",
               member == "size", argumentCount == 1
            {
                return "__kk_array_size"
            }
            if components.count == 3, components[1] == "Pair" {
                switch member {
                case "first", "component1": return "__kk_pair_first"
                case "second", "component2": return "__kk_pair_second"
                case "toString": return "__kk_wasm_pair_to_string"
                default: break
                }
            }
            if components.count >= 2 {
                switch components[1] {
                case "LazyImpl", "SynchronizedLazyImpl", "UnsafeLazyImpl":
                    if member == "<init>" || member == components[1] {
                        return "kk_lazy_new"
                    }
                    if member == "getValue" || member == "value" {
                        return "kk_lazy_get_value"
                    }
                    if member == "isInitialized" { return "kk_lazy_is_initialized" }
                case "Lazy":
                    if member == "getValue" || member == "value" {
                        return "kk_lazy_get_value"
                    }
                    if member == "isInitialized" { return "kk_lazy_is_initialized" }
                case "lazy":
                    if components.count == 2 { return "kk_lazy_new" }
                case "lazyOf":
                    if components.count == 2 { return "kk_lazy_of" }
                case "Result":
                    switch member {
                    case "isSuccess": return "kk_runtime_result_is_success"
                    case "isFailure": return "kk_runtime_result_is_failure"
                    case "getOrNull": return "kk_runtime_result_value_or_null"
                    case "exceptionOrNull": return "kk_runtime_result_exception_or_null"
                    case "getOrThrow": return "kk_runtime_result_get_or_throw"
                    default: break
                    }
                default: break
                }
            }
            if member == "toString" {
                switch components.count >= 2 ? components[1] : "" {
                case "ranges":
                    return "__kk_wasm_range_to_string"
                case "Any":
                    return "kk_any_to_string"
                case "collections":
                    if components.count >= 4,
                       components[2] == "Map" || components[2] == "MutableMap"
                    {
                        return "__kk_wasm_entry_to_string"
                    }
                    if components.count >= 3 {
                        switch components[2] {
                        case "IndexedValue":
                            return "__kk_wasm_indexed_value_to_string"
                        case "LinkedHashMap", "HashMap", "Map", "MutableMap",
                             "AbstractMap":
                            return "__kk_wasm_map_to_string"
                        case "LinkedHashSet", "HashSet", "Set", "MutableSet",
                             "List", "MutableList", "ArrayList",
                             "AbstractList", "AbstractCollection", "Collection",
                             "Iterable", "MutableIterable":
                            return "__kk_wasm_list_to_string"
                        default: break
                        }
                    }
                default:
                    break
                }
            }
            if components.count >= 2, components[1] == "IndexedValue",
               member == "toString"
            {
                return "__kk_wasm_indexed_value_to_string"
            }
            if components.count >= 3, components[1] == "collections",
               components[2] == "IndexedValue"
            {
                switch member {
                case "index", "component1": return "__kk_pair_first"
                case "value", "component2": return "__kk_pair_second"
                default: break
                }
            }
            if components.count >= 4, components[1] == "collections",
               (components[2] == "Map" && components[3] == "Entry")
                   || (components[2] == "MutableMap"
                       && components[3] == "MutableEntry")
            {
                switch member {
                case "key", "component1": return "__kk_pair_first"
                case "value", "component2": return "__kk_pair_second"
                case "setValue": return "__kk_mutable_map_entry_setValue"
                default: break
                }
            }
            if sem.fqName == KnownCompilerNames(interner: interner).kotlinCollectionsSizeGetFQName, argumentCount == 1 {
                return "__kk_array_size"
            }
            if sem.fqName == KnownCompilerNames(interner: interner).kotlinLengthGetFQName, argumentCount == 1 {
                return "kk_string_length"
            }
            if components.count == 2 {
                switch components[1] {
                case "addSuppressed": return "__kk_throwable_appendSuppressed"
                case "getSuppressed": return "__kk_throwable_suppressedRaw"
                case "suppressedExceptions": return "__kk_throwable_suppressed_list"
                case "initCause": return "__kk_throwable_initCause"
                case "error": return "__kk_wasm_error"
                case "TODO": return "__kk_wasm_todo"
                case "runCatching": return "kk_runtime_result_run_catching"
                case "getValue" where argumentCount == 3:
                    return "kk_lazy_get_value"
                default: break
                }
            }
            if components.count == 3, components[1] == "comparisons" {
                switch member {
                case "compareValues", "compareNullable",
                     "compareValuesUnchecked":
                    return "__kk_wasm_compare_values"
                case "naturalOrder":
                    return "__kk_wasm_natural_order"
                case "reverseOrder":
                    return "__kk_wasm_reverse_order"
                case "minOf":
                    return argumentCount == 2 ? "__kk_wasm_min_of" : nil
                case "maxOf":
                    return argumentCount == 2 ? "__kk_wasm_max_of" : nil
                default: break
                }
            }
            if components.count >= 2, components[1] == "ranges" {
                if let helper = unsignedRangeIntrinsicName(
                    member: member, symbol: symbol, argumentCount: argumentCount
                ) {
                    return helper
                }
                switch member {
                case "until": return "__kk_op_rangeUntil"
                case "downTo": return "__kk_op_downTo"
                case "step": return "__kk_op_step"
                case "rangeTo": return "__kk_op_rangeTo"
                case "toList": return "__kk_range_to_list"
                case "contains": return "__kk_range_contains"
                case "isEmpty": return "__kk_range_isEmpty"
                case "first", "start": return "__kk_range_first"
                case "last", "endInclusive": return "__kk_range_last"
                case "iterator": return "__kk_range_for_in_iterator"
                default: break
                }
            }
            // `kotlin.collections` member/extension calls on the shared
            // `{array,count,flags}` box. Owner guard keeps Map-box members
            // (`isEmpty`, `contains`…) from reading the wrong slot layout;
            // List-box-only helpers must also check the declared receiver
            // of extensions: their package does not identify their layout.
            if components.count >= 3, components[1] == "collections" {
                let listBoxOwners: Set<String> = [
                    "Iterable", "MutableIterable", "Collection",
                    "MutableCollection", "List", "MutableList", "ArrayList",
                    "AbstractList", "AbstractCollection", "Set", "MutableSet",
                    "HashSet", "LinkedHashSet",
                ]
                if components.count == 3 || listBoxOwners.contains(components[2]) {
                    func projectedElementType(_ arg: TypeArg) -> TypeID? {
                        switch arg {
                        case let .invariant(id), let .out(id), let .in(id): id
                        case .star: nil
                        }
                    }
                    func elementIsFp(_ sig: FunctionSignature?) -> Bool {
                        guard let t = sig?.receiverType, let types,
                              case let .classType(ct) = types.kind(of: t),
                              let arg = ct.args.first
                        else { return false }
                        guard let argType = projectedElementType(arg) else { return false }
                        guard case .primitive(.double, _) = types.kind(of: argType)
                        else { return false }
                        return true
                    }
                    func isIterableFloat(_ sig: FunctionSignature?) -> Bool {
                        guard let receiver = sig?.receiverType, let types,
                              case let .classType(ct) = types.kind(of: receiver),
                              ct.nullability == .nonNull,
                              let receiverSymbol = symbols?.symbol(ct.classSymbol),
                              receiverSymbol.fqName.map({ interner.resolve($0) }) == ["kotlin", "collections", "Iterable"],
                              let arg = ct.args.first
                        else { return false }
                        guard let argType = projectedElementType(arg) else { return false }
                        guard case .primitive(.float, .nonNull) = types.kind(of: argType)
                        else { return false }
                        return true
                    }
                    func receiverIsPrimArray(
                        _ sig: FunctionSignature?, names: Set<String>
                    ) -> Bool {
                        primReceiverName(sig).map { names.contains($0) } ?? false
                    }
                    func primReceiverName(_ sig: FunctionSignature?) -> String? {
                        guard let t = sig?.receiverType, let types,
                              case let .classType(ct) = types.kind(of: t),
                              let sym = symbols?.symbol(ct.classSymbol),
                              let last = sym.fqName.last
                        else { return nil }
                        return interner.resolve(last)
                    }
                    func signedArrayNullableEndpoint(
                        _ sig: FunctionSignature?, intHelper: String, longHelper: String
                    ) -> String? {
                        guard argumentCount == 1,
                              let sig, let receiver = sig.receiverType, let types,
                              case let .classType(ct) = types.kind(of: receiver),
                              ct.nullability == .nonNull,
                              let receiverSymbol = symbols?.symbol(ct.classSymbol)
                        else { return nil }
                        let receiverName = receiverSymbol.fqName.map { interner.resolve($0) }
                        if case .primitive(.int, .nullable) = types.kind(of: sig.returnType),
                           receiverName == ["kotlin", "IntArray"]
                        {
                            return intHelper
                        }
                        if case .primitive(.long, .nullable) = types.kind(of: sig.returnType),
                           receiverName == ["kotlin", "LongArray"]
                        {
                            return longHelper
                        }
                        return nil
                    }
                    let arrayToListHelpers: [String: String] = [
                        "IntArray": "__kk_intArray_toList",
                        "LongArray": "__kk_longArray_toList",
                        "ShortArray": "__kk_shortArray_toList",
                        "ByteArray": "__kk_byteArray_toList",
                        "CharArray": "__kk_charArray_toList",
                        "BooleanArray": "__kk_booleanArray_toList",
                        "UIntArray": "__kk_uIntArray_toList",
                        "ULongArray": "__kk_uLongArray_toList",
                        "DoubleArray": "__kk_doubleArray_toList",
                        "FloatArray": "__kk_floatArray_toList",
                        "UByteArray": "__kk_uByteArray_toList",
                        "UShortArray": "__kk_uShortArray_toList",
                        "Array": "__kk_array_toList",
                    ]
                    let sig = symbols?.functionSignature(for: symbol)
                    if member == "sum", argumentCount == 1, isIterableFloat(sig) {
                        return "__kk_wasm_iterable_sum_float"
                    }
                    let hasListBoxReceiver: Bool
                    if components.count > 3 {
                        hasListBoxReceiver = true  // Owner checked above.
                    } else if let receiver = sig?.receiverType, let types,
                              case let .classType(receiverClass) = types.kind(of: receiver),
                              receiverClass.nullability == .nonNull,
                              let receiverSymbol = symbols?.symbol(receiverClass.classSymbol)
                    {
                        let receiverPath = receiverSymbol.fqName.map { interner.resolve($0) }
                        hasListBoxReceiver = receiverPath.count == 3
                            && receiverPath[0] == "kotlin" && receiverPath[1] == "collections"
                            && listBoxOwners.contains(receiverPath[2])
                    } else {
                        hasListBoxReceiver = false
                    }
                    func listBoxShim(_ helper: String) -> String? {
                        hasListBoxReceiver ? helper : nil
                    }
                    if member == "sum", argumentCount == 1, let sig, let receiver = sig.receiverType, let types,
                       sig.returnType == types.intType,
                       case let .classType(ct) = types.kind(of: receiver),
                       ct.nullability == .nonNull,
                       let receiverSymbol = symbols?.symbol(ct.classSymbol),
                       receiverSymbol.fqName.map({ interner.resolve($0) }) == ["kotlin", "collections", "Iterable"],
                       let arg = ct.args.first
                    {
                        if let argType = projectedElementType(arg) {
                            switch types.kind(of: argType) {
                            case .primitive(.int, .nonNull), .primitive(.byte, .nonNull), .primitive(.short, .nonNull):
                                return "__kk_wasm_iterable_sum_int32"
                            default: break
                            }
                        }
                    }
                    switch member {
                    case "indexOf": return listBoxShim("__kk_list_index_of")
                    case "lastIndexOf": return listBoxShim("__kk_list_last_index_of")
                    case "contains": return listBoxShim("__kk_set_contains")
                    case "first":
                        return argumentCount == 1 ? "__kk_wasm_iterable_first" : nil
                    case "firstOrNull":
                        if let helper = signedArrayNullableEndpoint(
                            sig, intHelper: "__kk_wasm_int_array_first_or_null",
                            longHelper: "__kk_wasm_long_array_first_or_null"
                        ) {
                            return helper
                        }
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_first_or_null" : nil
                    case "last":
                        return argumentCount == 1 ? "__kk_wasm_iterable_last" : nil
                    case "lastOrNull":
                        if let helper = signedArrayNullableEndpoint(
                            sig, intHelper: "__kk_wasm_int_array_last_or_null",
                            longHelper: "__kk_wasm_long_array_last_or_null"
                        ) {
                            return helper
                        }
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_last_or_null" : nil
                    case "single":
                        return argumentCount == 1 ? "__kk_wasm_iterable_single" : nil
                    case "singleOrNull":
                        if let helper = signedArrayNullableEndpoint(
                            sig, intHelper: "__kk_wasm_int_array_single_or_null",
                            longHelper: "__kk_wasm_long_array_single_or_null"
                        ) {
                            return helper
                        }
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_single_or_null" : nil
                    case "elementAt":
                        return "__kk_wasm_iterable_element_at"
                    case "elementAtOrNull":
                        return "__kk_wasm_iterable_element_at_or_null"
                    case "isEmpty": return listBoxShim("__kk_list_is_empty")
                    case "count":
                        return argumentCount == 1 ? "__kk_wasm_iterable_count" : nil
                    case "min":
                        return argumentCount == 1 ? "__kk_wasm_iterable_min" : nil
                    case "max":
                        return argumentCount == 1 ? "__kk_wasm_iterable_max" : nil
                    case "minOrNull", "maxOrNull":
                        guard argumentCount == 1 else { return nil }
                        if let sig, let receiver = sig.receiverType, let types,
                           case let .classType(ct) = types.kind(of: receiver),
                           ct.nullability == .nonNull,
                           let receiverSymbol = symbols?.symbol(ct.classSymbol)
                        {
                            let receiverName = receiverSymbol.fqName.map { interner.resolve($0) }
                            if case .primitive(.int, .nullable) = types.kind(of: sig.returnType),
                               receiverName == ["kotlin", "IntArray"]
                            {
                                return member == "minOrNull"
                                    ? "__kk_wasm_int_array_min_or_null" : "__kk_wasm_int_array_max_or_null"
                            }
                            if case .primitive(.long, .nullable) = types.kind(of: sig.returnType),
                               receiverName == ["kotlin", "LongArray"]
                            {
                                return member == "minOrNull"
                                    ? "__kk_wasm_long_array_min_or_null" : "__kk_wasm_long_array_max_or_null"
                            }
                        }
                        return member == "minOrNull"
                            ? "__kk_wasm_iterable_min_or_null" : "__kk_wasm_iterable_max_or_null"
                    case "joinToString":
                        return argumentCount >= 7
                            ? "__kk_wasm_join_to_string_full"
                            : "__kk_string_joinToString"
                    case "toList":
                        if let recv = primReceiverName(sig),
                           let helper = arrayToListHelpers[recv] {
                            return helper
                        }
                        return argumentCount == 1 ? listBoxShim("__kk_list_to_list") : nil
                    case "toMutableList":
                        if primReceiverName(sig) != nil {
                            return "__kk_wasm_prim_array_to_mutable_list"
                        }
                        return "__kk_wasm_iterable_to_mutable_list"
                    case "copyOf":
                        if argumentCount == 1, primReceiverName(sig) != nil {
                            return "__kk_wasm_prim_array_copy"
                        }
                        return nil
                    case "toMutableSet":
                        return "__kk_wasm_iterable_to_mutable_set"
                    case "toHashSet":
                        return "__kk_wasm_iterable_to_hash_set"
                    case "toSet":
                        return "__kk_wasm_iterable_to_set"
                    case "take":
                        return "__kk_wasm_iterable_take"
                    case "drop":
                        return "__kk_wasm_iterable_drop"
                    case "reversed":
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_reversed" : nil
                    case "distinct":
                        return "__kk_wasm_iterable_distinct"
                    case "flatten":
                        return "__kk_wasm_iterable_flatten"
                    case "filterNotNull":
                        return "__kk_wasm_iterable_filter_not_null"
                    case "zipWithNext":
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_zip_with_next" : nil
                    case "withIndex":
                        return "__kk_wasm_iterable_with_index"
                    case "unzip":
                        return "__kk_wasm_iterable_unzip"
                    case "chunked":
                        return "__kk_wasm_iterable_chunked"
                    case "zip":
                        return argumentCount == 2 ? "__kk_wasm_iterable_zip" : nil
                    case "sorted":
                        if receiverIsPrimArray(sig, names: [
                            "IntArray", "LongArray", "ShortArray",
                            "ByteArray", "CharArray", "BooleanArray",
                        ]) {
                            return "__kk_wasm_int_array_sorted"
                        }
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_sorted" : nil
                    case "sortedDescending":
                        if receiverIsPrimArray(sig, names: [
                            "IntArray", "LongArray", "ShortArray",
                            "ByteArray", "CharArray", "BooleanArray",
                        ]) {
                            return "__kk_wasm_int_array_sorted_desc"
                        }
                        return argumentCount == 1
                            ? "__kk_wasm_iterable_sorted_desc" : nil
                    case "sortedWith":
                        return "__kk_wasm_iterable_sorted_with"
                    case "sortedBy":
                        return "__kk_wasm_iterable_sorted_by"
                    case "sum" where argumentCount == 1 && receiverIsPrimArray(sig, names: ["UByteArray"]):
                        return "__kk_wasm_prim_array_sum_ubyte"
                    case "sum" where argumentCount == 1 && receiverIsPrimArray(sig, names: ["UShortArray"]):
                        return "__kk_wasm_prim_array_sum_ushort"
                    case "sortedByDescending":
                        return "__kk_wasm_iterable_sorted_by_desc"
                    case "sum" where argumentCount == 1 && receiverIsPrimArray(sig, names: ["UIntArray"]):
                        return "__kk_wasm_prim_array_sum_uint"
                    case "sum":
                        if receiverIsPrimArray(sig, names: ["FloatArray"]) {
                            return "__kk_wasm_prim_array_sum_float"
                        }
                        if receiverIsPrimArray(sig, names: ["DoubleArray"]) {
                            return "__kk_wasm_prim_array_sum_fp"
                        }
                        if receiverIsPrimArray(sig, names: [
                            "IntArray", "ShortArray", "ByteArray",
                        ]) {
                            return "__kk_wasm_prim_array_sum_int"
                        }
                        if receiverIsPrimArray(sig, names: ["LongArray", "ULongArray"]) {
                            return "__kk_wasm_prim_array_sum_long"
                        }
                        return elementIsFp(sig)
                            ? "__kk_wasm_iterable_sum_fp"
                            : "__kk_wasm_iterable_sum_int"
                    default: break
                    }
                }
            }
            if components.count == 4,
               components[0] == "kotlin", components[1] == "collections",
               member == "size", argumentCount == 1,
               ["List", "MutableList", "ArrayList", "Collection",
                "MutableCollection", "AbstractList", "AbstractCollection",
                "Iterable"].contains(components[2])
            {
                return "__kk_list_size"
            }
            if components.count == 3, components[1] == "text" {
                let sig = symbols?.functionSignature(for: symbol)
                let sigParamCount = sig?.parameterTypes.count ?? -1
                func isCharParam(_ index: Int) -> Bool {
                    guard let sig, index < sig.parameterTypes.count,
                          let types,
                          case .primitive(.char, _) = types.kind(of: sig.parameterTypes[index])
                    else { return false }
                    return true
                }
                let receiverIsChar: Bool = {
                    guard let t = sig?.receiverType, let types else { return false }
                    if case .primitive(.char, _) = types.kind(of: t) { return true }
                    return false
                }()
                switch member {
                case "uppercase", "toUpperCase", "titlecase":
                    return receiverIsChar
                        ? "__kk_wasm_char_upper_str"
                        : "__kk_wasm_string_upper"
                case "lowercase", "toLowerCase":
                    return receiverIsChar
                        ? "__kk_wasm_char_lower_str"
                        : "__kk_wasm_string_lower"
                case "uppercaseChar":
                    return "__kk_wasm_char_upper"
                case "titlecaseChar", "toTitleCase":
                    if argumentCount == 1, let sig, let receiver = sig.receiverType, let types,
                       case .primitive(.char, .nonNull) = types.kind(of: receiver),
                       case .primitive(.char, .nonNull) = types.kind(of: sig.returnType)
                    {
                        return "__kk_wasm_char_title"
                    }
                    return "__kk_wasm_char_upper"
                case "lowercaseChar":
                    return "__kk_wasm_char_lower"
                case "capitalize":
                    return "__kk_wasm_string_capitalize"
                case "decapitalize":
                    return "__kk_wasm_string_decapitalize"
                case "substring", "subSequence":
                    return argumentCount == 2
                        ? "__kk_wasm_string_substring"
                        : "__kk_wasm_string_substring_to"
                case "trim":
                    return argumentCount == 1 ? "__kk_wasm_string_trim" : nil
                case "trimStart":
                    return argumentCount == 1 ? "__kk_wasm_string_trim_start" : nil
                case "trimEnd":
                    return argumentCount == 1 ? "__kk_wasm_string_trim_end" : nil
                case "repeat":
                    return argumentCount == 2 ? "__kk_wasm_string_repeat" : nil
                case "reversed":
                    return argumentCount == 1 ? "__kk_wasm_string_reversed" : nil
                case "isEmpty":
                    return argumentCount == 1 ? "__kk_wasm_string_is_empty" : nil
                case "isNotEmpty":
                    return argumentCount == 1 ? "__kk_wasm_string_is_not_empty" : nil
                case "isBlank":
                    return argumentCount == 1 ? "__kk_wasm_string_is_blank" : nil
                case "isNotBlank":
                    return argumentCount == 1 ? "__kk_wasm_string_is_not_blank" : nil
                case "contains":
                    let char = isCharParam(0)
                    if argumentCount == 2 {
                        return char
                            ? "__kk_wasm_string_contains_char"
                            : "__kk_wasm_string_contains"
                    }
                    return char
                        ? "__kk_wasm_string_contains_char_ic"
                        : "__kk_wasm_string_contains_ic"
                case "indexOf":
                    return isCharParam(0)
                        ? "__kk_wasm_string_index_of_char"
                        : "__kk_wasm_string_index_of"
                case "lastIndexOf":
                    let hasStart = sigParamCount >= 3
                        || (sigParamCount < 0 && argumentCount >= 4)
                    switch (hasStart, isCharParam(0)) {
                    case (false, false): return "__kk_wasm_string_last_index_of_nostart"
                    case (false, true): return "__kk_wasm_string_last_index_of_char_nostart"
                    case (true, false): return "__kk_wasm_string_last_index_of"
                    case (true, true): return "__kk_wasm_string_last_index_of_char"
                    }
                case "startsWith":
                    let hasStart = sigParamCount >= 3
                        || (sigParamCount < 0 && argumentCount >= 4)
                    if hasStart { return "__kk_wasm_string_starts_with_at" }
                    return isCharParam(0)
                        ? "__kk_wasm_string_starts_with_char"
                        : "__kk_wasm_string_starts_with"
                case "endsWith":
                    return isCharParam(0)
                        ? "__kk_wasm_string_ends_with_char"
                        : "__kk_wasm_string_ends_with"
                case "replace":
                    return isCharParam(0)
                        ? "__kk_wasm_string_replace_char"
                        : "__kk_wasm_string_replace"
                case "replaceFirst":
                    return isCharParam(0)
                        ? "__kk_wasm_string_replace_first_char"
                        : "__kk_wasm_string_replace_first"
                case "split":
                    if sig?.valueParameterIsVararg.first == true { break }
                    return "__kk_wasm_string_split"
                case "get", "charAt":
                    return "kk_string_get"
                case "toInt":
                    return "__kk_wasm_string_to_int"
                case "toLong":
                    return "__kk_wasm_string_to_long"
                case "toIntOrNull":
                    return "__kk_wasm_string_to_int_or_null"
                case "toLongOrNull":
                    return "__kk_wasm_string_to_long_or_null"
                case "toBoolean":
                    return "__kk_wasm_string_to_boolean"
                case "toDouble":
                    return "__kk_wasm_string_to_double"
                case "toFloat":
                    return "__kk_wasm_string_to_float"
                case "toDoubleOrNull":
                    return "__kk_wasm_string_to_double_or_null"
                case "toFloatOrNull":
                    return "__kk_wasm_string_to_float_or_null"
                case "substringAfter":
                    return isCharParam(0)
                        ? "__kk_wasm_string_substring_after_char"
                        : "__kk_wasm_string_substring_after"
                case "substringBefore":
                    return isCharParam(0)
                        ? "__kk_wasm_string_substring_before_char"
                        : "__kk_wasm_string_substring_before"
                case "substringAfterLast":
                    return isCharParam(0)
                        ? "__kk_wasm_string_substring_after_last_char"
                        : "__kk_wasm_string_substring_after_last"
                case "substringBeforeLast":
                    return isCharParam(0)
                        ? "__kk_wasm_string_substring_before_last_char"
                        : "__kk_wasm_string_substring_before_last"
                case "removePrefix":
                    return "__kk_wasm_string_remove_prefix"
                case "removeSuffix":
                    return "__kk_wasm_string_remove_suffix"
                case "padStart":
                    return argumentCount >= 3 ? "__kk_wasm_string_pad_start" : nil
                case "padEnd":
                    return argumentCount >= 3 ? "__kk_wasm_string_pad_end" : nil
                case "lines":
                    return "__kk_wasm_string_lines"
                default: break
                }
            }
            guard fq.count == 3, fq[1] == "io" else {
                return nil
            }
            // `println(Any?)` must stringify through the Any path — the raw
            // writer reads a string layout and mangles heap objects.
            let isStringParam: Bool = {
                guard let sig = symbols?.functionSignature(for: symbol),
                      let p = sig.parameterTypes.first, let types,
                      case .stringStruct = types.kind(of: p)
                else { return false }
                return true
            }()
            // The declared overload, not the runtime word, distinguishes
            // a signed Int payload from an erased value or object handle.
            let isIntParam = argumentCount == 1 && types.map { types in
                symbols?.functionSignature(for: symbol)?.parameterTypes.first == types.intType
            } == true
            switch fq[2] {
            case "println":
                if argumentCount == 0 { return "__kk_wasm_println_empty" }
                if isIntParam { return "__kk_wasm_println_int" }
                return isStringParam ? "__kk_println_raw" : "__kk_println_any"
            case "print":
                if argumentCount == 0 { return "__kk_wasm_noop" }
                if isIntParam { return "__kk_wasm_print_int" }
                return isStringParam ? "__kk_print_raw" : "__kk_print_any"
            default: return nil
            }
        }
        return nil
    }

    private func unsignedRangeIntrinsicName(member: String, symbol: SymbolID, argumentCount: Int) -> String? {
        guard let types, let symbols,
              let receiver = symbols.functionSignature(for: symbol)?.receiverType
        else { return nil }
        let receiverKind: WasmUnsignedRangeReceiver
        switch types.kind(of: receiver) {
        case .primitive(.uint, _): receiverKind = .uint
        case .primitive(.ubyte, _): receiverKind = .ubyte
        case .primitive(.ushort, _): receiverKind = .ushort
        case .primitive(.ulong, _): receiverKind = .ulong
        case let .classType(receiverClass):
            guard let owner = symbols.symbol(receiverClass.classSymbol) else { return nil }
            receiverKind = .nominal(owner.fqName.map(interner.resolve))
        default:
            return nil
        }
        return selectWasmUnsignedRangeIntrinsicWithLean(
            receiver: receiverKind, member: member, argumentCount: argumentCount
        )
    }

    func primitiveCompanionGetterConstant(for getter: SymbolID?) -> KIRExprKind? {
        guard let getter, let symbols, let types,
              functionIndexBySymbol[getter] == nil,
              let property = symbols.accessorOwnerProperty(for: getter),
              symbols.extensionPropertyGetterAccessor(for: property) == getter,
              symbols.isSourceBackedSymbol(property)
        else { return nil }
        return ConstPropertyEvaluator.primitiveCompanionConstant(
            for: property, symbols: symbols, types: types, interner: interner
        )
    }

    enum CalleeResolution {
        case direct(Int)
        case emittedHelper(Int)
        case stub(String)
    }

    private func addWASIImport(
        _ name: String, params: [WasmValType], results: [WasmValType] = [.i32]
    ) -> Int {
        module.addImportFunction(
            module: "wasi_snapshot_preview1",
            name: name,
            type: WasmFuncType(params: params, results: results)
        )
    }

    func wasmImportFDWrite() -> Int {
        if fdWriteImport < 0 {
            fdWriteImport = addWASIImport("fd_write", params: [.i32, .i32, .i32, .i32])
        }
        return fdWriteImport
    }

    func wasmImportProcExit() -> Int {
        if procExitImport < 0 {
            procExitImport = addWASIImport("proc_exit", params: [.i32], results: [])
        }
        return procExitImport
    }

    func registerHostBridgeImports(
        for functions: [KIRFunction], jsClocks: Set<WasmJSClock>, jsRandomSeed: Bool
    ) {
        guard isWASI || (target.isWasmJS && (!jsClocks.isEmpty || jsRandomSeed)) else { return }
        let clocks = WasmRuntimeHelpers.clockBridges
        let randomName = WasmRuntimeHelpers.randomSeedBridge
        func usedRuntimeBridges(in names: Set<String>) -> Set<String> {
            let lookup = Dictionary(uniqueKeysWithValues: names.map { (interner.intern($0), $0) })
            var used: Set<String> = []
            func record(_ name: String, arity: Int? = nil) {
                if let arity, !WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity) { return }
                used.insert(name)
            }
            func recordLink(_ symbol: SymbolID?, arity: Int? = nil) {
                guard let symbol,
                      let link = symbols?.externalLinkNameIfKnown(for: symbol),
                      names.contains(link)
                else { return }
                record(link, arity: arity)
            }
            for function in functions {
                for instruction in function.body {
                    switch instruction {
                    case let .call(symbol, callee, args, _, _, _, _, _):
                        if let name = lookup[callee] {
                            if let symbol, symbols?.isUnlinkedOrdinaryTopLevelSourceFunction(symbol, named: callee) == true {
                                continue
                            }
                            record(name, arity: args.count)
                        }
                        recordLink(symbol, arity: args.count)
                    case let .virtualCall(symbol, callee, _, args, _, _, _, _):
                        if let name = lookup[callee] { record(name, arity: args.count + 1) }
                        recordLink(symbol, arity: args.count + 1)
                    case let .constValue(_, .externSymbolAddress(name)):
                        if let name = lookup[name] { used.insert(name) }
                    case let .constValue(_, .symbolRef(symbol)):
                        recordLink(symbol)
                    default:
                        break
                    }
                    if used == names { return used }
                }
            }
            return used
        }
        if !isWASI {
            var names = Set(clocks.compactMap { name, bridge -> String? in
                jsClocks.contains(bridge.jsClock.requiredClock) ? name : nil
            })
            if jsRandomSeed { names.insert(randomName) }
            let used = usedRuntimeBridges(in: names)
            let imports = Set(used.compactMap { clocks[$0]?.jsClock })
            for clock in WasmJSClockImport.allCases where imports.contains(clock) {
                jsClockImports[clock] = module.addImportFunction(
                    module: "kswiftk", name: clock.rawValue, type: clock.type
                )
            }
            if used.contains(randomName) {
                randomGetImport = module.addImportFunction(module: "kswiftk", name: "random_seed", type: .i64Signature(0))
            }
            return
        }
        let clockNames = Set(clocks.keys)
        let closeName = WasmRuntimeHelpers.wasiCloseBridge
        let readName = WasmRuntimeHelpers.wasiReadBridge
        let used = usedRuntimeBridges(in: clockNames.union([randomName, closeName, readName]))
        if !used.isDisjoint(with: clockNames) {
            clockTimeGetImport = addWASIImport("clock_time_get", params: [.i32, .i64, .i32])
        }
        if used.contains(randomName) {
            randomGetImport = addWASIImport("random_get", params: [.i32, .i32])
        }
        if used.contains(closeName) {
            fdCloseImport = addWASIImport("fd_close", params: [.i32])
        }
        if used.contains(readName) {
            fdReadImport = addWASIImport("fd_read", params: [.i32, .i32, .i32, .i32])
        }
    }

    func dataOffset(for bytes: [UInt8]) -> Int64 {
        guard dataPlacementError == nil else { return dataCursor }
        guard let placement = LeanWasmStaticDataLayout.place(cursor: dataCursor, length: bytes.count) else {
            // Runtime helpers emit without throwing. Finalization reports the first placement failure.
            dataPlacementError = .placement(cursor: dataCursor, length: bytes.count)
            return dataCursor
        }
        dataCursor = placement.nextCursor
        module.addDataSegment(offset: placement.offset, bytes: bytes)
        return placement.offset
    }

    func slotThunk(for symbol: SymbolID) -> (helper: String, arity: Int)? {
        guard let thunk = memberThunkInfo(for: symbol) else { return nil }
        guard let symbols, let member = symbols.symbol(memberDeclaration(for: symbol)),
              member.fqName.dropLast().map(interner.resolve) == ["kotlin", "collections", "HashMap"],
              WasmRuntimeHelpers.hashMapMemberHelpers.contains(thunk.helper)
        else { return (thunk.helper, thunk.arity) }
        return (WasmRuntimeHelpers.hashMapMemberPrefix + thunk.helper, thunk.arity)
    }

    private func memberDeclaration(for symbol: SymbolID) -> SymbolID {
        guard let symbols else { return symbol }
        var lookup = symbol
        if let owner = symbols.accessorOwnerProperty(for: symbol)
            ?? SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(symbol) {
            lookup = owner
        } else if SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(symbol) {
            let owner = SyntheticSymbolScheme.originalPropertySymbolFromSetterAccessor(symbol)
            if owner.rawValue >= 0 { lookup = owner }
        }
        return lookup
    }

    func memberThunkInfo(for symbol: SymbolID) -> LeanWasmMemberThunk? {
        guard let symbols else { return nil }
        let lookup = memberDeclaration(for: symbol)
        guard let sem = symbols.symbol(lookup) else { return nil }
        return resolveWasmMemberThunkWithLean(
            fqName: sem.fqName.map(interner.resolve),
            parameterCount: symbols.functionSignature(for: lookup)?.parameterTypes.count
        )
    }

    // Distinguish a supported WASI target whose import was not registered
    // from a target that does not offer that WASI capability.
    var unavailableHostReason: WasmStubReason {
        isWASI ? .hostImportUnavailable : .targetUnavailable
    }

    func hasClockImport(for name: String) -> Bool {
        if isWASI { return clockTimeGetImport != nil }
        guard let clock = WasmRuntimeHelpers.clockBridges[name]?.jsClock else { return false }
        return jsClockImports[clock] != nil
    }

    private func hostBridgeFailureReason(for name: String, argumentCount: Int) -> WasmStubReason? {
        let requirement: (arity: Int, available: Bool)
        if let bridge = WasmRuntimeHelpers.clockBridges[name] {
            requirement = (bridge.arity, hasClockImport(for: name))
        } else if WasmRuntimeHelpers.instantAccessorOffsets[name] != nil {
            requirement = (1, true)
        } else {
            switch name {
            case WasmRuntimeHelpers.randomSeedBridge:
                requirement = (0, randomGetImport != nil)
            case WasmRuntimeHelpers.wasiCloseBridge:
                requirement = (1, fdCloseImport != nil)
            case WasmRuntimeHelpers.wasiReadBridge:
                requirement = (4, fdReadImport != nil)
            case WasmRuntimeHelpers.wasiWriteBridge:
                requirement = (4, isWASI)
            default:
                return nil
            }
        }
        if argumentCount != requirement.arity { return .invalidArity }
        return requirement.available ? nil : unavailableHostReason
    }

    func emittedHelperIndex(for name: String, argumentCount: Int) -> Int {
        let key = "\(name)/\(argumentCount)"
        if let existing = helperIndexByName[key] { return existing }
        if let reason = hostBridgeFailureReason(for: name, argumentCount: argumentCount) {
            return stubIndex(for: name, argumentCount: argumentCount, reason: reason)
        }
        guard WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: argumentCount) else {
            return stubIndex(
                for: name, argumentCount: argumentCount,
                reason: WasmRuntimeHelpers.isEmittedHelperName(name) ? .invalidArity : .unknownCallee
            )
        }
        if name == "__kk_kclass_register_cast_name", argumentCount != 2 {
            return stubIndex(for: name, argumentCount: argumentCount, reason: .invalidArity)
        }
        // Pre-register the function index so helpers that call each other
        // transitively (e.g. `kk_any_to_string` → collection renderers →
        // `kk_any_to_string`) resolve the cycle instead of recursing.
        let index = module.addFunction(
            type: .i64Signature(argumentCount),
            name: "$\(name)"
        )
        helperIndexByName[key] = index
        var failureReason: WasmStubReason = .implementationUnavailable
        if let body = WasmRuntimeHelpers.emittedBody(
            for: name,
            argumentCount: argumentCount,
            context: self,
            failureReason: &failureReason
        ) {
            module.setBody(body, forFunctionIndex: index)
        } else {
            installTrapStub(name, argumentCount: argumentCount, reason: failureReason, index: index)
        }
        return index
    }

    private func recordStub(_ name: String, argumentCount: Int, reason: WasmStubReason) {
        unresolvedCallees.append(WasmStubRecord(
            callee: name, argumentCount: argumentCount, target: target, reason: reason
        ))
    }

    private func emitStderrWrite(_ message: String, into code: inout WasmCode) {
        let bytes = Array(message.utf8)
        let text = dataOffset(for: bytes)
        let vector = [UInt32(truncatingIfNeeded: text), UInt32(bytes.count), 0].flatMap { word in
            (0..<4).map { UInt8(truncatingIfNeeded: word >> ($0 * 8)) }
        }
        let vectorOffset = Int32(truncatingIfNeeded: dataOffset(for: vector))
        code.i32Const(2)
        code.i32Const(vectorOffset)
        code.i32Const(1)
        code.i32Const(vectorOffset + 8)
        code.call(fdWriteImport)
        code.op(WasmOpcode.drop)
    }

    func stubIndex(
        for name: String, argumentCount: Int, reason: WasmStubReason = .unknownCallee
    ) -> Int {
        let key = "\(name)/\(argumentCount)"
        if let existing = stubIndexByNameArity[key] { return existing }
        let index = module.addFunction(type: .i64Signature(argumentCount), name: "$stub_\(name)")
        stubIndexByNameArity[key] = index
        installTrapStub(name, argumentCount: argumentCount, reason: reason, index: index)
        return index
    }

    private func installTrapStub(_ name: String, argumentCount: Int, reason: WasmStubReason, index: Int) {
        recordStub(name, argumentCount: argumentCount, reason: reason)
        stubCalleeByFunctionIndex[index] = name
        var code = WasmCode()
        if fdWriteImport >= 0 {
            emitStderrWrite("Unimplemented wasm runtime callee: \(name)\n", into: &code)
        }
        code.op(WasmOpcode.unreachable)
        module.setBody(WasmRuntimeHelpers.finish(code: &code, extraLocals: 0), forFunctionIndex: index)
    }
}

public struct WasmEmitter {
    public init() {}

    public func emitModule(
        module kir: KIRModule,
        interner: StringInterner,
        symbols: SymbolTable?,
        types: TypeSystem?,
        entrySymbol: SymbolID?,
        target: TargetTriple,
        diagnostics: DiagnosticEngine?,
        assertionsMode: AssertionsMode = .jvm,
        jsClocks: Set<WasmJSClock> = [],
        jsRandomSeed: Bool = false
    ) throws -> WasmEmissionResult {
        let ctx = WasmModuleContext(
            kir: kir,
            interner: interner,
            symbols: symbols,
            types: types,
            isWASI: target.isWASI || (!target.isWasmJS && target.isWasm),
            target: target
        )

        let functions = ctx.emitFunctions()
        if ctx.isWASI {
            _ = ctx.wasmImportFDWrite()
            _ = ctx.wasmImportProcExit()
        }
        ctx.registerHostBridgeImports(for: functions, jsClocks: jsClocks, jsRandomSeed: jsRandomSeed)

        // Reserve funcref table slot 0 for a dispatch-error thunk. Vtable and
        // itable memory is zero-initialised, so an unwritten slot reads back
        // as 0 — without a real occupant here `call_indirect` would alias
        // whatever function landed at slot 0 (the native equivalent is
        // `kk_dispatch_error`). Every genuine registration gets a slot >= 1.
        let dispatchErrorIndex = ctx.module.addFunction(
            type: .i64Signature(0), name: "$__kk_wasm_dispatch_error"
        )
        var dispatchErrorBody = WasmCode()
        dispatchErrorBody.u(0)
        dispatchErrorBody.op(WasmOpcode.unreachable)
        dispatchErrorBody.op(WasmOpcode.end)
        ctx.module.setBody(WasmFunctionBody(bytes: dispatchErrorBody.bytes), forFunctionIndex: dispatchErrorIndex)
        _ = ctx.module.tableSlot(forFunction: dispatchErrorIndex)

        var ambiguous: Set<String> = []
        for function in functions {
            let index = ctx.module.addFunction(
                type: .i64Signature(function.params.count),
                name: interner.resolve(function.name)
            )
            ctx.functionIndexBySymbol[function.symbol] = index
            let name = interner.resolve(function.name)
            var lookupKeys = ["\(name)/\(function.params.count)"]
            if let linkName = symbols?.externalLinkNameIfKnown(for: function.symbol),
               linkName.hasPrefix("kk_fn_"),
               linkName != name
            {
                lookupKeys.append("\(linkName)/\(function.params.count)")
            }
            for key in lookupKeys {
                if ctx.functionIndexByNameArity[key] != nil {
                    ambiguous.insert(key)
                } else {
                    ctx.functionIndexByNameArity[key] = index
                }
            }
            var paramLocals: [Int32: Int] = [:]
            for (index, param) in function.params.enumerated() {
                paramLocals[param.symbol.rawValue] = index
            }
            ctx.paramIndexBySymbolByFunction[function.symbol] = paramLocals
        }
        for key in ambiguous {
            ctx.functionIndexByNameArity.removeValue(forKey: key)
        }

        for decl in kir.arena.declarations {
            guard case let .global(global) = decl else { continue }
            ctx.globalIndexBySymbol[global.symbol] = ctx.module.addGlobal(
                initialValue: 0,
                name: "$g\(global.symbol.rawValue)"
            )
        }
        ctx.thrownGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_thrown")
        // The Native entry point forces this state when requested. Wasm has
        // no process environment for default-mode opt-in; use JVM's off default.
        ctx.assertionsEnabledGlobal = ctx.module.addGlobal(
            initialValue: assertionsMode.forcedState == true ? 1 : 0,
            name: "$__kk_assertions_enabled"
        )
        ctx.heapGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_heap")
        ctx.edgeHeadGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_type_edges")
        ctx.typeEdgeEpochGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_type_edge_epoch")
        // Filled in after all bodies are emitted: the data segments grow as
        // string literals are discovered, so the heap base is only known then.
        ctx.dataEndGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_data_end")
        ctx.forceCheckedShutdownGlobal = ctx.module.addGlobal(initialValue: 0, name: "$__kk_debugging_force_checked_shutdown")

        var emissionErrors: [Error] = []
        for function in functions {
            do {
                let emission = WasmFunctionEmission(ctx: ctx, function: function)
                let body = try emission.emitBody()
                guard let index = ctx.functionIndexBySymbol[function.symbol] else { continue }
                ctx.module.setBody(body, forFunctionIndex: index)
            } catch {
                emissionErrors.append(error)
            }
        }
        if let first = emissionErrors.first {
            if let wasmError = first as? WasmEmitterError {
                diagnostics?.error(wasmError.diagnosticCode, wasmError.diagnosticMessage, range: nil)
            } else {
                diagnostics?.error(
                    "KSWIFTK-WASM-0003",
                    "wasm emission failed: \(first)",
                    range: nil
                )
            }
            throw first
        }

        let candidates = functions.compactMap { function -> (name: String, index: Int)? in
            guard let index = ctx.functionIndexBySymbol[function.symbol] else { return nil }
            let name = ctx.symbols?.externalLinkName(for: function.symbol)
                ?? interner.resolve(function.name)
            return (name, index)
        }
        let entryIndex = entrySymbol.flatMap { ctx.functionIndexBySymbol[$0] }
        guard let exports = selectWasmExportsWithLean(
            names: candidates.map(\.name), isWASI: ctx.isWASI, hasEntry: entryIndex != nil
        ) else {
            let error = WasmExportSelectionError.unavailable
            diagnostics?.error("KSWIFTK-WASM-0003", "wasm emission failed: \(error)", range: nil)
            throw error
        }
        for export in exports.functions {
            ctx.module.addExport(name: export.name, kind: .function, index: candidates[export.position].index)
        }
        var roots = exports.functions.map { candidates[$0.position].index }
        if let entryIndex, let exportName = exports.entryName {
            roots = [emitEntryWrapper(ctx: ctx, entryIndex: entryIndex, exportName: exportName)]
        }
        let directlyReached = ctx.module.functionsReachedByDirectCalls(from: roots)
        let directlyReachedStubs = ctx.stubCalleeByFunctionIndex
            .filter { directlyReached.contains($0.key) }
            .values.sorted()

        // Memory sizing: data segments are placed as they are discovered, so
        // the heap base is fixed now that all bodies are emitted. `$__kk_alloc`
        // lazily seeds the bump pointer from this global on first use, which
        // also covers direct calls to exported functions that skip `_start`.
        guard ctx.dataPlacementError == nil,
              let heap = LeanWasmStaticDataLayout.finish(cursor: ctx.dataCursor)
        else {
            let error = ctx.dataPlacementError ?? .heap(cursor: ctx.dataCursor)
            diagnostics?.error("KSWIFTK-WASM-0003", "wasm emission failed: \(error)", range: nil)
            throw error
        }
        ctx.module.setGlobalInitialValue(index: ctx.dataEndGlobal, value: heap.base)
        ctx.module.memoryMinPages = heap.pages
        ctx.module.exportMemoryName = exports.memoryName

        let unresolvedCallees = ctx.unresolvedCallees.sorted(by: WasmStubRecord.precedes)
        if !unresolvedCallees.isEmpty {
            let dumpAll = ProcessInfo.processInfo.environment["KSWIFTK_WASM_ALL_STUBS"] != nil
            let previewRecords = dumpAll ? unresolvedCallees : Array(ctx.unresolvedCallees.prefix(8))
            let names = unresolvedCallees.map(\.callee).joined(separator: ", ")
            let details = previewRecords.sorted(by: WasmStubRecord.precedes)
                .map(\.diagnosticSummary).joined(separator: ", ")
            diagnostics?.warning(
                "KSWIFTK-WASM-0001",
                "\(unresolvedCallees.count) runtime callee(s) have no wasm implementation yet and trap when called: \(names); unresolved calls: \(details)",
                range: nil
            )
        }
        for note in ctx.notes {
            diagnostics?.warning("KSWIFTK-WASM-0002", note, range: nil)
        }

        return WasmEmissionResult(
            bytes: ctx.module.encode(),
            unresolvedCallees: unresolvedCallees,
            directlyReachedStubs: directlyReachedStubs
        )
    }

    private func emitEntryWrapper(ctx: WasmModuleContext, entryIndex: Int, exportName: String) -> Int {
        var code = WasmCode()
        code.call(entryIndex)
        code.op(WasmOpcode.drop)
        code.globalGet(ctx.thrownGlobal)
        code.localSet(0)
        code.localGet(0)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.elseBranch()
        if ctx.isWASI {
            let prefix = "Uncaught Kotlin exception: "
            let prefixOffset = ctx.dataOffset(for: Array(prefix.utf8))
            code.i64Const(prefixOffset)
            code.i64Const(Int64(prefix.utf8.count))
            code.call(ctx.emittedHelperIndex(
                for: "__kk_string_literal_from_utf8",
                argumentCount: 2
            ))
            code.call(ctx.emittedHelperIndex(for: "__kk_printStderr", argumentCount: 1))
            code.op(WasmOpcode.drop)
            // Check-failure markers (small ints, not heap objects) would
            // crash __kk_throwable_toString; only stringify real objects.
            code.localGet(0)
            code.globalGet(ctx.dataEndGlobal)
            code.op(WasmOpcode.i64GeU)
            code.openIf()
            code.localGet(0)
            code.call(ctx.emittedHelperIndex(for: "__kk_throwable_toString", argumentCount: 1))
            code.call(ctx.emittedHelperIndex(for: "$__kk_println_stderr", argumentCount: 1))
            code.op(WasmOpcode.drop)
            code.end()
            code.i32Const(70) // EX_SOFTWARE
            code.call(ctx.wasmImportProcExit())
        }
        code.op(WasmOpcode.unreachable)
        code.end()
        let body = WasmRuntimeHelpers.finish(code: &code, extraLocals: 1)
        let index = ctx.module.addFunction(
            type: WasmFuncType(params: [], results: []),
            name: "$__kk_wasm_start"
        )
        ctx.module.setBody(body, forFunctionIndex: index)
        ctx.module.addExport(name: exportName, kind: .function, index: index)
        return index
    }
}
