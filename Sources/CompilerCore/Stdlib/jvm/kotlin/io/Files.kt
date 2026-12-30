package kotlin.io

import java.io.File
import java.io.IOException
import kotlin.jvm.internal.__jvmFileName

private fun fileRootLength(path: String): Int {
    var first = path.indexOf('/', 0)
    if (first == 0) {
        if (path.length > 1 && path[1] == '/') {
            first = path.indexOf('/', 2)
            if (first >= 0) {
                first = path.indexOf('/', first + 1)
                if (first >= 0) {
                    return first + 1
                }
                return path.length
            }
        }
        return 1
    }
    if (first > 0 && path[first - 1] == ':') {
        first++
        return first
    }
    if (first == -1 && path.endsWith(':')) {
        return path.length
    }
    return 0
}

private fun File.isRootedPath(): Boolean = fileRootLength(getPath()) > 0

public val File.extension: String
    get() = __jvmFileName(this).substringAfterLast('.', "")

public fun File.resolve(relative: File): File {
    if (relative.isRootedPath()) {
        return relative
    }
    val baseName = getPath()
    val relativeName = relative.getPath()
    return if (baseName.isEmpty() || baseName.endsWith('/')) {
        File(baseName + relativeName)
    } else {
        File(baseName + "/" + relativeName)
    }
}

public fun File.resolve(relative: String): File = resolve(File(relative))

// Keep the JVM facade and ordinary default-argument contract for the
// deprecated Kotlin API. The platform owns the file creation itself.
@Deprecated(
    message = "Avoid creating temporary files in the default temp location with this function due to too wide permissions on the newly created file. Use kotlin.io.path.createTempFile instead or resort to java.io.File.createTempFile.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempFile(prefix, suffix)"),
    level = DeprecationLevel.ERROR
)
public fun createTempFile(prefix: String = "tmp", suffix: String? = null, directory: File? = null): File =
    File.createTempFile(prefix, suffix, directory)!!

@Deprecated(
    message = "Avoid creating temporary directories in the default temp location with this function due to too wide permissions on the newly created directory. Use kotlin.io.path.createTempDirectory instead.",
    replaceWith = ReplaceWith("kotlin.io.path.createTempDirectory(prefix)"),
    level = DeprecationLevel.ERROR
)
public fun createTempDir(prefix: String = "tmp", suffix: String? = null, directory: File? = null): File {
    val dir = File.createTempFile(prefix, suffix, directory)!!
    dir.delete()
    if (dir.mkdir()) return dir
    throw IOException("Unable to create temporary directory $dir.")
}
