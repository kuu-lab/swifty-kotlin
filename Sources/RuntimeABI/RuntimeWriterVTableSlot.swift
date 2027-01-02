public enum RuntimeWriterVTableSlot: Int, CaseIterable {
    case writeText = 0
    case flush = 1
    case close = 2
    case writeRange = 3

    public var bridgeLinkName: String {
        switch self {
        case .writeText: "__kk_buffered_writer_write"
        case .flush: "__kk_buffered_writer_flush"
        case .close: "__kk_buffered_writer_close_throwing"
        case .writeRange: "__kk_buffered_writer_write_range"
        }
    }

    public var argumentCount: Int {
        switch self {
        case .writeText: 2
        case .flush, .close: 1
        case .writeRange: 4
        }
    }
}
