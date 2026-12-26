package java.io

import kotlin.internal.KsSymbolName

public class File {
    @KsSymbolName("__kk_file_new")
    public constructor(path: String)

    @KsSymbolName("__kk_file_new_parent_child")
    public constructor(parent: String, child: String)

    @KsSymbolName("__kk_file_path")
    public external val path: String

    public companion object
}
