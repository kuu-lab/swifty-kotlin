package kotlin.io

import java.io.File
import kotlin.internal.KsSymbolName

// Keep the existing arities and runtime throw channels. The compiler retains
// the synthetic compatibility declarations only when the owning source is absent.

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
@KsSymbolName("__kk_io_createTempDir")
public external fun createTempDir(prefix: String, suffix: String?, directory: File?): File
