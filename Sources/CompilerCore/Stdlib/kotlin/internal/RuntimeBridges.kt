package kotlin.internal

@KsSymbolName("__kk_values_equal")
internal external fun __valuesEqual(lhs: Any?, rhs: Any?): Boolean

@KsSymbolName("__kk_objects_equals")
private external fun objectsEquals(a: Any, b: Any?): Boolean

// Object array comparisons and java.util.Objects use reference identity
// before invoking an element's potentially throwing equals implementation.
internal fun __objectValuesEqual(lhs: Any?, rhs: Any?): Boolean {
    if (lhs === rhs) return true
    if (lhs == null) return false
    return objectsEquals(lhs, rhs)
}

@KsSymbolName("__kk_array_contentDeepEquals")
internal external fun __arrayContentDeepEquals(array: Any?, other: Any?): Boolean

@KsSymbolName("__kk_array_contentDeepToString")
internal external fun __arrayContentDeepToString(array: Any?): String

@KsSymbolName("__kk_array_contentDeepHashCode")
internal external fun __arrayContentDeepHashCode(array: Any?): Int

internal external fun __kk_list_index_of(list: List<Any?>, element: Any?): Int

internal external fun __kk_list_lastIndexOf(list: List<Any?>, element: Any?): Int
