@testable import CompilerCore
import Testing

struct JVMRepeatableAnnotationGroupingTests {
    @Test
    func leanGroupsMatchTheInputOrderAcrossSmallSequences() throws {
        let descriptorIDs: [UInt64] = [17, 256, .max]
        var inputs: [[UInt64]] = [[]]
        for length in 0 ... 6 {
            for input in inputs {
                let actual = try #require(LeanParser.jvmRepeatableAnnotationGroups(input))
                var seen: Set<UInt64> = []
                let expected = input.compactMap { descriptor in
                    seen.insert(descriptor).inserted ? input.indices.filter { input[$0] == descriptor } : nil
                }
                #expect(actual == expected, "Input: \(input)")
            }
            if length < 6 {
                inputs = inputs.flatMap { input in descriptorIDs.map { input + [$0] } }
            }
        }
        let distinct = (0 ..< 128).map(UInt64.init)
        let wideGroups = try #require(LeanParser.jvmRepeatableAnnotationGroups(distinct))
        #expect(wideGroups == distinct.indices.map { [$0] })
    }

    @Test
    func interleavedGroupsKeepFirstVisibilityAndInstanceValues() throws {
        let annotations = [
            JVMAnnotation(descriptor: "LTag;", values: [("n", .constant(.int(1)))], visible: false),
            JVMAnnotation(descriptor: "LSingle;", values: [("n", .constant(.int(2)))]),
            JVMAnnotation(descriptor: "LOther;"),
            JVMAnnotation(descriptor: "LTag;", values: [("n", .constant(.int(3)))]),
            JVMAnnotation(descriptor: "LOther;"),
        ]
        var resolved: [String] = []
        let groups = try JVMProgramBuilder.groupedRepeatableAnnotations(annotations) { descriptor in
            resolved.append(descriptor)
            return descriptor == "LTag;" ? "Tags" : "Others"
        }

        #expect(resolved == ["LTag;", "LOther;"])
        #expect(groups.map(\.descriptor) == ["LTags;", "LSingle;", "LOthers;"])
        #expect(groups.map(\.visible) == [false, true, true])
        let value = try #require(groups.first?.values.first)
        #expect(value.0 == "value")
        let instances = try #require(value.1.arrayValue)
        let values = instances.compactMap { instance -> Int32? in
            guard case let .annotation(annotation) = instance,
                  case let .constant(.int(value))? = annotation.values.first?.1
            else { return nil }
            return value
        }
        #expect(values == [1, 3])
    }

    @Test(arguments: [false, true])
    func firstGroupErrorStopsResolutionOfLaterGroups(hasContainer: Bool) throws {
        let annotations = ["LEarlier;", "LLater;", "LLater;", "LEarlier;", "LEarlierContainer;"]
            .map { JVMAnnotation(descriptor: $0) }
        var resolved: [String] = []
        let error = try #require(#expect(throws: JVMFrontendError.self) {
            try JVMProgramBuilder.groupedRepeatableAnnotations(annotations) { descriptor in
                resolved.append(descriptor)
                if descriptor == "LLater;" {
                    throw JVMFrontendError(message: "Later container is invalid.")
                }
                return hasContainer ? "EarlierContainer" : nil
            }
        })
        let expectedMessage = hasContainer
            ? "A repeated annotation and its explicit container cannot be used together."
            : "Repeated JVM annotation is missing @Repeatable or @JvmRepeatable."
        #expect(error.message == expectedMessage)
        #expect(resolved == ["LEarlier;"])
    }

    @Test
    func resolverErrorStopsBeforeLaterContainerConflict() throws {
        let annotations = ["LLaterContainer;", "LEarlier;", "LLater;", "LLater;", "LEarlier;"]
            .map { JVMAnnotation(descriptor: $0) }
        var resolved: [String] = []
        let error = try #require(#expect(throws: JVMFrontendError.self) {
            try JVMProgramBuilder.groupedRepeatableAnnotations(annotations) { descriptor in
                resolved.append(descriptor)
                if descriptor == "LEarlier;" {
                    throw JVMFrontendError(message: "Earlier container is invalid.")
                }
                return "LaterContainer"
            }
        })
        #expect(error.message == "Earlier container is invalid.")
        #expect(resolved == ["LEarlier;"])
    }

    @Test
    func synthesizedContainerIsNotAnExplicitContainerForLaterGroups() throws {
        let annotations = ["LFirst;", "LSecond;", "LFirst;", "LSecond;"]
            .map { JVMAnnotation(descriptor: $0) }
        let grouped = try JVMProgramBuilder.groupedRepeatableAnnotations(annotations) { _ in "SharedContainer" }
        #expect(grouped.map(\.descriptor) == ["LSharedContainer;", "LSharedContainer;"])
    }
}

private extension JVMAnnotationValue {
    var arrayValue: [JVMAnnotationValue]? {
        guard case let .array(values) = self else { return nil }
        return values
    }
}
