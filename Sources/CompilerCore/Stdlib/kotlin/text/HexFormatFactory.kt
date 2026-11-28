@file:kotlin.jvm.JvmName("HexFormatKt")

package kotlin.text

public fun HexFormat(builderAction: HexFormat.Builder.() -> Unit): HexFormat =
    HexFormat.Builder().apply(builderAction).build()
