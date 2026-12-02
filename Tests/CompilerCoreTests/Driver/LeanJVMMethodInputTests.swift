@testable import CompilerCore
import Foundation
import Testing

@Suite struct LeanJVMMethodInputTests {
    @Test func roundTripsLoweredMethods() throws {
        let path = "/virtual/MethodInput.kt"
        let source = """
        fun ordinary(flag: Boolean): String {
            try {
                if (flag) return "結果 😀"
                throw IllegalArgumentException()
            } catch (e: IllegalArgumentException) {
                return "argument"
            } catch (e: RuntimeException) {
                return "runtime"
            }
        }

        class Box(val value: Long)

        fun wide(x: Long, y: Double, values: LongArray, z: Int): Long =
            x + y.toLong() + values[0] + z

        suspend fun leaf(x: Long): Long = x
        suspend fun suspended(x: Long): Long = leaf(x)
        """
        let options = CompilerOptions(
            moduleName: "MethodInput",
            inputs: [path],
            outputPath: "/virtual/MethodInput.jar",
            emit: .jvmJar,
            target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let ordinary = try #require(program.functions.first { $0.reference.name == "ordinary" })
        let wide = try #require(program.functions.first { $0.reference.name == "wide" })
        let suspended = try #require(program.functions.first { $0.reference.name == "suspended" })
        let resume = try #require(program.functions.first {
            $0.reference.name.hasPrefix("$resume") && $0.instructions.contains { instruction in
                if case let .call(target, _, _) = instruction { return target.name == "leaf" }
                return false
            }
        })
        let box = try #require(program.classes.first { $0.name == "Box" })
        let constructor = try #require(box.functions.first { $0.isConstructor })

        for (function, owner, descriptor, receiver, slots) in [
            (ordinary, program.internalClassName, "(Z)Ljava/lang/String;", nil, [0]),
            (constructor, box.name, "(J)V", 0, [1]),
            (wide, program.internalClassName, "(JD[JI)J", nil, [0, 2, 4, 5]),
            (suspended, program.internalClassName, "(JLkotlin/coroutines/Continuation;)Ljava/lang/Object;", nil, [0, 2]),
        ] {
            let layout = try #require(LeanJVMMethodInput.validate(function, owner: owner), "\(function.reference.name)")
            #expect(layout.descriptor == descriptor)
            #expect(layout.receiverSlot == receiver)
            #expect(layout.parameterSlots == slots)
            #expect(layout.maxLocals == function.locals.last.map { $0.slot + $0.type.width })
        }

        let resumeLayout = try #require(LeanJVMMethodInput.validate(resume, owner: program.internalClassName))
        #expect(resumeLayout.parameterSlots == [0, 1])
        #expect(suspended.isSuspend)

        let ordinaryLayout = try #require(LeanJVMMethodInput.validate(ordinary, owner: program.internalClassName))
        #expect(ordinaryLayout.handlers.map(\.catchType) == ["java/lang/IllegalArgumentException", "java/lang/RuntimeException"])
        try #require(ordinaryLayout.handlers.count == ordinary.handlers.count)
        for (handler, resolved) in zip(ordinary.handlers, ordinaryLayout.handlers) {
            let start = try #require(ordinary.instructions.firstIndex { $0.labelNumber == handler.start })
            let end = try #require(ordinary.instructions.firstIndex { $0.labelNumber == handler.end })
            let target = try #require(ordinary.instructions.firstIndex { instruction in
                if case let .exceptionHandler(label, _, _) = instruction { return label == handler.handler }
                return false
            })
            #expect(resolved.protectedInstructions == start..<end)
            #expect(resolved.protectedInstructions.contains(start))
            #expect(!resolved.protectedInstructions.contains(end))
            #expect(resolved.handlerInstruction == target)
        }
    }

    @Test func rejectsBrokenReferencesAndPhysicalLayout() throws {
        let wide = JVMValue(slot: 0, type: .long)
        let exception = JVMValue(slot: 2, type: .reference("java/lang/Throwable", nullable: false))
        let input = JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: [.long], result: .unit),
            isPrivate: false,
            locals: [wide, exception],
            parameterCount: 1,
            instructions: [
                .regionBoundary(9), .copy(wide, wide), .regionBoundary(3), .jump(5),
                .exceptionHandler(2, exception, preserving: [wide]), .throwValue(exception),
                .label(5), .returnValue(nil),
            ],
            parameterNames: ["value"],
            isInternal: false,
            handlers: [JVMExceptionHandler(start: 9, end: 3, handler: 2, type: nil)]
        )
        let owner = "Example"
        let layout = try #require(LeanJVMMethodInput.validate(input, owner: owner))
        #expect(layout.handlers == [.init(protectedInstructions: 0..<2, handlerInstruction: 4, catchType: nil)])

        var bad = input
        bad.instructions[1] = .copy(JVMValue(slot: 1, type: .int), wide)
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)
        bad.instructions[1] = .copy(JVMValue(slot: 0, type: .double), wide)
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)

        bad = input
        bad.locals[1] = JVMValue(slot: 1, type: exception.type)
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)
        bad = input
        bad.reference = JVMFunctionReference(name: "test", parameters: [.double], result: .unit)
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)
        bad = input
        bad.parameterCount = 2
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)

        bad = input
        bad.instructions[3] = .jump(99)
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)
        bad = input
        bad.instructions.append(.label(9))
        #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)

        for handler in [
            JVMExceptionHandler(start: 99, end: 3, handler: 2, type: nil),
            JVMExceptionHandler(start: 3, end: 9, handler: 2, type: nil),
            JVMExceptionHandler(start: 9, end: 3, handler: 5, type: nil),
            JVMExceptionHandler(start: 9, end: 3, handler: 99, type: nil),
        ] {
            bad = input
            bad.handlers = [handler]
            #expect(LeanJVMMethodInput.validate(bad, owner: owner) == nil)
        }
    }
}
