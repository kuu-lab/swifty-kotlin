@testable import Runtime
import Testing

@Suite
struct RuntimeKTypeProjectionTests {
    private func projection(
        varianceOrdinal: Int,
        typeRaw: Int
    ) throws -> RuntimeKTypeProjectionBox {
        let boxedVariance = kk_enum_box_ordinal(varianceOrdinal, 0, 0)
        #expect(kk_unbox_int(boxedVariance) == varianceOrdinal)

        var thrown = 0
        let raw = __kk_ktypeprojection_create_checked(boxedVariance, typeRaw, &thrown)
        #expect(thrown == 0)
        let pointer = try #require(
            UnsafeMutableRawPointer(bitPattern: raw),
            "Expected a KTypeProjection handle"
        )
        return try #require(
            tryCast(pointer, to: RuntimeKTypeProjectionBox.self),
            "Expected a RuntimeKTypeProjectionBox"
        )
    }

    @Test func boxedKVarianceOrdinalsPreserveConstructorVariance() throws {
        let invariant = try projection(varianceOrdinal: 0, typeRaw: 1)
        let `in` = try projection(varianceOrdinal: 1, typeRaw: 1)
        let out = try projection(varianceOrdinal: 2, typeRaw: 1)

        #expect(invariant.variance == .invariant)
        #expect(`in`.variance == .in)
        #expect(out.variance == .out)
    }

    @Test func nullPairCreatesStarProjection() throws {
        var thrown = 0
        let raw = __kk_ktypeprojection_create_checked(
            runtimeNullSentinelInt,
            runtimeNullSentinelInt,
            &thrown
        )
        #expect(thrown == 0)
        let pointer = try #require(UnsafeMutableRawPointer(bitPattern: raw))
        let box = try #require(tryCast(pointer, to: RuntimeKTypeProjectionBox.self))
        #expect(box.variance == nil)
        #expect(box.typeRaw == 0)
        #expect(raw != __kk_ktypeprojection_star())
    }

    @Test func uncheckedStarProjectionReusesCompanionSingleton() {
        let companionStar = __kk_ktypeprojection_star()
        let typeOfStar = __kk_ktypeprojection_create(123, -1)

        #expect(companionStar == typeOfStar)
        let pointer = UnsafeMutableRawPointer(bitPattern: companionStar)
        let box = pointer.flatMap { tryCast($0, to: RuntimeKTypeProjectionBox.self) }
        #expect(box?.typeRaw == 0)
    }

    @Test func sourceBackedAccessorsExposeKotlinProjectionSurface() throws {
        let typeRaw = 1
        let varianceNames = ["INVARIANT", "IN", "OUT"]
        let kVarianceClassID = Int(
            runtimeStableNominalTypeID(fqName: "kotlin.reflect.KVariance")
        )
        for (varianceOrdinal, expectedVarianceOrdinal) in [(0, 0), (1, 1), (2, 2)] {
            let boxedVariance = kk_enum_box_ordinal(varianceOrdinal, 0, 0)
            var thrown = 0
            let raw = __kk_ktypeprojection_create_checked(boxedVariance, typeRaw, &thrown)
            #expect(thrown == 0)
            let varianceResult = __kk_ktypeprojection_get_variance(raw)
            // A `KVariance?` slot holds the box-or-sentinel form: the getter
            // returns the canonical enum box (unboxing to the Kotlin
            // declaration ordinal), identical to a fresh box for the same
            // entry so erased `==`/`===` see the same object (KUU-3814).
            #expect(kk_unbox_int(varianceResult) == expectedVarianceOrdinal)
            #expect(varianceResult == kk_enum_box_ordinal(
                expectedVarianceOrdinal,
                runtimeMakeStringRaw(varianceNames[expectedVarianceOrdinal]),
                kVarianceClassID
            ))
            #expect(__kk_ktypeprojection_get_type(raw) == typeRaw)
        }

        var thrown = 0
        let starRaw = __kk_ktypeprojection_create_checked(
            runtimeNullSentinelInt,
            runtimeNullSentinelInt,
            &thrown
        )
        #expect(thrown == 0)
        #expect(__kk_ktypeprojection_get_variance(starRaw) == runtimeNullSentinelInt)
        #expect(__kk_ktypeprojection_get_type(starRaw) == runtimeNullSentinelInt)
    }

    @Test func mismatchedNullablePairReportsKotlinValidationErrors() throws {
        let boxedIn = kk_enum_box_ordinal(1, 0, 0)
        var varianceThrown = 0
        _ = __kk_ktypeprojection_create_checked(boxedIn, runtimeNullSentinelInt, &varianceThrown)
        let varianceErrorPointer = try #require(UnsafeMutableRawPointer(bitPattern: varianceThrown))
        let varianceError = try #require(tryCast(varianceErrorPointer, to: RuntimeThrowableBox.self))
        #expect(varianceError.message == "The projection variance IN requires type to be specified.")

        var typeThrown = 0
        _ = __kk_ktypeprojection_create_checked(runtimeNullSentinelInt, 1, &typeThrown)
        let typeErrorPointer = try #require(UnsafeMutableRawPointer(bitPattern: typeThrown))
        let typeError = try #require(tryCast(typeErrorPointer, to: RuntimeThrowableBox.self))
        #expect(typeError.message == "Star projection must have no type specified.")
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeKVarianceMappingTests {
    @Test func checkedProjectionAndParameterGetterUseSameKotlinOrdinalFallback() throws {
        let classifier = __kk_kclass_create(2, 0)
        let typeRaw = __kk_ktype_create(classifier, 0, 0)
        defer { _ = runtimeReleaseObject(typeRaw) }
        let names = ["INVARIANT", "IN", "OUT"]
        let enumClass = Int(runtimeStableNominalTypeID(fqName: "kotlin.reflect.KVariance"))
        for (index, ordinal) in [-10, -1, 0, 1, 2, 3, 99].enumerated() {
            let expected = ordinal == 1 ? 1 : ordinal == 2 ? 2 : 0
            let expectedBox = kk_enum_box_ordinal(expected, runtimeMakeStringRaw(names[expected]), enumClass)
            for input in [ordinal, kk_box_int(ordinal)] {
                var thrown = 0
                let projection = __kk_ktypeprojection_create_checked(input, typeRaw, &thrown)
                defer { _ = runtimeReleaseObject(projection) }
                #expect(thrown == 0)
                #expect(__kk_ktypeprojection_get_variance(projection) == expectedBox)
                #expect(__kk_ktypeprojection_get_type(projection) == typeRaw)

                var badThrown = 0
                #expect(__kk_ktypeprojection_create_checked(input, 0, &badThrown) == 0)
                defer { _ = runtimeReleaseObject(badThrown) }
                let error = try #require(resolveRuntimeHandle(badThrown, as: RuntimeThrowableBox.self))
                #expect(error.message == "The projection variance \(names[expected]) requires type to be specified.")
                #expect(__kk_ktypeprojection_create_checked(input, 0, nil) == 0)
            }

            // The actual KTypeParameter variance getter is at itable slot 0:3.
            let parameter = __kk_ktypeparameter_create(840_000 + index, runtimeMakeStringRaw("T"), ordinal, 0)
            let getterRaw = try #require(runtimeStorage.withMetadataLock { state in
                state.objectItableMethods[UInt(bitPattern: parameter)]?[3]
            })
            let getter = unsafeBitCast(getterRaw, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
            var thrown = 0
            #expect(getter(parameter, &thrown) == expectedBox)
            #expect(thrown == 0)
        }

        var thrown = 0
        let first = __kk_ktypeprojection_create_checked(runtimeNullSentinelInt, 0, &thrown)
        defer { _ = runtimeReleaseObject(first) }
        #expect(thrown == 0)
        let second = __kk_ktypeprojection_create_checked(runtimeNullSentinelInt, runtimeNullSentinelInt, &thrown)
        defer { _ = runtimeReleaseObject(second) }
        #expect(thrown == 0)
        #expect(first != second)
        #expect(first != __kk_ktypeprojection_star())
        #expect(__kk_ktypeprojection_get_variance(first) == runtimeNullSentinelInt)
        #expect(__kk_ktypeprojection_get_type(second) == runtimeNullSentinelInt)
    }
}

extension RuntimeKTypeReflectionTests {
    @Test func renderingKeepsInvalidRegisteredTypeAndClassifierFallbacks() throws {
        let wrong = runtimeMakeStringRaw("not a type")
        let tagged = kk_box_int(12_347)
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        for raw in [0, runtimeNullSentinelInt, wrong, tagged] {
            let projection = registerRuntimeObject(RuntimeKTypeProjectionBox(typeRaw: raw, variance: .out))
            let type = RuntimeKTypeBox(classifierRaw: raw, argumentRaws: [raw, projection], isMarkedNullable: true)
            #expect(runtimeKTypeToString(type) == "kotlin.Any<*, out kotlin.Any>?")
        }
    }
}
