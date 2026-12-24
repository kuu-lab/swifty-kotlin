package golden.sema

@kotlin.RequiresOptIn
annotation class DefaultMarker

@kotlin.RequiresOptIn("warning", kotlin.RequiresOptIn.Level.WARNING)
annotation class WarningMarker

fun useMarkers() {}

@kotlin.RequiresOptIn(
    message = "experimental",
    level = kotlin.RequiresOptIn.Level.WARNING
)
annotation class RequiresOptInMarker

fun useRequiresOptInMarker() {}

@kotlin.RequiresOptIn(
    message = "experimental",
    level = kotlin.RequiresOptIn.Level.WARNING
)
annotation class MyMarker

@golden.sema.MyMarker
fun useMarker() {}
