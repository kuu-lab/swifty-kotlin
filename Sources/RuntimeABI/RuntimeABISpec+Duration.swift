private let abi = RuntimeABISectionBuilder("Duration")

public extension RuntimeABISpec {

    static let durationFunctions: [RuntimeABIFunctionSpec] = [
        abi.nt("kk_duration_inWholeMilliseconds", "durationRaw"),
        abi.th("kk_duration_inWholeNanoseconds", "durationRaw"),
        abi.th("kk_duration_toDuration_long", "value unitOrdinal"),
        abi.th("kk_duration_plus", "lhsRaw rhsRaw"),
        abi.nt("__kk_time_source_mark_now_boxed", "receiver"),
        abi.nt("__kk_time_source_monotonic_mark_now_boxed", "receiver"),
        abi.nt("__kk_time_mark_now_reading_nanos"),
        abi.nt("__kk_time_source_mark_now", "receiver"),
        abi.nt("__kk_time_source_monotonic_mark_now", "receiver"),
        abi.nt("__kk_time_source_as_clock", "sourceRaw originRaw"),
    ]
}
