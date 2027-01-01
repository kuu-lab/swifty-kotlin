@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompilerPluginAnnotationTriggerTests {
    @Test
    func additionalTriggersKeepDefaultsAndRemainPluginSpecific() throws {
        let context = try semaContext(
            from: [
                "package android.os\ninterface Parcelable\nclass Parcel",
                "package kotlinx.parcelize\nannotation class Parcelize",
                "package kotlinx.serialization\ninterface KSerializer<T>\nannotation class Serializable",
                """
                package sample
                import android.os.Parcelable
                import kotlinx.parcelize.Parcelize
                import kotlinx.serialization.Serializable
                annotation class CustomParcel
                annotation class CustomSerial
                @Parcelize class DefaultParcel : Parcelable
                @CustomParcel class ParcelOnly : Parcelable
                @Serializable class DefaultSerial
                @CustomSerial class SerialOnly
                @CustomSerial @CustomParcel class Both : Parcelable
                class Neither : Parcelable
                """,
            ],
            emit: .kirDump,
            frontendFlags: [
                "plugin:org.jetbrains.kotlin.parcelize:additionalAnnotation=sample.CustomParcel",
                "plugin:org.jetbrains.kotlinx.serialization:additionalAnnotation=sample.CustomSerial",
            ],
            includeStdlib: false
        )
        try #require(!context.diagnostics.hasError)
        let sema = try #require(context.sema)
        for name in ["DefaultParcel", "ParcelOnly", "DefaultSerial", "SerialOnly", "Both", "Neither"] {
            let id = try #require(context.symbol("sample." + name))
            #expect((sema.parcelizeClasses[id] != nil) == ["DefaultParcel", "ParcelOnly", "Both"].contains(name))
            #expect((sema.serializationClasses[id] != nil) == ["DefaultSerial", "SerialOnly", "Both"].contains(name))
        }
    }
}
