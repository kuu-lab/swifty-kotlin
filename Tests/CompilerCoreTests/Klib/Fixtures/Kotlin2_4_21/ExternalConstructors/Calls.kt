package klibexternal.calls

import klibexternal.declarations.Ambiguous
import klibexternal.declarations.Unique

fun makeInt(value: Int) = Unique(value)

fun makeString(value: String) = Unique(value)

fun makeAmbiguous(value: String?) = Ambiguous(value)
