import Foundation

extension LeanParser {
    private typealias SourceLineStarts = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<Int>?
    private typealias SourceWindow = @convention(c) (
        UnsafePointer<Int>?, Int, Int, Int, Int, UInt8,
        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>
    ) -> Int32
    private typealias SourceColumn = @convention(c) (UnsafePointer<UInt8>?, Int, Int, UInt8) -> Int

    private static let sourceLineStartsEntry = featureSymbol(
        "kswiftk_lean_source_line_starts", as: SourceLineStarts.self
    )
    private static let sourceWindowEntry = featureSymbol(
        "kswiftk_lean_source_window", as: SourceWindow.self
    )
    private static let sourceColumnEntry = featureSymbol(
        "kswiftk_lean_source_column", as: SourceColumn.self
    )

    static func sourceLineStarts(_ contents: Data) -> [Int] {
        guard let sourceLineStarts = sourceLineStartsEntry else { preconditionFailure("Lean source positions are unavailable") }
        return contents.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var count = 0
            guard let starts = sourceLineStarts(
                buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count, &count
            ) else {
                preconditionFailure("Lean could not build the source line index")
            }
            defer { free(starts) }
            return Array(UnsafeBufferPointer(start: starts, count: count))
        }
    }

    static func sourceWindow(
        lineStarts: [Int], fileSize: Int, coordinate: Int, utf16Character: Int? = nil
    ) -> (line: Int, bytes: Range<Int>) {
        guard let sourceWindow = sourceWindowEntry else { preconditionFailure("Lean source positions are unavailable") }
        return lineStarts.withUnsafeBufferPointer { starts in
            var line = 0
            var start = 0
            var stop = 0
            let success = sourceWindow(
                starts.baseAddress, starts.count, fileSize, coordinate,
                utf16Character ?? 0, utf16Character == nil ? 0 : 1, &line, &start, &stop
            )
            precondition(success == 1, "Lean could not find the source line")
            return (line, start ..< stop)
        }
    }

    static func sourceColumn(_ text: String, utf16Character: Int? = nil) -> Int {
        guard let sourceColumn = sourceColumnEntry else { preconditionFailure("Lean source positions are unavailable") }
        var text = text
        return text.withUTF8 { bytes in
            let result = sourceColumn(
                bytes.baseAddress, bytes.count, utf16Character ?? 0, utf16Character == nil ? 0 : 1
            )
            precondition(result >= 0, "Lean could not convert the source column")
            return result
        }
    }
}
