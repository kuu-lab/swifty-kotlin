#if canImport(Testing)
import Foundation
import RuntimeABI
import Testing

// MARK: - Runtime Export / RuntimeABISpec Reconciliation

@Suite
struct ABIMismatchRuntimeExportParityTests {
    @Test
    func testOutputStreamAdapterFactoriesDoNotInvokeDownstreamIO() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_output_stream_bufferedWriter", "__kk_output_stream_encodingWith"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func staticPrimitiveCarriersUseInternalWordABI() throws {
        let boxes = [
            "int", "byte", "short", "uint", "ubyte", "ushort", "bool", "char", "float",
            "long", "long_nonnull", "ulong", "ulong_nonnull", "double", "double_nonnull",
        ]
        let unboxes = ["int", "bool", "long", "ulong", "float", "double", "double_nonnull", "char"]
        let expected = Set(boxes.map { "__kk_box_\($0)_static" } + unboxes.map { "__kk_unbox_\($0)_static" })
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        #expect(Set(RuntimeABISpec.staticPrimitiveBoxingFunctions.map(\.name)) == expected)
        for name in expected {
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.map(\.type) == [.intptr])
            #expect(spec.returnType == .intptr)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let publicUnbox = try #require(RuntimeABISpec.byName["kk_unbox_int"])
        #expect(exports[publicUnbox.name]?.parameterTypes == publicUnbox.parameterTypeStrings)
    }

    @Test
    func testPrimitiveArraySizesHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_intArray_size", "__kk_longArray_size", "__kk_byteArray_size",
            "__kk_shortArray_size", "__kk_uIntArray_size", "__kk_uLongArray_size",
            "__kk_doubleArray_size", "__kk_floatArray_size", "__kk_booleanArray_size",
            "__kk_charArray_size", "__kk_uByteArray_size", "__kk_uShortArray_size",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnType == .intptr)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Size reads do not relax checked indexing or allocation.
        for name in ["kk_array_new_checked", "kk_array_of_nulls", "kk_array_get", "kk_array_set"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
        }
    }

    @Test
    func testFlatStringTransformationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "kk_string_compareTo_flat",
            "kk_string_lowercase_flat",
            "kk_string_uppercase_flat",
            "kk_string_replace_flat",
            "kk_string_replaceFirst_flat",
            "__kk_locale_new_language_country_flat",
            "__kk_lowercase_locale_flat",
            "__kk_uppercase_locale_flat",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_string_first_flat", "__kk_string_toUIntOrNull_radix_flat"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testNullableDefaultRangeSelectionHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_int_range_box_or_null", "__kk_range_firstOrNull", "__kk_range_lastOrNull",
            "__kk_range_randomOrNull", "__kk_long_range_randomOrNull", "__kk_char_range_randomOrNull",
            "__kk_uint_range_randomOrNull", "__kk_ulong_range_randomOrNull",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_range_firstOrNull_predicate", "__kk_range_lastOrNull_predicate", "__kk_range_random"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testRangeConstructorsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_char_rangeTo", "__kk_uint_rangeTo", "__kk_ulong_rangeTo"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.map(\.type) == [.intptr, .intptr])
            #expect(spec.returnType == .intptr)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Arbitrary user callbacks in range HOFs still use a real thrown channel.
        for name in ["__kk_range_forEach", "__kk_range_map", "__kk_range_reduce"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
        }
    }

    @Test
    func testCoroutineRootRegistrationHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_register_coroutine_root", "kk_unregister_coroutine_root"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.nullableOpaquePointer.rawValue])
            #expect(spec.returnType == .void)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testRuntimeExportsHaveMatchingRuntimeABISpecEntries() throws {
        let exported = try runtimeExportedABIs()
        let specNames = Set(RuntimeABISpec.allFunctions.map { $0.name })
        let exportedNames = Set(exported.map { $0.name })
        #expect(exportedNames.count == exported.count, "Runtime export names must be unique across source files")
        let missing = exportedNames.subtracting(specNames).sorted()

        #expect(
            missing.isEmpty,
            "Runtime exported ABI names missing from RuntimeABISpec: \(missing.joined(separator: ", "))"
        )
    }

    @Test
    func vtableRegistrationUsesInternalThreeWordABI() throws {
        let name = "__kk_object_register_vtable_method"
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        let spec = try #require(RuntimeABISpec.byName[name])
        let export = try #require(exports[name])
        let legacy = String(name.dropFirst(2))
        #expect(RuntimeABISpec.byName[legacy] == nil)
        #expect(exports[legacy] == nil)
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(spec.parameters.map(\.name) == ["objectRaw", "methodSlot", "functionRaw"])
        #expect(spec.parameters.map(\.type) == [.intptr, .intptr, .intptr])
        #expect(spec.returnType == .intptr)
        #expect(spec.parameterTypeStrings == export.parameterTypes)
        #expect(spec.returnTypeString == export.returnType)
    }

    @Test
    func testKClassNameRegistrationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_kclass_register_display_name", "__kk_kclass_register_cast_name"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Object initialization is not a pure metadata registration.
        let checked = try #require(RuntimeABISpec.byName["__kk_kclass_object_instance"])
        #expect(checked.isThrowing)
        let checkedHasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(checkedHasThrownResult)
        #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(checked.name))
    }

    @Test
    func testPinnedHandleLifecycleHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_pin_object", "kk_pinned_get", "kk_unpin_object"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testRuntimeExportSignaturesMatchRuntimeABISpec() throws {
        let specsByName = Dictionary(uniqueKeysWithValues: RuntimeABISpec.allFunctions.map { ($0.name, $0) })
        for exported in try runtimeExportedABIs() {
            // Generic Swift signatures cannot satisfy this C ABI registry.
            #expect(exported.returnType != "generic", "Runtime export '\(exported.name)' from \(exported.source) has no concrete C ABI signature")
            guard exported.returnType != "generic" else { continue }
            let spec = try #require(
                specsByName[exported.name],
                "Runtime export '\(exported.name)' from \(exported.source) has no RuntimeABISpec entry"
            )
            #expect(
                spec.returnTypeString == exported.returnType,
                "Return type mismatch for runtime export '\(exported.name)' from \(exported.source)"
            )
            #expect(
                spec.parameterTypeStrings == exported.parameterTypes,
                "Parameter type mismatch for runtime export '\(exported.name)' from \(exported.source)"
            )
        }
    }

    @Test
    func testCoroutineContextAndDispatcherStateDoesNotInvokeThrowingCallbacks() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_dispatcher_is_unconfined",
            "__kk_dispatcher_is_dispatch_needed",
            "kk_coroutine_name_create",
            "kk_coroutine_name_get",
            "kk_coroutine_name_key",
            "kk_coroutine_name_key_get",
            "kk_context_get_dispatcher",
            "kk_coroutine_scope_is_active",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_context_get_dispatch", "kk_context_fold", "__kk_dispatcher_immediate"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testNullableFloatingStringParsersHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_string_toDoubleOrNull", "__kk_string_toFloatOrNull"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)

            let flat = try #require(RuntimeABISpec.byName[name + "_flat"])
            #expect(!flat.isThrowing)
            let flatHasThrownResult = flat.parameters.contains(where: \.isThrownResult)
            #expect(!flatHasThrownResult)
        }

        for name in ["__kk_string_toDouble", "__kk_string_toFloat",
                     "__kk_string_toDouble_flat", "__kk_string_toFloat_flat"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }

    @Test
    func testAssertionStateControlHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        let names = ["__kk_assertions_enabled", "kk_assertions_set_enabled"]
        for (index, name) in names.enumerated() {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.count == index)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testMatchResultDestructuredAccessHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_match_result_destructured", "__kk_match_result_destructured_match"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let compile = try #require(RuntimeABISpec.byName["__kk_regex_create_flat"])
        #expect(compile.isThrowing)
        let hasThrownResult = compile.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    @Test
    func testCdeclExportsAreDetectedWithEitherAttributeOrder() throws {
        let source = """
        @_cdecl("kk_test_after")
        @discardableResult
        public func testAfter(_ value: Int) -> Int { value }

        @discardableResult
        @_cdecl("kk_test_before")
        public func testBefore(_ value: Int) -> Int { value }
        """
        let exports = try runtimeExportedABIs(in: source, sourcePath: "fixture.swift")
        #expect(Set(exports.map(\.name)) == ["kk_test_after", "kk_test_before"])
        for export in exports {
            #expect(export.returnType == RuntimeABICType.intptr.rawValue)
            #expect(export.parameterTypes == [RuntimeABICType.intptr.rawValue])
        }
    }

    @Test
    func testRuntimeExportParserKeepsIndependentFixtureResultsAndErrors() throws {
        let patterns = try RuntimeExportPatterns()
        let first = try runtimeExportedABIs(
            in: #"@_cdecl("fixture_first") public func first(_ value: Int) -> Int { value }"#,
            sourcePath: "first.swift", patterns: patterns
        )
        #expect(first.map(\.name) == ["fixture_first"])
        #expect(first.map(\.source) == ["first.swift"])

        do {
            _ = try runtimeExportedABIs(
                in: #"@_cdecl("fixture_bad") public func bad(_ value: UnknownType) -> Int { 0 }"#,
                sourcePath: "bad.swift", patterns: patterns
            )
            Issue.record("Expected the unmapped ABI type to fail parsing")
        } catch let error as RuntimeExportParseError {
            #expect(error.description == "Runtime export uses an unmapped Swift ABI type in bad.swift: UnknownType")
        }

        let last = try runtimeExportedABIs(
            in: #"@_silgen_name("fixture_last") public func last(_ value: Int32) -> Int32 { value }"#,
            sourcePath: "last.swift", patterns: patterns
        )
        #expect(last.map(\.name) == ["fixture_last"])
        #expect(last.map(\.source) == ["last.swift"])
        #expect(last.first?.parameterTypes == [RuntimeABICType.int32.rawValue])
    }

    @Test
    func testMutexAndSemaphoreNonblockingStateOperationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_mutex_create",
            "__kk_mutex_tryLock",
            "__kk_mutex_isLocked",
            "__kk_mutex_holdsLock",
            "__kk_semaphore_tryAcquire",
            "__kk_semaphore_availablePermits",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_mutex_tryLock_owner", "__kk_mutex_unlock_owner", "kk_semaphore_release"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func nominalAncestryRegistrationUsesInternalTwoWordExports() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for (name, parent) in [("__kk_type_register_super", "superTypeId"), ("__kk_type_register_iface", "ifaceTypeId")] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(spec.parameters.map(\.name) == ["childTypeId", parent])
            #expect(spec.parameters.map(\.type) == [.intptr, .intptr])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
        }
    }

    @Test
    func testKClassMetadataRegistrationHasNoThrownResultChannel() throws {
        let name = "__kk_kclass_register_metadata"
        let exports = try runtimeExportedABIs()
        let export = try #require(exports.first { $0.name == name })
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(spec.parameterTypeStrings == Array(repeating: RuntimeABICType.intptr.rawValue, count: 8))
        #expect(spec.parameterTypeStrings == export.parameterTypes)
        #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
        #expect(spec.returnTypeString == export.returnType)
        let checked = try #require(RuntimeABISpec.byName["__kk_kclass_object_instance"])
        let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(checked.isThrowing)
        #expect(hasThrownResult)
        #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(checked.name))
    }

    @Test
    func testRawNumericOperationsHaveNoThrownResultChannel() throws {
        let names = [
            "kk_float_to_bits", "kk_bits_to_float", "kk_double_to_bits", "kk_bits_to_double",
            "kk_uint_to_float", "kk_uint_to_double", "kk_ulong_to_float", "kk_ulong_to_double",
            "kk_ubyte_to_float", "kk_ubyte_to_double", "kk_ushort_to_float", "kk_ushort_to_double",
            "kk_ubyte_to_ushort", "kk_ushort_to_ubyte",
            "__kk_math_truncate", "__kk_math_acosh", "__kk_math_asinh", "__kk_math_atanh",
            "kk_char_toInt", "kk_char_toDouble", "kk_char_directionality",
            "__kk_char_digit_value", "__kk_char_numeric_value", "kk_char_toIntOrNull",
            "kk_char_toDoubleOrNull",
        ]
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in names {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_op_dfloor_mod", "__kk_op_ffloor_mod"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.map(\.name) == ["lhs", "rhs"])
            #expect(spec.parameterTypeStrings == Array(repeating: RuntimeABICType.intptr.rawValue, count: 2))
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
        }
        // Floating-point zero divisors yield NaN; the corresponding integer
        // operations still propagate ArithmeticException instead.
        for name in ["kk_op_floor_mod", "kk_op_lfloor_mod"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.name == "outThrown")
        }
    }

    @Test
    func testUnindexedTextConversionOperationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_string_from_utf8", "__kk_string_codePointCount", "__kk_string_toBigDecimalOrNull"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_string_codePointCount_from", "__kk_string_codePointCount_range", "__kk_string_toBigDecimal"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testPairAccessUsesCanonicalRuntimeSymbolsOnly() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for legacy in ["component1", "component2"] {
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
        }
        for name in ["__kk_pair_first", "__kk_pair_second"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testPrimitiveArrayListCopiesHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_intArray_toList", "__kk_longArray_toList", "__kk_byteArray_toList",
            "__kk_shortArray_toList", "__kk_uIntArray_toList", "__kk_uLongArray_toList",
            "__kk_doubleArray_toList", "__kk_floatArray_toList", "__kk_booleanArray_toList",
            "__kk_charArray_toList", "__kk_uByteArray_toList", "__kk_uShortArray_toList",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.map(\.type) == [.intptr])
            #expect(spec.returnType == .intptr)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Checked access and allocation retain their actual exception channels.
        for name in ["kk_array_new_checked", "kk_array_get", "kk_array_set", "__kk_list_get"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
        }
    }

    @Test
    func testDispatchTableLookupsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for (name, parameterNames) in [
            ("__kk_itable_lookup", ["receiver", "ifaceSlot", "methodSlot"]),
            ("__kk_itable_lookup_dynamic", ["receiver", "interfaceTypeID", "methodSlot"]),
            ("__kk_vtable_lookup", ["receiver", "slot"]),
            ("__kk_vtable_lookup_or_default", ["receiver", "slot", "defaultMethod"]),
        ] {
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(spec.parameters.map(\.name) == parameterNames)
            #expect(spec.parameters.allSatisfy { $0.type == .intptr })
            #expect(spec.returnType == .intptr)
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        // This is a fatal dispatch trap, not a recoverable Kotlin exception.
        // Keep the physical zero-argument word signature used by NativeEmitter.
        let trap = try #require(RuntimeABISpec.byName["kk_dispatch_error"])
        let export = try #require(exports[trap.name])
        #expect(!trap.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(trap.name))
        #expect(trap.parameters.isEmpty)
        #expect(trap.returnType == .intptr)
        #expect(trap.parameterTypeStrings == export.parameterTypes)
        #expect(trap.returnTypeString == export.returnType)

        let checked = try #require(RuntimeABISpec.byName["__kk_compare_with_comparator"])
        #expect(checked.isThrowing)
        let checkedHasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(checkedHasThrownResult)
    }

    @Test
    func testDurationArithmeticUsesBundledDeclarationRatherThanLegacyExport() throws {
        #expect(RuntimeABISpec.byName["kk_duration_plus"] == nil)
        let exports = try runtimeExportedABIs()
        #expect(!exports.contains { $0.name == "kk_duration_plus" })
        let instantUntil = try #require(RuntimeABISpec.byName["kk_instant_until"])
        #expect(!instantUntil.isThrowing)
    }

    @Test
    func testDurationIntegralUnitConversionsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_duration_inWholeNanoseconds", "kk_duration_toDuration_long"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testSchedulerClockUsesWordABI() throws {
        for name in [RuntimeABISpec.testScopeCurrentTimeSpec, RuntimeABISpec.testSchedulerCurrentTimeSpec] {
            let spec = try name.requireRegistration()
            #expect(spec.returnType == .intptr)
            #expect(spec.parameters.map(\.type) == [.intptr])
        }
        let advance = try RuntimeABISpec.testSchedulerAdvanceTimeBySpec.requireRegistration()
        #expect(advance.parameters.map(\.type) == [.intptr, .intptr])
    }

    @Test
    func testKConstructorRegistrationIsNonthrowingButInvocationRetainsThrownChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        let registration = try #require(RuntimeABISpec.byName["__kk_kconstructor_create"])
        let export = try #require(exports[registration.name])
        #expect(!registration.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(registration.name))
        #expect(registration.parameterTypeStrings == export.parameterTypes)
        #expect(registration.returnTypeString == export.returnType)

        for name in ["__kk_kcallable_call", "__kk_kcallable_call_by"] {
            let invocation = try #require(RuntimeABISpec.byName[name])
            #expect(invocation.isThrowing)
            let hasThrownResult = invocation.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }

    @Test
    func testUnicodeCharQueriesAndCaseMappingsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "kk_char_isIdentifierIgnorable", "kk_char_isJavaIdentifierPart", "kk_char_isJavaIdentifierStart",
            "__kk_char_uppercase_string", "__kk_char_lowercase_string",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testPointerHandleAddressOperationsHaveNoThrownResultChannel() throws {
        let names = [
            "kk_cpointer_new", "kk_cpointer_address", "kk_cpointer_toLong",
            "kk_copaque_pointer_new", "kk_copaque_pointer_address",
        ]
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in names {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testCharCodeAndCaseReadersHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_char_code", "__kk_char_is_uppercase", "__kk_char_is_lowercase"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
        }

        // Checked indexing and invalid Char progression steps must still throw.
        for name in ["kk_char_sequence_get", "__kk_char_progression_fromClosedRange"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }

    @Test
    func testByteArrayOutputStreamStorageOperationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_bytearray_output_stream_new_default", "__kk_bytearray_output_stream_to_byte_array",
            "__kk_bytearray_output_stream_reset", "__kk_bytearray_output_stream_size",
            "__kk_bytearray_output_stream_to_string",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let checked = try #require(RuntimeABISpec.byName["__kk_bytearray_output_stream_new"])
        #expect(checked.isThrowing)
        let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    @Test
    func testAtomicPrimitiveArrayConstructionAndSizeHaveNoThrownResultChannel() throws {
        let names = [
            "kk_atomic_int_array_create", "kk_atomic_int_array_size",
            "kk_atomic_long_array_create", "kk_atomic_long_array_size",
        ]
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in names {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testMigratedBridgeExportsPreserveThrowingChannelContract() throws {
        let expected: [(spec: RuntimeABIFunctionSpec, isThrowing: Bool)] = [
            (RuntimeABISpec.sequenceFilterNotSpec, false),
            (RuntimeABISpec.sequenceContainsSpec, false),
            (RuntimeABISpec.sequenceElementAtOrNullSpec, false),
            (RuntimeABISpec.bridgeMutableListAddSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionAddSpec, false),
            (RuntimeABISpec.bridgeMutableCollectionAddThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionRemoveThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionClearThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionAddAllThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionRemoveAllThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableCollectionRetainAllThrowingSpec, true),
            (RuntimeABISpec.bridgeMutableSetAddSpec, true),
            (RuntimeABISpec.bridgeMutableSetRemoveSpec, true),
            (RuntimeABISpec.bridgeMutableMapPutSpec, true),
            (RuntimeABISpec.bridgeMutableMapRemoveSpec, true),
            (RuntimeABISpec.bridgeMutableMapClearSpec, true),
        ]
        let exportsByName = Dictionary(grouping: try runtimeExportedABIs(), by: \.name)

        for item in expected {
            let spec = try item.spec.requireRegistration()
            let export = try #require(exportsByName[spec.name]?.first, "Missing runtime export \(spec.name)")
            let exportHasThrownChannel = export.parameterTypes.last == RuntimeABICType.nullableIntptrPointer.rawValue
            #expect(spec.isThrowing == item.isThrowing)
            #expect(
                exportHasThrownChannel == item.isThrowing,
                "Runtime export \(spec.name) has the wrong throwing channel"
            )
            #expect(
                spec.parameters.map(\.type.rawValue) == export.parameterTypes,
                "Runtime export \(spec.name) parameter types must match RuntimeABISpec"
            )
            #expect(
                spec.returnType.rawValue == export.returnType,
                "Runtime export \(spec.name) return type must match RuntimeABISpec"
            )
        }
    }

    @Test
    func compilerGCFramesUseInternalNonthrowingExports() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        let entries: [(String, [String])] = [
            ("__kk_gc_push_root_frame", ["rootSlots", "rootCount"]),
            ("__kk_gc_frame_leave", ["returnValue", "hasRootFrame"]),
            ("__kk_gc_shadow_push", []),
            ("__kk_gc_shadow_set", ["slot", "value"]),
            ("__kk_gc_shadow_pop", ["result", "thrown"]),
            ("__kk_gc_frame_enter", ["rootSlots", "rootCount"]),
            ("__kk_gc_frame_enter_traced", ["rootSlots", "rootCount", "classNameRaw", "methodNameRaw", "fileNameRaw", "line"]),
            ("__kk_gc_frame_exit", ["result", "thrown"]),
        ]
        for (name, parameters) in entries {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            let types: [RuntimeABICType] = parameters.map { $0 == "rootSlots" ? .nullableOpaquePointer : .intptr }
            #expect(spec.parameters.map(\.name) == parameters)
            #expect(spec.parameters.map(\.type) == types)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
        }
        for name in ["kk_gc_collect", "kk_gc_schedule"] {
            #expect(RuntimeABISpec.byName[name] != nil)
            #expect(exports[name] != nil)
        }
    }

    @Test
    func testNativePointerUTFDecodersHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_cpointer_toKStringFromUtf16", "kk_cpointer_toKStringFromUtf32"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let checked = try #require(RuntimeABISpec.byName["__kk_byteArray_toKString"])
        #expect(checked.isThrowing)
        let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    @Test
    func testEmptySortedCollectionsAndDescendingViewsDoNotInvokeComparators() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_tree_set_new",
            "__kk_tree_set_init",
            "__kk_tree_map_new",
            "__kk_tree_map_init",
            "__kk_sorted_set_descending",
            "__kk_sorted_map_descending",
            "__kk_sorted_map_descending_key_set",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_sorted_set_sub_set", "__kk_sorted_map_first_key"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func enumArraysAndEntriesHaveInternalWordSignatures() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        let entries = [
            ("__kk_enum_make_values_array", ["valuesRaw", "count", "classID"]),
            ("__kk_enum_register_values", ["typeToken", "valuesRaw", "count"]),
            ("__kk_enum_values_for_token", ["typeToken"]),
            ("__kk_enum_make_entries_list", ["valuesRaw", "count"]),
            ("__kk_enum_make_entries_list_cached", ["valuesRaw", "count", "classID"]),
        ]
        for (name, parameters) in entries {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(spec.parameters.map(\.name) == parameters)
            #expect(spec.parameterTypeStrings == Array(repeating: RuntimeABICType.intptr.rawValue, count: parameters.count))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            let legacy = String(name.dropFirst(2))
            #expect(RuntimeABISpec.byName[legacy] == nil)
            #expect(exports[legacy] == nil)
        }
        #expect(RuntimeABISpec.byName["kk_enum_compareTo"] != nil)
        #expect(exports["kk_enum_compareTo"] != nil)
    }

    @Test
    func testArrayBackedListViewFactoriesHaveNoThrownResultChannel() throws {
        let names = [
            "__kk_array_asList", "__kk_intArray_asList", "__kk_longArray_asList",
            "__kk_shortArray_asList", "__kk_byteArray_asList", "__kk_charArray_asList",
            "__kk_booleanArray_asList", "__kk_uLongArray_asList",
            "__kk_doubleArray_asList", "__kk_floatArray_asList", "__kk_uByteArray_asList",
            "__kk_uShortArray_asList", "__kk_uIntArray_asList",
        ]
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in names {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Checked element reads and writes must still propagate Kotlin errors.
        for name in ["kk_array_new_checked", "kk_array_get", "kk_array_set", "__kk_list_get"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }

    @Test
    func testComparatorHandleAccessDoesNotExecuteThrowingComparisons() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_sorted_set_comparator", "__kk_sorted_map_comparator", "__kk_string_case_insensitive_order"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for checkedName in ["__kk_sorted_set_first", "__kk_sorted_map_first_key"] {
            let checked = try #require(RuntimeABISpec.byName[checkedName])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testRuntimeABISpecEntriesHaveMatchingRuntimeExports() throws {
        let exportedNames = Set(try runtimeExportedABIs().map { $0.name })
        let specNames = Set(RuntimeABISpec.allFunctions.map { $0.name })
        // The deprecated Native freeze() is a Kotlin identity. The runtime
        // registry is exercised through Swift-only test support, not a C export.
        #expect(!exportedNames.contains("kk_freeze_object"))
        #expect(!specNames.contains("kk_freeze_object"))
        #expect(specNames.count == RuntimeABISpec.allFunctions.count, "RuntimeABISpec names must be unique")
        let unexpected = specNames.subtracting(exportedNames).sorted()

        #expect(
            unexpected.isEmpty,
            "RuntimeABISpec entries without Runtime exports: \(unexpected.joined(separator: ", "))"
        )
    }

    private struct RuntimeExportedABI: Sendable {
        let name: String
        let returnType: String
        let parameterTypes: [String]
        let source: String
    }

    private enum RuntimeExportParseError: Error, CustomStringConvertible {
        case missingParameterType(String, source: String)
        case unknownSwiftType(String, source: String)

        var description: String {
            switch self {
            case let .missingParameterType(parameter, source):
                "Runtime export parameter is missing a type in \(source): \(parameter)"
            case let .unknownSwiftType(type, source):
                "Runtime export uses an unmapped Swift ABI type in \(source): \(type)"
            }
        }
    }

    // The checkout under test is immutable for this test process. Cache both the
    // complete sorted inventory and any scan error, never a partial inventory.
    private static let runtimeExportSnapshot: Result<[RuntimeExportedABI], Error> = Result {
        try ABIMismatchRuntimeExportParityTests().scanRuntimeExportedABIs()
    }

    private func runtimeExportedABIs() throws -> [RuntimeExportedABI] {
        try Self.runtimeExportSnapshot.get()
    }

    private func scanRuntimeExportedABIs() throws -> [RuntimeExportedABI] {
        let packageRoot = packageRootForRuntimeTests()
        let root = packageRoot.appendingPathComponent("Sources/Runtime")
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let patterns = try RuntimeExportPatterns()
        var exports: [RuntimeExportedABI] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard resourceValues.isRegularFile == true else { continue }
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let relativePath = fileURL.path.replacingOccurrences(
                of: packageRoot.path + "/",
                with: ""
            )
            exports.append(contentsOf: try runtimeExportedABIs(in: source, sourcePath: relativePath, patterns: patterns))
        }
        return exports.sorted { $0.name < $1.name }
    }

    @Test
    func testChannelAndDispatcherViewAllocationAreNonthrowing() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for (name, arity) in [("kk_channel_create", 1), ("__kk_dispatcher_limited_parallelism", 3)] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == Array(repeating: RuntimeABICType.intptr.rawValue, count: arity))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Suspend/send/receive contracts are independent of allocation.
        for name in ["kk_channel_send", "kk_channel_receive"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }

    private struct RuntimeExportPatterns {
        let generic: NSRegularExpression
        let concrete: [NSRegularExpression]

        init() throws {
            let concretePatterns = [
                #"@_cdecl\("([^"]+)"\)\s*(?:@discardableResult\s*)?(?:public\s+)?func\s+[A-Za-z0-9_]+\s*\((.*?)\)\s*(?:->\s*([^{\n]+))?"#,
                #"@_silgen_name\("([^"]+)"\)\s*public\s+func\s+[A-Za-z0-9_]+\s*\((.*?)\)\s*(?:->\s*([^{\n]+))?"#,
            ]
            let genericPattern = #"@_silgen_name\("([^"]+)"\)\s*public\s+func\s+[A-Za-z0-9_]+<[^>]+>"#
            generic = try NSRegularExpression(pattern: genericPattern, options: [])
            concrete = try concretePatterns.map {
                try NSRegularExpression(pattern: $0, options: [.dotMatchesLineSeparators])
            }
        }
    }

    private func runtimeExportedABIs(
        in source: String, sourcePath: String, patterns: RuntimeExportPatterns? = nil
    ) throws -> [RuntimeExportedABI] {
        let patterns = try patterns ?? RuntimeExportPatterns()

        var exports: [RuntimeExportedABI] = []

        // Collect generic-function names first (name-only; signature cannot be mapped to C types)
        let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
        var genericNames: Set<String> = []
        for match in patterns.generic.matches(in: source, range: fullRange) {
            guard let nameRange = Range(match.range(at: 1), in: source) else { continue }
            genericNames.insert(String(source[nameRange]))
        }
        for name in genericNames {
            exports.append(RuntimeExportedABI(name: name, returnType: "generic", parameterTypes: [], source: sourcePath))
        }

        for regex in patterns.concrete {
            let range = NSRange(source.startIndex..<source.endIndex, in: source)
            for match in regex.matches(in: source, range: range) {
                guard
                    let nameRange = Range(match.range(at: 1), in: source),
                    let paramsRange = Range(match.range(at: 2), in: source)
                else {
                    continue
                }
                let name = String(source[nameRange])
                guard !genericNames.contains(name) else { continue }
                let params = String(source[paramsRange])
                let returnType: String
                if match.range(at: 3).location == NSNotFound {
                    returnType = RuntimeABICType.void.rawValue
                } else if let returnRange = Range(match.range(at: 3), in: source) {
                    returnType = try cTypeString(
                        forSwiftType: normalizedSwiftType(String(source[returnRange])),
                        source: sourcePath
                    )
                } else {
                    returnType = RuntimeABICType.void.rawValue
                }

                exports.append(RuntimeExportedABI(
                    name: name,
                    returnType: returnType,
                    parameterTypes: try parameterCTypeStrings(params, source: sourcePath),
                    source: sourcePath
                ))
            }
        }
        return exports
    }

    private func parameterCTypeStrings(
        _ parameters: String,
        source: String
    ) throws -> [String] {
        let trimmed = parameters.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return []
        }

        return try trimmed.split(separator: ",").enumerated().map { index, rawParameter in
            let parameter = String(rawParameter).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colonIndex = parameter.firstIndex(of: ":") else {
                throw RuntimeExportParseError.missingParameterType(parameter, source: source)
            }
            let typeStart = parameter.index(after: colonIndex)
            let swiftType = normalizedSwiftType(String(parameter[typeStart...]))
            return try cTypeString(forSwiftType: swiftType, source: source)
        }
    }

    @Test
    func testKClassMemberRegistrationHasNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_kclass_register_member", "__kk_kclass_register_member_extension"] {
            let registration = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!registration.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(registration.parameterTypeStrings == export.parameterTypes)
            #expect(registration.returnTypeString == export.returnType)
        }
        let cast = try #require(RuntimeABISpec.byName["__kk_kclass_cast"])
        #expect(cast.isThrowing)
        let hasThrownResult = cast.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    private func normalizedSwiftType(_ type: String) -> String {
        let withoutDefault = type.split(separator: "=", maxSplits: 1).first.map(String.init) ?? type
        return withoutDefault
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cTypeString(forSwiftType swiftType: String, source: String) throws -> String {
        switch swiftType {
        case "Void":
            RuntimeABICType.void.rawValue
        case "Never":
            RuntimeABICType.noreturn.rawValue
        case "Int":
            RuntimeABICType.intptr.rawValue
        case "Int32":
            RuntimeABICType.int32.rawValue
        case "UInt32":
            RuntimeABICType.uint32.rawValue
        case "UInt64":
            RuntimeABICType.uint64.rawValue
        case "Int64":
            RuntimeABICType.int64.rawValue
        case "Float":
            RuntimeABICType.float.rawValue
        case "Double":
            RuntimeABICType.double.rawValue
        case "UnsafeMutableRawPointer":
            RuntimeABICType.opaquePointer.rawValue
        case "UnsafeMutableRawPointer?":
            RuntimeABICType.nullableOpaquePointer.rawValue
        case "UnsafeRawPointer":
            RuntimeABICType.constRawPointer.rawValue
        case "UnsafeRawPointer?":
            RuntimeABICType.nullableConstRawPointer.rawValue
        case "UnsafePointer<KTypeInfo>":
            RuntimeABICType.constTypeInfoPointer.rawValue
        case "UnsafePointer<UInt8>":
            RuntimeABICType.constUInt8Pointer.rawValue
        case "UnsafePointer<UInt8>?":
            RuntimeABICType.nullableConstUInt8Pointer.rawValue
        case "UnsafeMutablePointer<UInt8>?":
            RuntimeABICType.nullableUInt8Pointer.rawValue
        case "UnsafeMutablePointer<Int>?":
            RuntimeABICType.nullableIntptrPointer.rawValue
        case "UnsafeMutablePointer<UnsafeMutableRawPointer?>?":
            RuntimeABICType.nullableRawPointerPointer.rawValue
        default:
            throw RuntimeExportParseError.unknownSwiftType(swiftType, source: source)
        }
    }

    @Test
    func testFutureStorageABIOperationsDoNotPropagateExceptions() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["kk_future_new", "kk_future_complete", "kk_future_result", "kk_future_consume", "kk_future_getState"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let invocation = try #require(RuntimeABISpec.byName["kk_future_invoke"])
        #expect(invocation.isThrowing)
        let hasThrownResult = invocation.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
        #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(invocation.name))
    }

    @Test
    func testRuntimeWorkerAndDispatcherHandleOperationsHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_cancellable_continuation_state",
            "kk_worker_new",
            "kk_worker_is_terminated",
            "__kk_dispatcher_named",
            "kk_dispatcher_main",
            "kk_exception_handler_create",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        let checked = try #require(RuntimeABISpec.byName["__kk_cancellable_continuation_resume"])
        #expect(checked.isThrowing)
        let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    @Test
    func testULongProgressionStepGetterHasNoThrownResultChannel() throws {
        let name = "__kk_ulong_range_step"
        let spec = try #require(RuntimeABISpec.byName[name])
        let export = try #require(try runtimeExportedABIs().first { $0.name == name })
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue])
        #expect(spec.parameterTypeStrings == export.parameterTypes)
        #expect(spec.returnTypeString == RuntimeABICType.intptr.rawValue)
        #expect(spec.returnTypeString == export.returnType)

        for checkedName in ["__kk_ulong_progression_fromClosedRange", "__kk_ulong_range_first_orThrow", "__kk_ulong_range_last_orThrow"] {
            let checked = try #require(RuntimeABISpec.byName[checkedName])
            #expect(checked.isThrowing)
            let checkedHasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(checkedHasThrownResult)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(checkedName))
        }
    }

    @Test
    func testStreamMarkAndSequenceConstructionHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_input_stream_mark", "__kk_input_stream_mark_supported", "__kk_sequence_input_stream_new"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_input_stream_reset", "__kk_sequence_input_stream_read"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testCharCategoryReadersAreNonthrowingWithUnchangedExportSignatures() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_char_unicode_category", "kk_char_category"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testKClassMetadataQueriesDoNotInvokeThrowingCallables() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in [
            "__kk_kclass_constructors",
            "__kk_kclass_declared_member_extension_functions",
            "__kk_kclass_declared_member_extension_properties",
            "__kk_kclass_declared_member_functions",
            "__kk_kclass_declared_member_properties",
            "__kk_kclass_functions",
            "__kk_kclass_isInstance",
            "__kk_kclass_member_extension_functions",
            "__kk_kclass_member_extension_properties",
            "__kk_kclass_member_functions",
            "__kk_kclass_member_properties",
            "__kk_kclass_members",
            "__kk_kclass_nested_classes",
            "__kk_kclass_primary_constructor",
            "__kk_kclass_properties",
            "__kk_kclass_qualified_name",
            "__kk_kclass_simple_name",
        ] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        for name in ["__kk_kclass_cast", "__kk_kclass_object_instance", "__kk_kcallable_call"] {
            let checked = try #require(RuntimeABISpec.byName[name])
            #expect(checked.isThrowing)
            let hasThrownResult = checked.parameters.contains(where: \.isThrownResult)
            #expect(hasThrownResult)
        }
    }

    @Test
    func testAtomicReferenceArrayExportsHaveNoThrownResultChannel() throws {
        let names = [
            "kk_atomic_ref_array_new", "kk_atomic_ref_array_of",
            "kk_atomic_ref_array_size", "kk_atomic_ref_array_loadAt",
            "kk_atomic_ref_array_storeAt", "kk_atomic_ref_array_exchangeAt",
            "kk_atomic_ref_array_compareAndSetAt", "kk_atomic_ref_array_compareAndExchangeAt",
        ]
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in names {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
    }

    @Test
    func testEmptyFactoriesHaveNoThrownResultChannel() throws {
        let exports = Dictionary(uniqueKeysWithValues: try runtimeExportedABIs().map { ($0.name, $0) })
        for name in ["__kk_emptyList", "__kk_emptySet", "__kk_emptyMap", "kk_empty_array"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            let export = try #require(exports[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            #expect(spec.parameters.isEmpty)
            #expect(spec.returnType == .intptr)
            #expect(spec.parameterTypeStrings == export.parameterTypes)
            #expect(spec.returnTypeString == export.returnType)
        }
        // Allocation with a user-supplied negative size remains a real Kotlin
        // exception. These nullary factories do not relax its contract.
        for name in ["kk_array_new_checked", "kk_array_of_nulls"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
            let specHasThrownResult = spec.parameters.contains(where: \.isThrownResult)
            #expect(specHasThrownResult)
        }
    }

    @Test
    func testContinuationResumeReservationDoesNotDispatchOrThrow() throws {
        let name = "__kk_cancellable_continuation_try_resume"
        let spec = try #require(RuntimeABISpec.byName[name])
        let export = try #require(try runtimeExportedABIs().first { $0.name == name })
        #expect(!spec.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(spec.parameterTypeStrings == [RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue])
        #expect(spec.parameterTypeStrings == export.parameterTypes)
        #expect(spec.returnTypeString == export.returnType)
        let completion = try #require(RuntimeABISpec.byName["__kk_cancellable_continuation_complete_resume"])
        #expect(completion.isThrowing)
        let hasThrownResult = completion.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    @Test
    func testDispatcherInterceptionWrapperCreationIsNonthrowing() throws {
        let name = "kk_continuation_interceptor_intercept_continuation"
        let wrapper = try #require(RuntimeABISpec.byName[name])
        let export = try #require(try runtimeExportedABIs().first { $0.name == name })
        #expect(!wrapper.isThrowing)
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        #expect(wrapper.parameterTypeStrings == [RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue])
        #expect(wrapper.parameterTypeStrings == export.parameterTypes)
        #expect(wrapper.returnTypeString == export.returnType)

        // The generic ABI has an outThrown parameter.
        let intercepted = try #require(RuntimeABISpec.byName["__kk_continuation_intercepted"])
        #expect(intercepted.isThrowing)
        #expect(!RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(intercepted.name))
        let hasThrownResult = intercepted.parameters.contains(where: \.isThrownResult)
        #expect(hasThrownResult)
    }

    private func packageRootForRuntimeTests(file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
#endif
