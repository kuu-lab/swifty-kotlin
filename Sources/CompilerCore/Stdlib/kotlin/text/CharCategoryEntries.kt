package kotlin.text

import kotlin.enums.enumEntries

public val CharCategory.entries: kotlin.enums.EnumEntries<CharCategory>
    get() = enumEntries<CharCategory>()
