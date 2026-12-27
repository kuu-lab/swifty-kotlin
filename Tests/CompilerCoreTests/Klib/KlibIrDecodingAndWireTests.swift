@testable import CompilerCore
import Testing
import Foundation

@Suite
struct KlibIrDecodingTests {
    private func varint(_ value: UInt64) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    private func scalar(_ field: Int, _ value: UInt64) -> [UInt8] {
        varint(UInt64(field << 3)) + varint(value)
    }

    private func message(_ field: Int, _ bytes: [UInt8]) -> [UInt8] {
        varint(UInt64(field << 3 | 2)) + varint(UInt64(bytes.count)) + bytes
    }

    @Test
    func rejectsMissingDeclarationOriginAndRequiredNames() throws {
        let base = scalar(1, 0) + scalar(2, 0)
        // anonymous initializer, class, enum entry, property, type parameter.
        for declarator in [1, 2, 4, 7, 8] {
            let valid = message(1, base) + scalar(2, 0)
            _ = try KlibIrDecoding.declaration(ProtoFields(message(declarator, valid)))
            #expect(throws: KlibFormatError.self) {
                _ = try KlibIrDecoding.declaration(ProtoFields(message(declarator, message(1, base))))
            }
        }
        let fieldWithoutOrigin = message(1, scalar(1, 3)) + scalar(2, 0)
        #expect(throws: KlibFormatError.corruptProto("missing required field declaration.origin_name")) {
            _ = try KlibIrDecoding.declaration(ProtoFields(message(5, fieldWithoutOrigin)))
        }
    }

    @Test
    func rejectsMissingAnonymousInitAndLocalDelegatedPropertyBases() throws {
        let base = scalar(1, 0) + scalar(2, 0)
        for (declarator, fieldName) in [
            (1, "anonymous_init.base"),
            (11, "local_delegated_property.base"),
        ] {
            _ = try KlibIrDecoding.declaration(ProtoFields(message(declarator, message(1, base) + scalar(2, 0))))
            #expect(throws: KlibFormatError.corruptProto("missing required field \(fieldName)")) {
                _ = try KlibIrDecoding.declaration(ProtoFields(message(declarator, scalar(2, 0))))
            }
        }
    }

    @Test
    func rejectsMissingRequiredExpressionScalarsAndBlocks() throws {
        let constant = message(5, scalar(6, 42))
        let cases: [(operation: Int, required: [UInt8], remainder: [UInt8])] = [
            (9, scalar(2, 0), scalar(1, 1)),
            (19, scalar(2, 0), scalar(1, 6)),
            (22, scalar(1, 0), []),
            (23, scalar(1, 0), []),
            (14, scalar(2, 0), scalar(1, 2) + message(3, constant)),
            (32, scalar(1, 0), []),
            (33, scalar(1, 0), message(2, constant)),
            (37, scalar(1, 0), []),
            (38, scalar(1, 0), []),
            (11, message(2, []), scalar(1, 5)),
            (43, message(3, []), scalar(4, 0) + scalar(5, 0)),
            (43, scalar(4, 0), message(3, []) + scalar(5, 0)),
            (43, scalar(5, 0), message(3, []) + scalar(4, 0)),
        ]
        for entry in cases {
            _ = try KlibIrDecoding.expression(ProtoFields(message(entry.operation, entry.required + entry.remainder)))
            #expect(throws: KlibFormatError.self) {
                _ = try KlibIrDecoding.expression(ProtoFields(message(entry.operation, entry.remainder)))
            }
        }
    }

    @Test
    func preservesAnnotationCoordinatesAndRequiresConstructorTypeCount() throws {
        let valid = scalar(1, 1) + scalar(2, 0) + scalar(7, 0)
        let annotation = try KlibIrDecoding.annotation(ProtoFields(valid))
        #expect(annotation.localCoordinates == KlibCoordinates(start: 0, end: 0))
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrDecoding.annotation(ProtoFields(scalar(1, 1)))
        }
    }

    @Test
    func missingExpressionRetainsAbsentTypeAndCoordinates() throws {
        let expression = try KlibIrDecoding.expression(ProtoFields(message(44, [])))
        guard case .missingExpression = expression.kind else {
            Issue.record("expected missing_expression")
            return
        }
        #expect(expression.typeIndex == -1)
        #expect(expression.globalCoordinates == nil)
        #expect(expression.localCoordinates == nil)
    }

    @Test
    func modernOperationTakesPrecedenceOverLegacyFallback() throws {
        let legacy = message(1, message(6, scalar(6, 7)))
        let modern = message(5, scalar(6, 42))
        let expression = try KlibIrDecoding.expression(ProtoFields(legacy + modern))
        guard case .constInt(let value) = expression.kind else {
            Issue.record("expected const int")
            return
        }
        #expect(value == 42)
    }

    @Test
    func boundsRecursiveExpressionPathsWithoutResettingDepth() throws {
        let base = scalar(1, 0) + scalar(2, 0)
        let leaf = message(5, scalar(6, 42))
        let paths: [(Int, ([UInt8]) -> [UInt8])] = [
            // Modern expression: one decoder edge.
            (127, { message(18, message(1, $0)) }),
            (42, { message(10, message(1, message(3, $0))) }),
            (25, { message(10, message(1, message(2, message(9, message(1, base) + scalar(2, 0) + message(3, $0))))) }),
            // Legacy getClass: legacy retagging plus its nested expression.
            (42, { message(1, message(12, message(1, $0))) }),
            // Call receivers/arguments: expression -> callMemberAccess -> memberAccess -> expression.
            (42, { message(8, scalar(1, 0) + message(2, message(3, message(1, $0)))) }),
            (42, { message(8, scalar(1, 0) + message(2, message(6, message(1, $0)))) }),
            // Function -> functionBase -> declarationBase -> annotation -> expression.
            (25, { child in
                let annotation = scalar(1, 1) + scalar(2, 0) + message(5, child)
                let function = message(1, message(1, base + message(5, annotation)) + scalar(2, 0))
                return message(36, message(1, function) + scalar(2, 0))
            }),
        ]
        for (count, wrap) in paths {
            let accepted = (0 ..< count).reduce(leaf) { bytes, _ in wrap(bytes) }
            _ = try KlibIrDecoding.expression(ProtoFields(accepted))
            #expect(throws: KlibFormatError.corruptProto("IR nesting depth exceeded")) {
                _ = try KlibIrDecoding.expression(ProtoFields(wrap(accepted)))
            }
        }
        // Many siblings are not deep nesting.
        let siblings = (0 ..< 256).flatMap { _ in message(1, leaf) }
        let wide = try KlibIrDecoding.expression(ProtoFields(message(29, siblings)))
        guard case .stringConcat(let arguments) = wide.kind else { Issue.record("expected string concat"); return }
        #expect(arguments.count == 256)
    }

    @Test
    func boundsRecursiveStatementPaths() throws {
        let leaf = message(7, scalar(1, 1))
        let accepted = (0 ..< 63).reduce(leaf) { bytes, _ in message(4, message(1, bytes)) }
        _ = try KlibIrDecoding.statement(ProtoFields(accepted))
        #expect(throws: KlibFormatError.corruptProto("IR nesting depth exceeded")) {
            _ = try KlibIrDecoding.statement(ProtoFields(message(4, message(1, accepted))))
        }
    }

    @Test
    func rejectsUnknownRequiredEnums() {
        let constant = message(5, scalar(6, 42))
        let typeOp = scalar(1, 255) + scalar(2, 0) + message(3, constant)
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrDecoding.expression(ProtoFields(message(14, typeOp)))
        }
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrDecoding.statement(ProtoFields(message(7, scalar(1, 255))))
        }
    }
}

@Suite
struct KlibIrIndexTests {
    @Test
    func nestedLookupRespectsTheOwningRowAndEmptyRanges() throws {
        let firstRow = encode([[], [0x42], []], usesVarint: true)
        let lastRow = encode([[0x81]], usesVarint: false)
        let bytes = encode([firstRow, lastRow], usesVarint: true)

        let table = try KlibIrMultiTable(bytes: bytes)
        #expect(try table.columnCount(row: 0) == 3)
        #expect(try table.element(row: 0, column: 0).isEmpty)
        #expect(Array(try table.element(row: 0, column: 1)) == [0x42])
        #expect(try table.element(row: 0, column: 2).endIndex == bytes.count - lastRow.count)
        #expect(try table.element(row: 1, column: 0).endIndex == bytes.count)

        let truncated = encode([word(-1) + [0x80], lastRow], usesVarint: false)
        let truncatedTable = try KlibIrMultiTable(bytes: truncated)
        // The outer count and two row lengths precede the first row's count.
        let truncatedOffset = 4 * MemoryLayout<Int32>.size
        #expect(throws: KlibFormatError.corruptChunk("truncated uvarint at offset \(truncatedOffset)")) {
            _ = try truncatedTable.element(row: 0, column: 0)
        }
        #expect(Array(try truncatedTable.element(row: 1, column: 0)) == [0x81])
    }

    private func word(_ value: Int32) -> [UInt8] {
        withUnsafeBytes(of: value.bigEndian) { Array($0) }
    }

    private func encode(_ elements: [[UInt8]], usesVarint: Bool) -> [UInt8] {
        let count = Int32(elements.count)
        var bytes = word(usesVarint ? -count : count)
        for element in elements {
            if usesVarint {
                var size = element.count
                while size >= 128 {
                    bytes.append(UInt8(size & 0x7F) | 0x80)
                    size >>= 7
                }
                bytes.append(UInt8(size))
            } else {
                bytes += word(Int32(element.count))
            }
        }
        for element in elements { bytes += element }
        return bytes
    }
}

@Suite
struct KlibIrTableTests {

    private static func declarationWords(_ words: [Int32]) -> [UInt8] {
        var bytes: [UInt8] = []
        for word in words { appendInt32(&bytes, word) }
        return bytes
    }

    @Test
    func declarationRowHonorsSignedCountsAndSliceBounds() throws {
        let empty = Self.declarationWords([0])
        #expect(try KlibIrDeclarationTable(bytes: empty).count == 0)
        for (start, end) in [(-1, 4), (0, 5), (1, 4), (4, 3), (0, -1), (Int.max, Int.max)] {
            #expect(throws: KlibFormatError.corruptChunk("truncated declaration header")) {
                _ = try KlibIrDeclarationTable(bytes: empty, at: start, end: end)
            }
        }
        for count in [Int32.min, -1, 1, Int32.max] {
            #expect(throws: KlibFormatError.corruptChunk("invalid declaration count \(count)")) {
                _ = try KlibIrDeclarationTable(bytes: Self.declarationWords([count]))
            }
        }
    }

    @Test
    func declarationCoordinatesRespectHeaderAndEndExclusiveLimit() throws {
        for (offset, size): (Int32, Int32) in [(-1, 0), (15, 0), (17, 0), (16, -1), (16, 1), (16, .max)] {
            let bytes = Self.declarationWords([1, -7, offset, size]) + [0xAA]
            #expect(throws: KlibFormatError.corruptChunk("declaration -7 coordinates out of bounds")) {
                _ = try KlibIrDeclarationTable(bytes: bytes, end: 16)
            }
        }
        let bytes = Self.declarationWords([1, .min, 16, 0])
        let table = try KlibIrDeclarationTable(bytes: bytes)
        #expect(try table.element(.min).isEmpty)
    }

    @Test
    func declarationCoordinatesAreCheckedBeforeDuplicateIds() {
        let prefix = Self.declarationWords([2, -2, 28, 0, -2])
        #expect(throws: KlibFormatError.corruptChunk("duplicate declaration id -2")) {
            _ = try KlibIrDeclarationTable(bytes: prefix + Self.declarationWords([28, 0]))
        }
        #expect(throws: KlibFormatError.corruptChunk("declaration -2 coordinates out of bounds")) {
            _ = try KlibIrDeclarationTable(bytes: prefix + Self.declarationWords([27, 0]))
        }
    }

    @Test
    func declarationScanReturnsAllTriplesBeyondBridgeSlack() throws {
        let count: Int32 = 128
        var words = [count]
        for id in 0 ..< count { words += [id, 4 + 12 * count, 1] }
        let table = try KlibIrDeclarationTable(bytes: Self.declarationWords(words) + [0xAA])
        #expect(table.count == Int(count))
        #expect(Array(try table.element(count - 1)) == [0xAA])
    }

    @Test
    func readInt32RejectsOutOfRangeOffsets() {
        let bytes: [UInt8] = [0x01, 0x23, 0x45, 0x67]
        for offset in [-1, Int.max] {
            #expect(throws: KlibFormatError.corruptChunk("truncated Int32 at offset \(offset)")) {
                _ = try KlibChunkIO.readInt32(bytes, at: offset)
            }
        }
    }

    @Test
    func readsBigEndianDeclarationHeadersAtNonzeroOffset() throws {
        let bytes: [UInt8] = [
            0xCD,
            0, 0, 0, 1,
            0xFE, 0xDC, 0xBA, 0x99,
            0, 0, 0, 16,
            0, 0, 0, 2,
            0xAB, 0xCD,
        ]
        let table = try KlibIrDeclarationTable(bytes: bytes, at: 1)
        #expect(table.count == 1)
        #expect(Array(try table.element(-0x0123_4567)) == [0xAB, 0xCD])
    }

    /// `count` + `count` Int32 sizes + payloads (Kotlin pre-2.4 layout).
    private static func fixedTable(_ elements: [[UInt8]]) -> [UInt8] {
        var bytes: [UInt8] = []
        appendInt32(&bytes, Int32(elements.count))
        for element in elements { appendInt32(&bytes, Int32(element.count)) }
        for element in elements { bytes += element }
        return bytes
    }

    /// Negative count + unsigned-LEB128 sizes (Kotlin 2.4 layout).
    private static func varintTable(_ elements: [[UInt8]]) -> [UInt8] {
        var bytes: [UInt8] = []
        appendInt32(&bytes, Int32(-elements.count))
        for element in elements { appendUVarint(&bytes, UInt32(element.count)) }
        for element in elements { bytes += element }
        return bytes
    }

    private static func appendInt32(_ bytes: inout [UInt8], _ value: Int32) {
        let big = UInt32(bitPattern: value).bigEndian
        withUnsafeBytes(of: big) { bytes += $0 }
    }

    private static func appendUVarint(_ bytes: inout [UInt8], _ value: UInt32) {
        var value = value
        while true {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
            if value == 0 { break }
        }
    }

    // MARK: - Single table

    @Test
    func readsFixedSizeElements() throws {
        let table = try KlibIrTable(bytes: Self.fixedTable([[1, 2, 3], [9], []]))
        #expect(table.count == 3)
        #expect(Array(try table.element(0)) == [1, 2, 3])
        #expect(Array(try table.element(1)) == [9])
        #expect(Array(try table.element(2)) == [])
    }

    @Test
    func readsVarintSizeElements() throws {
        let elements: [[UInt8]] = [[1, 2, 3], [UInt8](repeating: 7, count: 300)]
        let table = try KlibIrTable(bytes: Self.varintTable(elements))
        #expect(table.count == 2)
        #expect(Array(try table.element(0)) == [1, 2, 3])
        #expect(Array(try table.element(1)) == elements[1])
    }

    @Test
    func rejectsElementIndexOutOfBounds() throws {
        let table = try KlibIrTable(bytes: Self.fixedTable([[1]]))
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(1)
        }
    }

    @Test
    func rejectsTruncatedPayload() {
        var bytes = Self.fixedTable([[1, 2, 3]])
        bytes.removeLast()
        #expect(throws: KlibFormatError.self) {
            _ = try KlibIrTable(bytes: bytes)
        }
    }

    // MARK: - Multi table

    @Test
    func readsMultiTableCells() throws {
        // Two rows; row contents are inner tables.
        let row0 = Self.fixedTable([[10, 11], [12]])
        let row1 = Self.fixedTable([[20]])
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([row0, row1]))
        #expect(table.rowCount == 2)
        #expect(try table.columnCount(row: 0) == 2)
        #expect(try table.columnCount(row: 1) == 1)
        #expect(Array(try table.element(row: 0, column: 0)) == [10, 11])
        #expect(Array(try table.element(row: 0, column: 1)) == [12])
        #expect(Array(try table.element(row: 1, column: 0)) == [20])
    }

    @Test
    func rejectsMultiTableIndexOutOfBounds() throws {
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([Self.fixedTable([[1]])]))
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(row: 0, column: 1)
        }
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(row: 5, column: 0)
        }
    }

    // MARK: - Declaration coordinate tables

    @Test
    func readsDeclarationTable() throws {
        // count=2; (declId, offset, size) triples; offsets relative to
        // table start.
        var bytes: [UInt8] = []
        Self.appendInt32(&bytes, 2)
        let headerSize = 4 + 2 * 12
        Self.appendInt32(&bytes, 7); Self.appendInt32(&bytes, Int32(headerSize)); Self.appendInt32(&bytes, 3)
        Self.appendInt32(&bytes, 42); Self.appendInt32(&bytes, Int32(headerSize + 3)); Self.appendInt32(&bytes, 2)
        bytes += [1, 2, 3]
        bytes += [4, 5]

        let table = try KlibIrDeclarationTable(bytes: bytes)
        #expect(table.count == 2)
        #expect(Array(try table.element(7)) == [1, 2, 3])
        #expect(Array(try table.element(42)) == [4, 5])
        #expect(throws: KlibFormatError.self) {
            _ = try table.element(99)
        }
    }

    @Test
    func readsDeclarationMultiTable() throws {
        // Two file rows; each row is a declaration coordinate table.
        func row(declId: Int32, payload: [UInt8]) -> [UInt8] {
            var row: [UInt8] = []
            Self.appendInt32(&row, 1)
            Self.appendInt32(&row, declId)
            Self.appendInt32(&row, 16) // offset just past the header
            Self.appendInt32(&row, Int32(payload.count))
            row += payload
            return row
        }
        let table = try KlibIrDeclarationMultiTable(
            bytes: Self.fixedTable([row(declId: 3, payload: [0xAA]), row(declId: 9, payload: [0xBB, 0xCC])])
        )
        #expect(table.fileCount == 2)
        #expect(try table.declarationIds(fileIndex: 0) == [3])
        #expect(try table.declarationIds(fileIndex: 1) == [9])
        #expect(Array(try table.element(fileIndex: 0, declarationId: 3)) == [0xAA])
        #expect(Array(try table.element(fileIndex: 1, declarationId: 9)) == [0xBB, 0xCC])
    }

    @Test
    func rejectsInvalidCountsAndNegativeSizesBeforeAllocation() {
        let invalidHeaders: [[Int32]] = [[1, -1], [Int32.max], [Int32.min], [-5, 0]]
        for words in invalidHeaders {
            var bytes: [UInt8] = []
            for word in words { Self.appendInt32(&bytes, word) }
            #expect(throws: KlibFormatError.self) { _ = try KlibIrTable(bytes: bytes) }
        }
    }

    @Test
    func rejectsVarintOverflow() {
        #expect(throws: KlibFormatError.self) {
            _ = try KlibChunkIO.readUVarint([0xFF, 0xFF, 0xFF, 0xFF, 0x10], at: 0)
        }
        #expect(throws: KlibFormatError.self) {
            _ = try KlibChunkIO.readUVarint([1], at: -1)
        }
    }

    @Test
    func rejectsInnerPayloadCrossingIntoNextRow() throws {
        var invalidRow: [UInt8] = []
        Self.appendInt32(&invalidRow, 1)
        Self.appendInt32(&invalidRow, 5)
        invalidRow.append(0xAA) // Only one byte belongs to this row.
        let table = try KlibIrMultiTable(bytes: Self.fixedTable([invalidRow, Self.fixedTable([[2]])]))
        #expect(throws: KlibFormatError.self) { _ = try table.element(row: 0, column: 0) }
    }

    @Test
    func rejectsDeclarationCoordinatesOutsideOwningRow() throws {
        var invalidRow: [UInt8] = []
        for word in [Int32(1), 7, 16, 5] { Self.appendInt32(&invalidRow, word) }
        invalidRow.append(0xAA)
        let table = try KlibIrDeclarationMultiTable(bytes: Self.fixedTable([invalidRow, [0, 0, 0, 0]]))
        #expect(throws: KlibFormatError.self) { _ = try table.element(fileIndex: 0, declarationId: 7) }
    }

    @Test
    func rejectsDeclarationPayloadOverlappingHeader() {
        var bytes: [UInt8] = []
        for word in [Int32(1), 7, 4, 1] { Self.appendInt32(&bytes, word) }
        #expect(throws: KlibFormatError.self) { _ = try KlibIrDeclarationTable(bytes: bytes) }
    }
}
