import RuntimeABI

extension CallLowerer {
    func runtimeCallableInvokeCallee(
        callableValueCallBinding: CallableValueCallBinding?,
        sema: SemaModule,
        interner: StringInterner
    ) -> InternedString? {
        guard let callableValueCallBinding else {
            return nil
        }
        let nonNullFunctionType = sema.types.makeNonNullable(callableValueCallBinding.functionType)
        guard case let .functionType(functionType) = sema.types.kind(of: nonNullFunctionType) else {
            return nil
        }

        let selection = LeanCallableInvokeABIPlanner.authoritativeSelection(
            contextReceiverCount: functionType.contextReceivers.count,
            valueParameterCount: functionType.params.count,
            hasExtensionReceiver: functionType.receiver != nil,
            isSuspend: functionType.isSuspend
        )
        guard let runtimeName = selection.runtimeName else {
            return nil
        }
        return interner.intern(runtimeName)
    }

    // Legacy call routes that materialize an explicit KIR thrown-result slot.
    // Other registered throwing calls can still propagate via their implicit
    // channel; ABI throwability alone must not opt them into this routing.
    private static let legacyExplicitThrownChannelRoutes: Set<String> = [
        "__kk_channel_result_get_or_throw",
        "__kk_synchronized",
        "__kk_cancellable_continuation_resume",
        "__kk_cancellable_continuation_invoke_on_cancellation",
        "__kk_cancellable_continuation_complete_resume",
        "__kk_cancellable_continuation_get_result",
        "kk_job_get_child_cancellation_cause",
        "kk_job_parent_cancelled",
        "__kk_mutable_list_add",
        "__kk_mutable_list_addAll_checked",
        "__kk_mutable_list_add_at",
        "__kk_mutable_list_remove_checked",
        "__kk_mutable_list_removeAll_checked",
        "__kk_mutable_list_removeAt",
        "__kk_mutable_list_set",
        "__kk_list_get",
        "__kk_sorted_set_head_set",
        "__kk_sorted_set_tail_set",
        "__kk_sorted_set_sub_set",
        "__kk_sorted_map_head_map",
        "__kk_sorted_map_tail_map",
        "__kk_sorted_map_sub_map",
        "__kk_sorted_set_lower",
        "__kk_sorted_set_floor",
        "__kk_sorted_set_ceiling",
        "__kk_sorted_set_higher",
        "__kk_sorted_map_lower_key",
        "__kk_sorted_map_floor_key",
        "__kk_sorted_map_ceiling_key",
        "__kk_sorted_map_higher_key",
        "__kk_sorted_set_first",
        "__kk_sorted_set_last",
        "__kk_sorted_set_poll_first",
        "__kk_sorted_set_poll_last",
        "__kk_sorted_set_descending_iterator",
        "__kk_sorted_map_first_key",
        "__kk_sorted_map_last_key",
        "__kk_sorted_map_first_entry",
        "__kk_sorted_map_last_entry",
        "__kk_sorted_map_poll_first_entry",
        "__kk_sorted_map_poll_last_entry",
        "__kk_mutable_set_add",
        "__kk_mutable_collection_add_throwing",
        "__kk_mutable_collection_addAll_throwing",
        "__kk_mutable_set_remove",
        "__kk_mutable_set_removeAll",
        "__kk_mutable_set_clear",
        "__kk_mutable_map_put",
        "__kk_mutable_map_remove",
        "__kk_mutable_map_clear",
        "__kk_mutable_map_putAll",
        "__kk_enum_entries_get",
        "__kk_array_contentDeepEquals",
        "__kk_regex_replace_lambda",
        "__kk_sequence_builder_yieldAll_checked",
        "kk_sequence_elementAt",
        "kk_sequence_toMutableList",
        "kk_sequence_unzip",
        "kk_iterable_iterator",
        "__kk_collection_toList",
        "__kk_collection_toTypedArray",
        "__kk_collection_toMutableList",
        "__kk_collection_toArrayList",
        // KUU-1404: channel send/receive surface terminal status
        // (closed/cancelled) through the outThrown channel as Kotlin
        // exceptions (ClosedSendChannelException /
        // ClosedReceiveChannelException / CancellationException).
        "kk_channel_send",
        "kk_channel_receive",
        "kk_mutex_unlock",
        "__kk_mutex_lock_owner",
        "__kk_mutex_unlock_owner",
        "kk_semaphore_release",
        "__kk_file_readText",
        "__kk_buffered_reader_useLines",
        "__kk_buffered_reader_forEachLine",
        "__kk_buffered_writer_write",
        "__kk_buffered_writer_new_line",
        "__kk_buffered_writer_flush",
        "__kk_writer_buffered_default",
        "__kk_writer_buffered",
        "__kk_bytearrayinputstream_new",
        "__kk_any_to_string_throwing",
        "__kk_any_member_to_string_throwing",
        "__kk_array_contentDeepToString",
        "__kk_io_stream_to_string",
        "__kk_sequence_input_stream_read",
        "__kk_sequence_input_stream_available_throwing",
        "__kk_sequence_input_stream_close_throwing",
        "__kk_native_filechannel_open",
        "__kk_native_filechannel_write",
        "__kk_native_nio_create_file",
        "__kk_bytearray_output_stream_new",
        "__kk_input_stream_read_range",
        "__kk_output_stream_write_range",
        "__kk_input_stream_available_throwing",
        "__kk_input_stream_close_throwing",
        "__kk_output_stream_close_throwing",
        "__kk_buffered_writer_close_throwing",
        "__kk_bytearray_inputStream",
        "__kk_bytearray_inputStream_range",
        "__kk_input_stream_read",
        "__kk_input_stream_skip",
        "__kk_input_stream_read_bytes",
        "__kk_input_stream_readAllBytes",
        "__kk_input_stream_reset",
        "__kk_input_stream_buffered_default",
        "__kk_input_stream_buffered",
        "__kk_input_stream_copyTo",
        "__kk_input_stream_bufferedReader",
        "__kk_output_stream_write_byte",
        "__kk_output_stream_write_bytes",
        "__kk_output_stream_flush",
        "__kk_output_stream_buffered_sized",
        "__kk_reader_copyTo",
        "__kk_reader_copyTo_default",
        "__kk_reader_read",
        "__kk_reader_read_range",
        "__kk_reader_readText",
        "kk_iterator_next",
        "kk_list_iterator_next",
        "kk_array_of_nulls",
        "__kk_array_contentDeepHashCode",
        // KUU-4321: `Throwable.initCause` surfaces the JVM self-cause /
        // overwrite guards (IllegalArgumentException / IllegalStateException)
        // through the outThrown channel.
        "__kk_throwable_initCause",
    ]

    private static let thrownChannelCalleeNames: Set<String> = {
        // Result's complete runtime family already shares the explicit channel
        // route. Derive its membership and ABI facts from the registry instead
        // of maintaining a second list of Result bridge spellings.
        let resultNames = RuntimeABISpec.resultFunctions.lazy.filter {
            $0.isThrowing && $0.parameters.last?.isThrownResult == true
        }.map(\.name)
        let legacyNames = legacyExplicitThrownChannelRoutes.lazy.filter { name in
            guard let spec = RuntimeABISpec.byName[name] else { return false }
            return spec.isThrowing && spec.parameters.last?.isThrownResult == true
        }
        return Set(resultNames).union(legacyNames)
    }()

    private static let nonRethrowingThrownChannelCalleeNames: Set<String> = [
        "kk_runtime_result_recover_catching",
        "kk_runtime_result_run_catching",
    ]

    private func isThrowingRuntimeCallee(_ name: String) -> Bool {
        name == "kk_function_invoke" || name.hasPrefix("kk_function_invoke_")
            || name == "kk_suspend_function_invoke" || name.hasPrefix("kk_suspend_function_invoke_")
            || Self.thrownChannelCalleeNames.contains(name)
    }

    func needsThrownChannel(calleeName: InternedString, interner: StringInterner) -> Bool {
        isThrowingRuntimeCallee(interner.resolve(calleeName))
    }

    func isIteratorNextName(_ name: String) -> Bool {
        switch name {
        case "next", "kk_iterator_next", "kk_list_iterator_next":
            true
        default:
            false
        }
    }

    func shouldRethrowThrownChannelResult(calleeName: InternedString, interner: StringInterner) -> Bool {
        let name = interner.resolve(calleeName)
        return isThrowingRuntimeCallee(name)
            && !Self.nonRethrowingThrownChannelCalleeNames.contains(name)
    }

    func callableRequiresThrownChannel(_ lambdaSymbol: SymbolID, arena: KIRArena) -> Bool {
        guard let function = arena.function(for: lambdaSymbol) else {
            return false
        }
        for instruction in function.body {
            switch instruction {
            case let .call(_, _, _, _, canThrow, _, _, _),
                 let .virtualCall(_, _, _, _, _, canThrow, _, _):
                if canThrow {
                    return true
                }
            case .rethrow:
                return true
            default:
                continue
            }
        }
        return false
    }
}
