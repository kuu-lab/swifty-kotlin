/// Existing java.io.OutputStream virtual slots installed by Native and Wasm.
/// The two byte-buffer overloads have distinct slots even though they share
/// the same checked raw bridge. Slot zero's ByteArrayOutputStream description
/// uses its existing specialized helper rather than the generic Native one.
public enum RuntimeOutputStreamVTableSlot: Int, CaseIterable {
    case description = 0
    case writeByte = 1
    case writeList = 2
    case writeByteArray = 3
    case writeRange = 4
    case flush = 5
    case close = 6

    public var rootBridgeLinkName: String {
        switch self {
        case .description: "__kk_io_stream_to_string"
        case .writeByte: "__kk_output_stream_write_byte"
        case .writeList, .writeByteArray: "__kk_output_stream_write_bytes"
        case .writeRange: "__kk_output_stream_write_range"
        case .flush: "__kk_output_stream_flush"
        case .close: "__kk_output_stream_close_throwing"
        }
    }

    public var byteArrayBridgeLinkName: String {
        self == .description ? "__kk_bytearray_output_stream_to_string" : rootBridgeLinkName
    }
}
