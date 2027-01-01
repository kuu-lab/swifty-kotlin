@testable import Runtime
import RuntimeABI
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeWriterVTableTests {
    @Test
    func writerEntriesKeepTheirABI() throws {
        let slots = RuntimeWriterVTableSlot.allCases
        #expect(slots.map(\.rawValue) == [0, 1, 2, 3])
        #expect(slots.map(\.argumentCount) == [2, 1, 1, 4])
        #expect(slots.map(\.bridgeLinkName) == [
            "__kk_buffered_writer_write", "__kk_buffered_writer_flush",
            "__kk_buffered_writer_close_throwing", "__kk_buffered_writer_write_range",
        ])
        for slot in slots {
            let spec = try #require(RuntimeABISpec.byName[slot.bridgeLinkName])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.type == .nullableIntptrPointer)
            #expect(spec.parameters.count == slot.argumentCount + 1)
        }
    }

    @Test(arguments: [false, true])
    func virtualWritesUseCheckedRangesAndExistingLifecycleSlots(buffered: Bool) throws {
        let sink = __kk_string_writer_new_default()
        var thrown = 0
        let writer = buffered ? __kk_writer_buffered(sink, 16, &thrown) : sink
        try #require(thrown == 0)
        let entries = runtimeStorage.withMetadataLock {
            $0.objectVtableMethods[UInt(bitPattern: writer)] ?? [:]
        }
        #expect(Set(entries.keys) == Set(0...3))
        func address(_ slot: Int) throws -> Int {
            let entry = try #require(entries[slot])
            try #require(entry != 0)
            #expect(kk_vtable_lookup(writer, slot) == entry)
            return entry
        }
        typealias Text = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
        typealias Lifecycle = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
        typealias RangeWrite = @convention(c) (Int, Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int
        let text = unsafeBitCast(try address(0), to: Text.self)
        let flush = unsafeBitCast(try address(1), to: Lifecycle.self)
        let close = unsafeBitCast(try address(2), to: Lifecycle.self)
        let range = unsafeBitCast(try address(3), to: RangeWrite.self)
        let chars = kk_array_new(4)
        for (index, unit) in [120, 0xD800, 0, 121].enumerated() {
            _ = kk_array_set(chars, index, unit, nil)
        }
        _ = text(writer, registerRuntimeObject(RuntimeStringBox("A")), &thrown)
        #expect(thrown == 0)
        _ = range(writer, chars, 1, 2, &thrown)
        #expect(thrown == 0)
        _ = range(writer, chars, 4, 0, &thrown)
        #expect(thrown == 0)
        _ = range(writer, chars, 2, 3, &thrown)
        let bounds = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(bounds, RuntimeIndexOutOfBoundsExceptionBox.self))
        _ = flush(writer, &thrown)
        #expect(thrown == 0)
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(sink)) == [65, 0xD800, 0])
        _ = close(writer, &thrown)
        #expect(thrown == 0)
        _ = range(writer, chars, 3, 1, &thrown)
        if buffered {
            let closed = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(closed, RuntimeIOExceptionBox.self))
        } else {
            #expect(thrown == 0)
            #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(sink)) == [65, 0xD800, 0, 121])
        }
    }
}
