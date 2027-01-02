import Foundation
@testable import Runtime
import Testing

// KUU-3701: the DeepRecursive trampoline's scope/function boxes are opaque
// runtime objects that stand in for kotlin.DeepRecursiveScope /
// kotlin.DeepRecursiveFunction. They carry no object type metadata, so
// nominal `is`/`as` checks recover their identity through
// runtimeDeepRecursiveNominalTypeID — including the receiver cast emitted by
// suspend function value adapters for `DeepRecursiveScope<T, R>.() -> R`.
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIsCheckDeepRecursiveBoxTests {
    private func nominalToken(_ name: String) -> Int {
        Int(6 | (runtimeStableNominalTypeID(fqName: name) << 9))
    }

    private func makeFunctionBox() -> RuntimeDeepRecursiveFunctionBox {
        RuntimeDeepRecursiveFunctionBox(
            fnPtr: 0,
            functionID: 0,
            closureRaw: 0,
            launcherArgCount: 2
        )
    }

    @Test
    func scopeBoxAnswersDeepRecursiveScopeChecks() {
        let scope = registerRuntimeObject(
            RuntimeDeepRecursiveScopeBox(function: makeFunctionBox()) as AnyObject
        )
        let scopeToken = nominalToken("kotlin.DeepRecursiveScope")
        #expect(kk_op_is(scope, scopeToken) == 1)
        #expect(kk_op_is(scope, nominalToken("kotlin.DeepRecursiveFunction")) == 0)
        #expect(kk_op_is(scope, nominalToken("kotlin.String")) == 0)
        var thrown = 0
        #expect(kk_op_cast(scope, scopeToken, &thrown) == scope)
        #expect(thrown == 0)
        _ = kk_op_cast(scope, nominalToken("kotlin.String"), &thrown)
        #expect(thrown != 0)
        #expect(kk_op_is(thrown, nominalToken("kotlin.ClassCastException")) == 1)
    }

    @Test
    func scopeBoxFollowsRegisteredSupertypeEdges() {
        let scopeTypeID = runtimeStableNominalTypeID(fqName: "kotlin.DeepRecursiveScope")
        runtimeRegisterTypeEdge(
            childTypeID: scopeTypeID,
            parentTypeID: runtimeStableNominalTypeID(fqName: "kotlin.Any")
        )
        let scope = registerRuntimeObject(
            RuntimeDeepRecursiveScopeBox(function: makeFunctionBox()) as AnyObject
        )
        #expect(kk_op_is(scope, nominalToken("kotlin.Any")) == 1)
    }

    @Test
    func functionBoxAnswersDeepRecursiveFunctionChecks() {
        let raw = registerRuntimeObject(makeFunctionBox() as AnyObject)
        let functionToken = nominalToken("kotlin.DeepRecursiveFunction")
        #expect(kk_op_is(raw, functionToken) == 1)
        #expect(kk_op_is(raw, nominalToken("kotlin.DeepRecursiveScope")) == 0)
        var thrown = 0
        #expect(kk_op_cast(raw, functionToken, &thrown) == raw)
        #expect(thrown == 0)
    }
}

@testable import Runtime
import Testing

/// Regression coverage for a bug where a Double/Float/Long/Int/... boxed
/// into an Any slot answered `is Number`/`is Comparable<*>` as false. Unlike
/// value classes and String, a boxed primitive carries no object type ID, so
/// `kk_op_is`'s nominalBase case had no way back to its Number/Comparable
/// ancestry -- fixed by `runtimePrimitiveBoxNominalTypeID` recovering the
/// identity from the box itself, the same way `runtimeIsStringBoxPointer`
/// already does for String.
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIsCheckPrimitiveNumberComparableTests {
    private var numberToken: Int { nominalTypeToken(for: "kotlin.Number") }
    private var comparableToken: Int { nominalTypeToken(for: "kotlin.Comparable") }

    @Test(arguments: ["Byte", "Short", "Int", "Long", "Float", "Double",
                      "UByte", "UShort", "UInt", "ULong", "Char", "Boolean", "LegacyInt"])
    func nominalPrimitiveBoxRegistersAncestryOnlyAfterMatching(kind: String) {
        let edgesRegistered = { runtimeStorage.withMetadataLock { $0.primitiveTypeEdgesRegistered } }
        #expect(!edgesRegistered())
        let enumBox = kk_enum_box_ordinal(1, 0, Int(runtimeStableNominalTypeID(fqName: "test.NominalPrimitiveEnum")))
        let unrelated = registerRuntimeObject(RuntimeStringBox("not primitive"))
        for box in [enumBox, unrelated] {
            #expect(kk_op_is(box, numberToken) == 0)
            #expect(!edgesRegistered())
        }
        let box: Int = switch kind {
        case "Byte": kk_box_byte(7)
        case "Short": kk_box_short(7)
        case "Int": kk_box_int(7)
        case "Long": kk_box_long_nonnull(7)
        case "Float": kk_box_float(0)
        case "Double": kk_box_double_nonnull(0)
        case "UByte": kk_box_ubyte(7)
        case "UShort": kk_box_ushort(7)
        case "UInt": kk_box_uint(7)
        case "ULong": kk_box_ulong_nonnull(7)
        case "Char": kk_box_char(65)
        case "Boolean": kk_box_bool(1)
        default: registerRuntimeObject(RuntimeIntBox(7, primitiveTypeBase: -1))
        }
        let name = kind == "LegacyInt" ? "Int" : kind
        #expect(kk_op_is(box, nominalTypeToken(for: "kotlin.\(name)")) == 1)
        #expect(edgesRegistered())
        #expect(kk_op_is(box, comparableToken) == 1)
        #expect(kk_op_is(box, numberToken) == (["Byte", "Short", "Int", "Long", "Float", "Double", "LegacyInt"].contains(kind) ? 1 : 0))
    }

    @Test
    func signedNumericBoxesInheritSerializableThroughNumber() {
        let serializableToken = nominalTypeToken(for: "java.io.Serializable")
        let boxes = [
            kk_box_byte(3), kk_box_short(3), kk_box_int(3), kk_box_long_nonnull(3),
            kk_box_float(kk_float_to_bits(3.0)), kk_box_double_nonnull(kk_double_to_bits(3.0)),
        ]
        for boxed in boxes {
            #expect(kk_op_is(boxed, serializableToken) == 1)
        }
        #expect(kk_op_is(kk_box_uint(3), serializableToken) == 0)
    }

    @Test
    func charAndBooleanBoxesInheritSerializableWithoutNumber() {
        let serializableToken = nominalTypeToken(for: "java.io.Serializable")
        let boxes = [kk_box_char(0), kk_box_char(0xFFFF), kk_box_bool(0), kk_box_bool(1)]
        for box in boxes {
            #expect(kk_op_is(box, serializableToken) == 1)
            #expect(kk_op_is(box, comparableToken) == 1)
            #expect(kk_op_is(box, numberToken) == 0)
            var thrown = 0
            #expect(kk_op_cast(box, serializableToken, &thrown) == box)
            #expect(thrown == 0)
        }

        let unsigned = [kk_box_ubyte(3), kk_box_ushort(3), kk_box_uint(3), kk_box_ulong_nonnull(3)]
        let wrappedChar = kk_tag_value_class_box(
            registerRuntimeObject(RuntimeCharBox(65)),
            Int(runtimeStableNominalTypeID(fqName: "test.WrappedSerializableChar"))
        )
        let wrappedBool = kk_tag_value_class_box(
            registerRuntimeObject(RuntimeBoolBox(true)),
            Int(runtimeStableNominalTypeID(fqName: "test.WrappedSerializableBool"))
        )
        for box in unsigned + [wrappedChar, wrappedBool, runtimeNullSentinelInt] {
            #expect(kk_op_is(box, serializableToken) == 0)
        }
    }

    @Test
    func signedNumericBoxesAreNumberAndComparable() {
        let boxedDouble = kk_box_double_nonnull(kk_double_to_bits(3.0))
        let boxedFloat = kk_box_float(kk_float_to_bits(3.0))
        let boxedLong = kk_box_long_nonnull(3)
        let boxedInt = kk_box_int(3)

        for boxed in [boxedDouble, boxedFloat, boxedLong, boxedInt, kk_box_byte(3), kk_box_short(3)] {
            #expect(kk_op_is(boxed, numberToken) == 1)
            #expect(kk_op_is(boxed, comparableToken) == 1)
        }
    }

    @Test
    func unsignedCharAndBooleanBoxesAreComparableButNotNumber() {
        // UInt/UByte/UShort share RuntimeIntBox with Int, distinguished only
        // by anyFallbackTag -- this is the non-obvious routing this test pins.
        let boxedUInt = kk_box_uint(3)
        let boxedChar = kk_box_char(67) // 'C'
        let boxedBool = kk_box_bool(1)

        for boxed in [boxedUInt, boxedChar, boxedBool] {
            #expect(kk_op_is(boxed, numberToken) == 0)
            #expect(kk_op_is(boxed, comparableToken) == 1)
        }
    }
}

@testable import Runtime
import Testing

/// KUU-952 regression coverage: range values and range iterators are
/// runtime-internal boxes allocated by the `__kk_*_rangeTo`/`downTo`/`until`
/// and `__kk_range_iterator`/`kk_iterable_iterator` factories, so they carry no
/// `objectTypeByPointer` metadata. `kk_op_is` recovers their nominal identity
/// structurally -- `RuntimeRangeBox` by its kind tag and
/// `RuntimeRangeIteratorBox` as `kotlin.collections.Iterator`.
///
/// `RuntimeRangeIteratorBox` intentionally answers `is Iterator` only: the
/// element-specialized `XIterator` classes (`IntIterator`/`CharIterator`/...)
/// can't be honored because member calls on an `XIterator` receiver lower to
/// vtable/itable dispatch that an unregistered box cannot answer, so claiming
/// them would turn `is IntIterator` into a reachable dispatch trap.
@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIsCheckRangeBoxTests {
    private var intRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.IntRange") }
    private var intProgressionToken: Int { nominalTypeToken(for: "kotlin.ranges.IntProgression") }
    private var longRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.LongRange") }
    private var longProgressionToken: Int { nominalTypeToken(for: "kotlin.ranges.LongProgression") }
    private var charRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.CharRange") }
    private var charProgressionToken: Int { nominalTypeToken(for: "kotlin.ranges.CharProgression") }
    private var uintRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.UIntRange") }
    private var uintProgressionToken: Int { nominalTypeToken(for: "kotlin.ranges.UIntProgression") }
    private var ulongRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.ULongRange") }
    private var ulongProgressionToken: Int { nominalTypeToken(for: "kotlin.ranges.ULongProgression") }
    private var closedRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.ClosedRange") }
    private var openEndRangeToken: Int { nominalTypeToken(for: "kotlin.ranges.OpenEndRange") }
    private var closedFloatingPointRangeToken: Int {
        nominalTypeToken(for: "kotlin.ranges.ClosedFloatingPointRange")
    }
    private var iterableToken: Int { nominalTypeToken(for: "kotlin.collections.Iterable") }
    private var iteratorToken: Int { nominalTypeToken(for: "kotlin.collections.Iterator") }
    private var mutableIteratorToken: Int { nominalTypeToken(for: "kotlin.collections.MutableIterator") }
    private var listIteratorToken: Int { nominalTypeToken(for: "kotlin.collections.ListIterator") }
    private var intIteratorToken: Int { nominalTypeToken(for: "kotlin.collections.IntIterator") }
    private var listToken: Int { nominalTypeToken(for: "kotlin.collections.List") }
    private var stringToken: Int { nominalTypeToken(for: "kotlin.String") }

    private func rangeBox(_ kind: RuntimeRangeKind, step: Int = 1) -> Int {
        registerRuntimeObject(RuntimeRangeBox(first: 1, last: 5, step: step, kind: kind))
    }

    @Test
    func rangeBoxesAnswerTheirOwnNominal() {
        let cases: [(kind: RuntimeRangeKind, range: Int, progression: Int)] = [
            (.intRange, intRangeToken, intProgressionToken),
            (.intProgression, intRangeToken, intProgressionToken),
            (.longRange, longRangeToken, longProgressionToken),
            (.longProgression, longRangeToken, longProgressionToken),
            (.charRange, charRangeToken, charProgressionToken),
            (.charProgression, charRangeToken, charProgressionToken),
            (.uintRange, uintRangeToken, uintProgressionToken),
            (.uintProgression, uintRangeToken, uintProgressionToken),
            (.ulongRange, ulongRangeToken, ulongProgressionToken),
            (.ulongProgression, ulongRangeToken, ulongProgressionToken),
        ]
        for (kind, rangeToken, progressionToken) in cases {
            let value = rangeBox(kind)
            if kind.isProgression {
                // A bare progression is not a ClosedRange (kotlinc: `5 downTo 1`
                // `is IntRange` is false).
                #expect(kk_op_is(value, rangeToken) == 0)
                #expect(kk_op_is(value, progressionToken) == 1)
                #expect(kk_op_is(value, closedRangeToken) == 0)
                #expect(kk_op_is(value, openEndRangeToken) == 0)
            } else {
                // A range is also its own progression (kotlinc: `1..5`
                // `is IntProgression` is true).
                #expect(kk_op_is(value, rangeToken) == 1)
                #expect(kk_op_is(value, progressionToken) == 1)
                #expect(kk_op_is(value, closedRangeToken) == 1)
                #expect(kk_op_is(value, openEndRangeToken) == 1)
            }
            #expect(kk_op_is(value, iterableToken) == 1)
        }
    }

    @Test
    func rangeBoxesRejectUnrelatedNominals() {
        let intRange = rangeBox(.intRange)
        #expect(kk_op_is(intRange, uintRangeToken) == 0)
        #expect(kk_op_is(intRange, longRangeToken) == 0)
        #expect(kk_op_is(intRange, ulongProgressionToken) == 0)
        #expect(kk_op_is(intRange, closedFloatingPointRangeToken) == 0)
        #expect(kk_op_is(intRange, listToken) == 0)
        #expect(kk_op_is(intRange, stringToken) == 0)
        #expect(kk_op_is(intRange, iteratorToken) == 0)

        let uintRange = rangeBox(.uintRange)
        #expect(kk_op_is(uintRange, intRangeToken) == 0)
        #expect(kk_op_is(uintRange, ulongRangeToken) == 0)
    }

    @Test
    func floatingPointRangeBoxesAnswerClosedFloatingPointRange() {
        let doubleRange = registerRuntimeObject(
            RuntimeDoubleRangeBox(first: 1.0, last: 5.0)
        )
        #expect(kk_op_is(doubleRange, closedFloatingPointRangeToken) == 1)
        #expect(kk_op_is(doubleRange, closedRangeToken) == 1)
        #expect(kk_op_is(doubleRange, openEndRangeToken) == 0)
        #expect(kk_op_is(doubleRange, iterableToken) == 0)
    }

    @Test
    func rangeIteratorsAnswerIteratorInterface() {
        for kind in [
            RuntimeRangeKind.intRange, .longRange, .charRange, .uintRange,
            .ulongRange, .intProgression,
        ] {
            let iterator = registerRuntimeObject(
                RuntimeRangeIteratorBox(current: 1, last: 5, step: 1, kind: kind)
            )
            #expect(kk_op_is(iterator, iteratorToken) == 1)
            #expect(kk_op_is(iterator, mutableIteratorToken) == 0)
            #expect(kk_op_is(iterator, listIteratorToken) == 0)
            #expect(kk_op_is(iterator, iterableToken) == 0)
            #expect(kk_op_is(iterator, stringToken) == 0)
        }
    }

    @Test
    func rangeIteratorsRejectSpecializedIteratorClasses() {
        // `is IntIterator` stays false deliberately: member calls on an
        // `IntIterator` receiver lower to vtable/itable dispatch the box can't
        // answer, so a true answer would open a reachable dispatch trap.
        let iterator = registerRuntimeObject(
            RuntimeRangeIteratorBox(current: 1, last: 5, step: 1, kind: .intRange)
        )
        #expect(kk_op_is(iterator, intIteratorToken) == 0)
    }

    @Test
    func iteratorFactoryProducesCheckableBox() {
        // End-to-end through the real factory: `__kk_range_iterator` must hand
        // back the box the nominalBase recovery recognizes.
        let range = kk_op_rangeTo(1, 5)
        let iterator = kk_range_iterator(range)
        #expect(kk_op_is(iterator, iteratorToken) == 1)
        #expect(kk_op_is(iterator, intRangeToken) == 0)
    }

    @Test
    func safeCastsUseTheSameRecovery() {
        let range = rangeBox(.intRange)
        #expect(kk_op_safe_cast(range, intRangeToken) == range)
        #expect(kk_op_safe_cast(range, closedRangeToken) == range)
        #expect(kk_op_safe_cast(range, uintRangeToken) == runtimeNullSentinelInt)

        let iterator = registerRuntimeObject(
            RuntimeRangeIteratorBox(current: 1, last: 5, step: 1, kind: .intRange)
        )
        #expect(kk_op_safe_cast(iterator, iteratorToken) == iterator)
        #expect(kk_op_safe_cast(iterator, intIteratorToken) == runtimeNullSentinelInt)
    }
}

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeIntegerTypeIdentityTests {
    private let tokens: [Int64] = [
        RuntimeTypeTokenEncoding.byteBase, RuntimeTypeTokenEncoding.shortBase,
        RuntimeTypeTokenEncoding.ubyteBase, RuntimeTypeTokenEncoding.ushortBase,
        RuntimeTypeTokenEncoding.uintBase, RuntimeTypeTokenEncoding.ulongBase,
        RuntimeTypeTokenEncoding.intBase, RuntimeTypeTokenEncoding.longBase,
    ]

    @Test
    func integerBoxesMatchTheirOwnType() {
        let legacy = [
            kk_box_byte(-128), kk_box_short(0x1234), kk_box_ubyte(255), kk_box_ushort(0x8000),
            kk_box_uint(0xDEADBEEF), kk_box_ulong_nonnull(Int.min), kk_box_int(42), kk_box_long_nonnull(Int.min),
        ]
        let fast = [
            kk_box_byte_static(-128), kk_box_short_static(0x1234), kk_box_ubyte_static(255), kk_box_ushort_static(0x8000),
            kk_box_uint_static(0xDEADBEEF), kk_box_ulong_nonnull_static(Int.min), kk_box_int_static(42), kk_box_long_nonnull_static(Int.min),
        ]
        for boxes in [legacy, fast] {
            for (index, box) in boxes.enumerated() {
                let token = tokens[index]
                #expect(kk_op_is(box, Int(token)) == 1)
                #expect(kk_op_is(box, Int(token | RuntimeTypeTokenEncoding.nullableBit)) == 1)
                #expect(kk_op_safe_cast(box, Int(token)) == box)
                var thrown = 0
                let cast = kk_op_cast(box, Int(token), &thrown)
                #expect(thrown == 0)
                #expect(cast == box)
            }
        }
    }

    @Test
    func integerBoxesRejectDifferentTypes() {
        let legacy = [
            kk_box_byte(-128), kk_box_short(0x1234), kk_box_ubyte(255), kk_box_ushort(0x8000),
            kk_box_uint(0xDEADBEEF), kk_box_ulong_nonnull(Int.min), kk_box_int(42), kk_box_long_nonnull(Int.min),
        ]
        let fast = [
            kk_box_byte_static(-128), kk_box_short_static(0x1234), kk_box_ubyte_static(255), kk_box_ushort_static(0x8000),
            kk_box_uint_static(0xDEADBEEF), kk_box_ulong_nonnull_static(Int.min), kk_box_int_static(42), kk_box_long_nonnull_static(Int.min),
        ]
        for boxes in [legacy, fast] {
            for (index, box) in boxes.enumerated() {
                for (target, token) in tokens.enumerated() where index != target {
                    #expect(kk_op_is(box, Int(token)) == 0)
                    #expect(kk_op_is(box, Int(token | RuntimeTypeTokenEncoding.nullableBit)) == 0)
                    #expect(kk_op_safe_cast(box, Int(token)) == runtimeNullSentinelInt)
                    var thrown = 0
                    _ = kk_op_cast(box, Int(token), &thrown)
                    #expect(thrown != 0)
                }
            }
        }
    }

    @Test
    func narrowBoxesPreservePayloadAndNull() {
        for (box, value) in [
            (kk_box_byte(-128), -128), (kk_box_byte_static(127), 127),
            (kk_box_short(-32768), -32768), (kk_box_short_static(32767), 32767),
        ] {
            #expect(kk_unbox_int(box) == value)
            #expect(kk_unbox_int_static(box) == value)
            #expect(kk_any_hashCode(box, 0) == value)
        }
        for box in [kk_box_byte, kk_box_short, kk_box_byte_static, kk_box_short_static] {
            #expect(box(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        }
        for token in tokens {
            #expect(kk_op_is(runtimeNullSentinelInt, Int(token)) == 0)
            #expect(kk_op_is(runtimeNullSentinelInt, Int(token | RuntimeTypeTokenEncoding.nullableBit)) == 1)
        }
    }

    @Test
    func nonIntegerAndNominalBoxesDoNotMatchIntegerTypes() {
        let enumBox = kk_enum_box_ordinal(1, 0, Int(runtimeStableNominalTypeID(fqName: "test.Entry")))
        let valueClassBox = kk_tag_value_class_box(
            kk_box_byte_static(1), Int(runtimeStableNominalTypeID(fqName: "test.WrappedByte"))
        )
        for box in [kk_box_bool(1), kk_box_char(65), kk_box_float(0), kk_box_double(0), enumBox, valueClassBox] {
            for token in tokens {
                #expect(kk_op_is(box, Int(token)) == 0)
            }
        }
    }
}

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeRangeClassLiteralTests {
    private var cases: [(RuntimeRangeKind, String)] {
        [(.intRange, "IntRange"), (.intProgression, "IntProgression"),
         (.longRange, "LongRange"), (.longProgression, "LongProgression"),
         (.charRange, "CharRange"), (.charProgression, "CharProgression"),
         (.uintRange, "UIntRange"), (.uintProgression, "UIntProgression"),
         (.ulongRange, "ULongRange"), (.ulongProgression, "ULongProgression")]
    }

    @Test(arguments: [false, true], [false, true])
    func cachedMissingOrShortNamesDoNotChangeRangeNames(metadataPresent: Bool, namedHint: Bool) throws {
        for (kind, simpleName) in cases {
            let qualifiedName = "kotlin.ranges." + simpleName
            let typeID = runtimeStableNominalTypeID(fqName: qualifiedName)
            let token = Int(truncatingIfNeeded:
                (typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift
                    | RuntimeTypeTokenEncoding.nominalBase)
            let shortHint = runtimeMakeStringRaw(simpleName)
            let hint = namedHint ? shortHint : 0
            let cached = __kk_kclass_create(token, hint)
            if metadataPresent {
                _ = __kk_kclass_register_metadata(token, shortHint, shortHint, 0, 0, 0, 0, 0)
            }
            let range = registerRuntimeObject(RuntimeRangeBox(first: 1, last: 2, step: 1, kind: kind))
            #expect(__kk_kclass_of(range, Int(RuntimeTypeTokenEncoding.anyBase), 0) == cached)
            #expect(runtimeRenderAnyForPrint(__kk_type_token_simple_name(token, hint)) == simpleName)
            #expect(runtimeRenderAnyForPrint(__kk_type_token_qualified_name(token, shortHint)) == qualifiedName)
            kk_gc_collect()
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(cached)) == simpleName)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(cached)) == qualifiedName)
        }
    }

    @Test func unrelatedClassNamedIntRangeKeepsItsQualifiedName() {
        let qualifiedName = "sample.IntRange"
        let typeID = runtimeStableNominalTypeID(fqName: qualifiedName)
        let token = Int(truncatingIfNeeded:
            (typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift
                | RuntimeTypeTokenEncoding.nominalBase)
        _ = __kk_kclass_register_metadata(
            token, runtimeMakeStringRaw(qualifiedName), runtimeMakeStringRaw("IntRange"),
            0, 0, 0, 0, 0
        )
        let value = kk_object_new(0, Int(typeID))
        let actual = __kk_kclass_of(value, Int(RuntimeTypeTokenEncoding.anyBase), 0)
        #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(actual)) == qualifiedName)
        #expect(runtimeRenderAnyForPrint(__kk_type_token_qualified_name(token, 0)) == qualifiedName)
    }

    @Test(arguments: [false, true], [false, true])
    func rangeIdentitySurvivesLiteralAndMetadataRegistrationOrder(literalFirst: Bool, metadataFirst: Bool) throws {
        for (kind, simpleName) in cases {
            let qualifiedName = "kotlin.ranges." + simpleName
            let typeID = runtimeStableNominalTypeID(fqName: qualifiedName)
            let token = Int(truncatingIfNeeded:
                (typeID & RuntimeTypeTokenEncoding.payloadMask) << RuntimeTypeTokenEncoding.payloadShift
                    | RuntimeTypeTokenEncoding.nominalBase)
            let registerMetadata = {
                _ = __kk_kclass_register_metadata(
                    token, runtimeMakeStringRaw(qualifiedName), runtimeMakeStringRaw(simpleName),
                    0, 0, 0, 0, 0
                )
            }
            if metadataFirst { registerMetadata() }
            let literal = literalFirst ? __kk_kclass_create(token, runtimeMakeStringRaw(qualifiedName)) : nil
            let range = registerRuntimeObject(RuntimeRangeBox(first: 1, last: 2, step: 1, kind: kind))
            let actual = __kk_kclass_of(range, Int(RuntimeTypeTokenEncoding.anyBase), runtimeMakeStringRaw("Any"))
            let expectedLiteral = literal ?? __kk_kclass_create(token, runtimeMakeStringRaw(qualifiedName))
            #expect(try #require(runtimeKClassBox(from: actual)).typeToken == token)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(actual)) == simpleName)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(actual)) == qualifiedName)
            #expect(actual == expectedLiteral)
            #expect(kk_op_is(range, token) == 1)
            // Collect before late registration so metadata cannot hide a lost name hint.
            kk_gc_collect()
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(actual)) == simpleName)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(actual)) == qualifiedName)
            if !metadataFirst { registerMetadata() }
            #expect(runtimeRenderAnyForPrint(__kk_kclass_simple_name(actual)) == simpleName)
            #expect(runtimeRenderAnyForPrint(__kk_kclass_qualified_name(actual)) == qualifiedName)
            #expect(__kk_kclass_of(range, Int(RuntimeTypeTokenEncoding.intBase), 0) == actual)
        }
    }
}
