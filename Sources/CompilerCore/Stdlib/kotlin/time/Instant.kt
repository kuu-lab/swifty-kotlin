package kotlin.time

import kotlin.internal.KsSymbolName

// Migration source: Sources/Runtime/RuntimeInstant.swift
//   kk_instant_is_distant_past, kk_instant_is_distant_future,
//   kk_instant_plus_duration, kk_instant_minus_duration
//
// Only the compare/until bare compiler fixtures retain synthetic bridges in
// HeaderHelpers+SyntheticInstantStubs.swift. All bundled operations below own
// their runtime bindings through private source extensions.

// KSP-1472: the runtime stores Instant values in an opaque native box. The
// source declaration supplies the public nominal type and Companion while the
// existing bridge extensions below expose its value operations.
public class Instant private constructor() {
    public override fun equals(other: Any?): Boolean =
        this == other

    public override fun hashCode(): Int =
        this.epochSeconds.hashCode() + 51 * this.nanosecondsOfSecond

    public override fun toString(): String = instantFormatIso(this)

    public companion object {}
}

@KsSymbolName("kk_instant_epoch_seconds")
private external fun Instant.__kk_instant_epoch_seconds(): Long

@KsSymbolName("kk_instant_nano_of_second")
private external fun Instant.__kk_instant_nano_of_second(): Int

public val Instant.epochSeconds: Long
    get() = this.__kk_instant_epoch_seconds()

public val Instant.nanosecondsOfSecond: Int
    get() = this.__kk_instant_nano_of_second()

@KsSymbolName("kk_instant_is_distant_past")
private external fun Instant.__kk_instant_is_distant_past(): Boolean

@KsSymbolName("kk_instant_is_distant_future")
private external fun Instant.__kk_instant_is_distant_future(): Boolean

@KsSymbolName("kk_instant_plus_duration")
private external fun Instant.__kk_instant_plus_duration(duration: Duration): Instant

@KsSymbolName("kk_instant_minus_duration")
private external fun Instant.__kk_instant_minus_duration(duration: Duration): Instant

public val Instant.isDistantPast: Boolean
    get() = this.__kk_instant_is_distant_past()

public val Instant.isDistantFuture: Boolean
    get() = this.__kk_instant_is_distant_future()

public operator fun Instant.plus(duration: Duration): Instant =
    this.__kk_instant_plus_duration(duration)

public operator fun Instant.minus(duration: Duration): Instant =
    this.__kk_instant_minus_duration(duration)

@KsSymbolName("kk_instant_compare")
private external fun Instant.__kk_instant_compare(other: Instant): Int

public operator fun Instant.compareTo(other: Instant): Int =
    this.__kk_instant_compare(other)

@KsSymbolName("kk_instant_until")
private external fun Instant.__kk_instant_until(other: Instant): Long

// Real kotlin.time.Instant has no until(); the duration between two instants
// is obtained via this minus operator overload (t2 - t1), matching the real
// stdlib's `operator fun minus(other: Instant): Duration`. __kk_instant_until
// returns Duration's tagged Long payload, not an ordinary nanosecond count.
// Reconstruct the Duration without rescaling or interpreting the low-bit tag.
public operator fun Instant.minus(other: Instant): Duration =
    Duration(other.__kk_instant_until(this))

public fun Instant.elapsed(): Duration =
    Duration(this.__kk_instant_until(Instant.now()))

public fun Instant.toEpochMilliseconds(): Long = instantEpochMilliseconds(this)

@KsSymbolName("kk_instant_now")
private external fun __kk_instant_now(): Instant

@KsSymbolName("kk_instant_from_epoch_millis")
private external fun __kk_instant_from_epoch_millis(epochMilliseconds: Long): Instant

public fun Instant.Companion.now(): Instant = __kk_instant_now()

public fun Instant.Companion.fromEpochMilliseconds(epochMilliseconds: Long): Instant =
    __kk_instant_from_epoch_millis(epochMilliseconds)
