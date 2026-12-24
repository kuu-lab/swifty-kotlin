package kotlin
@kotlin.jvm.JvmInline
value class Result<out T>(val value: Any?) {
    val isSuccess: Boolean get() = !(value is Failure)
    val isFailure: Boolean get() = value is Failure
    fun getOrThrow(): T { kotlin.throwOnFailure(value); return value as T }
    fun getOrNull(): T? = if (value is Failure) null else value as T?
    fun getOrDefault(defaultValue: @UnsafeVariance T): T = if (isSuccess) getOrThrow() else defaultValue
    @Deprecated("Binary compatibility bridge; use kotlin.getOrElse", level = DeprecationLevel.HIDDEN)
    inline fun getOrElse(failureTransform: (Throwable) -> @UnsafeVariance T): T {
        val exception = exceptionOrNull()
        return if (exception == null) getOrThrow() else failureTransform(exception)
    }
    fun exceptionOrNull(): Throwable? = if (value is Failure) value.exception else null
    @Deprecated("Binary compatibility bridge; use kotlin.map", level = DeprecationLevel.HIDDEN)
    inline fun <R> map(transform: (T) -> R): Result<R> =
        if (isSuccess) Result.success(transform(getOrThrow())) else this as Result<R>
    @Deprecated("Binary compatibility bridge; use kotlin.mapCatching", level = DeprecationLevel.HIDDEN)
    inline fun <R> mapCatching(transform: (T) -> R): Result<R> =
        if (isSuccess) runCatching { transform(getOrThrow()) } else this as Result<R>
    @Deprecated("Binary compatibility bridge; use kotlin.fold", level = DeprecationLevel.HIDDEN)
    inline fun <R> fold(onSuccess: (T) -> R, onFailure: (Throwable) -> R): R {
        val exception = exceptionOrNull()
        return if (exception == null) onSuccess(getOrThrow()) else onFailure(exception)
    }
    @Deprecated("Binary compatibility bridge; use kotlin.onSuccess", level = DeprecationLevel.HIDDEN)
    inline fun onSuccess(action: (T) -> Unit): Result<T> {
        if (isSuccess) action(getOrThrow())
        return this
    }
    @Deprecated("Binary compatibility bridge; use kotlin.onFailure", level = DeprecationLevel.HIDDEN)
    inline fun onFailure(action: (Throwable) -> Unit): Result<T> {
        val exception = exceptionOrNull()
        if (exception != null) action(exception)
        return this
    }
    @Deprecated("Binary compatibility bridge; use kotlin.recover", level = DeprecationLevel.HIDDEN)
    inline fun <R> recover(transform: (Throwable) -> R): Result<R> {
        val exception = exceptionOrNull()
        return if (exception == null) this as Result<R> else Result.success(transform(exception))
    }
    @Deprecated("Binary compatibility bridge; use kotlin.recoverCatching", level = DeprecationLevel.HIDDEN)
    inline fun <R> recoverCatching(transform: (Throwable) -> R): Result<R> {
        val exception = exceptionOrNull()
        return if (exception == null) this as Result<R> else runCatching { transform(exception) }
    }
    override fun toString(): String = if (value is Failure) value.toString() else "Success($value)"
    companion object {
        @kotlin.internal.InlineOnly
        inline fun <T> success(value: T): Result<T> = Result<T>(value)
        @kotlin.internal.InlineOnly
        inline fun <T> failure(exception: Throwable): Result<T> = Result<T>(Failure(exception))
    }
    class Failure(value: Throwable) {
        @kotlin.jvm.JvmField val exception: Throwable = value
        override fun equals(other: Any?): Boolean = other is Failure && exception == other.exception
        override fun hashCode(): Int = exception.hashCode()
        override fun toString(): String = "Failure($exception)"
    }
}
