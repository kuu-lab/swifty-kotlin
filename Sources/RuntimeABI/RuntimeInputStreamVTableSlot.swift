/// Existing java.io.InputStream virtual slots installed by Native and Wasm.
/// Slot zero is reserved for the non-virtual description; it is not installed.
/// The List and ByteArray entries retain distinct slots and one raw bridge.
public enum RuntimeInputStreamVTableSlot: Int, CaseIterable {
    case read = 1
    case available = 2
    case skip = 3
    case readList = 4
    case readByteArray = 5
    case readRange = 6
    case readAllBytes = 7
    case mark = 8
    case reset = 9
    case markSupported = 10
    case close = 11

    public var bridgeLinkName: String {
        switch self {
        case .read: "__kk_input_stream_read"
        case .available: "__kk_input_stream_available_throwing"
        case .skip: "__kk_input_stream_skip"
        case .readList, .readByteArray: "__kk_input_stream_read_bytes"
        case .readRange: "__kk_input_stream_read_range"
        case .readAllBytes: "__kk_input_stream_readAllBytes"
        case .mark: "__kk_input_stream_mark"
        case .reset: "__kk_input_stream_reset"
        case .markSupported: "__kk_input_stream_mark_supported"
        case .close: "__kk_input_stream_close_throwing"
        }
    }
}
