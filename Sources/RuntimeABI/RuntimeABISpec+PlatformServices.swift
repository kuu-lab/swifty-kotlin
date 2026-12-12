private let appleFoundationABI = RuntimeABISectionBuilder("AppleFoundation")

public extension RuntimeABISpec {
    static let appleFoundationFunctions: [RuntimeABIFunctionSpec] = [
        appleFoundationABI.th("__kk_foundation_attach", "owner handle outThrown"),
        appleFoundationABI.th("__kk_foundation_object_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_object_kind", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_object_equals", "lhs rhs outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_object_hash", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_data_create", "bytes length noCopy freeWhenDone outThrown"),
        appleFoundationABI.th("__kk_foundation_data_base64", "text options outThrown"),
        appleFoundationABI.th("__kk_foundation_data_length", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_data_bytes", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_data_compressed", "handle algorithm outThrown"),
        appleFoundationABI.th("__kk_foundation_data_decompressed", "handle algorithm outThrown"),
        appleFoundationABI.th("__kk_foundation_mutable_data_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_mutable_data_create_length", "length outThrown"),
        appleFoundationABI.th("__kk_foundation_mutable_data_append", "handle bytes length outThrown"),
        appleFoundationABI.th("__kk_foundation_string_data_using_encoding", "text encoding outThrown"),
        appleFoundationABI.th("__kk_foundation_string_from_data", "handle encoding outThrown"),
        appleFoundationABI.th("__kk_foundation_error_create", "domain code description underlying outThrown"),
        appleFoundationABI.th("__kk_foundation_error_description", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_url_file", "path outThrown"),
        appleFoundationABI.th("__kk_foundation_input_create", "data outThrown"),
        appleFoundationABI.th("__kk_foundation_input_url", "url outThrown"),
        appleFoundationABI.th("__kk_foundation_output_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_stream_call", "handle operation arg1 arg2 outThrown"),
        appleFoundationABI.th("__kk_foundation_stream_install", "handle block input outThrown"),
        appleFoundationABI.th("__kk_foundation_stream_delegate", "handle block outThrown"),
        appleFoundationABI.th("__kk_foundation_stream_event", "handle event outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_current", "outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_perform", "handle modes block outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_run", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_stop", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_add_port", "handle port mode outThrown"),
        appleFoundationABI.th("__kk_foundation_port_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_create", "block outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_current", "outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_name", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_set_name", "handle name outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_start", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_pinned_bytes_address", "pinned index outThrown"),
        appleFoundationABI.th("__kk_foundation_memcpy", "dst src length outThrown"),
        appleFoundationABI.th("__kk_foundation_memset", "dst value length outThrown"),
        appleFoundationABI.th("__kk_foundation_malloc", "length outThrown"),
        appleFoundationABI.th("__kk_foundation_free", "pointer outThrown"),
        appleFoundationABI.th("__kk_foundation_errno", "outThrown"),
        appleFoundationABI.th("__kk_foundation_strerror", "code outThrown"),
        appleFoundationABI.th("__kk_foundation_byte_pointer_add", "pointer offset outThrown"),
        appleFoundationABI.th("__kk_foundation_lock_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_lock_lock", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_lock_unlock", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_access", "path mode outThrown"),
        appleFoundationABI.th("__kk_foundation_runloop_cf_pointer", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_date_now", "outThrown"),
        appleFoundationABI.th("__kk_foundation_date_create_reference", "seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_date_create_since", "seconds since outThrown"),
        appleFoundationABI.th("__kk_foundation_date_interval", "handle kind outThrown"),
        appleFoundationABI.th("__kk_foundation_date_add", "handle seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_date_extreme", "handle other kind outThrown"),
        appleFoundationABI.th("__kk_foundation_date_compare", "handle other outThrown"),
        appleFoundationABI.th("__kk_foundation_date_is_equal", "handle other outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_date_interval_since", "handle other outThrown"),
        appleFoundationABI.th("__kk_foundation_date_description", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_date_distant", "kind outThrown"),
        appleFoundationABI.th("__kk_foundation_date_factory_since1970", "seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_date_factory_since_now", "seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_date_factory_since", "seconds since outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_date_format", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_set_date_format", "handle format outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_style", "handle kind outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_set_style", "handle kind value outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_bool", "handle kind outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_date_formatter_set_bool", "handle kind value outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_object", "handle kind outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_set_object", "handle kind value outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_string_from_date", "handle date outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_date_from_string", "handle string outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_localized_string", "date dateStyle timeStyle outThrown"),
        appleFoundationABI.th("__kk_foundation_date_formatter_format_from_template", "template options locale outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_create_name", "name outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_name", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_abbreviation", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_seconds_from_gmt", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_seconds_from_gmt_for_date", "handle date outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_abbreviation_for_date", "handle date outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_is_equal", "handle other outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_timezone_local", "outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_system", "outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_with_name", "name outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_with_abbreviation", "abbreviation outThrown"),
        appleFoundationABI.th("__kk_foundation_timezone_for_seconds_from_gmt", "seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_create_identifier", "identifier outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_identifier", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_language_code", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_country_code", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_current", "outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_autoupdating", "outThrown"),
        appleFoundationABI.th("__kk_foundation_locale_with_identifier", "identifier outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_standard", "outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_create_suite", "suiteName outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_object_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_string_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_bool_for_key", "handle key outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_defaults_integer_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_double_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_float_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_object", "handle value key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_bool", "handle value key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_integer", "handle value key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_double", "handle value key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_float", "handle value key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_remove_object_for_key", "handle key outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_synchronize", "handle outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_defaults_dictionary_representation", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_persistent_domain_for_name", "handle name outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_set_persistent_domain", "handle domain name outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_remove_persistent_domain_for_name", "handle name outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_register_defaults", "handle domain outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_volatile_domain_names", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_persistent_domain_names", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_defaults_object_is_forced_for_key", "handle key outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_uuid_create", "outThrown"),
        appleFoundationABI.th("__kk_foundation_uuid_string", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_callstack", "outThrown"),
        appleFoundationABI.th("__kk_foundation_thread_is_main", "outThrown", raw: true),
        appleFoundationABI.th("__kk_foundation_thread_sleep", "seconds outThrown"),
        appleFoundationABI.th("__kk_foundation_nslog", "format arguments outThrown"),
        appleFoundationABI.th("__kk_foundation_object_description", "handle outThrown"),
        appleFoundationABI.th("__kk_foundation_object_probe", "raw outThrown"),
    ]
}

private let printABI = RuntimeABISectionBuilder("Print")

public extension RuntimeABISpec {
    static let bridgePrintRawSpec: RuntimeABIFunctionSpec = printABI.nt("__kk_print_raw", "messageRaw", ret: .void)
    static let bridgePrintlnRawSpec: RuntimeABIFunctionSpec = printABI.nt("__kk_println_raw", "messageRaw", ret: .void)
    static let bridgeConsoleStdoutCloseSpec: RuntimeABIFunctionSpec = printABI.nt("__kk_console_stdout_close", ret: .void)
    static let bridgeConsoleStderrCloseSpec: RuntimeABIFunctionSpec = printABI.nt("__kk_console_stderr_close", ret: .void)

    static let consolePrintFunctions: [RuntimeABIFunctionSpec] = [
        bridgePrintRawSpec,
        bridgePrintlnRawSpec,
        bridgeConsoleStdoutCloseSpec,
        bridgeConsoleStderrCloseSpec,
    ]
}

private let dateFormatABI = RuntimeABISectionBuilder("DateFormat")

public extension RuntimeABISpec {
    static let dateFormatFunctions: [RuntimeABIFunctionSpec] = [
        dateFormatABI.nt("__kk_simple_date_format_parse", "patternRaw sourceRaw"),
        dateFormatABI.nt("__kk_messageformat_datetime", "kind style millis locale"),
        dateFormatABI.nt("__kk_simple_date_format_format", "pattern millis locale"),
    ]
}

private let dateTimeABI = RuntimeABISectionBuilder("DateTime")

public extension RuntimeABISpec {
    static let dateTimeFunctions: [RuntimeABIFunctionSpec] = [
        dateTimeABI.nt("__kk_calendar_create", "timeZoneRaw"),
        dateTimeABI.nt("__kk_calendar_create_fields", "timeZoneRaw year month day hour minute second"),
        dateTimeABI.nt("__kk_calendar_get_time_in_millis", "calendarRaw"),
        dateTimeABI.nt("__kk_calendar_set_time_in_millis", "calendarRaw value", ret: .void),
        dateTimeABI.nt("__kk_calendar_get_field", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_set_field", "calendarRaw field value", ret: .void),
        dateTimeABI.nt("__kk_calendar_set_week_date", "calendarRaw year weekOfYear dayOfWeek", ret: .void),
        dateTimeABI.nt("__kk_calendar_get_week_year", "calendarRaw"),
        dateTimeABI.nt("__kk_calendar_add_field", "calendarRaw field amount", ret: .void),
        dateTimeABI.nt("__kk_calendar_get_time_zone", "calendarRaw"),
        dateTimeABI.nt("__kk_calendar_set_time_zone", "calendarRaw timeZoneRaw", ret: .void),
        dateTimeABI.nt("__kk_calendar_get_minimum", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_get_maximum", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_get_greatest_minimum", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_get_least_maximum", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_get_actual_minimum", "calendarRaw field"),
        dateTimeABI.nt("__kk_calendar_get_actual_maximum", "calendarRaw field"),
        dateTimeABI.nt("__kk_time_zone_get_default"),
        dateTimeABI.nt("__kk_time_zone_get_time_zone", "idRaw"),
        dateTimeABI.nt("__kk_time_zone_get_id", "timeZoneRaw"),
        dateTimeABI.nt("__kk_time_zone_get_raw_offset", "timeZoneRaw"),
        dateTimeABI.nt("__kk_time_zone_get_offset", "timeZoneRaw epochMilliseconds"),
        dateTimeABI.nt("__kk_time_zone_get_display_name", "timeZoneRaw inDaylight style localeRaw"),
    ]
}

private let fileIOABI = RuntimeABISectionBuilder("FileIO")

public extension RuntimeABISpec {
    static let fileIOFunctions: [RuntimeABIFunctionSpec] = [
        fileIOABI.nt("__kk_input_stream_reader_new", "streamRaw"),
        fileIOABI.nt("__kk_buffered_reader_new", "readerRaw"),
        fileIOABI.nt("__kk_string_writer_new_default"),
        fileIOABI.th("__kk_string_writer_new", "initialSize outThrown"),
        fileIOABI.nt("__kk_string_writer_to_string", "writerRaw"),
        fileIOABI.nt("__kk_string_writer_get_buffer", "writerRaw"),
        // File must stay constructible for kotlin.io.FileSystemException (KSP-619)
        // and Files.kt's resolveSibling/normalize (KSP-483); see CLEANUP-STUB-107.
        fileIOABI.th("__kk_bytearray_output_stream_new_default"),
        fileIOABI.th("__kk_bytearray_output_stream_new", "value0 outThrown"),
        fileIOABI.th("__kk_bytearray_output_stream_to_byte_array", "value0"),
        fileIOABI.th("__kk_bytearray_output_stream_reset", "value0"),
        fileIOABI.th("__kk_bytearray_output_stream_size", "value0"),
        fileIOABI.th("__kk_bytearray_output_stream_to_string", "value0"),
        fileIOABI.nt("__kk_file_new", "pathRaw"),
        fileIOABI.nt("__kk_file_new_parent_child", "parentRaw childRaw"),
        fileIOABI.th("__kk_file_readText", "fileRaw charsetTag outThrown"),
        fileIOABI.nt("__kk_file_path", "fileRaw"),
        fileIOABI.nt("__kk_buffered_reader_readLine", "readerRaw"),
        fileIOABI.nt("__kk_buffered_reader_readLines", "readerRaw"),
        fileIOABI.nt("__kk_buffered_reader_close", "readerRaw"),
        fileIOABI.nt("__kk_buffered_reader_read", "readerRaw"),
        fileIOABI.nt("__kk_buffered_reader_ready", "readerRaw"),
        fileIOABI.nt("__kk_buffered_reader_iterator", "readerRaw"),
        fileIOABI.th("__kk_buffered_reader_useLines", "readerRaw fnPtr closureRaw outThrown"),
        fileIOABI.th("__kk_buffered_reader_forEachLine", "readerRaw fnPtr closureRaw outThrown"),
        fileIOABI.th("__kk_reader_readText", "readerRaw"),
        fileIOABI.th("__kk_buffered_writer_write", "writerRaw textRaw outThrown"),
        fileIOABI.th("__kk_buffered_writer_new_line", "writerRaw outThrown"),
        fileIOABI.th("__kk_buffered_writer_flush", "writerRaw outThrown"),
        fileIOABI.th("__kk_buffered_writer_close_throwing", "writerRaw outThrown"),
        fileIOABI.th("__kk_writer_buffered_default", "writerRaw outThrown"),
        fileIOABI.th("__kk_writer_buffered", "writerRaw bufferSizeRaw outThrown"),
        fileIOABI.th("__kk_bytearrayinputstream_new", "bufferRaw outThrown"),
        fileIOABI.th("__kk_bytearray_inputStream", "arrayRaw outThrown"),
        fileIOABI.th("__kk_bytearray_inputStream_range", "arrayRaw offsetRaw lengthRaw outThrown"),
        fileIOABI.nt("__kk_string_byteInputStream_flat", "receiverData:nullableConstUInt8Pointer receiverLength receiverByteCount receiverHash"),
        fileIOABI.th("__kk_input_stream_read", "streamRaw outThrown"),
        fileIOABI.th("__kk_input_stream_available", "streamRaw"),
        fileIOABI.th("__kk_input_stream_skip", "streamRaw countRaw outThrown"),
        fileIOABI.th("__kk_input_stream_read_bytes", "streamRaw bytesRaw outThrown"),
        fileIOABI.th("__kk_input_stream_readAllBytes", "streamRaw outThrown"),
        fileIOABI.th("__kk_input_stream_close", "streamRaw"),
        fileIOABI.th("__kk_input_stream_buffered_default", "streamRaw outThrown"),
        fileIOABI.th("__kk_input_stream_buffered", "streamRaw bufferSizeRaw outThrown"),
        fileIOABI.th("__kk_input_stream_copyTo", "streamRaw outStreamRaw bufferSizeRaw outThrown"),
        fileIOABI.th("__kk_input_stream_bufferedReader", "streamRaw charsetRaw outThrown"),
        fileIOABI.th("__kk_output_stream_write_byte", "streamRaw valueRaw outThrown"),
        fileIOABI.th("__kk_output_stream_write_bytes", "streamRaw bytesRaw outThrown"),
        fileIOABI.th("__kk_output_stream_flush", "streamRaw outThrown"),
        fileIOABI.th("__kk_output_stream_bufferedWriter", "streamRaw charsetRaw"),
        fileIOABI.th("__kk_output_stream_buffered", "streamRaw"),
        fileIOABI.th("__kk_reader_copyTo", "readerRaw writerRaw bufferSizeRaw outThrown"),
        fileIOABI.th("__kk_reader_copyTo_default", "readerRaw writerRaw outThrown"),
        // `java.io.Reader.read(CharArray, Int, Int)` — the class's virtual
        // char-source contract (KUU-4031); reader boxes install it as vtable
        // slot `readerReadChars`, Kotlin subclasses land their override in
        // the same slot.
        fileIOABI.th("__kk_reader_read_range", "readerRaw bufferRaw offsetRaw lengthRaw outThrown"),
        fileIOABI.th("__kk_reader_read", "readerRaw bufferRaw outThrown"),
        fileIOABI.th("__kk_output_stream_buffered_sized", "streamRaw bufferSize"),
        fileIOABI.th("__kk_io_stream_to_string", "stream outThrown"),
        fileIOABI.th("__kk_sequence_input_stream_available_throwing", "stream outThrown"),
        fileIOABI.th("__kk_sequence_input_stream_close_throwing", "stream outThrown"),
        fileIOABI.nt("__kk_kotlin_source_input_stream", "readFn readClosure rangeFn rangeClosure availableFn availableClosure closeFn closeClosure descriptionFn descriptionClosure"),
        fileIOABI.nt("__kk_kotlin_sink_output_stream_range", "writeFn writeClosure flushFn flushClosure closeFn closeClosure descriptionFn descriptionClosure"),
        fileIOABI.th("__kk_input_stream_read_range", "streamRaw bytesRaw offset count outThrown"),
        fileIOABI.th("__kk_output_stream_write_range", "streamRaw bytesRaw offset count outThrown"),
        fileIOABI.th("__kk_input_stream_available_throwing", "streamRaw outThrown"),
        fileIOABI.th("__kk_input_stream_close_throwing", "streamRaw outThrown"),
        fileIOABI.th("__kk_output_stream_close_throwing", "streamRaw outThrown"),
        fileIOABI.nt("__kk_kotlin_sink_output_stream", "writeFnPtr writeClosureRaw flushFnPtr flushClosureRaw closeFnPtr closeClosureRaw"),
        fileIOABI.th("__kk_native_filechannel_open", "pathRaw options outThrown"),
        fileIOABI.th("__kk_native_filechannel_write", "descriptor bytesRaw offset count outThrown"),
        fileIOABI.th("__kk_native_nio_create_file", "pathRaw outThrown"),
        fileIOABI.nt("__kk_classloader_getSystemClassLoader"),
        fileIOABI.nt("__kk_classloader_getResource", "loaderRaw nameRaw"),
        fileIOABI.nt("__kk_classloader_getResourceAsStream", "loaderRaw nameRaw"),
        fileIOABI.nt("__kk_resource_exists", "nameRaw"),
        fileIOABI.th("__kk_readResourceAsText", "nameRaw outThrown"),
    ]

}

private let ioABI = RuntimeABISectionBuilder("IO")

public extension RuntimeABISpec {
    static let ioFunctions: [RuntimeABIFunctionSpec] = [
        ioABI.nt("__kk_readline_raw"),
        ioABI.nt("__kk_console_stdin_closed"),
    ]
}

private let ioFileSystemABI = RuntimeABISectionBuilder("IoFileSystem")

public extension RuntimeABISpec {
    static let ioFileSystemFunctions: [RuntimeABIFunctionSpec] = [
        ioFileSystemABI.nt("__kk_io_fs_temporary_directory"),
        ioFileSystemABI.nt("__kk_io_fs_exists", "pathRaw"),
        ioFileSystemABI.th("__kk_io_fs_delete", "pathRaw mustExist outThrown"),
        ioFileSystemABI.th("__kk_io_fs_create_directories", "pathRaw mustCreate outThrown"),
        ioFileSystemABI.th("__kk_io_fs_atomic_move", "sourceRaw destinationRaw outThrown"),
        ioFileSystemABI.nt("__kk_io_fs_metadata", "pathRaw"),
        ioFileSystemABI.th("__kk_io_fs_list", "pathRaw outThrown"),
        ioFileSystemABI.th("__kk_io_fs_resolve", "pathRaw outThrown"),
        ioFileSystemABI.th("__kk_io_fs_open_read", "pathRaw outThrown"),
        ioFileSystemABI.th("__kk_io_fs_open_write", "pathRaw append outThrown"),
        ioFileSystemABI.th("__kk_io_fs_read", "descriptor dstRaw dstOffset byteCount outThrown"),
        ioFileSystemABI.th("__kk_io_fs_write", "descriptor srcRaw srcOffset byteCount outThrown"),
        ioFileSystemABI.th("__kk_io_fs_close", "descriptor outThrown"),
    ]
}

private let jdbcABI = RuntimeABISectionBuilder("JDBC")
private let jdbcExceptionABI = RuntimeABISectionBuilder("Exception")

public extension RuntimeABISpec {
    static let jdbcFunctions: [RuntimeABIFunctionSpec] = [
        jdbcABI.th("__kk_jdbc_open", "urlRaw outThrown"),
        jdbcABI.nt("__kk_jdbc_connection_is_closed", "connectionRaw", raw: true),
        jdbcABI.th("__kk_jdbc_connection_create_statement", "connectionRaw outThrown"),
        jdbcABI.th("__kk_jdbc_connection_prepare_statement", "connectionRaw sqlRaw outThrown"),
        jdbcABI.nt("__kk_jdbc_connection_close", "connectionRaw", ret: .void),
        jdbcABI.nt("__kk_jdbc_statement_is_closed", "statementRaw", raw: true),
        jdbcABI.th("__kk_jdbc_statement_execute_update", "statementRaw sqlRaw outThrown"),
        jdbcABI.th("__kk_jdbc_statement_execute_query", "statementRaw sqlRaw outThrown"),
        jdbcABI.nt("__kk_jdbc_statement_close", "statementRaw", ret: .void),
        jdbcABI.th("__kk_jdbc_prepared_statement_set_double", "statementRaw parameterIndex value outThrown", ret: .void),
        jdbcABI.th("__kk_jdbc_prepared_statement_set_int", "statementRaw parameterIndex value outThrown", ret: .void),
        jdbcABI.th("__kk_jdbc_prepared_statement_execute_update", "statementRaw outThrown"),
        jdbcABI.th("__kk_jdbc_prepared_statement_execute_query", "statementRaw outThrown"),
        jdbcABI.nt("__kk_jdbc_result_set_is_closed", "resultSetRaw", raw: true),
        jdbcABI.th("__kk_jdbc_result_set_next", "resultSetRaw outThrown", raw: true),
        jdbcABI.th("__kk_jdbc_result_set_get_int", "resultSetRaw columnIndex outThrown"),
        jdbcABI.th("__kk_jdbc_result_set_get_string", "resultSetRaw columnIndex outThrown"),
        jdbcABI.th("__kk_jdbc_result_set_get_double", "resultSetRaw columnIndex outThrown"),
        jdbcABI.nt("__kk_jdbc_result_set_close", "resultSetRaw", ret: .void),
        jdbcExceptionABI.nt("__kk_jdbc_sql_exception_new"),
        jdbcExceptionABI.nt("__kk_jdbc_sql_exception_new_message", "messageRaw"),
    ]
}

private let javaNetABI = RuntimeABISectionBuilder("JavaNet")
private let javaNetAwtABI = RuntimeABISectionBuilder("Awt")

public extension RuntimeABISpec {
    static let javaNetFunctions: [RuntimeABIFunctionSpec] = [
        javaNetABI.th("__kk_net_resolve", "hostRaw outThrown"),
        javaNetABI.nt("__kk_net_reverse_lookup", "addressRaw"),
        javaNetABI.nt("__kk_net_local_host_name"),
        javaNetABI.nt("__kk_net_socket_create"),
        javaNetABI.th("__kk_net_socket_connect", "boxRaw hostRaw port timeoutMillis outThrown", ret: .void),
        javaNetABI.th("__kk_net_socket_bind", "boxRaw hostRaw port outThrown", ret: .void),
        javaNetABI.th("__kk_net_socket_input_stream", "boxRaw outThrown"),
        javaNetABI.th("__kk_net_socket_output_stream", "boxRaw outThrown"),
        javaNetABI.nt("__kk_net_socket_close", "boxRaw", ret: .void),
        javaNetABI.nt("__kk_net_socket_is_closed", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_socket_is_connected", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_socket_is_bound", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_socket_remote_address", "boxRaw"),
        javaNetABI.nt("__kk_net_socket_remote_port", "boxRaw"),
        javaNetABI.nt("__kk_net_socket_local_address", "boxRaw"),
        javaNetABI.nt("__kk_net_socket_local_port", "boxRaw"),
        javaNetABI.nt("__kk_net_socket_get_option", "boxRaw option"),
        javaNetABI.nt("__kk_net_socket_set_option", "boxRaw option value", ret: .void),
        javaNetABI.nt("__kk_net_socket_shutdown", "boxRaw how", ret: .void),
        javaNetABI.nt("__kk_net_socket_is_input_shutdown", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_socket_is_output_shutdown", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_server_socket_create"),
        javaNetABI.th("__kk_net_server_socket_bind", "boxRaw hostRaw port backlog outThrown", ret: .void),
        javaNetABI.th("__kk_net_server_socket_accept", "boxRaw outThrown"),
        javaNetABI.nt("__kk_net_server_socket_close", "boxRaw", ret: .void),
        javaNetABI.nt("__kk_net_server_socket_is_closed", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_server_socket_is_bound", "boxRaw", raw: true),
        javaNetABI.nt("__kk_net_server_socket_local_port", "boxRaw"),
        javaNetABI.nt("__kk_net_server_socket_local_address", "boxRaw"),
        javaNetABI.nt("__kk_net_server_socket_get_timeout", "boxRaw"),
        javaNetABI.nt("__kk_net_server_socket_set_timeout", "boxRaw timeoutMillis", ret: .void),
        javaNetABI.nt("__kk_net_server_socket_get_reuse_address", "boxRaw"),
        javaNetABI.nt("__kk_net_server_socket_set_reuse_address", "boxRaw value", ret: .void),
        javaNetABI.th("__kk_net_url_open_stream", "specRaw outThrown"),
        javaNetABI.nt("__kk_net_url_connection_new", "specRaw"),
        javaNetABI.nt("__kk_net_url_connection_set_method", "boxRaw methodRaw", ret: .void),
        javaNetABI.nt("__kk_net_url_connection_set_do_output", "boxRaw value", ret: .void),
        javaNetABI.th("__kk_net_url_connection_connect", "boxRaw headersRaw connectTimeoutMs readTimeoutMs outThrown", ret: .void),
        javaNetABI.th("__kk_net_url_connection_connect_with_headers", "boxRaw headersRaw followRedirects connectTimeoutMs readTimeoutMs outThrown", ret: .void),
        javaNetABI.th("__kk_net_url_connection_input_stream", "boxRaw outThrown"),
        javaNetABI.th("__kk_net_url_connection_output_stream", "boxRaw outThrown"),
        javaNetABI.nt("__kk_net_url_connection_body_text", "boxRaw"),
        javaNetABI.nt("__kk_net_url_connection_header", "boxRaw nameRaw"),
        javaNetABI.nt("__kk_net_url_connection_header_long", "boxRaw nameRaw"),
        javaNetABI.nt("__kk_net_url_connection_header_at", "boxRaw index"),
        javaNetABI.nt("__kk_net_url_connection_header_key_at", "boxRaw index"),
        javaNetABI.nt("__kk_net_url_connection_headers_map", "boxRaw"),
        javaNetABI.nt("__kk_net_url_connection_response_code", "boxRaw"),
        javaNetABI.nt("__kk_net_url_connection_response_message", "boxRaw"),
        javaNetABI.nt("__kk_net_url_connection_disconnect", "boxRaw", ret: .void),
        javaNetAwtABI.nt("__kk_awt_is_headless", raw: true),
        javaNetAwtABI.th("__kk_awt_pointer_location", "outThrown"),
    ]
}

private let kotlinVersionABI = RuntimeABISectionBuilder("KotlinVersion")

public extension RuntimeABISpec {
    static let kotlinVersionFunctions: [RuntimeABIFunctionSpec] = [
        kotlinVersionABI.nt("__kk_kotlin_version_current"),
    ]
}

private let localeABI = RuntimeABISectionBuilder("String")

/// `__kk_locale_new_flat`, `__kk_locale_new_language_country_flat`, and the private
/// `__kk_string_format_locale_flat` bridge are registered in
/// `RuntimeABISpec+String.swift` (`stringFunctions`); they are intentionally omitted
/// here to avoid duplicate `allFunctions` entries.
public extension RuntimeABISpec {
    static let localeFunctions: [RuntimeABIFunctionSpec] = [
        localeABI.nt("__kk_locale_get_default"),
        localeABI.nt("__kk_locale_set_default", "localeRaw", ret: .void),
        localeABI.nt("__kk_locale_for_language_tag", "tagRaw"),
        localeABI.nt("__kk_locale_get_language", "localeRaw"),
        localeABI.nt("__kk_locale_get_country", "localeRaw"),
        localeABI.nt("__kk_locale_get_variant", "localeRaw"),
        localeABI.nt("__kk_locale_get_display_name", "localeRaw displayLocaleRaw"),
        localeABI.nt("__kk_locale_get_display_language", "localeRaw displayLocaleRaw"),
        localeABI.nt("__kk_locale_get_display_country", "localeRaw displayLocaleRaw"),
        localeABI.nt("__kk_locale_to_language_tag", "localeRaw"),
        localeABI.nt("__kk_locale_toString_flat", "localeRaw outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer", ret: .nullableUInt8Pointer),
        localeABI.nt("__kk_lowercase_locale", "strRaw localeRaw"),
        localeABI.nt("__kk_uppercase_locale", "strRaw localeRaw"),
        localeABI.nt("__kk_string_compareTo_locale", "lhsRaw rhsRaw localeRaw"),
    ]
}

private let memoryABI = RuntimeABISectionBuilder("Memory")

public extension RuntimeABISpec {
    static let gcCollectSpec: RuntimeABIFunctionSpec = memoryABI.nt("kk_gc_collect", "gcRaw", ret: .void)

    static let memoryFunctions: [RuntimeABIFunctionSpec] = [
        gcCollectSpec,
    ]
}

private let securityABI = RuntimeABISectionBuilder("Security")

public extension RuntimeABISpec {
    static let securityFunctions: [RuntimeABIFunctionSpec] = [
        securityABI.nt("__kk_security_rsa_generate_key_pair", "keySize privateOutput publicOutput"),
        securityABI.nt("__kk_security_rsa_sign", "algorithm privateKey data output"),
        securityABI.nt("__kk_security_rsa_verify", "algorithm publicKey data signature"),
        securityABI.nt("__kk_security_pkcs12_load", "input password output"),
        securityABI.nt("__kk_security_pkcs12_store", "password input output"),
    ]
}

private let systemABI = RuntimeABISectionBuilder("System")

public extension RuntimeABISpec {
    static let systemFunctions: [RuntimeABIFunctionSpec] = [
        systemABI.nt("__kk_system_in"),
        systemABI.nt("__kk_system_getProperty", "propertyName"),
        systemABI.nt("__kk_system_setProperty", "propertyName value"),
        systemABI.nt("__kk_system_clearProperty", "propertyName"),
        systemABI.nt("__kk_system_getenv", "variableName"),
        systemABI.nt("__kk_system_envCount"),
        systemABI.nt("__kk_system_envKeyAt", "index"),
        systemABI.nt("__kk_system_envValueAt", "index"),
        // Compiler-only startup bridge: argc is the C int32 ABI and argv is
        // a borrowed pointer to a null-terminated C-string pointer vector.
        systemABI.nt("__kk_process_args_from_argv", "argc:int32 argv:nullableConstRawPointer"),
        systemABI.nt("__kk_system_exitProcess", "status", ret: .noreturn),
        systemABI.nt("__kk_system_currentTimeMillis"),
        systemABI.nt("__kk_system_nanoTime"),
        systemABI.nt("__kk_system_getTimeMicros"),
        systemABI.nt("__kk_system_getTimeMillis"),
        systemABI.nt("__kk_system_getTimeNanos"),
        systemABI.nt("__kk_system_process_start_nanos"),
        systemABI.nt("kk_platform_canAccessUnaligned", "platformRaw"),
        systemABI.nt("kk_platform_isLittleEndian", "platformRaw"),
        systemABI.nt("kk_platform_osFamily", "platformRaw"),
        systemABI.nt("kk_platform_cpuArchitecture", "platformRaw"),
        systemABI.nt("kk_platform_getAvailableProcessors", "platformRaw"),
        systemABI.nt("kk_platform_programName", "platformRaw"),
        systemABI.nt("kk_platform_isMemoryLeakCheckerActive_load", "platformRaw"),
        systemABI.nt("kk_platform_isMemoryLeakCheckerActive_store", "platformRaw value"),
        systemABI.nt("kk_platform_getAvailableProcessorsEnv", "platformRaw"),
        systemABI.nt("__kk_system_gc", ret: .void),
        systemABI.th("__kk_system_arraycopy", "sourceRaw sourcePosition destinationRaw destinationPosition length outThrown"),
        systemABI.nt("__kk_runtime_getRuntime"),
        systemABI.nt("__kk_runtime_totalMemory"),
        systemABI.nt("__kk_runtime_freeMemory"),
        systemABI.nt("__kk_runtime_maxMemory"),
        systemABI.nt("__kk_runtime_availableProcessors"),
        systemABI.nt("__kk_process_current_pid"),
        systemABI.nt("__kk_process_start", "commandRaw"),
        systemABI.nt("__kk_process_start_ex", "commandRaw envpRaw dirRaw"),
        systemABI.nt("__kk_process_start_full", "commandRaw envpRaw dirRaw redirectsRaw errorStreamRaw"),
        systemABI.nt("__kk_process_wait_for", "handle"),
        systemABI.nt("__kk_process_wait_for_timeout", "handle timeoutNanos"),
        systemABI.nt("__kk_process_exit_value", "handle"),
        systemABI.nt("__kk_process_is_alive", "handle"),
        systemABI.nt("__kk_process_pid", "handle"),
        systemABI.nt("__kk_process_destroy", "handle", ret: .void),
        systemABI.nt("__kk_process_destroy_forcibly", "handle", ret: .void),
        systemABI.nt("__kk_process_handle_alive", "pid"),
        systemABI.nt("__kk_process_handle_destroy", "pid forcible"),
        systemABI.nt("__kk_process_handle_table"),
        systemABI.nt("__kk_process_info_command", "pid"),
        systemABI.nt("__kk_process_info_command_line", "pid"),
        systemABI.nt("__kk_process_info_arguments", "pid"),
        systemABI.nt("__kk_process_info_start_time", "pid"),
        systemABI.nt("__kk_process_info_cpu_time", "pid"),
        systemABI.nt("__kk_process_info_user", "pid"),
        systemABI.th("__kk_process_input_stream", "handle outThrown"),
        systemABI.th("__kk_process_output_stream", "handle outThrown"),
        systemABI.th("__kk_process_error_stream", "handle outThrown"),
        systemABI.nt("kk_clock_now", "receiver"),
        systemABI.nt("kk_clock_system_now"),
    ]
}

private let uuidABI = RuntimeABISectionBuilder("Uuid")

public extension RuntimeABISpec {
    static let uuidFunctions: [RuntimeABIFunctionSpec] = [
        uuidABI.nt("__kk_uuid_random"),
        uuidABI.nt("__kk_uuid_lexicalOrder"),
        uuidABI.nt("__kk_uuid_fromLongs", "mostSignificantBits leastSignificantBits"),
        uuidABI.nt("__kk_uuid_toKotlinUuid", "receiver"),
    ]
}
