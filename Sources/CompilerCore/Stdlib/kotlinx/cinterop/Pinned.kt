@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

/** A value held in place by the native runtime. Instances are supplied by pin(). */
public class Pinned<T : Any> private constructor()
