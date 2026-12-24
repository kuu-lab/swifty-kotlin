import RuntimeABI

extension NativeEmitter {
    /// Shape of the existing flat-string calling convention, decoded from the
    /// selected runtime export. Route membership and legacy aliases remain
    /// explicit below; this does not make unlisted runtime exports eligible.
    struct FlatRuntimeCallShape {
        let stringArgumentPositions: [Int]
        let extraArgumentCount: Int
        let hasThrownChannel: Bool

        var stringArgumentCount: Int { stringArgumentPositions.count }

        init?(abi: RuntimeABIFunctionSpec, returnsString: Bool) {
            guard abi.returnType == (returnsString ? .nullableUInt8Pointer : .intptr) else {
                return nil
            }

            var inputs = abi.parameters[...]
            let hasThrownChannel = inputs.last?.isThrownResult == true
            if hasThrownChannel {
                guard abi.isThrowing else { return nil }
                inputs.removeLast()
            }
            if returnsString {
                // String-return bridges use the returned data pointer plus
                // these three out parameters, in this exact order.
                let outputs = [
                    RuntimeABIParameter(name: "outLength", type: .nullableIntptrPointer),
                    RuntimeABIParameter(name: "outByteCount", type: .nullableIntptrPointer),
                    RuntimeABIParameter(name: "outHash", type: .nullableIntptrPointer),
                ]
                guard inputs.suffix(outputs.count).elementsEqual(outputs) else { return nil }
                inputs = inputs.dropLast(outputs.count)
            }

            var positions: [Int] = []
            var extra = 0
            var logicalIndex = 0
            while let first = inputs.first {
                switch first.type {
                case .nullableConstUInt8Pointer:
                    // The flat String ABI is data, length, byteCount, hash.
                    // A group can be bare or carry a shared argument prefix.
                    let names: [String]
                    if first.name == "data" {
                        names = ["data", "length", "byteCount", "hash"]
                    } else if first.name.hasSuffix("Data") {
                        let prefix = String(first.name.dropLast("Data".count))
                        names = [prefix + "Data", prefix + "Length", prefix + "ByteCount", prefix + "Hash"]
                    } else {
                        return nil
                    }
                    let fields = Array(inputs.prefix(names.count))
                    let types: [RuntimeABICType] = [.nullableConstUInt8Pointer, .intptr, .intptr, .intptr]
                    guard fields.map(\.name) == names, fields.map(\.type) == types else { return nil }
                    positions.append(logicalIndex)
                    inputs = inputs.dropFirst(names.count)
                case .intptr:
                    extra += 1
                    inputs.removeFirst()
                default:
                    // Unhandled pointer/output shapes must not silently become
                    // scalar logical arguments.
                    return nil
                }
                logicalIndex += 1
            }
            stringArgumentPositions = positions
            extraArgumentCount = extra
            self.hasThrownChannel = hasThrownChannel
        }
    }

    struct FlatStringReturnCallSpec {
        let flatName: String
        let shape: FlatRuntimeCallShape
        var stringArgumentCount: Int { shape.stringArgumentCount }
        var extraArgumentCount: Int { shape.extraArgumentCount }
        var stringArgumentPositions: [Int] { shape.stringArgumentPositions }
        var canThrow: Bool { shape.hasThrownChannel }
    }

    struct FlatScalarReturnCallSpec {
        let flatName: String
        let shape: FlatRuntimeCallShape
        let defaultMissingClosureRaw: Bool = false
        var stringArgumentCount: Int { shape.stringArgumentCount }
        var extraArgumentCount: Int { shape.extraArgumentCount }
        var stringArgumentPositions: [Int] { shape.stringArgumentPositions }
        var canThrow: Bool { shape.hasThrownChannel }
    }

    private static func flatRuntimeCallShape(_ name: String, returnsString: Bool) -> FlatRuntimeCallShape {
        guard let abi = RuntimeABISpec.byName[name],
              let shape = FlatRuntimeCallShape(abi: abi, returnsString: returnsString)
        else {
            // These are compiler-owned static routing declarations, not
            // arbitrary user inputs. An inconsistent ABI must fail closed
            // rather than emit an unvalidated LLVM call signature.
            preconditionFailure("Invalid flat runtime call ABI: \(name)")
        }
        return shape
    }

    static let flatStringReturnCallSpecs: [String: FlatStringReturnCallSpec] = {
        let names = [
            "kk_string_to_flat",
            "__kk_locale_toString_flat",
            "__kk_string_concat_flat",
            "kk_string_lowercase_flat",
            "kk_string_uppercase_flat",
            "__kk_lowercase_locale_flat",
            "__kk_uppercase_locale_flat",
            "__kk_string_normalize_flat",
            "kk_string_ifBlank_flat",
            "kk_string_ifEmpty_flat",
            "kk_string_replace_flat",
            "kk_string_replaceFirst_flat",
            "__kk_string_format_flat",
            "__kk_string_format_locale_flat",
        ]
        let specs = Dictionary(uniqueKeysWithValues: names.map { name in
            (name, FlatStringReturnCallSpec(
                flatName: name, shape: flatRuntimeCallShape(name, returnsString: true)
            ))
        })
        return specs
    }()

    static let flatScalarReturnCallSpecs: [String: FlatScalarReturnCallSpec] = {
        let names = [
            "kk_string_from_flat",
            "__kk_locale_new_flat",
            "__kk_locale_new_language_country_flat",
            "__kk_regex_create_flat",
            "__kk_regex_create_with_option_flat",
            "__kk_regex_create_with_options_flat",
            "__kk_string_matches_regex_flat",
            "__kk_string_contains_regex_flat",
            "__kk_string_split_regex_flat",
            "__kk_string_toRegex_flat",
            "__kk_string_toRegex_with_option_flat",
            "__kk_string_toRegex_with_options_flat",
            "__kk_regex_find_flat",
            "__kk_regex_findAll_flat",
            "__kk_regex_matchEntire_flat",
            "__kk_regex_containsMatchIn_flat",
            "__kk_regex_from_literal_flat",
            "__kk_regex_matches_flat",
            "__kk_string_builder_new_from_string_flat",
            "__kk_string_builder_toString",
            "__kk_bignum_toString",
            "kk_string_compareTo_flat",
            "__kk_string_compareTo_locale_flat",
            "__kk_string_isNormalized_flat",
            "__kk_string_equals_flat",
            "__kk_string_first_flat",
            "__kk_string_last_flat",
            "__kk_string_single_flat",
            "__kk_string_firstOrNull_flat",
            "__kk_string_lastOrNull_flat",
            "__kk_string_singleOrNull_flat",
            "__kk_string_get_flat",
            "__kk_string_toInt_flat",
            "__kk_string_toInt_radix_flat",
            "__kk_string_toIntOrNull_flat",
            "__kk_string_toIntOrNull_radix_flat",
            "__kk_string_toUByteOrNull_radix_flat",
            "__kk_string_toUShortOrNull_radix_flat",
            "__kk_string_toUIntOrNull_radix_flat",
            "__kk_string_toULongOrNull_radix_flat",
            "__kk_string_toDouble_flat",
            "__kk_string_toDoubleOrNull_flat",
            "__kk_string_toLong_flat",
            "__kk_string_toLongOrNull_flat",
            "__kk_string_toFloat_flat",
            "__kk_string_toFloatOrNull_flat",
            "__kk_string_toShort_flat",
            "__kk_string_toShortOrNull_flat",
            "__kk_string_toByte_flat",
            "__kk_string_toByte_radix_flat",
            "__kk_string_toByteOrNull_flat",
            "__kk_string_toBigDecimal_flat",
            "__kk_string_toByteArray_flat",
            "__kk_string_toByteArray_charset_flat",
            "__kk_string_encodeToByteArray_flat",
            "__kk_string_encodeToByteArray_range_flat",
            "__kk_string_encodeToByteArray_charset_flat",
            "__kk_string_byteInputStream_flat",
        ]
        var specs = Dictionary(uniqueKeysWithValues: names.map { name in
            (name, FlatScalarReturnCallSpec(
                flatName: name, shape: flatRuntimeCallShape(name, returnsString: false)
            ))
        })
        // Preserve both the legacy source key and the actual flat export.
        let groupIndex = FlatScalarReturnCallSpec(
            flatName: "__kk_match_result_group_index_of_name_flat",
            shape: flatRuntimeCallShape("__kk_match_result_group_index_of_name_flat", returnsString: false)
        )
        specs["__kk_match_result_group_index_of_name"] = groupIndex
        specs[groupIndex.flatName] = groupIndex
        let appendObject = FlatScalarReturnCallSpec(
            flatName: "__kk_string_builder_append_obj_flat",
            shape: flatRuntimeCallShape("__kk_string_builder_append_obj_flat", returnsString: false)
        )
        specs["__kk_string_builder_append_obj"] = appendObject
        specs[appendObject.flatName] = appendObject
        return specs
    }()
}
