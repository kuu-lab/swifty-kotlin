#if canImport(Testing)
import Foundation
import RuntimeABI
import Testing
@testable import Runtime

private nonisolated(unsafe) var bulkSetComparatorTrace: [String] = []
private let bulkSetComparator: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, lhs, rhs, thrown in
    thrown?.pointee = 0
    bulkSetComparatorTrace.append("\(lhs):\(rhs)")
    return kk_box_int(lhs == rhs ? 0 : (lhs < rhs ? -1 : 1))
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeRawBooleanPredicateTests {
    private static let rawBooleanOperations = [
        "_set_contains",
        "_set_is_empty",
        "_mutable_set_add",
        "_mutable_set_remove",
        "_mutable_set_removeAll",
        "_mutable_set_retainAll",
        "_map_is_empty",
    ]

    @Test
    func testSetContainsReturnsRawBoolean() {
        let set = kk_set_of(runtimeTestMakeArray([1, 2, 3]), 3)
        let before = kk_debugging_global_object_count()
        #expect(kk_set_contains(set, 2) == 1)
        #expect(kk_set_contains(set, 9) == 0)
        #expect(kk_set_contains(0, 2) == 0)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testSetIsEmptyReturnsRawBoolean() {
        let set = kk_set_of(runtimeTestMakeArray([1]), 1)
        let emptySet = kk_set_of(runtimeTestMakeArray([]), 0)
        let before = kk_debugging_global_object_count()
        #expect(kk_set_is_empty(set) == 0)
        #expect(kk_set_is_empty(emptySet) == 1)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testMutableSetAddReturnsRawBoolean() {
        let set = kk_iterable_toMutableSet(runtimeTestMakeList([1, 2, 3]))
        let before = kk_debugging_global_object_count()
        #expect(kk_mutable_set_add(set, 4, nil) == 1)
        #expect(kk_mutable_set_add(set, 4, nil) == 0)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testMutableSetRemoveReturnsRawBoolean() {
        let set = kk_iterable_toMutableSet(runtimeTestMakeList([1, 2, 3]))
        let before = kk_debugging_global_object_count()
        #expect(kk_mutable_set_remove(set, 2, nil) == 1)
        #expect(kk_mutable_set_remove(set, 9, nil) == 0)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testMutableSetRemoveAllReturnsRawBoolean() {
        let set = kk_iterable_toMutableSet(runtimeTestMakeList([1, 2, 3]))
        let present = runtimeTestMakeList([2, 3])
        let absent = runtimeTestMakeList([7, 8])
        let before = kk_debugging_global_object_count()
        #expect(kk_mutable_set_removeAll(set, present, nil) == 1)
        #expect(kk_mutable_set_removeAll(set, absent, nil) == 0)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testMutableSetRetainAllReturnsRawBoolean() {
        let set = kk_iterable_toMutableSet(runtimeTestMakeList([1, 2, 3]))
        let keepOne = runtimeTestMakeList([1])
        let before = kk_debugging_global_object_count()
        #expect(kk_mutable_set_retainAll(set, keepOne, nil) == 1)
        #expect(kk_mutable_set_retainAll(set, keepOne, nil) == 0)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testBulkSetFilterPreservesSortedViewCallbacksAndOrder() throws {
        defer { bulkSetComparatorTrace.removeAll() }
        let comparatorType = runtimeStableNominalTypeID(fqName: "kotlin.Comparator")
        let comparator = kk_object_new(0, 0)
        runtimeRegisterObjectType(rawValue: comparator, classID: comparatorType)
        _ = kk_object_register_itable_iface(comparator, Int(comparatorType), 0)
        _ = kk_object_register_itable_method(comparator, 0, 0, unsafeBitCast(bulkSetComparator, to: Int.self))
        let input = runtimeTestMakeList([2, 4])
        for removeMatches in [true, false] {
            let direct = kk_iterable_toMutableSet(runtimeTestMakeList([1, 2, 3]))
            let operation = removeMatches ? kk_mutable_set_removeAll : kk_mutable_set_retainAll
            #expect(operation(direct, input, nil) == 1)
            #expect(operation(direct, input, nil) == 0)
            #expect(try #require(runtimeSetBox(from: direct)).elements == (removeMatches ? [1, 3] : [2]))

            let root = kk_tree_set_new(comparator)
            for element in [1, 2, 3, 4, 5] { _ = kk_mutable_collection_add(root, element) }
            var thrown = -1
            let view = kk_sorted_set_head_set(root, 4, &thrown)
            #expect(thrown == 0)
            bulkSetComparatorTrace.removeAll()
            thrown = -1
            let result = removeMatches
                ? kk_mutable_set_removeAll(view, input, &thrown)
                : kk_mutable_set_retainAll(view, input, &thrown)
            let trace = bulkSetComparatorTrace
            // Preserve existing observable comparator call order, including both count reads.
            let expectedTrace = removeMatches
                ? ["1:4", "2:4", "3:4", "4:4", "5:4", "1:4", "2:4", "3:4", "4:4", "5:4",
                   "2:4", "3:2", "1:2", "2:2", "1:4", "3:4", "4:4", "5:4"]
                : ["1:4", "2:4", "3:4", "4:4", "5:4", "1:4", "2:4", "3:4", "4:4", "5:4",
                   "1:4", "3:1", "1:1", "3:4", "3:3", "2:4", "4:4", "5:4"]
            #expect(trace == expectedTrace)
            #expect(result == 1 && thrown == 0)
            #expect(try #require(runtimeSetBox(from: root)).elements == (removeMatches ? [1, 3, 4, 5] : [2, 4, 5]))
        }
    }

    @Test
    func testBulkSetFilterPreservesSourceSlotsAndFailureGuards() {
        let source = kk_object_new(2, 0)
        let box = tryCast(UnsafeMutableRawPointer(bitPattern: source)!, to: RuntimeObjectBox.self)!
        let input = runtimeTestMakeList([1])
        let exception = runtimeAllocateException(message: "retainAll")
        box.elements[0] = input
        box.elements[1] = exception
        let type = runtimeStableNominalTypeID(fqName: "kotlin.collections.MutableSet")
        let remove: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, arg, thrown in
            thrown?.pointee = 0
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            return arg == box.elements[0] ? 1 : 0
        }
        let retain: @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int = { raw, _, thrown in
            let box = tryCast(UnsafeMutableRawPointer(bitPattern: raw)!, to: RuntimeObjectBox.self)!
            thrown?.pointee = box.elements[1]
            return 7
        }
        _ = kk_object_register_itable_iface(source, Int(type), 0)
        _ = kk_object_register_itable_method(source, 0, 4, unsafeBitCast(remove, to: Int.self))
        _ = kk_object_register_itable_method(source, 0, 5, unsafeBitCast(retain, to: Int.self))
        var thrown = -1
        #expect(kk_mutable_set_removeAll(source, input, &thrown) == 1 && thrown == 0)
        thrown = -1
        #expect(kk_mutable_set_retainAll(source, input, &thrown) == 7 && thrown == exception)

        // Source receivers own their dispatch even with a missing argument;
        // the missing-collection no-op is confined to the runtime set path.
        thrown = -1
        #expect(kk_mutable_set_removeAll(source, 0, &thrown) == 0 && thrown == 0)
        thrown = -1
        #expect(kk_mutable_set_retainAll(source, 0, &thrown) == 7 && thrown == exception)

        let frozen = kk_set_of(runtimeTestMakeArray([1]), 1)
        for operation in [kk_mutable_set_removeAll, kk_mutable_set_retainAll] {
            thrown = -1
            #expect(operation(frozen, input, &thrown) == 0 && thrown != 0)
            #expect(kk_set_size(frozen) == 1)
            thrown = -1
            #expect(operation(frozen, 0, &thrown) == 0 && thrown != 0)
            #expect(kk_set_size(frozen) == 1)
            thrown = -1
            #expect(operation(0, input, &thrown) == 0 && thrown == 0)
            let mutable = kk_iterable_toMutableSet(input)
            thrown = -1
            #expect(operation(mutable, 0, &thrown) == 0 && thrown == 0)
            #expect(kk_set_size(mutable) == 1)
        }
    }

    @Test
    func testMapIsEmptyReturnsRawBoolean() {
        let map = kk_map_of(runtimeTestMakeArray([1, 2]), runtimeTestMakeArray([10, 20]), 2)
        let emptyMap = kk_map_of(0, 0, 0)
        let before = kk_debugging_global_object_count()
        #expect(kk_map_is_empty(map) == 0)
        #expect(kk_map_is_empty(emptyMap) == 1)
        #expect(kk_debugging_global_object_count() == before)
    }

    @Test
    func testRawBooleanCalleeNamesAreDeclaredInSpec() throws {
        let names = RuntimeABISpec.rawBooleanReturnCalleeNames
        for operation in Self.rawBooleanOperations {
            let specs = RuntimeABISpec.collectionFunctions.filter { $0.name.hasSuffix(operation) }
            try #require(specs.count == 1, "Expected one collection ABI declaration for \(operation)")
            let spec = specs[0]
            #expect(names.contains(spec.name), "Missing raw-Boolean callee in spec: \(spec.name)")
            #expect(spec.returnType == .intptr, "\(spec.name) must return intptr_t")
            #expect(spec.returnsRawBoolean)
        }
    }
}
#endif
