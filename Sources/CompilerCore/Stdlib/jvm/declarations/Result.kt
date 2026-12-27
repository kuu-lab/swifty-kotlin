@file:Suppress("UNCHECKED_CAST")

package kotlin
class Result<out T> {
    val isSuccess: Boolean get() = true
    val isFailure: Boolean get() = false
    fun getOrThrow(): T = null!!
    fun exceptionOrNull(): Throwable? = null

    inline fun getOrNull(): T? = if (this.isFailure) null else this.getOrThrow()

    @Deprecated("Binary compatibility bridge; use kotlin.fold", level = DeprecationLevel.HIDDEN)
    inline fun <R> fold(onSuccess: (T) -> R, onFailure: (Throwable) -> R): R {
        val exception = this.exceptionOrNull()
        return if (exception == null) onSuccess(this.getOrThrow()) else onFailure(exception)
    }

    @Deprecated("Binary compatibility bridge; use kotlin.onSuccess", level = DeprecationLevel.HIDDEN)
    inline fun onSuccess(action: (T) -> Unit): Result<T> {
        if (this.isSuccess) action(this.getOrThrow())
        return this
    }

    @Deprecated("Binary compatibility bridge; use kotlin.onFailure", level = DeprecationLevel.HIDDEN)
    inline fun onFailure(action: (Throwable) -> Unit): Result<T> {
        val exception = this.exceptionOrNull()
        if (exception != null) action(exception)
        return this
    }

    companion object {
        fun <T> success(value: T): Result<T> = null!!
        fun <T> failure(exception: Throwable): Result<T> = null!!
    }
}

inline fun <R, T : R> Result<T>.getOrElse(onFailure: (exception: Throwable) -> R): R {
    val exception = this.exceptionOrNull()
    return if (exception == null) this.getOrThrow() else onFailure(exception)
}

@Suppress("UNCHECKED_CAST")
public inline fun <R, T> Result<T>.map(transform: (value: T) -> R): Result<R> =
    if (this.isSuccess) Result.success(transform(this.getOrThrow())) else this as Result<R>

@Suppress("UNCHECKED_CAST")
public inline fun <R, T> Result<T>.mapCatching(transform: (value: T) -> R): Result<R> =
    if (this.isSuccess) runCatching { transform(this.getOrThrow()) } else this as Result<R>

public inline fun <R, T : R> Result<T>.recover(transform: (exception: Throwable) -> R): Result<R> {
    val exception = this.exceptionOrNull()
    return if (exception == null) this else Result.success(transform(exception))
}

public inline fun <R, T : R> Result<T>.recoverCatching(transform: (exception: Throwable) -> R): Result<R> {
    val exception = this.exceptionOrNull()
    return if (exception == null) this else runCatching { transform(exception) }
}

inline fun <R, T : R> Result<T>.getOrDefault(defaultValue: R): R =
    if (this.isFailure) defaultValue else this.getOrNull() as T

inline fun <R> runCatching(block: () -> R): Result<R> {
    return try {
        Result.success(block())
    } catch (exception: Throwable) {
        Result.failure(exception)
    }
}

inline fun <T, R> T.runCatching(block: T.() -> R): Result<R> {
    return try {
        Result.success(block())
    } catch (exception: Throwable) {
        Result.failure(exception)
    }
}

public inline fun <R, T> Result<T>.fold(onSuccess: (value: T) -> R, onFailure: (exception: Throwable) -> R): R {
    val exception = this.exceptionOrNull()
    return if (exception == null) onSuccess(this.getOrThrow()) else onFailure(exception)
}

public inline fun <T> Result<T>.onSuccess(action: (value: T) -> Unit): Result<T> {
    if (this.isSuccess) action(this.getOrThrow())
    return this
}

public inline fun <T> Result<T>.onFailure(action: (exception: Throwable) -> Unit): Result<T> {
    val exception = this.exceptionOrNull()
    if (exception != null) action(exception)
    return this
}
