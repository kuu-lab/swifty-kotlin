@file:kotlin.jvm.JvmName("HexFormatKt")

package kotlin.text

@PublishedApi
internal fun newHexFormatBuilder(): HexFormat.Builder = HexFormat.Builder()

@PublishedApi
internal fun buildHexFormat(builder: HexFormat.Builder): HexFormat = builder.build()

public inline fun HexFormat(builderAction: HexFormat.Builder.() -> Unit): HexFormat =
    buildHexFormat(newHexFormatBuilder().apply(builderAction))
