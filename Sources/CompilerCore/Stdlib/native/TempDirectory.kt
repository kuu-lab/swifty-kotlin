package kotlin.io

import java.io.File
import kotlin.internal.KsSymbolName

// Keep the existing arities and runtime throw channels. Native uses these
// declarations; the other target-specific compatibility paths remain separate.

@Deprecated(
    message = "Avoid creating temporary directories in the default temp location with this function due to too wide permissions on the newly created directory. Use kotlin.io.path.createTempDirectory instead.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempDirectory(prefix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempDir_default")
public external fun createTempDir(): File

@Deprecated(
    message = "Avoid creating temporary directories in the default temp location with this function due to too wide permissions on the newly created directory. Use kotlin.io.path.createTempDirectory instead.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempDirectory(prefix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempDir_prefix")
public external fun createTempDir(prefix: String): File

@Deprecated(
    message = "Avoid creating temporary directories in the default temp location with this function due to too wide permissions on the newly created directory. Use kotlin.io.path.createTempDirectory instead.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempDirectory(prefix)"),
    level = DeprecationLevel.ERROR
)
@KsSymbolName("__kk_io_createTempDir_prefix_suffix")
public external fun createTempDir(prefix: String, suffix: String?): File

@Deprecated(
    message = "Avoid creating temporary directories in the default temp location with this function due to too wide permissions on the newly created directory. Use kotlin.io.path.createTempDirectory instead.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempDirectory(prefix)"),
    level = DeprecationLevel.ERROR
)
public fun createTempDir(prefix: String = "tmp", suffix: String? = null, directory: File? = null): File {
    @KsSymbolName("__kk_io_createTempDir")
    external fun createTempDirRuntime(prefix: String, suffix: String?, directory: File?): File
    return createTempDirRuntime(prefix, suffix, directory)
}
