package kotlin.collections

// Iterable aggregate HOFs that return List<R> so an Iterable-typed receiver
// (e.g. `val xs: Iterable<Int> = setOf(...)`) does not accidentally dispatch to
// Sequence<T>.scan/scanIndexed/runningFold/runningFoldIndexed, which return
// Sequence<R> and therefore print as an object handle.
//
// Sequence receivers continue to use the Sequence variants in
// SequenceAggregateHOF.kt, which return Sequence<R>.
