package kotlin.io

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_resource_exists")
public external fun resourceExists(name: String): Boolean

@KsSymbolName("__kk_readResourceAsText")
public external fun readResourceAsText(name: String): String
