import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

import CompilerCore

enum LLVMEntryPointObjectEmitterError: Error, CustomStringConvertible {
    case bindingsUnavailable
    case invalidIR(String)
    case emissionFailed(String)

    var description: String {
        switch self {
        case .bindingsUnavailable:
            "LLVM backend is unavailable while emitting the entry wrapper object."
        case let .invalidIR(reason):
            reason
        case let .emissionFailed(reason):
            reason
        }
    }
}

private struct LLVMEntryPointPrimitiveTypes {
    let int64Type: LLVMCAPIBindings.LLVMTypeRef
    let int32Type: LLVMCAPIBindings.LLVMTypeRef
    let thrownPointerType: LLVMCAPIBindings.LLVMTypeRef
    let cStringPointerType: LLVMCAPIBindings.LLVMTypeRef
    let argvPointerType: LLVMCAPIBindings.LLVMTypeRef
}

private struct LLVMEntryPointFunctionTypes {
    let entryType: LLVMCAPIBindings.LLVMTypeRef
    let writeType: LLVMCAPIBindings.LLVMTypeRef
    let mainType: LLVMCAPIBindings.LLVMTypeRef
    let argumentsType: LLVMCAPIBindings.LLVMTypeRef
    let waitThreadsType: LLVMCAPIBindings.LLVMTypeRef
    let assertionsSetType: LLVMCAPIBindings.LLVMTypeRef
    let reportUncaughtType: LLVMCAPIBindings.LLVMTypeRef
}

private struct LLVMEntryPointFunctions {
    let entryFunction: LLVMCAPIBindings.LLVMValueRef
    let writeFunction: LLVMCAPIBindings.LLVMValueRef
    let mainFunction: LLVMCAPIBindings.LLVMValueRef
    let argumentsFunction: LLVMCAPIBindings.LLVMValueRef
    let waitThreadsFunction: LLVMCAPIBindings.LLVMValueRef
    let assertionsSetFunction: LLVMCAPIBindings.LLVMValueRef?
    let reportUncaughtFunction: LLVMCAPIBindings.LLVMValueRef
}

private struct LLVMEntryPointBlocks {
    let entryBlock: LLVMCAPIBindings.LLVMBasicBlockRef
    let successBlock: LLVMCAPIBindings.LLVMBasicBlockRef
    let failureBlock: LLVMCAPIBindings.LLVMBasicBlockRef
}

private struct LLVMEntryPointConstants {
    let thrownSlot: LLVMCAPIBindings.LLVMValueRef
    let zero: LLVMCAPIBindings.LLVMValueRef
    let zero32: LLVMCAPIBindings.LLVMValueRef
    let one32: LLVMCAPIBindings.LLVMValueRef
    let stderrFD: LLVMCAPIBindings.LLVMValueRef
    let panicMessageLength: LLVMCAPIBindings.LLVMValueRef
}

struct LLVMEntryPointObjectEmitter {
    private let bindings: LLVMCAPIBindings
    private let target: TargetTriple
    private let phaseTimer: PhaseTimer?
    private let takesArguments: Bool
    private let assertionsMode: AssertionsMode
    private let panicMessageText = "KSwiftK panic [KSWIFTK-LINK-0003]: Unhandled top-level exception\n"

    init(
        target: TargetTriple,
        takesArguments: Bool = false,
        assertionsMode: AssertionsMode = .jvm,
        phaseTimer: PhaseTimer? = nil,
        session: LLVMBackendSession = LLVMBackendSession()
    ) throws {
        guard let bindings = PhaseTimer.measureSubPhase("entry/backend init", timer: phaseTimer, {
            session.loadBindings()
        }) else {
            throw LLVMEntryPointObjectEmitterError.bindingsUnavailable
        }
        self.phaseTimer = phaseTimer
        self.bindings = bindings
        self.target = target
        self.takesArguments = takesArguments
        self.assertionsMode = assertionsMode
    }

    func emit(entrySymbol: String) throws -> String {
        // Emit into a per-invocation directory created with mkdtemp (mode 0700, unpredictable
        // name). This avoids the previous shared, predictable path under the world-writable temp
        // directory: an attacker cannot pre-plant a symlink at the destination nor replace the
        // emitted `.o` before the linker consumes it, since the containing directory is private to
        // the compiling user and not guessable.
        let objectURL = try makePrivateObjectURL()
        do {
            // Keep the target machine alive inside the same Linux critical
            // section as its creation, IR construction, emission, and
            // disposal. LLVM target machines retain process-global target
            // state, so splitting those operations across separate lock
            // scopes still permits another worker to mutate that state while
            // this wrapper is using it.
            try CodegenCriticalSection.withLinuxLLVMProcessLock(target: target) {
                try PhaseTimer.measureSubPhase("entry emission", timer: phaseTimer) {
                    try emitObject(entrySymbol: entrySymbol, objectURL: objectURL)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: objectURL.deletingLastPathComponent())
            throw error
        }
        return objectURL.path
    }

    private func makePrivateObjectURL() throws -> URL {
        let tempDirectory = FileManager.default.temporaryDirectory
        let template = tempDirectory.appendingPathComponent("kswiftk-entry.XXXXXX").path
        var templateBytes = template.utf8CString
        let privateDirectoryPath = try templateBytes.withUnsafeMutableBufferPointer { buffer -> String in
            guard let baseAddress = buffer.baseAddress, mkdtemp(baseAddress) != nil else {
                throw LLVMEntryPointObjectEmitterError.emissionFailed(
                    "failed to create a private temporary directory for the entry wrapper object"
                )
            }
            return String(cString: baseAddress)
        }
        return URL(fileURLWithPath: privateDirectoryPath, isDirectory: true)
            .appendingPathComponent("entry.o", isDirectory: false)
    }

    @discardableResult
    private func require(_ value: OpaquePointer?, _ reason: @autoclosure () -> String) throws -> OpaquePointer {
        guard let value else {
            throw LLVMEntryPointObjectEmitterError.invalidIR(reason())
        }
        return value
    }

    private func emitObject(entrySymbol: String, objectURL: URL) throws {
        let context = try require(bindings.createContext(), "LLVMContextCreate returned null")
        defer { bindings.disposeContext(context) }

        let module = try require(
            bindings.createModule(name: "kswiftk_entry_wrapper", context: context),
            "LLVMModuleCreateWithNameInContext returned null"
        )
        defer { bindings.disposeModule(module) }

        let triple = CodegenRuntimeSupport.targetTripleString(target)
        bindings.setTarget(module, triple: triple)

        guard let targetMachine = PhaseTimer.measureSubPhase("entry/target machine", timer: phaseTimer, {
            bindings.createTargetMachine(triple: triple, optLevel: .O0)
        }) else {
            throw LLVMEntryPointObjectEmitterError.emissionFailed("failed to create LLVM target machine for entry wrapper")
        }
        defer {
            bindings.disposeTargetMachine(targetMachine)
        }

        guard bindings.applyTargetMachine(targetMachine, to: module) else {
            throw LLVMEntryPointObjectEmitterError.emissionFailed("failed to apply target data layout to entry wrapper")
        }

        let primitiveTypes = try makePrimitiveTypes(context: context)
        let functionTypes = try makeFunctionTypes(primitiveTypes)
        let functions = try declareFunctions(module: module, entrySymbol: entrySymbol, functionTypes: functionTypes)

        let builder = try require(bindings.createBuilder(context: context), "LLVMCreateBuilderInContext returned null")
        defer { bindings.disposeBuilder(builder) }

        try emitMainWrapper(
            builder: builder,
            context: context,
            primitiveTypes: primitiveTypes,
            functionTypes: functionTypes,
            functions: functions
        )

        if let errorMessage = PhaseTimer.measureSubPhase("entry/object write", timer: phaseTimer, {
            bindings.emitObject(targetMachine: targetMachine, module: module, outputPath: objectURL.path)
        }) {
            throw LLVMEntryPointObjectEmitterError.emissionFailed(errorMessage)
        }
    }

    private func makePrimitiveTypes(context: LLVMCAPIBindings.LLVMContextRef) throws -> LLVMEntryPointPrimitiveTypes {
        let int64Type = try require(bindings.int64Type(context: context), "LLVMInt64TypeInContext returned null")
        let int32Type = try require(bindings.int32Type(context: context), "LLVMInt32TypeInContext returned null")
        let int8Type = try require(bindings.int8Type(context: context), "LLVMInt8TypeInContext returned null")
        let thrownPointerType = try require(bindings.pointerType(int64Type), "LLVMPointerType returned null for thrown channel")
        let cStringPointerType = try require(bindings.pointerType(int8Type), "LLVMPointerType returned null for panic message")
        let argvPointerType = try require(bindings.pointerType(cStringPointerType), "LLVMPointerType returned null for argv")
        return LLVMEntryPointPrimitiveTypes(
            int64Type: int64Type,
            int32Type: int32Type,
            thrownPointerType: thrownPointerType,
            cStringPointerType: cStringPointerType,
            argvPointerType: argvPointerType
        )
    }

    private func makeFunctionTypes(_ primitiveTypes: LLVMEntryPointPrimitiveTypes) throws -> LLVMEntryPointFunctionTypes {
        let entryType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type,
            parameters: (takesArguments ? [primitiveTypes.int64Type] : []) + [primitiveTypes.thrownPointerType],
            isVarArg: false
        ), "failed to create entry function type")
        let writeType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type,
            parameters: [
                primitiveTypes.int64Type,
                primitiveTypes.cStringPointerType,
                primitiveTypes.int64Type,
            ],
            isVarArg: false
        ), "failed to create stderr write function type")
        let mainType = try require(bindings.functionType(
            returnType: primitiveTypes.int32Type,
            parameters: [primitiveTypes.int32Type, primitiveTypes.argvPointerType],
            isVarArg: false
        ), "failed to create main wrapper type")
        let argumentsType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type,
            parameters: [primitiveTypes.int32Type, primitiveTypes.argvPointerType],
            isVarArg: false
        ), "failed to create process arguments function type")
        let waitThreadsType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type, parameters: [], isVarArg: false
        ), "failed to create thread wait function type")
        let assertionsSetType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type,
            parameters: [primitiveTypes.int64Type],
            isVarArg: false
        ), "failed to create assertions setter function type")
        let reportUncaughtType = try require(bindings.functionType(
            returnType: primitiveTypes.int64Type,
            parameters: [primitiveTypes.int64Type],
            isVarArg: false
        ), "failed to create uncaught exception report function type")
        return LLVMEntryPointFunctionTypes(
            entryType: entryType, writeType: writeType, mainType: mainType,
            argumentsType: argumentsType, waitThreadsType: waitThreadsType,
            assertionsSetType: assertionsSetType, reportUncaughtType: reportUncaughtType
        )
    }

    private func declareFunctions(
        module: LLVMCAPIBindings.LLVMModuleRef,
        entrySymbol: String,
        functionTypes: LLVMEntryPointFunctionTypes
    ) throws -> LLVMEntryPointFunctions {
        let entryFunction = try require(
            bindings.getNamedFunction(module: module, name: entrySymbol)
                ?? bindings.addFunction(module: module, name: entrySymbol, functionType: functionTypes.entryType),
            "failed to declare entry function '\(entrySymbol)'"
        )
        let writeFunction = try require(
            bindings.getNamedFunction(module: module, name: "write")
                ?? bindings.addFunction(module: module, name: "write", functionType: functionTypes.writeType),
            "failed to declare stderr write function"
        )
        let mainFunction = try require(
            bindings.addFunction(module: module, name: "main", functionType: functionTypes.mainType),
            "failed to declare main wrapper function"
        )
        let argumentsFunction = try require(bindings.addFunction(
            module: module, name: "__kk_process_args_from_argv", functionType: functionTypes.argumentsType
        ), "failed to declare process arguments function")
        let waitThreadsFunction = try require(bindings.addFunction(
            module: module, name: "__kk_thread_wait_non_daemon", functionType: functionTypes.waitThreadsType
        ), "failed to declare thread wait function")
        let assertionsSetFunction: LLVMCAPIBindings.LLVMValueRef?
        if assertionsMode.forcedState != nil {
            let setter = try require(bindings.addFunction(
                module: module,
                name: "kk_assertions_set_enabled",
                functionType: functionTypes.assertionsSetType
            ), "failed to declare assertions setter function")
            assertionsSetFunction = setter
        } else {
            assertionsSetFunction = nil
        }
        let reportUncaughtFunction = try require(bindings.addFunction(
            module: module,
            name: "__kk_thread_report_uncaught",
            functionType: functionTypes.reportUncaughtType
        ), "failed to declare uncaught exception report function")
        return LLVMEntryPointFunctions(
            entryFunction: entryFunction,
            writeFunction: writeFunction,
            mainFunction: mainFunction,
            argumentsFunction: argumentsFunction,
            waitThreadsFunction: waitThreadsFunction,
            assertionsSetFunction: assertionsSetFunction,
            reportUncaughtFunction: reportUncaughtFunction
        )
    }

    private func emitMainWrapper(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        context: LLVMCAPIBindings.LLVMContextRef,
        primitiveTypes: LLVMEntryPointPrimitiveTypes,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions
    ) throws {
        let blocks = try makeMainBlocks(context: context, mainFunction: functions.mainFunction)
        bindings.positionBuilder(builder, at: blocks.entryBlock)

        let constants = try makeMainConstants(builder: builder, primitiveTypes: primitiveTypes)
        try emitAssertionsOverride(
            builder: builder,
            primitiveTypes: primitiveTypes,
            functionTypes: functionTypes,
            functions: functions
        )
        try emitEntryDispatch(
            builder: builder,
            blocks: blocks,
            primitiveTypes: primitiveTypes,
            functionTypes: functionTypes,
            functions: functions,
            constants: constants
        )

        bindings.positionBuilder(builder, at: blocks.failureBlock)
        try emitFailurePath(
            builder: builder,
            primitiveTypes: primitiveTypes,
            functionTypes: functionTypes,
            functions: functions,
            constants: constants
        )

        bindings.positionBuilder(builder, at: blocks.successBlock)
        try emitThreadWait(builder: builder, functionTypes: functionTypes, functions: functions)
        try emitSuccessPath(builder: builder, constants: constants)
    }

    private func makeMainBlocks(
        context: LLVMCAPIBindings.LLVMContextRef,
        mainFunction: LLVMCAPIBindings.LLVMValueRef
    ) throws -> LLVMEntryPointBlocks {
        guard let entryBlock = bindings.appendBasicBlock(context: context, function: mainFunction, name: "entry"),
              let successBlock = bindings.appendBasicBlock(context: context, function: mainFunction, name: "success"),
              let failureBlock = bindings.appendBasicBlock(context: context, function: mainFunction, name: "failure")
        else {
            throw LLVMEntryPointObjectEmitterError.invalidIR("failed to create entry wrapper basic blocks")
        }
        return LLVMEntryPointBlocks(entryBlock: entryBlock, successBlock: successBlock, failureBlock: failureBlock)
    }

    private func makeMainConstants(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        primitiveTypes: LLVMEntryPointPrimitiveTypes
    ) throws -> LLVMEntryPointConstants {
        guard let thrownSlot = bindings.buildAlloca(builder, type: primitiveTypes.int64Type, name: "thrown.slot"),
              let zero = bindings.constInt(primitiveTypes.int64Type, value: 0),
              let zero32 = bindings.constInt(primitiveTypes.int32Type, value: 0),
              let one32 = bindings.constInt(primitiveTypes.int32Type, value: 1),
              let stderrFD = bindings.constInt(primitiveTypes.int64Type, value: 2),
              let panicMessageLength = bindings.constInt(
                  primitiveTypes.int64Type,
                  value: UInt64(panicMessageText.utf8.count)
              )
        else {
            throw LLVMEntryPointObjectEmitterError.invalidIR("failed to create entry wrapper constants")
        }
        try require(bindings.buildStore(builder, value: zero, pointer: thrownSlot), "failed to initialize thrown channel")
        return LLVMEntryPointConstants(
            thrownSlot: thrownSlot,
            zero: zero,
            zero32: zero32,
            one32: one32,
            stderrFD: stderrFD,
            panicMessageLength: panicMessageLength
        )
    }

    private func emitAssertionsOverride(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        primitiveTypes: LLVMEntryPointPrimitiveTypes,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions
    ) throws {
        guard let forcedState = assertionsMode.forcedState,
              let setter = functions.assertionsSetFunction
        else { return }
        let enabled = try require(bindings.constInt(
            primitiveTypes.int64Type,
            value: forcedState ? 1 : 0
        ), "failed to create assertions override constant")
        try require(bindings.buildCall(
            builder,
            functionType: functionTypes.assertionsSetType,
            callee: setter,
            arguments: [enabled],
            name: "assertions.override"
        ), "failed to emit assertions override call")
    }

    private func emitEntryDispatch(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        blocks: LLVMEntryPointBlocks,
        primitiveTypes: LLVMEntryPointPrimitiveTypes,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions,
        constants: LLVMEntryPointConstants
    ) throws {
        try emitEntryResult(
            builder: builder,
            functionTypes: functionTypes,
            functions: functions,
            constants: constants
        )
        let thrownValue = try require(bindings.buildLoad(
            builder,
            type: primitiveTypes.int64Type,
            pointer: constants.thrownSlot,
            name: "thrown.value"
        ), "failed to load thrown channel")
        let hasThrown = try require(bindings.buildICmpNotEqual(
            builder,
            lhs: thrownValue,
            rhs: constants.zero,
            name: "has.thrown"
        ), "failed to compare thrown channel")
        try require(bindings.buildCondBr(
            builder,
            condition: hasThrown,
            thenBlock: blocks.failureBlock,
            elseBlock: blocks.successBlock
        ), "failed to emit entry wrapper branch")
    }

    private func emitEntryResult(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions,
        constants: LLVMEntryPointConstants
    ) throws {
        var arguments: [LLVMCAPIBindings.LLVMValueRef?] = []
        if takesArguments {
            guard let argc = bindings.getParam(function: functions.mainFunction, index: 0),
                  let argv = bindings.getParam(function: functions.mainFunction, index: 1),
                  let args = bindings.buildCall(
                    builder,
                    functionType: functionTypes.argumentsType,
                    callee: functions.argumentsFunction,
                    arguments: [argc, argv],
                    name: "process.arguments"
                  )
            else {
                throw LLVMEntryPointObjectEmitterError.invalidIR("failed to materialize process arguments")
            }
            arguments.append(args)
        }
        arguments.append(constants.thrownSlot)
        try require(bindings.buildCall(
            builder,
            functionType: functionTypes.entryType,
            callee: functions.entryFunction,
            arguments: arguments,
            name: "entry.result"
        ), "failed to emit entry function call")
    }

    private func emitThreadWait(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions
    ) throws {
        try require(bindings.buildCall(
            builder, functionType: functionTypes.waitThreadsType,
            callee: functions.waitThreadsFunction, arguments: [], name: "wait.threads"
        ), "failed to emit thread wait")
    }

    private func emitFailurePath(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        primitiveTypes: LLVMEntryPointPrimitiveTypes,
        functionTypes: LLVMEntryPointFunctionTypes,
        functions: LLVMEntryPointFunctions,
        constants: LLVMEntryPointConstants
    ) throws {
        let thrownValue = try require(bindings.buildLoad(
            builder,
            type: primitiveTypes.int64Type,
            pointer: constants.thrownSlot,
            name: "thrown.report"
        ), "failed to load thrown value for uncaught report")
        try require(bindings.buildCall(
            builder,
            functionType: functionTypes.reportUncaughtType,
            callee: functions.reportUncaughtFunction,
            arguments: [thrownValue],
            name: "uncaught.report"
        ), "failed to emit uncaught exception report")
        let panicMessage = try require(bindings.buildGlobalStringPtr(
            builder,
            value: panicMessageText,
            name: "panic.message"
        ), "failed to create panic message literal")
        try require(bindings.buildCall(
            builder,
            functionType: functionTypes.writeType,
            callee: functions.writeFunction,
            arguments: [constants.stderrFD, panicMessage, constants.panicMessageLength],
            name: "stderr.write"
        ), "failed to emit stderr write")
        try emitThreadWait(builder: builder, functionTypes: functionTypes, functions: functions)
        try require(bindings.buildRet(builder, value: constants.one32), "failed to emit failure return")
    }

    /// Kotlin never uses the value of `main` as the process status: a valid
    /// entry point returns `Unit`, and a program chooses a non-zero status
    /// through `kotlin.system.exitProcess`, which terminates the process
    /// directly (`__kk_system_exitProcess` returns `Never`) without ever
    /// reaching this wrapper. Earlier this path truncated the entry
    /// function's `i64` result into the `main` ABI's `i32`, so any `main`
    /// whose inferred type was not `Unit` leaked its return value — or, when
    /// that value was a boxed object, the low bits of a heap pointer — into
    /// the exit status. `fun main() = runBlocking { 42 }` exited 42, and
    /// shapes whose type widened to `Any` (`coroutineScope`/`await` are
    /// modelled as returning `Any`) exited with a different garbage status on
    /// each run of the same binary.
    private func emitSuccessPath(
        builder: LLVMCAPIBindings.LLVMBuilderRef,
        constants: LLVMEntryPointConstants
    ) throws {
        try require(bindings.buildRet(builder, value: constants.zero32), "failed to emit success return")
    }
}
