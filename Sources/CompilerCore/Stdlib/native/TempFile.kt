package kotlin.io

import java.io.File
import kotlin.internal.KsSymbolName

// Keep the existing arities and runtime throw channels. Native uses these
// declarations; the other target-specific compatibility paths remain separate.

@Deprecated(
    message = "Avoid creating temporary files in the default temp location with this function due to too wide permissions on the newly created file. Use kotlin.io.path.createTempFile instead or resort to java.io.File.createTempFile.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempFile(prefix, suffix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempFile_default")
public external fun createTempFile(): File

@Deprecated(
    message = "Avoid creating temporary files in the default temp location with this function due to too wide permissions on the newly created file. Use kotlin.io.path.createTempFile instead or resort to java.io.File.createTempFile.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempFile(prefix, suffix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempFile_prefix")
public external fun createTempFile(prefix: String): File

@Deprecated(
    message = "Avoid creating temporary files in the default temp location with this function due to too wide permissions on the newly created file. Use kotlin.io.path.createTempFile instead or resort to java.io.File.createTempFile.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempFile(prefix, suffix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempFile_prefix_suffix")
public external fun createTempFile(prefix: String, suffix: String?): File

@Deprecated(
    message = "Avoid creating temporary files in the default temp location with this function due to too wide permissions on the newly created file. Use kotlin.io.path.createTempFile instead or resort to java.io.File.createTempFile.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempFile(prefix, suffix)"),
    level = DeprecationLevel.ERROR
)
public fun createTempFile(prefix: String = "tmp", suffix: String? = null, directory: File? = null): File {
    @KsSymbolName("__kk_io_createTempFile")
    external fun createTempFileRuntime(prefix: String, suffix: String?, directory: File?): File
    return createTempFileRuntime(prefix, suffix, directory)
}
