private let arrayABI = RuntimeABISectionBuilder("Array")

public extension RuntimeABISpec {
    static let arrayFunctions: [RuntimeABIFunctionSpec] = [
        arrayABI.nt("__kk_array_new_same_component", "sourceRaw size"),
        arrayABI.nt("__kk_array_component_type", "classifier element"),
        arrayABI.nt("__kk_array_component_element", "component"),
        arrayABI.nt("__kk_array_tag_component", "arrayRaw component"),
        arrayABI.nt("kk_array_new", "length"),
        arrayABI.th("kk_array_new_checked", "length outThrown"),
        arrayABI.nt("kk_array_tag_type", "arrayRaw typeID"),
        arrayABI.nt("kk_array_is_array_of", "arrayRaw componentType", raw: true),
        arrayABI.th("kk_array_of_nulls", "length outThrown"),
        arrayABI.nt("kk_object_new", "length classId"),
        arrayABI.nt("kk_runtime_register_data_class", "classID"),
        arrayABI.nt("kk_runtime_register_data_class_fields", "classID mask"),
        arrayABI.nt("kk_object_type_id", "objectRaw"),
        arrayABI.th("kk_array_get", "arrayRaw index outThrown"),
        arrayABI.nt("kk_array_get_inbounds", "arrayRaw index"),
        arrayABI.th("kk_array_set", "arrayRaw index value outThrown"),
        arrayABI.nt("kk_array_set_typed", "arrayRaw index value anyFallbackTag"),
        arrayABI.nt("kk_vararg_spread_concat", "pairsArrayRaw pairCount"),
    ]
}

private let collectionABI = RuntimeABISectionBuilder("Collection")
private let collectionEnumABI = RuntimeABISectionBuilder("Enum")

public extension RuntimeABISpec {
    static let bridgeListGetSpec: RuntimeABIFunctionSpec = collectionABI.th("__kk_list_get", "listRaw index outThrown")
    static let listIteratorNextSpec: RuntimeABIFunctionSpec = collectionABI.th("kk_list_iterator_next", "iterRaw outThrown")
    static let indexingIterableNextSpec: RuntimeABIFunctionSpec = collectionABI.th("kk_indexing_iterable_next", "iterRaw outThrown")

    static let collectionFunctions: [RuntimeABIFunctionSpec] = [
        collectionABI.th("__kk_objects_equals", "lhs rhs outThrown"),
        collectionABI.nt("__kk_values_equal", "lhs rhs"),
        collectionABI.th("__kk_list_check_modification", "listRaw outThrown"),
        collectionABI.nt("__kk_list_of", "arrayRaw count"),
        collectionABI.nt("__kk_singleton_list_of", "element"),
        collectionABI.th("__kk_emptyList"),
        collectionABI.nt("__kk_array_list_is_read_only", "listRaw"),
        collectionABI.nt("__kk_list_size", "listRaw"),
        bridgeListGetSpec,
        collectionABI.th("__kk_list_index_of", "listRaw element outThrown"),
        collectionABI.th("__kk_list_lastIndexOf", "listRaw element outThrown"),
        collectionEnumABI.th("__kk_enum_entries_get", "listRaw index outThrown"),
    ]
    + [
        collectionABI.nt("kk_list_is_empty", "listRaw"),
        collectionABI.nt("kk_list_iterator", "listRaw"),
        collectionABI.nt("kk_list_iterator_hasNext", "iterRaw"),
        collectionABI.nt("__kk_mutable_list_listIterator", "listRaw"),
        collectionABI.nt("__kk_list_listIterator", "listRaw"),
        listIteratorNextSpec,
        collectionABI.nt("kk_indexing_iterable_iterator", "iterableRaw"),
        collectionABI.nt("kk_indexing_iterable_hasNext", "iterRaw"),
        indexingIterableNextSpec,
        collectionABI.th("kk_list_iterator_at", "listRaw index outThrown"),
        collectionABI.th("kk_list_subList", "listRaw fromIndex toIndex outThrown"),
        collectionABI.th("kk_list_iterator_hasPrevious", "iterRaw"),
        collectionABI.th("kk_list_iterator_previous", "iterRaw"),
        collectionABI.nt("kk_list_iterator_nextIndex", "iterRaw"),
        collectionABI.nt("kk_list_iterator_previousIndex", "iterRaw"),
        collectionABI.nt("kk_list_to_string", "listRaw", ret: .opaquePointer),
    ] + collectionSetFunctions
        + Self.collectionHOFFunctions
        + collectionMapFunctions
        + collectionArrayFunctions
        + collectionTupleFunctions
        + collectionBuilderFunctions
        + collectionSortedFunctions
}

private let collectionArrayABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let collectionArrayFunctions: [RuntimeABIFunctionSpec] = [
        collectionArrayABI.nt("kk_array_of", "elements count"),
        collectionArrayABI.nt("__kk_array_size", "arrayRaw"),
        collectionArrayABI.nt("kk_array_is_empty", "arrayRaw"),
        collectionArrayABI.th("kk_empty_array"),
        collectionArrayABI.th("__kk_array_contentDeepEquals", "arrayRaw otherRaw"),
        collectionArrayABI.th("__kk_array_contentDeepToString", "arrayRaw", ret: .opaquePointer),
        collectionArrayABI.th("__kk_array_contentDeepHashCode", "arrayRaw"),
        collectionArrayABI.nt("__kk_array_toList", "arrayRaw"),
        collectionArrayABI.nt("kk_array_toMutableList", "arrayRaw"),
        collectionArrayABI.th("__kk_intArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_longArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_byteArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_shortArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_uIntArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_uLongArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_doubleArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_floatArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_booleanArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_charArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_uByteArray_toList", "arrayRaw"),
        collectionArrayABI.th("__kk_uShortArray_toList", "arrayRaw"),
        collectionArrayABI.nt("__kk_byteArray_asUByteArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_shortArray_asUShortArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_intArray_asUIntArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_longArray_asULongArray", "arrayRaw"),
        collectionArrayABI.th("__kk_array_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_intArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_longArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_shortArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_byteArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_charArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_booleanArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_doubleArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_floatArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_uByteArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_uShortArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_uIntArray_asList", "arrayRaw"),
        collectionArrayABI.th("__kk_uLongArray_asList", "arrayRaw"),
        collectionArrayABI.nt("__kk_uByteArray_asByteArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_uShortArray_asShortArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_uIntArray_asIntArray", "arrayRaw"),
        collectionArrayABI.nt("__kk_uLongArray_asLongArray", "arrayRaw"),
        collectionArrayABI.th("__kk_intArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_longArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_byteArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_shortArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_uIntArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_uLongArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_doubleArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_floatArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_booleanArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_charArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_uByteArray_size", "arrayRaw"),
        collectionArrayABI.th("__kk_uShortArray_size", "arrayRaw"),
        collectionArrayABI.nt("__kk_array_copyOf", "arrayRaw"),
        collectionArrayABI.nt("kk_array_fill", "arrayRaw element"),
        collectionArrayABI.nt("kk_list_asSequence", "listRaw"),
        collectionArrayABI.nt("kk_array_asSequence", "arrayRaw"),
    ]
}

private let collectionBuildersABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let collectionBuilderFunctions: [RuntimeABIFunctionSpec] = [
        collectionBuildersABI.nt("__kk_builder_list_new", "capacity"),
        collectionBuildersABI.nt("__kk_builder_set_new", "capacity"),
        collectionBuildersABI.nt("__kk_builder_map_new", "capacity"),
        collectionBuildersABI.nt("__kk_builder_list_freeze", "raw"),
        collectionBuildersABI.nt("__kk_builder_set_freeze", "raw"),
        collectionBuildersABI.nt("__kk_builder_map_freeze", "raw"),
        bridgeMutableListAddSpec,
        bridgeMutableCollectionAddThrowingSpec,
        bridgeMutableCollectionRemoveThrowingSpec,
        bridgeMutableCollectionClearThrowingSpec,
        bridgeMutableCollectionRemoveAllThrowingSpec,
        bridgeMutableCollectionRetainAllThrowingSpec,
        bridgeMutableCollectionAddAllThrowingSpec,
        bridgeMutableCollectionAddSpec,
        collectionBuildersABI.th("__kk_mutable_collection_add_checked", "raw argument outThrown"),
        collectionBuildersABI.th("__kk_mutable_list_addAll_checked", "raw argument outThrown"),
        collectionBuildersABI.th("__kk_mutable_list_remove_checked", "raw argument outThrown"),
        collectionBuildersABI.th("__kk_mutable_list_clear_checked", "raw outThrown"),
        collectionBuildersABI.th("__kk_mutable_list_removeAll_checked", "raw argument outThrown"),
        collectionBuildersABI.th("__kk_mutable_list_retainAll_checked", "raw argument outThrown"),
        bridgeMutableListRemoveSpec,
        bridgeMutableListRemoveDispatchSpec,
        bridgeMutableCollectionAddAllSpec,
        collectionBuildersABI.nt("__kk_mutable_list_addAll", "listRaw collectionRaw"),
        collectionBuildersABI.th("__kk_mutable_collection_addAll_iterable", "collectionRaw iterableRaw"),
        collectionBuildersABI.nt("__kk_mutable_list_removeAll", "listRaw collectionRaw"),
        collectionBuildersABI.nt("__kk_mutable_list_retainAll", "listRaw collectionRaw"),
        bridgeMutableListRemoveAtSpec,
        collectionBuildersABI.th("__kk_mutable_list_removeFirst", "listRaw outThrown"),
        collectionBuildersABI.nt("__kk_mutable_list_removeFirstOrNull", "listRaw"),
        collectionBuildersABI.th("__kk_mutable_list_removeLast", "listRaw outThrown"),
        collectionBuildersABI.nt("__kk_mutable_list_removeLastOrNull", "listRaw"),
        collectionBuildersABI.nt("__kk_mutable_list_clear", "listRaw"),
        bridgeMutableListAddAtSpec,
        collectionBuildersABI.th("__kk_mutable_list_addAll_at", "listRaw index collectionRaw outThrown"),
        bridgeMutableListSetSpec,
        bridgeMutableSetAddSpec,
        bridgeMutableSetRemoveSpec,
        bridgeMutableSetClearSpec,
        collectionBuildersABI.nt("__kk_mutable_set_addAll", "setRaw collectionRaw"),
        collectionBuildersABI.nt("__kk_mutable_set_addAll_sequence", "setRaw sequenceRaw"),
        collectionBuildersABI.th("__kk_mutable_set_addAll_iterable", "setRaw iterableRaw"),
        collectionBuildersABI.th("__kk_mutable_set_removeAll", "setRaw collectionRaw outThrown", raw: true),
        collectionBuildersABI.th("__kk_mutable_set_retainAll", "setRaw collectionRaw outThrown", raw: true),
        bridgeMutableMapPutSpec,
        bridgeMutableMapRemoveSpec,
        bridgeMutableMapClearSpec,
        bridgeMutableMapPutAllSpec,
        collectionBuildersABI.nt("__kk_mutable_map_plusAssign_pair", "mapRaw pairRaw"),
        collectionBuildersABI.nt("__kk_mutable_map_withDefault", "mapRaw fnPtr closureRaw"),
        collectionBuildersABI.th("__kk_mutable_map_entry_setValue", "entryRaw value outThrown"),
    ]
}

private let collectionHOFABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let listSortedBySpec = collectionHOFABI.th("kk_list_sortedBy", "listRaw fnPtr closureRaw outThrown")

    static let listZipTransformSpec = collectionHOFABI.th("kk_list_zip_transform", "listRaw otherRaw fnPtr closureRaw outThrown")

    static let listMaxOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_maxOrNull", "listRaw")
    static let listMinOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_minOrNull", "listRaw")
    static let listMaxSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_max", "listRaw outThrown")
    static let listMinSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_min", "listRaw outThrown")
    static let listSortedSpec: RuntimeABIFunctionSpec = collectionHOFABI.nt("kk_list_sorted", "listRaw")
    static let listSortedPrimitiveSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_sorted_primitive", "listRaw kindRaw:int32")
    static let listShuffledSpec: RuntimeABIFunctionSpec = collectionHOFABI.nt("kk_list_shuffled", "listRaw")
    static let listShuffledRandomSpec: RuntimeABIFunctionSpec = collectionHOFABI.nt("kk_list_shuffled_random", "listRaw randomRaw")
    static let listSortedByPrimitiveSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_sortedBy_primitive", "listRaw fnPtr closureRaw kindRaw:int32 outThrown")
    static let listSortedDescendingSpec: RuntimeABIFunctionSpec = collectionHOFABI.nt("kk_list_sortedDescending", "listRaw")

    static let listSortedDescendingPrimitiveSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_sortedDescending_primitive", "listRaw kindRaw:int32")

    static let listSortedByDescendingSpec = collectionHOFABI.th("kk_list_sortedByDescending", "listRaw fnPtr closureRaw outThrown")

    static let listSortedByDescendingPrimitiveSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_sortedByDescending_primitive", "listRaw fnPtr closureRaw kindRaw:int32 outThrown")

    static let listSortedWithSpec = collectionHOFABI.th("kk_list_sortedWith", "listRaw fnPtr closureRaw outThrown")

    static let listMaxBySpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_maxBy", "listRaw fnPtr closureRaw outThrown")
    static let listMaxByOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_maxByOrNull", "listRaw fnPtr closureRaw outThrown")
    static let listMinByOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_minByOrNull", "listRaw fnPtr closureRaw outThrown")
    static let listMinBySpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_minBy", "listRaw fnPtr closureRaw outThrown")
    static let listMaxOfOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_maxOfOrNull", "listRaw fnPtr closureRaw outThrown")
    static let listMinOfOrNullSpec: RuntimeABIFunctionSpec = collectionHOFABI.th("kk_list_minOfOrNull", "listRaw fnPtr closureRaw outThrown")

    static let collectionHOFFunctions: [RuntimeABIFunctionSpec] = [
        collectionHOFABI.th("kk_list_forEach", "listRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_requireNoNulls", "iterableRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_firstNotNullOf", "iterableRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_firstNotNullOfOrNull", "iterableRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_all", "iterableRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_any", "iterableRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_iterable_last", "iterableRaw outThrown"),
        listSortedBySpec,
        listSortedByPrimitiveSpec,
        listZipTransformSpec,
        collectionHOFABI.th("__kk_list_chunked", "listRaw size outThrown"),
        collectionHOFABI.th("__kk_list_chunked_transform", "listRaw size fnPtr closureRaw outThrown"),
        collectionHOFABI.th("__kk_list_windowed", "listRaw size step partialWindows outThrown"),
        collectionHOFABI.th("__kk_list_windowed_transform", "listRaw size step partialWindows fnPtr closureRaw outThrown"),
        collectionHOFABI.nt("__kk_list_zip", "listRaw otherRaw"),
        collectionHOFABI.th("__kk_list_zip_transform", "listRaw otherRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.nt("__kk_list_zipWithNext", "listRaw"),
        collectionHOFABI.th("__kk_list_zipWithNextTransform", "listRaw fnPtr closureRaw outThrown"),
        collectionHOFABI.nt("__kk_list_as_reversed", "listRaw"),
        collectionHOFABI.nt("__kk_mutable_list_as_reversed", "listRaw"),
        listMaxOrNullSpec, listMinOrNullSpec,
        listMaxSpec, listMinSpec,
        listSortedSpec,
        listSortedPrimitiveSpec,
        listShuffledSpec, listShuffledRandomSpec, collectionHOFABI.th("kk_list_random", "listRaw outThrown"), collectionHOFABI.nt("kk_list_randomOrNull", "listRaw"),
        listSortedDescendingSpec,
        listSortedDescendingPrimitiveSpec,
        listSortedByDescendingSpec,
        listSortedByDescendingPrimitiveSpec,
        listSortedWithSpec,
        listMaxBySpec,
        listMaxByOrNullSpec,
        listMinByOrNullSpec,
        listMinBySpec,
        listMaxOfOrNullSpec,
        listMinOfOrNullSpec,
        collectionHOFABI.nt("__kk_arraydeque_new"),
        collectionHOFABI.th("__kk_arraydeque_new_with_capacity", "capacity outThrown"),
        collectionHOFABI.nt("__kk_arraydeque_new_from_collection", "collectionRaw"),
        collectionHOFABI.nt("__kk_arraydeque_addFirst", "dequeRaw element"),
        collectionHOFABI.nt("__kk_arraydeque_addLast", "dequeRaw element"),
        collectionHOFABI.nt("__kk_arraydeque_removeFirst", "dequeRaw"),
        collectionHOFABI.nt("__kk_arraydeque_removeLast", "dequeRaw"),
        collectionHOFABI.nt("__kk_arraydeque_get", "dequeRaw index"),
        collectionHOFABI.nt("__kk_arraydeque_size", "dequeRaw"),
        collectionHOFABI.nt("__kk_auto_closeable_create", "fnPtr closureRaw"),
        collectionHOFABI.nt("__kk_closeable_create", "fnPtr closureRaw"),
    ]
}

private let collectionMapABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let mapForEachSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("forEach", arity: 1, fallback: "kk_map_forEach"), "mapRaw fnPtr closureRaw outThrown")
    static let mapMapSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("map", arity: 1, fallback: "kk_map_map"), "mapRaw fnPtr closureRaw outThrown")
    static let mapFilterSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("filter", arity: 1, fallback: "kk_map_filter"), "mapRaw fnPtr closureRaw outThrown")
    static let mapFilterKeysSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("filterKeys", arity: 1, fallback: "kk_map_filterKeys"), "mapRaw fnPtr closureRaw outThrown")
    static let mapFilterValuesSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("filterValues", arity: 1, fallback: "kk_map_filterValues"), "mapRaw fnPtr closureRaw outThrown")
    static let mapMapValuesSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("mapValues", arity: 1, fallback: "kk_map_mapValues"), "mapRaw fnPtr closureRaw outThrown")
    static let mapMapKeysSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("mapKeys", arity: 1, fallback: "kk_map_mapKeys"), "mapRaw fnPtr closureRaw outThrown")
    static let mapMapKeysToSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("mapKeysTo", arity: 2, fallback: "kk_map_mapKeysTo"), "mapRaw destRaw fnPtr closureRaw outThrown")
    static let mapMapValuesToSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("mapValuesTo", arity: 2, fallback: "kk_map_mapValuesTo"), "mapRaw destRaw fnPtr closureRaw outThrown")
    static let mapCountSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("count", arity: 1, fallback: "kk_map_count"), "mapRaw fnPtr closureRaw outThrown")
    static let mapAnySpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("any", arity: 1, fallback: "kk_map_any"), "mapRaw fnPtr closureRaw outThrown")
    static let mapAllSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("all", arity: 1, fallback: "kk_map_all"), "mapRaw fnPtr closureRaw outThrown")
    static let mapNoneSpec: RuntimeABIFunctionSpec = collectionMapABI.th(stdlibMapHOFName("none", arity: 1, fallback: "kk_map_none"), "mapRaw fnPtr closureRaw outThrown")
    static let mapPlusSpec: RuntimeABIFunctionSpec = collectionMapABI.nt("kk_map_plus", "mapRaw pairRaw")
    static let mapMinusSpec: RuntimeABIFunctionSpec = collectionMapABI.nt("kk_map_minus", "mapRaw key")
    static let bridgeMapIteratorNextSpec: RuntimeABIFunctionSpec = collectionMapABI.th("__kk_map_iterator_next", "iterRaw outThrown")
    static let bridgeMutableMapIteratorNextSpec: RuntimeABIFunctionSpec = collectionMapABI.th("__kk_mutable_map_iterator_next", "iterRaw outThrown")

    private static func stdlibMapHOFName(_ memberName: String, arity: Int, fallback: String) -> String {
        StdlibSurfaceSpec.collectionHOFRuntimeLinkName(
            ownerKind: .map,
            memberName: memberName,
            arity: arity,
            fallback: fallback
        )
    }

    static let collectionMapFunctions: [RuntimeABIFunctionSpec] = [
        collectionMapABI.nt("__kk_map_of", "keysArrayRaw valuesArrayRaw count"),
        collectionMapABI.nt("__kk_hash_map_of", "keysArrayRaw valuesArrayRaw count"),
        collectionMapABI.nt("__kk_linked_hash_map_of", "keysArrayRaw valuesArrayRaw count"),
        collectionMapABI.nt("__kk_map_set_access_order", "mapRaw accessOrder"),
        collectionMapABI.nt("__kk_map_of_pairs", "pairsArrayRaw count"),
        collectionMapABI.nt("__kk_hash_map_of_pairs", "pairsArrayRaw count"),
        collectionMapABI.nt("__kk_linked_hash_map_of_pairs", "pairsArrayRaw count"),
        collectionMapABI.th("__kk_emptyMap"),
        collectionMapABI.nt("__kk_identity_hash_map_init", "mapRaw"),
        collectionMapABI.nt("__kk_hash_map_storage", "mapRaw"),
        collectionMapABI.nt("__kk_map_size", "mapRaw"),
        collectionMapABI.nt("__kk_map_get", "mapRaw key"),
        collectionMapABI.nt("__kk_map_contains_key", "mapRaw key", raw: true),
        collectionMapABI.nt("__kk_map_contains_value", "mapRaw value", raw: true),
        collectionMapABI.nt("__kk_map_is_empty", "mapRaw", raw: true),
        mapForEachSpec,
        mapMapSpec,
        mapFilterSpec,
        collectionMapABI.nt("__kk_map_withDefault", "mapRaw fnPtr closureRaw"),
        collectionMapABI.th("__kk_map_implicit_default", "mapRaw key outThrown"),
        collectionMapABI.nt("__kk_map_has_default", "mapRaw"),
        mapFilterKeysSpec,
        mapFilterValuesSpec,
        mapMapValuesSpec,
        mapMapKeysSpec,
        mapMapKeysToSpec,
        mapMapValuesToSpec,
        collectionMapABI.nt("__kk_map_entries", "mapRaw"),
        collectionMapABI.nt("__kk_map_keys", "mapRaw"),
        collectionMapABI.nt("__kk_map_values", "mapRaw"),
        mapCountSpec,
        mapAnySpec,
        mapAllSpec,
        mapNoneSpec,
        mapPlusSpec,
        mapMinusSpec,
        collectionMapABI.nt("__kk_map_iterator", "mapRaw"),
        collectionMapABI.nt("__kk_map_iterator_hasNext", "iterRaw"),
        bridgeMapIteratorNextSpec,
        collectionMapABI.nt("__kk_mutable_map_iterator", "mapRaw"),
        collectionMapABI.nt("__kk_mutable_map_iterator_hasNext", "iterRaw"),
        bridgeMutableMapIteratorNextSpec,
        collectionMapABI.th("__kk_mutable_map_iterator_remove", "iterRaw outThrown"),
    ]
}

private let collectionSetABI = RuntimeABISectionBuilder("Collection")
private let collectionSetEnumABI = RuntimeABISectionBuilder("Enum")

public extension RuntimeABISpec {
    static let collectionSetFunctions: [RuntimeABIFunctionSpec] = [
        collectionSetEnumABI.nt("__kk_enum_set_class", "classRaw"),
        collectionSetEnumABI.nt("__kk_enum_set_values", "classRaw"),
        collectionSetABI.nt("__kk_set_of", "arrayRaw count"),
        collectionSetABI.nt("__kk_hash_set_of", "arrayRaw count"),
        collectionSetABI.th("__kk_hash_set_new_checked", "capacity loadFactorBits outThrown"),
        collectionSetABI.nt("__kk_linked_hash_set_of", "arrayRaw count"),
        collectionSetABI.th("__kk_emptySet"),
        collectionSetABI.nt("__kk_linked_hash_set_init", "setRaw"),
        collectionSetABI.nt("__kk_set_size", "setRaw"),
        collectionSetABI.nt("__kk_set_contains", "setRaw element", raw: true),
        collectionSetABI.nt("__kk_set_is_empty", "setRaw", raw: true),
        collectionSetABI.nt("__kk_set_to_string", "setRaw", ret: .opaquePointer),
        collectionSetABI.th("__kk_collection_toList", "collRaw"),
        collectionSetABI.nt("__kk_collection_toMutableList", "collRaw"),
        collectionSetABI.nt("__kk_array_list_of", "arrayRaw count"),
        collectionSetABI.th("__kk_array_list_new_checked", "initialCapacity outThrown"),
        collectionSetABI.nt("__kk_array_list_init", "listRaw"),
        collectionSetABI.nt("__kk_collection_toArrayList", "collRaw"),
        collectionSetABI.th("__kk_collection_toTypedArray", "collRaw"),
        collectionSetABI.nt("__kk_iterable_toMutableSet", "iterableRaw"),
        collectionSetABI.nt("__kk_iterable_toHashSet", "iterableRaw"),
        collectionSetABI.nt("__kk_collection_toCollection", "collRaw destRaw"),
        collectionSetABI.nt("__kk_collection_size", "collRaw"),
        collectionSetABI.nt("__kk_collection_isEmpty", "collRaw"),
        collectionSetABI.nt("__kk_collection_containsAll", "collRaw elementsRaw"),
    ]
}

private let collectionSortedABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let collectionSortedFunctions: [RuntimeABIFunctionSpec] = [
        collectionSortedABI.th("__kk_tree_set_new", "comparatorRaw"),
        collectionSortedABI.th("__kk_tree_set_new_collection", "collectionRaw"),
        collectionSortedABI.th("__kk_tree_set_new_sorted_set", "setRaw"),
        collectionSortedABI.th("__kk_tree_set_init", "setRaw comparatorRaw"),
        collectionSortedABI.th("__kk_sorted_set_comparator", "setRaw"),
        collectionSortedABI.th("__kk_sorted_set_first", "setRaw outThrown"),
        collectionSortedABI.th("__kk_sorted_set_last", "setRaw outThrown"),
        collectionSortedABI.th("__kk_sorted_set_head_set", "setRaw toElement outThrown"),
        collectionSortedABI.th("__kk_sorted_set_tail_set", "setRaw fromElement outThrown"),
        collectionSortedABI.th("__kk_sorted_set_sub_set", "setRaw fromElement toElement outThrown"),
        collectionSortedABI.th("__kk_sorted_set_lower", "setRaw element"),
        collectionSortedABI.th("__kk_sorted_set_floor", "setRaw element"),
        collectionSortedABI.th("__kk_sorted_set_ceiling", "setRaw element"),
        collectionSortedABI.th("__kk_sorted_set_higher", "setRaw element"),
        collectionSortedABI.th("__kk_sorted_set_poll_first", "setRaw"),
        collectionSortedABI.th("__kk_sorted_set_poll_last", "setRaw"),
        collectionSortedABI.th("__kk_sorted_set_descending", "setRaw"),
        collectionSortedABI.th("__kk_sorted_set_descending_iterator", "setRaw"),
        collectionSortedABI.th("__kk_tree_map_new", "comparatorRaw"),
        collectionSortedABI.th("__kk_tree_map_new_map", "mapRaw"),
        collectionSortedABI.th("__kk_tree_map_new_sorted_map", "mapRaw"),
        collectionSortedABI.th("__kk_tree_map_init", "mapRaw comparatorRaw"),
        collectionSortedABI.th("__kk_sorted_map_comparator", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_first_key", "mapRaw outThrown"),
        collectionSortedABI.th("__kk_sorted_map_last_key", "mapRaw outThrown"),
        collectionSortedABI.th("__kk_sorted_map_head_map", "mapRaw toKey outThrown"),
        collectionSortedABI.th("__kk_sorted_map_tail_map", "mapRaw fromKey outThrown"),
        collectionSortedABI.th("__kk_sorted_map_sub_map", "mapRaw fromKey toKey outThrown"),
        collectionSortedABI.th("__kk_sorted_map_lower_key", "mapRaw key"),
        collectionSortedABI.th("__kk_sorted_map_floor_key", "mapRaw key"),
        collectionSortedABI.th("__kk_sorted_map_ceiling_key", "mapRaw key"),
        collectionSortedABI.th("__kk_sorted_map_higher_key", "mapRaw key"),
        collectionSortedABI.th("__kk_sorted_map_first_entry", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_last_entry", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_poll_first_entry", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_poll_last_entry", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_descending", "mapRaw"),
        collectionSortedABI.th("__kk_sorted_map_descending_key_set", "mapRaw"),
    ]
}

private let collectionTuplesABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let collectionTupleFunctions: [RuntimeABIFunctionSpec] = [
        collectionTuplesABI.nt("__kk_pair_new", "first second"),
        collectionTuplesABI.nt("__kk_pair_first", "pairRaw"),
        collectionTuplesABI.nt("__kk_pair_second", "pairRaw"),
        collectionTuplesABI.nt("__kk_triple_new", "first second third"),
        collectionTuplesABI.nt("__kk_triple_first", "tripleRaw"),
        collectionTuplesABI.nt("__kk_triple_second", "tripleRaw"),
        collectionTuplesABI.nt("__kk_triple_third", "tripleRaw"),
    ]
}

private let mutableCollectionABI = RuntimeABISectionBuilder("Collection")

public extension RuntimeABISpec {
    static let bridgeMutableListAddSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_list_add", "listRaw elem outThrown")
    static let bridgeMutableCollectionAddThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_add_throwing", "collectionRaw elem outThrown")
    static let bridgeMutableCollectionRemoveThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_remove_throwing", "collectionRaw elem outThrown")
    static let bridgeMutableCollectionClearThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_clear_throwing", "collectionRaw outThrown")
    static let bridgeMutableCollectionRemoveAllThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_removeAll_throwing", "collectionRaw elementsRaw outThrown")
    static let bridgeMutableCollectionRetainAllThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_retainAll_throwing", "collectionRaw elementsRaw outThrown")
    static let bridgeMutableCollectionAddAllThrowingSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_collection_addAll_throwing", "collectionRaw elementsRaw outThrown")
    static let bridgeMutableCollectionAddSpec: RuntimeABIFunctionSpec = mutableCollectionABI.nt("__kk_mutable_collection_add", "collectionRaw elem")
    static let bridgeMutableListRemoveSpec: RuntimeABIFunctionSpec = mutableCollectionABI.nt("__kk_mutable_list_remove", "listRaw elem")
    static let bridgeMutableListRemoveDispatchSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_list_remove_dispatch", "listRaw elem outThrown")
    static let bridgeMutableCollectionAddAllSpec: RuntimeABIFunctionSpec = mutableCollectionABI.nt("__kk_mutable_collection_addAll", "collectionRaw elementsRaw")
    static let bridgeMutableListRemoveAtSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_list_removeAt", "listRaw index outThrown")
    static let bridgeMutableListAddAtSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_list_add_at", "listRaw index element outThrown")
    static let bridgeMutableListSetSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_list_set", "listRaw index element outThrown")
    static let bridgeMutableSetAddSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_set_add", "setRaw elem outThrown", raw: true)
    static let bridgeMutableSetRemoveSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_set_remove", "setRaw elem outThrown", raw: true)
    static let bridgeMutableSetClearSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_set_clear", "setRaw outThrown")
    static let bridgeMutableMapPutSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_map_put", "mapRaw key value outThrown")
    static let bridgeMutableMapRemoveSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_map_remove", "mapRaw key outThrown")
    static let bridgeMutableMapClearSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_map_clear", "mapRaw outThrown")
    static let bridgeMutableMapPutAllSpec: RuntimeABIFunctionSpec = mutableCollectionABI.th("__kk_mutable_map_putAll", "mapRaw entriesRaw outThrown")
}

private let sequenceABI = RuntimeABISectionBuilder("Sequence")

public extension RuntimeABISpec {
    static let sequenceContainsSpec: RuntimeABIFunctionSpec = sequenceABI.nt("kk_sequence_contains", "seqRaw element")
    static let sequenceElementAtOrNullSpec: RuntimeABIFunctionSpec = sequenceABI.nt("kk_sequence_elementAtOrNull", "seqRaw index")
    static let sequenceReduceIndexedSpec: RuntimeABIFunctionSpec = sequenceABI.th("kk_sequence_reduceIndexed", "seqRaw fnPtr closureRaw outThrown")
    static let sequenceReduceIndexedOrNullSpec: RuntimeABIFunctionSpec = sequenceABI.th("kk_sequence_reduceIndexedOrNull", "seqRaw fnPtr closureRaw outThrown")

    private static func stdlibSequenceHOFName(_ memberName: String, arity: Int, fallback: String) -> String {
        StdlibSurfaceSpec.collectionHOFRuntimeLinkName(
            ownerKind: .sequence,
            memberName: memberName,
            arity: arity,
            fallback: fallback
        )
    }

    static let sequenceFunctions: [RuntimeABIFunctionSpec] = [
        sequenceABI.nt(stdlibSequenceHOFName("map", arity: 1, fallback: "kk_sequence_map"), "seqRaw fnPtr closureRaw"),
        sequenceABI.nt(stdlibSequenceHOFName("filter", arity: 1, fallback: "kk_sequence_filter"), "seqRaw fnPtr closureRaw"),
        sequenceABI.th("kk_sequence_take", "seqRaw count outThrown"),
        sequenceABI.th("kk_sequence_drop", "seqRaw count outThrown"),
        sequenceABI.nt("kk_sequence_takeWhile", "seqRaw fnPtr closureRaw"),
        sequenceABI.nt("kk_sequence_dropWhile", "seqRaw fnPtr closureRaw"),
        sequenceABI.th("kk_sequence_to_list", "seqRaw outThrown"),
        sequenceABI.nt("kk_sequence_constrainOnce", "seqRaw"),
        sequenceABI.nt("__kk_sequence_builder_yield", "builderRaw value"),
        sequenceABI.th("__kk_sequence_builder_yieldAll_checked", "builderRaw collectionRaw outThrown"),
        sequenceABI.th("__kk_sequence_builder_yieldAll", "builderRaw collectionRaw"),
        sequenceABI.nt("__kk_sequence_builder_build", "fnPtr closureRaw"),
        sequenceABI.nt("__kk_sequence_builder_build_coro", "entryPointRaw functionID closureRaw"),
        sequenceABI.nt("__kk_iterator_builder_build", "fnPtr closureRaw"),
        sequenceABI.nt("__kk_iterator_builder_build_coro", "entryPointRaw functionID closureRaw"),
        sequenceABI.th("__kk_iterator_builder_yield", "builderRaw value"),
        sequenceABI.th("__kk_iterator_builder_hasNext", "iterRaw"),
        sequenceABI.th("__kk_iterator_builder_next", "iterRaw"),
        sequenceABI.nt("__kk_sequence_of", "arrayRaw"),
        sequenceABI.nt("kk_sequence_of_single", "element"),
        sequenceABI.nt("__kk_sequence_generate", "seed fnPtr closureRaw"),
        sequenceABI.nt("__kk_sequence_generate_noarg", "fnPtr closureRaw"),
        sequenceABI.nt(stdlibSequenceHOFName("flatMap", arity: 1, fallback: "kk_sequence_flatMap"), "seqRaw fnPtr closureRaw"),
        sequenceABI.nt(stdlibSequenceHOFName("flatMapIndexed", arity: 1, fallback: "kk_sequence_flatMapIndexed"), "seqRaw fnPtr closureRaw"),
        sequenceABI.nt("kk_sequence_sorted", "seqRaw"),
        sequenceABI.th("kk_sequence_sortedBy", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_sortedByDescending", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_sortedDescending", "seqRaw"),
        sequenceABI.nt("kk_sequence_shuffled", "seqRaw"),
        sequenceABI.nt("kk_sequence_shuffled_random", "seqRaw randomRaw"),
        sequenceABI.th(stdlibSequenceHOFName("mapNotNull", arity: 1, fallback: "kk_sequence_mapNotNull"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th(stdlibSequenceHOFName("mapIndexedNotNull", arity: 1, fallback: "kk_sequence_mapIndexedNotNull"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th(stdlibSequenceHOFName("firstNotNullOf", arity: 1, fallback: "kk_sequence_firstNotNullOf"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th(stdlibSequenceHOFName("firstNotNullOfOrNull", arity: 1, fallback: "kk_sequence_firstNotNullOfOrNull"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_filterNotNull", "seqRaw"),
        sequenceABI.nt("kk_sequence_requireNoNulls", "seqRaw"),
        sequenceABI.th(stdlibSequenceHOFName("mapIndexed", arity: 1, fallback: "kk_sequence_mapIndexed"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th(stdlibSequenceHOFName("filterIndexed", arity: 1, fallback: "kk_sequence_filterIndexed"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th(stdlibSequenceHOFName("onEachIndexed", arity: 1, fallback: "kk_sequence_onEachIndexed"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_withIndex", "seqRaw"),
        sequenceABI.nt("__kk_empty_sequence"),
        sequenceABI.th(stdlibSequenceHOFName("onEach", arity: 1, fallback: "kk_sequence_onEach"), "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_ifEmpty", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_first", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_firstOrNull", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_last", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_lastOrNull", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_single", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_singleOrNull", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_count", "seqRaw outThrown"),
        sequenceContainsSpec,
        sequenceABI.nt("kk_sequence_indexOf", "seqRaw element"),
        sequenceABI.th("kk_sequence_indexOfFirst", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_lastIndexOf", "seqRaw element"),
        sequenceABI.th("kk_sequence_indexOfLast", "seqRaw fnPtr closureRaw outThrown"),
        sequenceElementAtOrNullSpec,
        sequenceABI.th("kk_sequence_elementAt", "seqRaw index outThrown"),
        sequenceABI.th("kk_sequence_elementAtOrElse", "seqRaw index fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_sum", "seqRaw"),
        sequenceABI.th("kk_sequence_average", "seqRaw"),
        sequenceABI.th("kk_sequence_toMutableList", "seqRaw"),
        sequenceABI.nt("kk_sequence_toMutableSet", "seqRaw"),
        sequenceABI.nt("kk_sequence_toHashSet", "seqRaw"),
        sequenceABI.nt("kk_sequence_toCollection", "seqRaw destRaw"),
        sequenceABI.th("kk_sequence_unzip", "seqRaw"),
        sequenceABI.nt("kk_sequence_toSet", "seqRaw"),
        sequenceABI.nt("kk_sequence_toSortedSet", "seqRaw"),
        sequenceABI.th("kk_sequence_toMap", "seqRaw outThrown"),
        sequenceABI.th("kk_sequence_max", "seqRaw outThrown"),
        sequenceABI.nt("kk_sequence_maxOrNull", "seqRaw"),
        sequenceABI.nt("kk_sequence_minOrNull", "seqRaw"),
        sequenceABI.th("kk_sequence_min", "seqRaw outThrown"),
        sequenceABI.nt("kk_sequence_flatten", "seqRaw"),
        sequenceReduceIndexedSpec,
        sequenceReduceIndexedOrNullSpec,
        sequenceABI.th("kk_sequence_reduce", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_reduceOrNull", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_reduceRight", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_reduceRightIndexed", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_reduceRightIndexedOrNull", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_reduceRightOrNull", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_plus", "seqRaw otherRaw"),
        sequenceABI.nt("kk_sequence_plus_element", "seqRaw element"),
        sequenceABI.nt("kk_sequence_minus", "seqRaw element"),
        sequenceABI.th("kk_sequence_any", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_all", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.th("kk_sequence_none", "seqRaw fnPtr closureRaw outThrown"),
        sequenceABI.nt("kk_sequence_box_iterator", "seqRaw outThrown"),
        sequenceABI.nt("kk_sequence_iterator_hasNext", "iterRaw outThrown"),
        sequenceABI.nt("kk_sequence_iterator_next", "iterRaw outThrown"),
    ]
}

// swiftlint:disable file_length

private let stringABI = RuntimeABISectionBuilder("String")
private let byteArrayABI = RuntimeABISectionBuilder("ByteArray")
private let collectionsABI = RuntimeABISectionBuilder("Collections")
private let enumABI = RuntimeABISectionBuilder("Enum")
private let exceptionABI = RuntimeABISectionBuilder("Exception")

public extension RuntimeABISpec {
    static let stringFromUtf8Spec: RuntimeABIFunctionSpec = stringABI.th("kk_string_from_utf8", "ptr:constUInt8Pointer len:int32", ret: .opaquePointer)

    static let bridgeStringConcatFlatSpec: RuntimeABIFunctionSpec = stringABI.nt(
        "__kk_string_concat_flat",
        "lhsData:nullableConstUInt8Pointer lhsLength lhsByteCount lhsHash rhsData:nullableConstUInt8Pointer "
            + "rhsLength rhsByteCount rhsHash outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer "
            + "outHash:nullableIntptrPointer",
        ret: .nullableUInt8Pointer
    )

    static let stringReplaceFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "kk_string_replace_flat",
        "data:nullableConstUInt8Pointer length byteCount hash oldData:nullableConstUInt8Pointer oldLength "
            + "oldByteCount oldHash newData:nullableConstUInt8Pointer newLength newByteCount newHash "
            + "outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
        ret: .nullableUInt8Pointer
    )

    static let stringReplaceFirstFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "kk_string_replaceFirst_flat",
        "data:nullableConstUInt8Pointer length byteCount hash oldData:nullableConstUInt8Pointer oldLength "
            + "oldByteCount oldHash newData:nullableConstUInt8Pointer newLength newByteCount newHash "
            + "outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
        ret: .nullableUInt8Pointer
    )

    static let charSequenceLengthSpec: RuntimeABIFunctionSpec = stringABI.nt("kk_char_sequence_length", "raw")

    static let bridgeStringFormatFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "__kk_string_format_flat",
        "data:nullableConstUInt8Pointer length byteCount hash argsArrayRaw outLength:nullableIntptrPointer "
            + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer outThrown",
        ret: .nullableUInt8Pointer
    )

    static let bridgeStringFormatLocaleFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "__kk_string_format_locale_flat",
        "localeRaw data:nullableConstUInt8Pointer length byteCount hash argsArrayRaw "
            + "outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer "
            + "outThrown",
        ret: .nullableUInt8Pointer
    )

    static let stringIfBlankFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "kk_string_ifBlank_flat",
        "data:nullableConstUInt8Pointer length byteCount hash fnPtr closureRaw outLength:nullableIntptrPointer "
            + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer outThrown",
        ret: .nullableUInt8Pointer
    )

    static let stringIfEmptyFlatSpec: RuntimeABIFunctionSpec = stringABI.th(
        "kk_string_ifEmpty_flat",
        "data:nullableConstUInt8Pointer length byteCount hash fnPtr closureRaw outLength:nullableIntptrPointer "
            + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer outThrown",
        ret: .nullableUInt8Pointer
    )

    static let bridgeStringJoinToStringSpec: RuntimeABIFunctionSpec = stringABI.nt("__kk_string_joinToString", "listRaw separatorRaw prefixRaw postfixRaw")

    static let stringFunctions: [RuntimeABIFunctionSpec] = [
        stringABI.nt("__kk_string_literal_from_utf8", "pointer:constUInt8Pointer count"),
        stringFromUtf8Spec,
        stringABI.th("kk_string_from_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.th("kk_string_to_flat", "raw outLength:nullableIntptrPointer outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer", ret: .nullableUInt8Pointer),
        bridgeStringConcatFlatSpec,
        stringABI.th(
            "kk_string_lowercase_flat",
            "data:nullableConstUInt8Pointer length byteCount hash outLength:nullableIntptrPointer "
                + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
            ret: .nullableUInt8Pointer
        ),
        stringABI.th(
            "kk_string_uppercase_flat",
            "data:nullableConstUInt8Pointer length byteCount hash outLength:nullableIntptrPointer "
                + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
            ret: .nullableUInt8Pointer
        ),
        stringReplaceFlatSpec,
        stringReplaceFirstFlatSpec,
        stringABI.th("kk_string_compareTo_flat", "lhsData:nullableConstUInt8Pointer lhsLength lhsByteCount lhsHash rhsData:nullableConstUInt8Pointer rhsLength rhsByteCount rhsHash"),
        stringABI.nt("__kk_string_equals_flat", "data:nullableConstUInt8Pointer length byteCount hash otherData:nullableConstUInt8Pointer otherLength otherByteCount otherHash"),
        stringABI.th("__kk_string_first_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.th("__kk_string_last_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.th("__kk_string_single_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_string_firstOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.nt("__kk_string_lastOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.nt("__kk_string_singleOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.nt("kk_compare_any", "lhs rhs"),
        charSequenceLengthSpec,
        stringABI.th("kk_char_sequence_get", "sequenceRaw indexRaw outThrown"),
        stringABI.th("kk_char_sequence_subSequence", "sequenceRaw startIndex endIndex outThrown"),

        stringABI.th("kk_charsequence_ifBlank", "sequenceRaw fnPtr closureRaw outThrown"),
        stringABI.th("kk_charsequence_ifEmpty", "sequenceRaw fnPtr closureRaw outThrown"),
        stringABI.nt("kk_string_lowercase", "strRaw"),
        stringABI.nt("kk_string_uppercase", "strRaw"),
        stringABI.nt("__kk_locale_new_flat", "identifierData:nullableConstUInt8Pointer identifierLength identifierByteCount identifierHash"),
        stringABI.th(
            "__kk_locale_new_language_country_flat",
            "languageData:nullableConstUInt8Pointer languageLength languageByteCount languageHash "
                + "countryData:nullableConstUInt8Pointer countryLength countryByteCount countryHash",
        ),
        stringABI.th(
            "__kk_lowercase_locale_flat",
            "data:nullableConstUInt8Pointer length byteCount hash localeRaw outLength:nullableIntptrPointer "
                + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
            ret: .nullableUInt8Pointer
        ),
        stringABI.th(
            "__kk_uppercase_locale_flat",
            "data:nullableConstUInt8Pointer length byteCount hash localeRaw outLength:nullableIntptrPointer "
                + "outByteCount:nullableIntptrPointer outHash:nullableIntptrPointer",
            ret: .nullableUInt8Pointer
        ),
        stringABI.nt(
            "__kk_string_compareTo_locale_flat",
            "lhsData:nullableConstUInt8Pointer lhsLength lhsByteCount lhsHash rhsData:nullableConstUInt8Pointer "
                + "rhsLength rhsByteCount rhsHash localeRaw",
        ),
        bridgeStringFormatFlatSpec,
        bridgeStringFormatLocaleFlatSpec,
        stringABI.th("__kk_any_to_string_throwing", "value tag outThrown", ret: .opaquePointer),
        stringABI.nt("kk_any_to_string", "value tag", ret: .opaquePointer),
        stringABI.nt("kk_any_hashCode", "value tag"),
        stringABI.nt("kk_any_equals", "lhs lhsTag rhs rhsTag"),
        stringABI.nt("kk_any_member_to_string", "raw", ret: .opaquePointer),
        stringABI.nt("kk_any_member_hashCode", "raw"),
        stringABI.nt("kk_any_member_equals", "lhs rhs"),
        collectionsABI.nt("kk_structural_eq", "lhs rhs"),
        stringABI.nt("__kk_string_split", "strRaw delimRaw"),
        stringABI.nt("__kk_string_split_limit", "strRaw delimRaw ignoreCaseRaw limitRaw"),
        stringABI.th("__kk_string_toInt", "strRaw outThrown"),
        stringABI.th("__kk_string_toInt_radix", "strRaw radix outThrown"),
        stringABI.nt("__kk_string_toIntOrNull", "strRaw"),
        stringABI.th("__kk_string_toIntOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toUByteOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toUShortOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toUIntOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toULongOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toDouble", "strRaw outThrown"),
        stringABI.th("__kk_string_toDoubleOrNull", "strRaw"),
        stringABI.th("__kk_string_toLong", "strRaw outThrown"),
        stringABI.th("__kk_string_toLongOrNull", "strRaw"),
        stringABI.th("__kk_string_toLong_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toLongOrNull_radix", "strRaw radix outThrown"),
        stringABI.th("__kk_string_toFloat", "strRaw outThrown"),
        stringABI.th("__kk_string_toFloatOrNull", "strRaw"),
        stringABI.th("__kk_string_toInt_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_string_toInt_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.nt("__kk_string_toIntOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.th("__kk_string_toIntOrNull_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.th("__kk_string_toUByteOrNull_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.th("__kk_string_toUShortOrNull_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.th("__kk_string_toUIntOrNull_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.th("__kk_string_toULongOrNull_radix_flat", "data:nullableConstUInt8Pointer length byteCount hash radix outThrown"),
        stringABI.th("__kk_string_toDouble_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_string_toDoubleOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.th("__kk_string_toLong_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_string_toLongOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.th("__kk_string_toFloat_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_string_toFloatOrNull_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.th("__kk_string_get_flat", "data:nullableConstUInt8Pointer length byteCount hash indexRaw outThrown"),
        exceptionABI.th("kk_enum_valueOf_throw", "nameRaw outThrown"),
        enumABI.nt("kk_enum_make_values_array", "valuesRaw count classID"),
        enumABI.nt("kk_enum_register_values", "typeToken valuesRaw count"),
        enumABI.nt("kk_enum_values_for_token", "typeToken"),
        enumABI.nt("kk_enum_make_entries_list", "valuesRaw count"),
        enumABI.nt("kk_enum_make_entries_list_cached", "valuesRaw count classID"),
        enumABI.nt("__kk_enum_entries_from_array", "valuesRaw"),
        enumABI.nt("kk_enum_box_ordinal", "ordinal namePtr classID"),
        enumABI.nt("__kk_enum_name", "valueRaw"),
        stringABI.nt("__kk_string_toByteArray_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.nt("__kk_string_toByteArray_charset_flat", "data:nullableConstUInt8Pointer length byteCount hash charsetTag"),
        stringABI.nt("__kk_charset_utf_8"),
        stringABI.nt("__kk_charset_iso_8859_1"),
        stringABI.nt("__kk_charset_us_ascii"),
        stringABI.nt("__kk_charset_utf_16"),
        stringABI.nt("__kk_charset_utf_16be"),
        stringABI.nt("__kk_charset_utf_16le"),
        stringABI.nt("__kk_charset_utf_32"),
        stringABI.nt("__kk_charset_utf_32be"),
        stringABI.nt("__kk_charset_utf_32le"),
        stringABI.nt("__kk_charset_name", "charsetTag"),
        stringABI.nt("__kk_string_encodeToByteArray_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringABI.nt("__kk_string_encodeToByteArray_range_flat", "data:nullableConstUInt8Pointer length byteCount hash startIndex endIndex"),
        stringABI.nt("__kk_string_encodeToByteArray_charset_flat", "data:nullableConstUInt8Pointer length byteCount hash charsetID"),
        byteArrayABI.nt("__kk_bytearray_decodeToString", "arrRaw"),
        byteArrayABI.nt("__kk_bytearray_decodeToString_charset", "arrRaw charsetId"),
        byteArrayABI.th("__kk_bytearray_decodeToString_range", "arrRaw startIndex endIndex outThrown"),
        byteArrayABI.th("__kk_bytearray_decodeToString_range_throw", "arrRaw startIndex endIndex throwOnInvalidSequence outThrown"),
        stringABI.th("kk_char_isIdentifierIgnorable", "value"),
        stringABI.th("__kk_char_uppercase_string", "code"),
        stringABI.th("__kk_char_lowercase_string", "code"),
        stringABI.th("__kk_char_uppercase_code", "code"),
        stringABI.th("__kk_char_lowercase_code", "code"),
        stringABI.th("__kk_char_titlecase_code", "code"),
        stringABI.nt("__kk_char_uppercase_locale", "code localeRaw"),
        stringABI.nt("__kk_char_lowercase_locale", "code localeRaw"),
        stringABI.th("__kk_char_digit_value", "code"),
        stringABI.th("__kk_char_numeric_value", "code"),
        stringABI.th("kk_char_isJavaIdentifierPart", "value"),
        stringABI.th("kk_char_isJavaIdentifierStart", "value"),
        stringABI.nt("kk_chararray_concatToString", "arrRaw"),

        stringIfBlankFlatSpec,
        stringIfEmptyFlatSpec,
        stringABI.nt("__kk_string_toBigDecimal_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        stringABI.nt("__kk_bignum_toString", "numRaw"),
        stringABI.nt("__kk_bignum_compareTo", "lhsRaw rhsRaw"),
        stringABI.th("__kk_bignum_add", "lhsRaw rhsRaw outThrown"),
        stringABI.th("__kk_bignum_subtract", "lhsRaw rhsRaw outThrown"),
        stringABI.th("__kk_bignum_multiply", "lhsRaw rhsRaw outThrown"),
        stringABI.th("__kk_bignum_divide", "lhsRaw rhsRaw outThrown"),
        stringABI.th("__kk_bignum_divideAtScale", "lhsRaw rhsRaw scale roundingMode outThrown"),
        stringABI.th("__kk_bignum_divideMathContext", "lhsRaw rhsRaw precision roundingMode outThrown"),
        stringABI.th("__kk_bignum_setScale", "valueRaw scale roundingMode outThrown"),
        stringABI.nt("__kk_bignum_scale", "valueRaw"),
        stringABI.nt("__kk_bignum_toDouble", "numRaw"),
        stringABI.nt("__kk_bignum_toFloat", "numRaw"),
        stringABI.nt("__kk_bignum_toLong", "numRaw"),
        stringABI.nt("__kk_bignum_toInt", "numRaw"),
        stringABI.nt("__kk_bignum_toShort", "numRaw"),
        stringABI.nt("__kk_bignum_toByte", "numRaw"),
        stringABI.nt("__kk_string_splitToSequence", "strRaw delimRaw"),
        bridgeStringJoinToStringSpec,

        stringABI.th("__kk_string_codePointCount", "strRaw"),
        stringABI.th("__kk_string_codePointCount_from", "strRaw startIndex outThrown"),
        stringABI.th("__kk_string_codePointCount_range", "strRaw startIndex endIndex outThrown"),
        stringABI.nt("__kk_string_compareTo_member", "strRaw otherRaw"),
        stringABI.nt("__kk_string_intern", "strRaw"),
        stringABI.nt("__kk_string_plus", "receiverRaw otherRaw"),
    ]
}

private let stringBuilderABI = RuntimeABISectionBuilder("StringBuilder")

public extension RuntimeABISpec {
    static let stringBuilderFunctions: [RuntimeABIFunctionSpec] = [
        stringBuilderABI.nt("__kk_string_builder_capacity", "sbRaw"),
        stringBuilderABI.nt("__kk_string_builder_ensure_capacity", "sbRaw minimumCapacity"),
        stringBuilderABI.nt("__kk_string_builder_trim_to_size", "sbRaw"),
        stringBuilderABI.nt("__kk_string_builder_new"),
        stringBuilderABI.nt("__kk_string_builder_new_from_string_flat", "data:nullableConstUInt8Pointer length byteCount hash"),
        stringBuilderABI.nt("__kk_string_builder_new_from_char_sequence", "valueRaw"),
        stringBuilderABI.th("__kk_string_builder_new_capacity_checked", "capacity outThrown"),
        stringBuilderABI.nt("__kk_string_builder_append_obj", "sbRaw valueRaw"),
        stringBuilderABI.nt("__kk_string_builder_append_char", "sbRaw charRaw"),
        stringBuilderABI.th("__kk_string_builder_append_char_array", "sbRaw arrayRaw startIndex endIndex outThrown"),
        stringBuilderABI.th("__kk_string_builder_insert_obj", "sbRaw index valueRaw outThrown"),
        stringBuilderABI.th("__kk_string_builder_insert_char_sequence", "sbRaw index valueRaw outThrown"),
        stringBuilderABI.th("__kk_string_builder_insert_char_array", "sbRaw index arrayRaw startIndex endIndex outThrown"),
        stringBuilderABI.nt("__kk_string_builder_index_of", "sbRaw stringRaw startIndex"),
        stringBuilderABI.nt("__kk_string_builder_last_index_of", "sbRaw stringRaw startIndex"),
        stringBuilderABI.th("__kk_string_builder_set_length", "sbRaw newLength outThrown"),
        stringBuilderABI.th("__kk_string_builder_substring", "sbRaw startIndex endIndex outThrown"),
        stringBuilderABI.th("__kk_string_builder_to_char_array", "sbRaw destinationRaw destinationOffset startIndex endIndex outThrown"),
        stringBuilderABI.nt("__kk_string_builder_length_utf16", "sbRaw"),
        stringBuilderABI.nt("__kk_string_builder_append_obj_flat", "sbRaw data:nullableConstUInt8Pointer length byteCount hash"),
        stringBuilderABI.nt("__kk_string_builder_toString", "sbRaw"),
        stringBuilderABI.th("__kk_string_builder_get", "sbRaw index outThrown"),
        stringBuilderABI.nt("__kk_string_builder_length_prop", "sbRaw"),
        stringBuilderABI.nt("__kk_string_builder_clear", "sbRaw"),
    ]
}

private let stringParsingABI = RuntimeABISectionBuilder("String")

/// `__kk_string_toInt`/`toInt_radix`/`toIntOrNull`/`toIntOrNull_radix`/`toUByteOrNull`/
/// `toUShortOrNull`/`toUIntOrNull`/`toULongOrNull` (and their `_radix` variants)/`toDouble`/
/// `toDoubleOrNull`/`toLong`/`toLongOrNull`/`toFloat`/`toFloatOrNull`/`__kk_bignum_toString`
/// are already registered in `RuntimeABISpec+String.swift` (`stringFunctions`); they are
/// intentionally omitted here to avoid duplicate `allFunctions` entries.
public extension RuntimeABISpec {
    static let stringParsingFunctions: [RuntimeABIFunctionSpec] = [
        stringParsingABI.nt("__kk_string_toShortOrNull", "strRaw"),
        stringParsingABI.nt("__kk_string_toByteOrNull", "strRaw"),
        stringParsingABI.th("__kk_string_toBigDecimal", "strRaw outThrown"),
        stringParsingABI.th("__kk_string_toBigDecimalOrNull", "strRaw"),
        stringParsingABI.th("__kk_double_toBigDecimal", "value outThrown"),
        stringParsingABI.th("__kk_int_toBigDecimal", "valueRaw outThrown"),
        stringParsingABI.th("__kk_long_toBigDecimal", "valueRaw outThrown"),
    ]
}

private let base64ABI = RuntimeABISectionBuilder("Base64")

public extension RuntimeABISpec {
    static let base64Functions: [RuntimeABIFunctionSpec] = [
        base64ABI.th("__kk_output_stream_encodingWith", "streamRaw alphabetRaw addPaddingRaw"),
    ]
}

private let regexABI = RuntimeABISectionBuilder("Regex")

public extension RuntimeABISpec {
    static let regexFunctions: [RuntimeABIFunctionSpec] = [
        regexABI.th("__kk_regex_create_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        regexABI.nt("__kk_string_matches_regex_flat", "data:nullableConstUInt8Pointer length byteCount hash regex"),
        regexABI.nt("__kk_string_contains_regex_flat", "data:nullableConstUInt8Pointer length byteCount hash regex"),
        regexABI.nt("__kk_regex_find_flat", "regexRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.nt("__kk_regex_findAll_flat", "regexRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.th("__kk_string_replace_regex", "str regex replacement outThrown"),
        regexABI.nt("__kk_string_split_regex_flat", "data:nullableConstUInt8Pointer length byteCount hash regexRaw"),
        regexABI.th("__kk_string_toRegex_with_option_flat", "data:nullableConstUInt8Pointer length byteCount hash optionRaw outThrown"),
        regexABI.th("__kk_string_toRegex_with_options_flat", "data:nullableConstUInt8Pointer length byteCount hash optionsRaw outThrown"),
        regexABI.th("__kk_string_toRegex_flat", "data:nullableConstUInt8Pointer length byteCount hash outThrown"),
        regexABI.nt("__kk_regex_pattern", "regex"),
        regexABI.nt("__kk_regex_option_mask", "regex"),
        regexABI.th("__kk_regex_replace_lambda", "regexRaw strRaw fnPtr closureRaw outThrown"),
        regexABI.nt("__kk_regex_matchEntire_flat", "regexRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.th("__kk_regex_create_with_option_flat", "data:nullableConstUInt8Pointer length byteCount hash optionRaw outThrown"),
        regexABI.th("__kk_regex_create_with_options_flat", "data:nullableConstUInt8Pointer length byteCount hash optionsSetRaw outThrown"),
        regexABI.nt("__kk_regex_containsMatchIn_flat", "regexRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.nt("__kk_regex_matches_flat", "regexRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.nt("__kk_match_result_group_count", "matchRaw"),
        regexABI.nt("__kk_match_result_group_value", "matchRaw index"),
        regexABI.nt("__kk_match_result_group_start", "matchRaw index"),
        regexABI.nt("__kk_match_result_group_end", "matchRaw index"),
        regexABI.nt("__kk_match_result_group_index_of_name", "matchRaw nameRaw"),
        regexABI.nt("__kk_match_result_group_index_of_name_flat", "matchRaw data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.nt("__kk_match_result_has_named_group", "matchRaw nameRaw"),
        // First param is the Companion object receiver (ignored at runtime).
        regexABI.nt("__kk_regex_from_literal_flat", "companionRef data:nullableConstUInt8Pointer length byteCount hash"),
        regexABI.th("__kk_string_replaceFirst_regex", "str regex replacement outThrown"),
    ]
}
