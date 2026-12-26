package java.lang

import java.io.InputStream
import kotlin.internal.KsSymbolName

public class ClassLoader private constructor() {
    @KsSymbolName("__kk_classloader_getResource")
    public external fun getResource(name: String): String?

    @KsSymbolName("__kk_classloader_getResourceAsStream")
    public external fun getResourceAsStream(name: String): InputStream?
}

@KsSymbolName("__kk_classloader_getSystemClassLoader")
public external fun getSystemClassLoader(): ClassLoader
