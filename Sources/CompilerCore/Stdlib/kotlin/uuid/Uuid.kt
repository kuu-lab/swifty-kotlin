/*
 * Portions of this file (the generateV7()/generateV7NonMonotonicAt() UUID
 * version 7 generation algorithm) are derived from kotlin-stdlib
 * <commonMain/kotlin/uuid/Uuid.kt> (UuidV7Generator), Copyright 2010-2024
 * JetBrains s.r.o. and Kotlin Programming Language contributors, licensed
 * under the Apache License, Version 2.0.
 */
package kotlin.uuid

import java.nio.ByteBuffer
import kotlin.concurrent.atomics.AtomicLong
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.concurrent.atomics.load
import kotlin.internal.KsSymbolName
import kotlin.time.Clock
import kotlin.time.Instant
import kotlin.time.toEpochMilliseconds

private const val UUID_HEX_DIGITS: String = "0123456789abcdef"

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
public class Uuid private constructor(
    msb: Long,
    lsb: Long,
) : Comparable<Uuid> {
    @PublishedApi internal val mostSignificantBits: Long = msb
    @PublishedApi internal val leastSignificantBits: Long = lsb
    public companion object {
        public const val SIZE_BITS: Int = 128
        public const val SIZE_BYTES: Int = 16

        // Initialize the companion value directly; the public zero factory reuses it.
        public val NIL: Uuid = __kk_uuid_fromLongs(0L, 0L)

        // kotlin-stdlib raises LEXICAL_ORDER's deprecation to ERROR at
        // api-version 2.4 via @DeprecatedSinceKotlin; this compiler pins
        // api-version 2.2, so the level is pinned explicitly instead of being
        // reached through the version gate.
        @ExperimentalUuidApi
        @Deprecated(
            "Use naturalOrder<Uuid>() instead",
            ReplaceWith("naturalOrder<Uuid>()", imports = ["kotlin.comparisons.naturalOrder"]),
            DeprecationLevel.ERROR
        )
        @DeprecatedSinceKotlin(warningSince = "2.1", errorSince = "2.4")
        public val LEXICAL_ORDER: Comparator<Uuid> = __kk_uuid_lexicalOrder()

        public fun random(): Uuid = __kk_uuid_random()

        public fun parse(uuidString: String): Uuid = when (uuidString.length) {
            36 -> parseHexDash(uuidString)
            32 -> parseHex(uuidString)
            else -> throw invalidUuidLength(
                uuidString,
                "either a 36-char string in the standard hex-and-dash UUID format or a 32-char hexadecimal string"
            )
        }

        public fun parseOrNull(uuidString: String): Uuid? = when (uuidString.length) {
            36 -> parseHexDashOrNull(uuidString)
            32 -> parseHexOrNull(uuidString)
            else -> null
        }

        public fun parseHex(hexString: String): Uuid {
            if (hexString.length != 32) {
                throw invalidUuidLength(hexString, "a 32-char hexadecimal string")
            }
            return parseHexOrNull(hexString) ?: throw invalidUuidCharacter(hexString, false)
        }

        public fun parseHexOrNull(hexString: String): Uuid? {
            if (hexString.length != 32) return null
            var msb = 0L
            var lsb = 0L
            var i = 0
            while (i < 16) {
                val digit = hexDigit(hexString[i])
                if (digit < 0) return null
                msb = (msb shl 4) or digit.toLong()
                i += 1
            }
            while (i < 32) {
                val digit = hexDigit(hexString[i])
                if (digit < 0) return null
                lsb = (lsb shl 4) or digit.toLong()
                i += 1
            }
            return Uuid(msb, lsb)
        }

        public fun parseHexDash(hexDashString: String): Uuid {
            if (hexDashString.length != 36) {
                throw invalidUuidLength(hexDashString, "a 36-char string in the standard hex-and-dash UUID format")
            }
            return parseHexDashOrNull(hexDashString) ?: throw invalidUuidCharacter(hexDashString, true)
        }

        private fun invalidUuidLength(input: String, expected: String): IllegalArgumentException {
            val preview = if (input.length <= 64) input else input.substring(0, 64) + "..."
            return IllegalArgumentException("Expected $expected, but was \"$preview\" of length ${input.length}")
        }

        // The nullable parsers already validated the input. Only on failure,
        // locate the first invalid UTF-16 code unit in the original spelling.
        private fun invalidUuidCharacter(input: String, dashed: Boolean): IllegalArgumentException {
            var i = 0
            while (i < input.length) {
                val ch = input[i]
                if (dashed && (i == 8 || i == 13 || i == 18 || i == 23)) {
                    if (ch != '-') {
                        return IllegalArgumentException("Expected '-' (hyphen) at index $i, but was '$ch'")
                    }
                } else if (hexDigit(ch) < 0) {
                    return IllegalArgumentException("Expected a hexadecimal digit at index $i, but was '$ch'")
                }
                i += 1
            }
            // Unreachable when parseHexOrNull/parseHexDashOrNull returned null
            // for a string of the corresponding valid length.
            return IllegalArgumentException("Invalid UUID string: $input")
        }

        public fun parseHexDashOrNull(hexDashString: String): Uuid? {
            val hex = hexFromHexDashString(hexDashString) ?: return null
            return parseHexOrNull(hex)
        }

        public fun fromLongs(mostSignificantBits: Long, leastSignificantBits: Long): Uuid =
            if (mostSignificantBits == 0L && leastSignificantBits == 0L) NIL
            else __kk_uuid_fromLongs(mostSignificantBits, leastSignificantBits)

        public fun fromULongs(mostSignificantBits: ULong, leastSignificantBits: ULong): Uuid =
            fromLongs(mostSignificantBits.toLong(), leastSignificantBits.toLong())

        public fun fromByteArray(byteArray: ByteArray): Uuid {
            if (byteArray.size != SIZE_BYTES) {
                throw invalidUuidByteArraySize(byteArray)
            }
            var msb = 0L
            var lsb = 0L
            var i = 0
            while (i < 8) {
                msb = (msb shl 8) or (byteArray[i].toLong() and 0xffL)
                i += 1
            }
            while (i < 16) {
                lsb = (lsb shl 8) or (byteArray[i].toLong() and 0xffL)
                i += 1
            }
            return Uuid(msb, lsb)
        }

        @ExperimentalUnsignedTypes
        public fun fromUByteArray(ubyteArray: UByteArray): Uuid {
            if (ubyteArray.size != SIZE_BYTES) {
                throw invalidUuidByteArraySize(ubyteArray.asByteArray())
            }
            return fromByteArray(ubyteArray.asByteArray())
        }

        private fun invalidUuidByteArraySize(bytes: ByteArray): IllegalArgumentException {
            // Match ByteArray.joinToString(limit = 32) without traversing the
            // entire array; the bundled primitive overload has no limit.
            val preview = StringBuilder()
            preview.append('[')
            var i = 0
            while (i < bytes.size && i < 32) {
                if (i > 0) preview.append(", ")
                preview.append(bytes[i].toString())
                i += 1
            }
            if (bytes.size > 32) preview.append(", ...")
            preview.append(']')
            return IllegalArgumentException("Expected exactly $SIZE_BYTES bytes, but was $preview of size ${bytes.size}")
        }

        @SinceKotlin("2.3")
        @ExperimentalUuidApi
        public fun generateV4(): Uuid = random()

        // Ported from kotlin-stdlib's UuidV7Generator (see file header for
        // attribution). Bit layout per RFC 9562 section-4.2:
        //   msb = unix_ts_ms(48) | ver(4)=0111 | rand_a/counter(12)
        //   lsb = var(2)=10 | rand_b(62)
        // The monotonic state lives in UuidV7Generator, which mirrors
        // upstream's AtomicLong CAS loop so concurrent callers keep
        // monotonicity and uniqueness within the process.
        // Randomness is drawn from random()'s existing secure entropy bridge
        // (__kk_uuid_random) rather than a new bridge; only the fixed
        // version/variant bit positions of that v4 source are avoided when
        // slicing bits out, so the reused entropy stays uniformly random.
        @SinceKotlin("2.3")
        @ExperimentalUuidApi
        public fun generateV7(): Uuid = generateV7(Clock.System)

        // Clock-injectable entry point matching upstream's
        // `internal fun generateV7(clock: Clock)`; same-module tests use it to
        // exercise the same-millisecond, clock-regression, and counter
        // rollover paths deterministically.
        internal fun generateV7(clock: Clock): Uuid = UuidV7Generator.generate(clock)

        // See generateV7() above for bit-layout and entropy-reuse notes.
        // Unlike generateV7(), this is a pure function of [timestamp] with no
        // shared state, so repeated calls with the same timestamp are not
        // guaranteed to sort in call order (hence "NonMonotonic").
        @SinceKotlin("2.3")
        @ExperimentalUuidApi
        public fun generateV7NonMonotonicAt(timestamp: Instant): Uuid {
            val entropy = random()
            val randA = (entropy.mostSignificantBits ushr 52).toInt() and 0xFFF
            val unixTsMs = timestamp.toEpochMilliseconds()
            val tsVerAndRandA = (unixTsMs shl 16) or (0x7000L or randA.toLong())

            val randB = entropy.leastSignificantBits and ((1L shl 62) - 1L)
            val variantAndRandB = (0x2L shl 62) or randB
            return fromLongs(tsVerAndRandA, variantAndRandB)
        }

        private fun hexFromHexDashString(hexDashString: String): String? {
            if (hexDashString.length != 36) return null
            val sb = StringBuilder()
            var i = 0
            while (i < 36) {
                val ch = hexDashString[i]
                if (i == 8 || i == 13 || i == 18 || i == 23) {
                    if (ch != '-') return null
                } else {
                    sb.append(ch)
                }
                i += 1
            }
            return sb.toString()
        }

        private fun hexDigit(ch: Char): Int {
            if (ch >= '0' && ch <= '9') return ch.code - '0'.code
            if (ch >= 'a' && ch <= 'f') return ch.code - 'a'.code + 10
            if (ch >= 'A' && ch <= 'F') return ch.code - 'A'.code + 10
            return -1
        }

    }

    public override fun toString(): String {
        val sb = StringBuilder()
        val msb = mostSignificantBits
        val lsb = leastSignificantBits
        appendHex(sb, msb ushr 32, 8)
        sb.append('-')
        appendHex(sb, msb ushr 16, 4)
        sb.append('-')
        appendHex(sb, msb, 4)
        sb.append('-')
        appendHex(sb, lsb ushr 48, 4)
        sb.append('-')
        appendHex(sb, lsb, 12)
        return sb.toString()
    }

    public fun toHexString(): String {
        val sb = StringBuilder()
        appendHex(sb, mostSignificantBits, 16)
        appendHex(sb, leastSignificantBits, 16)
        return sb.toString()
    }

    public fun toHexDashString(): String = toString()

    public inline fun <T> toLongs(action: (Long, Long) -> T): T =
        action(mostSignificantBits, leastSignificantBits)

    public inline fun <T> toULongs(action: (ULong, ULong) -> T): T =
        action(mostSignificantBits.toULong(), leastSignificantBits.toULong())

    public fun toByteArray(): ByteArray {
        val bytes = ByteArray(SIZE_BYTES) { 0 }
        val msb = mostSignificantBits
        val lsb = leastSignificantBits
        var i = 0
        while (i < 8) {
            bytes[i] = ((msb ushr (56 - i * 8)) and 0xffL).toByte()
            i += 1
        }
        while (i < 16) {
            bytes[i] = ((lsb ushr (56 - (i - 8) * 8)) and 0xffL).toByte()
            i += 1
        }
        return bytes
    }

    @ExperimentalUnsignedTypes
    public fun toUByteArray(): UByteArray = toByteArray().asUByteArray()

    public override fun compareTo(other: Uuid): Int {
        val msbSelf = mostSignificantBits.toULong()
        val msbOther = other.mostSignificantBits.toULong()
        if (msbSelf != msbOther) return if (msbSelf < msbOther) -1 else 1
        val lsbSelf = leastSignificantBits.toULong()
        val lsbOther = other.leastSignificantBits.toULong()
        if (lsbSelf != lsbOther) return if (lsbSelf < lsbOther) -1 else 1
        return 0
    }

    public override fun equals(other: Any?): Boolean {
        if (other !is Uuid) return false
        // Explicit re-cast: `is`-checks do not smart-cast in bundled source yet.
        val that = other as Uuid
        return mostSignificantBits == that.mostSignificantBits &&
            leastSignificantBits == that.leastSignificantBits
    }

    public override fun hashCode(): Int {
        val hilo = mostSignificantBits xor leastSignificantBits
        return ((hilo ushr 32) xor hilo).toInt()
    }

    private fun appendHex(sb: StringBuilder, value: Long, digits: Int) {
        var shift = (digits - 1) * 4
        while (shift >= 0) {
            val digit = ((value ushr shift) and 0x0fL).toInt()
            sb.append(UUID_HEX_DIGITS[digit])
            shift -= 4
        }
    }
}

// Ported from kotlin-stdlib's UuidV7Generator (see file header for
// attribution). Last-used (timestamp << 16 | version | counter) value is
// packed identically to a v7 uuid's own msb and kept in an AtomicLong so
// concurrent generateV7() calls update it through a CAS loop, preserving
// process-wide monotonicity and uniqueness.
//
// Layout:                                          TIMESTAMP_BIAS_BITS
//                                                   /
// 64                                               16   12            0
//  |----------unix timestamp in milliseconds--------|rdzn|--counter---|
//  |tttttttttttttttttttttttttttttttttttttttttttttttt|0111|cccccccccccc|
//
// Where rdzn (or a red zone) works both as a valid UUID version for UUIDv7
// (0b0111) and works as an overflow guard.
@OptIn(ExperimentalAtomicApi::class)
private object UuidV7Generator {
    private const val TIMESTAMP_BIAS_BITS = 16
    // covers ver and rand_a fields, set ver to 7
    private const val VERSION_MASK = 0x7000
    // if counter's highest bit is set to one, we have an overflow
    private const val OVERFLOW_MASK = 0x8000L

    private val timestampAndCounter = AtomicLong(0L)

    fun generate(clock: Clock): Uuid {
        // One draw from the shared entropy bridge supplies both the counter
        // seed (rand_a, with the top counter bit kept clear) and rand_b.
        val entropy = Uuid.random()
        // Note that the MSB is always unset (thus the mask is 0x7FF).
        val newCounter = ((entropy.mostSignificantBits ushr 53).toInt() and 0x7FF) or VERSION_MASK

        var newTimeStampAndCounter: Long
        while (true) {
            val previousTimeStampAndCounter = timestampAndCounter.load()
            val currentTimeMillis = clock.now().toEpochMilliseconds()

            val previousTimeMillis = previousTimeStampAndCounter ushr TIMESTAMP_BIAS_BITS

            newTimeStampAndCounter = if (previousTimeMillis < currentTimeMillis) {
                // clocks are ticking: concatenate a new timestamp with a
                // counter value
                (currentTimeMillis shl TIMESTAMP_BIAS_BITS) or newCounter.toLong()
            } else {
                // clocks are not ticking: increment the counter; on overflow
                // increment the timestamp by 1ms and reseed the counter
                val incremented = previousTimeStampAndCounter + 1L
                if ((incremented and OVERFLOW_MASK) != 0L) {
                    ((previousTimeMillis + 1L) shl TIMESTAMP_BIAS_BITS) or newCounter.toLong()
                } else {
                    incremented
                }
            }
            // try to save updated timestamp and counter values, retry on
            // failure
            if (timestampAndCounter.compareAndSet(previousTimeStampAndCounter, newTimeStampAndCounter)) {
                break
            }
        }

        val randB = entropy.leastSignificantBits and ((1L shl 62) - 1L)
        val variantAndRandB = (0x2L shl 62) or randB
        return Uuid.fromLongs(newTimeStampAndCounter, variantAndRandB)
    }
}

@KsSymbolName("__kk_uuid_random")
private external fun __kk_uuid_random(): Uuid

@KsSymbolName("__kk_uuid_fromLongs")
private external fun __kk_uuid_fromLongs(mostSignificantBits: Long, leastSignificantBits: Long): Uuid

@KsSymbolName("__kk_uuid_lexicalOrder")
private external fun __kk_uuid_lexicalOrder(): Comparator<Uuid>

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
public fun java.util.UUID.toKotlinUuid(): Uuid =
    Uuid.fromLongs(getMostSignificantBits(), getLeastSignificantBits())

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
@Suppress("NOTHING_TO_INLINE")
public inline fun Uuid.toJavaUuid(): java.util.UUID = toLongs { mostSignificantBits, leastSignificantBits ->
    java.util.UUID(mostSignificantBits, leastSignificantBits)
}

private fun readUuidFromByteBuffer(buffer: ByteBuffer, offset: Int): Uuid {
    if (offset < 0 || offset + 15 >= buffer.limit()) {
        throw IndexOutOfBoundsException(
            "offset $offset is out of bounds for buffer of limit ${buffer.limit()}"
        )
    }
    var msb = 0L
    var i = 0
    while (i < 8) {
        msb = (msb shl 8) or (buffer.get(offset + i).toLong() and 0xFFL)
        i += 1
    }
    var lsb = 0L
    i = 8
    while (i < 16) {
        lsb = (lsb shl 8) or (buffer.get(offset + i).toLong() and 0xFFL)
        i += 1
    }
    return Uuid.fromLongs(msb, lsb)
}

private fun writeUuidToByteBuffer(buffer: ByteBuffer, offset: Int, uuid: Uuid) {
    val bytes = uuid.toByteArray()
    var i = 0
    while (i < Uuid.SIZE_BYTES) {
        buffer.put(offset + i, bytes[i])
        i += 1
    }
}

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
public fun ByteBuffer.getUuid(): Uuid {
    val p = position()
    if (p + 15 >= limit()) {
        throw IndexOutOfBoundsException(
            "position $p is out of bounds for buffer of limit ${limit()}"
        )
    }
    val uuid = readUuidFromByteBuffer(this, p)
    position(p + 16)
    return uuid
}

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
public fun ByteBuffer.getUuid(index: Int): Uuid = readUuidFromByteBuffer(this, index)

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
@IgnorableReturnValue
public fun ByteBuffer.putUuid(uuid: Uuid): ByteBuffer {
    val p = position()
    if (p + 15 >= limit()) {
        throw IndexOutOfBoundsException(
            "position $p is out of bounds for buffer of limit ${limit()}"
        )
    }
    writeUuidToByteBuffer(this, p, uuid)
    position(p + 16)
    return this
}

@SinceKotlin("2.4")
@WasExperimental(ExperimentalUuidApi::class)
@IgnorableReturnValue
public fun ByteBuffer.putUuid(index: Int, uuid: Uuid): ByteBuffer {
    writeUuidToByteBuffer(this, index, uuid)
    return this
}
