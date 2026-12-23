package kotlin.text
import java.util.stream.IntStream
operator fun String.get(index: Int): Char = null!!
fun String.subSequence(startIndex: Int, endIndex: Int): CharSequence = null!!
fun String.codePointAt(index: Int): Int = null!!
fun CharSequence.chars(): IntStream = null!!
fun CharSequence.codePoints(): IntStream = null!!
operator fun CharSequence.get(index: Int): Char = null!!
fun CharSequence.subSequence(startIndex: Int, endIndex: Int): CharSequence = null!!
fun String.substring(startIndex: Int, endIndex: Int = null!!): String = null!!
fun String.substring(range: kotlin.ranges.IntRange): String = null!!
fun CharSequence.substring(range: kotlin.ranges.IntRange): String = null!!
fun CharSequence.subSequence(range: kotlin.ranges.IntRange): CharSequence = null!!
fun String.trimIndent(): String = null!!
fun String.replaceIndent(newIndent: String = null!!): String = null!!
fun String.prependIndent(indent: String = null!!): String = null!!
fun String.trimMargin(marginPrefix: String = null!!): String = null!!
fun String.replaceIndentByMargin(newIndent: String = null!!, marginPrefix: String = null!!): String = null!!
fun CharSequence.lines(): List<String> = null!!
fun String.split(vararg delimiters: String, ignoreCase: Boolean = null!!, limit: Int = null!!): List<String> = null!!
fun String.split(vararg delimiters: Char, ignoreCase: Boolean = null!!, limit: Int = null!!): List<String> = null!!
fun String.equals(other: Any?): Boolean = null!!
fun String?.equals(other: String?, ignoreCase: Boolean = null!!): Boolean = null!!
fun String.toCharArray(startIndex: Int = null!!, endIndex: Int = null!!): CharArray = null!!
fun CharArray.concatToString(startIndex: Int = null!!, endIndex: Int = null!!): String = null!!
operator fun String?.plus(other: Any?): String = null!!
val String.length: Int get() = 0
val String.lastIndex: Int get() = 0
val CharSequence.length: Int get() = 0
val CharSequence.lastIndex: Int get() = 0
