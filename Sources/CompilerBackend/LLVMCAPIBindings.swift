#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import CompilerCore

final class LLVMCAPIBindings {
    typealias LLVMContextRef = OpaquePointer
    typealias LLVMModuleRef = OpaquePointer
    typealias LLVMMemoryBufferRef = OpaquePointer
    typealias LLVMTypeRef = OpaquePointer
    typealias LLVMValueRef = OpaquePointer
    typealias LLVMBasicBlockRef = OpaquePointer
    typealias LLVMBuilderRef = OpaquePointer
    typealias LLVMTargetRef = OpaquePointer
    typealias LLVMTargetMachineRef = OpaquePointer
    typealias LLVMTargetDataRef = OpaquePointer
    typealias LLVMPassBuilderOptionsRef = OpaquePointer
    typealias LLVMErrorRef = OpaquePointer
    typealias LLVMRunPassesFn = @convention(c) (
        LLVMModuleRef?, UnsafePointer<CChar>?, LLVMTargetMachineRef?, LLVMPassBuilderOptionsRef?
    ) -> LLVMErrorRef?
    typealias LLVMCreatePassBuilderOptionsFn = @convention(c) () -> LLVMPassBuilderOptionsRef?
    typealias LLVMDisposePassBuilderOptionsFn = @convention(c) (LLVMPassBuilderOptionsRef?) -> Void
    typealias LLVMGetErrorMessageFn = @convention(c) (LLVMErrorRef?) -> UnsafeMutablePointer<CChar>?
    typealias LLVMDisposeErrorMessageFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
    typealias LLVMVerifyModuleFn = @convention(c) (
        LLVMModuleRef?, UInt32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> Int32
    typealias LLVMBool = Int32
    typealias LLVMContextCreateFn = @convention(c) () -> LLVMContextRef?
    typealias LLVMContextDisposeFn = @convention(c) (LLVMContextRef?) -> Void
    typealias LLVMModuleCreateWithNameInContextFn = @convention(c) (UnsafePointer<CChar>?, LLVMContextRef?) -> LLVMModuleRef?
    typealias LLVMDisposeModuleFn = @convention(c) (LLVMModuleRef?) -> Void
    // LLVMLinkModules2(Dest, Src) -> LLVMBool (nonzero on failure). Destructively
    // merges Src into Dest; Src must not be used or disposed afterwards.
    typealias LLVMLinkModules2Fn = @convention(c) (LLVMModuleRef?, LLVMModuleRef?) -> LLVMBool
    // LLVMWriteBitcodeToFile(M, Path) -> int (0 on success).
    typealias LLVMWriteBitcodeToFileFn = @convention(c) (LLVMModuleRef?, UnsafePointer<CChar>?) -> Int32
    typealias LLVMWriteBitcodeToMemoryBufferFn = @convention(c) (LLVMModuleRef?) -> LLVMMemoryBufferRef?
    typealias LLVMParseBitcodeInContext2Fn = @convention(c) (LLVMContextRef?, LLVMMemoryBufferRef?, UnsafeMutablePointer<LLVMModuleRef?>?) -> LLVMBool
    typealias LLVMDisposeMemoryBufferFn = @convention(c) (LLVMMemoryBufferRef?) -> Void
    typealias LLVMPrintModuleToStringFn = @convention(c) (LLVMModuleRef?) -> UnsafeMutablePointer<CChar>?
    typealias LLVMDisposeMessageFn = @convention(c) (UnsafeMutablePointer<CChar>?) -> Void
    typealias LLVMSetTargetFn = @convention(c) (LLVMModuleRef?, UnsafePointer<CChar>?) -> Void
    typealias LLVMSetDataLayoutFn = @convention(c) (LLVMModuleRef?, UnsafePointer<CChar>?) -> Void
    typealias LLVMSetLinkageFn = @convention(c) (LLVMValueRef?, UInt32) -> Void
    typealias LLVMSetThreadLocalFn = @convention(c) (LLVMValueRef?, LLVMBool) -> Void
    typealias LLVMVoidTypeInContextFn = @convention(c) (LLVMContextRef?) -> LLVMTypeRef?
    typealias LLVMInt8TypeInContextFn = @convention(c) (LLVMContextRef?) -> LLVMTypeRef?
    typealias LLVMInt64TypeInContextFn = @convention(c) (LLVMContextRef?) -> LLVMTypeRef?
    typealias LLVMStructTypeInContextFn = @convention(c) (
        LLVMContextRef?,
        UnsafeMutablePointer<LLVMTypeRef?>?,
        UInt32,
        LLVMBool
    ) -> LLVMTypeRef?
    typealias LLVMPointerTypeFn = @convention(c) (LLVMTypeRef?, UInt32) -> LLVMTypeRef?
    typealias LLVMFunctionTypeFn = @convention(c) (LLVMTypeRef?, UnsafeMutablePointer<LLVMTypeRef?>?, UInt32, LLVMBool) -> LLVMTypeRef?
    typealias LLVMAddFunctionFn = @convention(c) (LLVMModuleRef?, UnsafePointer<CChar>?, LLVMTypeRef?) -> LLVMValueRef?
    typealias LLVMGetNamedFunctionFn = @convention(c) (LLVMModuleRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMGetParamFn = @convention(c) (LLVMValueRef?, UInt32) -> LLVMValueRef?
    typealias LLVMGetUndefFn = @convention(c) (LLVMTypeRef?) -> LLVMValueRef?
    typealias LLVMAppendBasicBlockInContextFn = @convention(c) (LLVMContextRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMBasicBlockRef?
    typealias LLVMCreateBuilderInContextFn = @convention(c) (LLVMContextRef?) -> LLVMBuilderRef?
    typealias LLVMDisposeBuilderFn = @convention(c) (LLVMBuilderRef?) -> Void
    typealias LLVMPositionBuilderAtEndFn = @convention(c) (LLVMBuilderRef?, LLVMBasicBlockRef?) -> Void
    typealias LLVMPositionBuilderBeforeFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?) -> Void
    typealias LLVMGetFirstInstructionFn = @convention(c) (LLVMBasicBlockRef?) -> LLVMValueRef?
    typealias LLVMGetBasicBlockTerminatorFn = @convention(c) (LLVMBasicBlockRef?) -> LLVMValueRef?
    typealias LLVMBuildRetFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?) -> LLVMValueRef?
    typealias LLVMBuildBrFn = @convention(c) (LLVMBuilderRef?, LLVMBasicBlockRef?) -> LLVMValueRef?
    typealias LLVMBuildCondBrFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMBasicBlockRef?, LLVMBasicBlockRef?) -> LLVMValueRef?
    typealias LLVMBuildUnreachableFn = @convention(c) (LLVMBuilderRef?) -> LLVMValueRef?
    typealias LLVMBuildBinaryOpFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildNotFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildICmpFn = @convention(c) (LLVMBuilderRef?, UInt32, LLVMValueRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildZExtFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildAllocaFn = @convention(c) (LLVMBuilderRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildStoreFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMValueRef?) -> LLVMValueRef?
    typealias LLVMBuildLoad2Fn = @convention(c) (LLVMBuilderRef?, LLVMTypeRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildLoadFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildSelectFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMValueRef?, LLVMValueRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildExtractValueFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, UInt32, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildInsertValueFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMValueRef?, UInt32, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMTypeOfFn = @convention(c) (LLVMValueRef?) -> LLVMTypeRef?
    typealias LLVMGetTypeKindFn = @convention(c) (LLVMTypeRef?) -> Int32
    typealias LLVMBuildGlobalStringPtrFn = @convention(c) (LLVMBuilderRef?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildPtrToIntFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildIntToPtrFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildPointerCastFn = @convention(c) (LLVMBuilderRef?, LLVMValueRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMBuildCall2Fn = @convention(c) (
        LLVMBuilderRef?,
        LLVMTypeRef?,
        LLVMValueRef?,
        UnsafeMutablePointer<LLVMValueRef?>?,
        UInt32,
        UnsafePointer<CChar>?
    ) -> LLVMValueRef?
    typealias LLVMBuildCallFn = @convention(c) (
        LLVMBuilderRef?,
        LLVMValueRef?,
        UnsafeMutablePointer<LLVMValueRef?>?,
        UInt32,
        UnsafePointer<CChar>?
    ) -> LLVMValueRef?
    typealias LLVMAddGlobalFn = @convention(c) (LLVMModuleRef?, LLVMTypeRef?, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMSetInitializerFn = @convention(c) (LLVMValueRef?, LLVMValueRef?) -> Void
    typealias LLVMConstIntFn = @convention(c) (LLVMTypeRef?, UInt64, LLVMBool) -> LLVMValueRef?
    typealias LLVMConstPointerNullFn = @convention(c) (LLVMTypeRef?) -> LLVMValueRef?
    typealias LLVMConstStructInContextFn = @convention(c) (
        LLVMContextRef?,
        UnsafeMutablePointer<LLVMValueRef?>?,
        UInt32,
        LLVMBool
    ) -> LLVMValueRef?
    // LLVMConstStringInContext(Context, Str, Length, DontNullTerminate) -> [N x i8] constant
    typealias LLVMConstStringInContextFn = @convention(c) (LLVMContextRef?, UnsafePointer<CChar>?, UInt32, LLVMBool) -> LLVMValueRef?
    // LLVMArrayType(ElementType, ElementCount) -> [N x ElementType]
    typealias LLVMArrayTypeFn = @convention(c) (LLVMTypeRef?, UInt32) -> LLVMTypeRef?
    // LLVMSetGlobalConstant(GlobalVar, IsConstant)
    typealias LLVMSetGlobalConstantFn = @convention(c) (LLVMValueRef?, LLVMBool) -> Void
    // LLVMSetUnnamedAddr(Global, HasUnnamedAddr)
    typealias LLVMSetUnnamedAddrFn = @convention(c) (LLVMValueRef?, LLVMBool) -> Void
    // LLVMBuildInBoundsGEP2(Builder, Ty, Pointer, Indices, NumIndices, Name) -> GEP value
    typealias LLVMBuildInBoundsGEP2Fn = @convention(c) (LLVMBuilderRef?, LLVMTypeRef?, LLVMValueRef?, UnsafeMutablePointer<LLVMValueRef?>?, UInt32, UnsafePointer<CChar>?) -> LLVMValueRef?
    typealias LLVMGetDefaultTargetTripleFn = @convention(c) () -> UnsafeMutablePointer<CChar>?
    typealias LLVMGetTargetFromTripleFn = @convention(c) (
        UnsafePointer<CChar>?,
        UnsafeMutablePointer<LLVMTargetRef?>?,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> LLVMBool
    typealias LLVMCreateTargetMachineFn = @convention(c) (
        LLVMTargetRef?,
        UnsafePointer<CChar>?,
        UnsafePointer<CChar>?,
        UnsafePointer<CChar>?,
        UInt32,
        UInt32,
        UInt32
    ) -> LLVMTargetMachineRef?
    typealias LLVMDisposeTargetMachineFn = @convention(c) (LLVMTargetMachineRef?) -> Void
    typealias LLVMTargetMachineEmitToFileFn = @convention(c) (
        LLVMTargetMachineRef?,
        LLVMModuleRef?,
        UnsafeMutablePointer<CChar>?,
        UInt32,
        UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> LLVMBool
    typealias LLVMCreateTargetDataLayoutFn = @convention(c) (LLVMTargetMachineRef?) -> LLVMTargetDataRef?
    typealias LLVMCopyStringRepOfTargetDataFn = @convention(c) (LLVMTargetDataRef?) -> UnsafeMutablePointer<CChar>?
    typealias LLVMDisposeTargetDataFn = @convention(c) (LLVMTargetDataRef?) -> Void
    typealias LLVMInitializeTargetFn = @convention(c) () -> Void
    typealias LLVMDIBuilderRef = OpaquePointer
    typealias LLVMMetadataRef = OpaquePointer
    typealias LLVMCreateDIBuilderFn = @convention(c) (LLVMModuleRef?) -> LLVMDIBuilderRef?
    typealias LLVMDisposeDIBuilderFn = @convention(c) (LLVMDIBuilderRef?) -> Void
    typealias LLVMDIBuilderFinalizeFn = @convention(c) (LLVMDIBuilderRef?) -> Void
    typealias LLVMDIBuilderCreateFileFn = @convention(c) (
        LLVMDIBuilderRef?,
        UnsafePointer<CChar>?, Int,
        UnsafePointer<CChar>?, Int
    ) -> LLVMMetadataRef?
    typealias LLVMDIBuilderCreateCompileUnitFn = @convention(c) (
        LLVMDIBuilderRef?,
        UInt32, LLVMMetadataRef?,
        UnsafePointer<CChar>?, Int,
        Int32,
        UnsafePointer<CChar>?, Int,
        UInt32,
        UnsafePointer<CChar>?, Int,
        UInt32, UInt32, Int32, Int32,
        UnsafePointer<CChar>?, Int,
        UnsafePointer<CChar>?, Int
    ) -> LLVMMetadataRef?
    typealias LLVMDIBuilderCreateSubroutineTypeFn = @convention(c) (
        LLVMDIBuilderRef?,
        LLVMMetadataRef?,
        UnsafeMutablePointer<LLVMMetadataRef?>?, UInt32,
        UInt32
    ) -> LLVMMetadataRef?
    typealias LLVMDIBuilderCreateFunctionFn = @convention(c) (
        LLVMDIBuilderRef?,
        LLVMMetadataRef?,
        UnsafePointer<CChar>?, Int,
        UnsafePointer<CChar>?, Int,
        LLVMMetadataRef?,
        UInt32, LLVMMetadataRef?,
        Int32, Int32, UInt32, UInt32, Int32
    ) -> LLVMMetadataRef?
    typealias LLVMSetSubprogramFn = @convention(c) (LLVMValueRef?, LLVMMetadataRef?) -> Void
    typealias LLVMAddModuleFlagFn = @convention(c) (
        LLVMModuleRef?, UInt32,
        UnsafePointer<CChar>?, Int,
        LLVMMetadataRef?
    ) -> Void
    typealias LLVMValueAsMetadataFn = @convention(c) (LLVMValueRef?) -> LLVMMetadataRef?
    typealias LLVMInt32TypeInContextFn = @convention(c) (LLVMContextRef?) -> LLVMTypeRef?
    typealias LLVMSetCurrentDebugLocation2Fn = @convention(c) (LLVMBuilderRef?, LLVMMetadataRef?) -> Void
    typealias LLVMDIBuilderCreateDebugLocationFn = @convention(c) (
        LLVMContextRef?, UInt32, UInt32, LLVMMetadataRef?, LLVMMetadataRef?
    ) -> LLVMMetadataRef?
    typealias LLVMDIBuilderCreateBasicTypeFn = @convention(c) (
        LLVMDIBuilderRef?,
        UnsafePointer<CChar>?, Int,
        UInt64, UInt32, UInt32
    ) -> LLVMMetadataRef?
    /// LLVMDIBuilderCreateParameterVariable(
    ///   Builder, Scope, Name, NameLen, ArgNo, File, LineNo, Ty,
    ///   AlwaysPreserve, Flags)
    typealias LLVMDIBuilderCreateParameterVariableFn = @convention(c) (
        LLVMDIBuilderRef?,
        LLVMMetadataRef?,
        UnsafePointer<CChar>?, Int,
        UInt32,
        LLVMMetadataRef?,
        UInt32,
        LLVMMetadataRef?,
        Int32, UInt32
    ) -> LLVMMetadataRef?
    /// LLVMDIBuilderCreateAutoVariable(
    ///   Builder, Scope, Name, NameLen, File, LineNo, Ty,
    ///   AlwaysPreserve, Flags, AlignInBits)
    typealias LLVMDIBuilderCreateAutoVariableFn = @convention(c) (
        LLVMDIBuilderRef?,
        LLVMMetadataRef?,
        UnsafePointer<CChar>?, Int,
        LLVMMetadataRef?,
        UInt32,
        LLVMMetadataRef?,
        Int32, UInt32, UInt32
    ) -> LLVMMetadataRef?
    typealias LLVMDIBuilderInsertDeclareAtEndFn = @convention(c) (
        LLVMDIBuilderRef?,
        LLVMValueRef?,
        LLVMMetadataRef?,
        LLVMMetadataRef?,
        LLVMMetadataRef?,
        LLVMBasicBlockRef?
    ) -> LLVMValueRef?
    typealias LLVMDIBuilderCreateExpressionFn = @convention(c) (
        LLVMDIBuilderRef?,
        UnsafeMutablePointer<UInt64>?, Int
    ) -> LLVMMetadataRef?
    private let handle: UnsafeMutableRawPointer
    let libraryPath: String

    var nativeSymbolResolver: SymbolResolver {
        SymbolResolver { [self] name in dlsym(handle, name) }
    }

    var llvmVersion: String? {
        typealias GetVersion = @convention(c) (
            UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>
        ) -> Void
        guard let address = dlsym(handle, "LLVMGetVersion") else { return nil }
        let version = unsafeBitCast(address, to: GetVersion.self)
        var major: UInt32 = 0, minor: UInt32 = 0, patch: UInt32 = 0
        version(&major, &minor, &patch)
        return "\(major).\(minor).\(patch)"
    }

    // The loader returns the same handle for repeated opens of the same image.
    // The registration owner retains the first usable binding for that image,
    // so its handle cannot be recycled after dlclose while the key is recorded.
    var targetRegistryImageID: UInt { UInt(bitPattern: handle) }
    let runPassesFn: LLVMRunPassesFn?
    let createPassBuilderOptionsFn: LLVMCreatePassBuilderOptionsFn?
    let disposePassBuilderOptionsFn: LLVMDisposePassBuilderOptionsFn?
    let getErrorMessageFn: LLVMGetErrorMessageFn?
    let disposeErrorMessageFn: LLVMDisposeErrorMessageFn?
    let verifyModuleFn: LLVMVerifyModuleFn?
    let contextCreateFn: LLVMContextCreateFn
    let contextDisposeFn: LLVMContextDisposeFn
    let moduleCreateFn: LLVMModuleCreateWithNameInContextFn
    let disposeModuleFn: LLVMDisposeModuleFn
    let linkModules2Fn: LLVMLinkModules2Fn?
    let writeBitcodeToFileFn: LLVMWriteBitcodeToFileFn?
    let writeBitcodeToMemoryBufferFn: LLVMWriteBitcodeToMemoryBufferFn?
    let parseBitcodeInContext2Fn: LLVMParseBitcodeInContext2Fn?
    let disposeMemoryBufferFn: LLVMDisposeMemoryBufferFn?
    let printModuleToStringFn: LLVMPrintModuleToStringFn
    let disposeMessageFn: LLVMDisposeMessageFn
    let setTargetFn: LLVMSetTargetFn
    let setDataLayoutFn: LLVMSetDataLayoutFn
    let setLinkageFn: LLVMSetLinkageFn
    let setThreadLocalFn: LLVMSetThreadLocalFn
    let voidTypeFn: LLVMVoidTypeInContextFn?
    let int8TypeInContextFn: LLVMInt8TypeInContextFn
    let int64TypeFn: LLVMInt64TypeInContextFn
    let structTypeInContextFn: LLVMStructTypeInContextFn?
    let pointerTypeFn: LLVMPointerTypeFn
    let functionTypeFn: LLVMFunctionTypeFn
    let addFunctionFn: LLVMAddFunctionFn
    let getNamedFunctionFn: LLVMGetNamedFunctionFn
    let getParamFn: LLVMGetParamFn
    let getUndefFn: LLVMGetUndefFn
    let appendBasicBlockFn: LLVMAppendBasicBlockInContextFn
    let createBuilderFn: LLVMCreateBuilderInContextFn
    let disposeBuilderFn: LLVMDisposeBuilderFn
    let positionBuilderFn: LLVMPositionBuilderAtEndFn
    let getBasicBlockTerminatorFn: LLVMGetBasicBlockTerminatorFn
    let buildRetFn: LLVMBuildRetFn
    let buildBrFn: LLVMBuildBrFn
    let buildCondBrFn: LLVMBuildCondBrFn
    let buildUnreachableFn: LLVMBuildUnreachableFn
    let buildAddFn: LLVMBuildBinaryOpFn
    let buildSubFn: LLVMBuildBinaryOpFn
    let buildMulFn: LLVMBuildBinaryOpFn
    let buildSDivFn: LLVMBuildBinaryOpFn
    let buildAndFn: LLVMBuildBinaryOpFn?
    let buildOrFn: LLVMBuildBinaryOpFn?
    let buildXorFn: LLVMBuildBinaryOpFn?
    let buildShlFn: LLVMBuildBinaryOpFn?
    let buildAShrFn: LLVMBuildBinaryOpFn?
    let buildLShrFn: LLVMBuildBinaryOpFn?
    let buildNotFn: LLVMBuildNotFn?
    let buildICmpFn: LLVMBuildICmpFn
    let buildZExtFn: LLVMBuildZExtFn?
    let buildAllocaFn: LLVMBuildAllocaFn?
    let buildStoreFn: LLVMBuildStoreFn?
    let buildLoad2Fn: LLVMBuildLoad2Fn?
    let buildLoadFn: LLVMBuildLoadFn?
    let buildSelectFn: LLVMBuildSelectFn?
    let buildExtractValueFn: LLVMBuildExtractValueFn?
    let typeOfFn: LLVMTypeOfFn?
    let getTypeKindFn: LLVMGetTypeKindFn?
    let buildInsertValueFn: LLVMBuildInsertValueFn?
    let buildGlobalStringPtrFn: LLVMBuildGlobalStringPtrFn?
    let buildPtrToIntFn: LLVMBuildPtrToIntFn?
    let buildIntToPtrFn: LLVMBuildIntToPtrFn?
    let buildPointerCastFn: LLVMBuildPointerCastFn?
    let buildCall2Fn: LLVMBuildCall2Fn?
    let buildCallFn: LLVMBuildCallFn?
    let constIntFn: LLVMConstIntFn
    let constPointerNullFn: LLVMConstPointerNullFn?
    let constStructInContextFn: LLVMConstStructInContextFn?
    let constStringInContextFn: LLVMConstStringInContextFn?
    let arrayTypeFn: LLVMArrayTypeFn?
    let setGlobalConstantFn: LLVMSetGlobalConstantFn?
    let setUnnamedAddrFn: LLVMSetUnnamedAddrFn?
    let buildInBoundsGEP2Fn: LLVMBuildInBoundsGEP2Fn?
    let getDefaultTargetTripleFn: LLVMGetDefaultTargetTripleFn
    let getTargetFromTripleFn: LLVMGetTargetFromTripleFn
    let createTargetMachineFn: LLVMCreateTargetMachineFn
    let disposeTargetMachineFn: LLVMDisposeTargetMachineFn
    let emitToFileFn: LLVMTargetMachineEmitToFileFn
    let createTargetDataLayoutFn: LLVMCreateTargetDataLayoutFn
    let copyStringRepOfTargetDataFn: LLVMCopyStringRepOfTargetDataFn
    let disposeTargetDataFn: LLVMDisposeTargetDataFn
    let initializeX86TargetInfoFn: LLVMInitializeTargetFn?
    let initializeX86TargetFn: LLVMInitializeTargetFn?
    let initializeX86TargetMCFn: LLVMInitializeTargetFn?
    let initializeX86AsmPrinterFn: LLVMInitializeTargetFn?
    let initializeAArch64TargetInfoFn: LLVMInitializeTargetFn?
    let initializeAArch64TargetFn: LLVMInitializeTargetFn?
    let initializeAArch64TargetMCFn: LLVMInitializeTargetFn?
    let initializeAArch64AsmPrinterFn: LLVMInitializeTargetFn?
    let initializeWebAssemblyTargetInfoFn: LLVMInitializeTargetFn?
    let initializeWebAssemblyTargetFn: LLVMInitializeTargetFn?
    let initializeWebAssemblyTargetMCFn: LLVMInitializeTargetFn?
    let initializeWebAssemblyAsmPrinterFn: LLVMInitializeTargetFn?
    let addGlobalFn: LLVMAddGlobalFn?
    let setInitializerFn: LLVMSetInitializerFn?
    let positionBuilderBeforeFn: LLVMPositionBuilderBeforeFn?
    let getFirstInstructionFn: LLVMGetFirstInstructionFn?
    let createDIBuilderFn: LLVMCreateDIBuilderFn?
    let disposeDIBuilderFn: LLVMDisposeDIBuilderFn?
    let diBuilderFinalizeFn: LLVMDIBuilderFinalizeFn?
    let diBuilderCreateFileFn: LLVMDIBuilderCreateFileFn?
    let diBuilderCreateCompileUnitFn: LLVMDIBuilderCreateCompileUnitFn?
    let diBuilderCreateSubroutineTypeFn: LLVMDIBuilderCreateSubroutineTypeFn?
    let diBuilderCreateFunctionFn: LLVMDIBuilderCreateFunctionFn?
    let setSubprogramFn: LLVMSetSubprogramFn?
    let addModuleFlagFn: LLVMAddModuleFlagFn?
    let valueAsMetadataFn: LLVMValueAsMetadataFn?
    let int32TypeFn: LLVMInt32TypeInContextFn?
    let setCurrentDebugLocation2Fn: LLVMSetCurrentDebugLocation2Fn?
    let diBuilderCreateDebugLocationFn: LLVMDIBuilderCreateDebugLocationFn?
    let diBuilderCreateBasicTypeFn: LLVMDIBuilderCreateBasicTypeFn?
    let diBuilderCreateParameterVariableFn: LLVMDIBuilderCreateParameterVariableFn?
    let diBuilderCreateAutoVariableFn: LLVMDIBuilderCreateAutoVariableFn?
    let diBuilderInsertDeclareAtEndFn: LLVMDIBuilderInsertDeclareAtEndFn?
    let diBuilderCreateExpressionFn: LLVMDIBuilderCreateExpressionFn?
    init(
        handle: UnsafeMutableRawPointer,
        libraryPath: String,
        symbols: SymbolResolver
    ) throws(MissingRequiredSymbols) {
        let contextCreate = symbols.required("LLVMContextCreate", as: LLVMContextCreateFn.self)
        let contextDispose = symbols.required("LLVMContextDispose", as: LLVMContextDisposeFn.self)
        let moduleCreate = symbols.required("LLVMModuleCreateWithNameInContext", as: LLVMModuleCreateWithNameInContextFn.self)
        let disposeModule = symbols.required("LLVMDisposeModule", as: LLVMDisposeModuleFn.self)
        let printModule = symbols.required("LLVMPrintModuleToString", as: LLVMPrintModuleToStringFn.self)
        let disposeMessage = symbols.required("LLVMDisposeMessage", as: LLVMDisposeMessageFn.self)
        let setTarget = symbols.required("LLVMSetTarget", as: LLVMSetTargetFn.self)
        let setDataLayout = symbols.required("LLVMSetDataLayout", as: LLVMSetDataLayoutFn.self)
        let setLinkage = symbols.required("LLVMSetLinkage", as: LLVMSetLinkageFn.self)
        let setThreadLocal = symbols.required("LLVMSetThreadLocal", as: LLVMSetThreadLocalFn.self)
        let int8Type = symbols.required("LLVMInt8TypeInContext", as: LLVMInt8TypeInContextFn.self)
        let int64Type = symbols.required("LLVMInt64TypeInContext", as: LLVMInt64TypeInContextFn.self)
        let pointerType = symbols.required("LLVMPointerType", as: LLVMPointerTypeFn.self)
        let functionType = symbols.required("LLVMFunctionType", as: LLVMFunctionTypeFn.self)
        let addFunction = symbols.required("LLVMAddFunction", as: LLVMAddFunctionFn.self)
        let getNamedFunction = symbols.required("LLVMGetNamedFunction", as: LLVMGetNamedFunctionFn.self)
        let getParam = symbols.required("LLVMGetParam", as: LLVMGetParamFn.self)
        let getUndef = symbols.required("LLVMGetUndef", as: LLVMGetUndefFn.self)
        let appendBasicBlock = symbols.required("LLVMAppendBasicBlockInContext", as: LLVMAppendBasicBlockInContextFn.self)
        let createBuilder = symbols.required("LLVMCreateBuilderInContext", as: LLVMCreateBuilderInContextFn.self)
        let disposeBuilder = symbols.required("LLVMDisposeBuilder", as: LLVMDisposeBuilderFn.self)
        let positionBuilder = symbols.required("LLVMPositionBuilderAtEnd", as: LLVMPositionBuilderAtEndFn.self)
        let getTerminator = symbols.required("LLVMGetBasicBlockTerminator", as: LLVMGetBasicBlockTerminatorFn.self)
        let buildRet = symbols.required("LLVMBuildRet", as: LLVMBuildRetFn.self)
        let buildBr = symbols.required("LLVMBuildBr", as: LLVMBuildBrFn.self)
        let buildCondBr = symbols.required("LLVMBuildCondBr", as: LLVMBuildCondBrFn.self)
        let buildUnreachable = symbols.required("LLVMBuildUnreachable", as: LLVMBuildUnreachableFn.self)
        let buildAdd = symbols.required("LLVMBuildAdd", as: LLVMBuildBinaryOpFn.self)
        let buildSub = symbols.required("LLVMBuildSub", as: LLVMBuildBinaryOpFn.self)
        let buildMul = symbols.required("LLVMBuildMul", as: LLVMBuildBinaryOpFn.self)
        let buildSDiv = symbols.required("LLVMBuildSDiv", as: LLVMBuildBinaryOpFn.self)
        let buildICmp = symbols.required("LLVMBuildICmp", as: LLVMBuildICmpFn.self)
        let constInt = symbols.required("LLVMConstInt", as: LLVMConstIntFn.self)
        let getDefaultTargetTriple = symbols.required("LLVMGetDefaultTargetTriple", as: LLVMGetDefaultTargetTripleFn.self)
        let getTargetFromTriple = symbols.required("LLVMGetTargetFromTriple", as: LLVMGetTargetFromTripleFn.self)
        let createTargetMachine = symbols.required("LLVMCreateTargetMachine", as: LLVMCreateTargetMachineFn.self)
        let disposeTargetMachine = symbols.required("LLVMDisposeTargetMachine", as: LLVMDisposeTargetMachineFn.self)
        let emitToFile = symbols.required("LLVMTargetMachineEmitToFile", as: LLVMTargetMachineEmitToFileFn.self)
        let createTargetDataLayout = symbols.required("LLVMCreateTargetDataLayout", as: LLVMCreateTargetDataLayoutFn.self)
        let copyStringRepOfTargetData = symbols.required("LLVMCopyStringRepOfTargetData", as: LLVMCopyStringRepOfTargetDataFn.self)
        let disposeTargetData = symbols.required("LLVMDisposeTargetData", as: LLVMDisposeTargetDataFn.self)
        guard let contextCreate, let contextDispose, let moduleCreate, let disposeModule, let printModule,
              let disposeMessage, let setTarget, let setDataLayout, let setLinkage, let setThreadLocal, let int8Type,
              let int64Type, let pointerType, let functionType, let addFunction, let getNamedFunction, let getParam,
              let getUndef, let appendBasicBlock, let createBuilder, let disposeBuilder, let positionBuilder,
              let getTerminator, let buildRet, let buildBr, let buildCondBr, let buildUnreachable, let buildAdd,
              let buildSub, let buildMul, let buildSDiv, let buildICmp, let constInt, let getDefaultTargetTriple,
              let getTargetFromTriple, let createTargetMachine, let disposeTargetMachine, let emitToFile,
              let createTargetDataLayout, let copyStringRepOfTargetData, let disposeTargetData
        else {
            throw MissingRequiredSymbols(names: symbols.missingRequired)
        }

        let buildCall2 = symbols.optional("LLVMBuildCall2", as: LLVMBuildCall2Fn.self)
        let buildCall = symbols.optional("LLVMBuildCall", as: LLVMBuildCallFn.self)

        self.handle = handle
        self.libraryPath = libraryPath
        runPassesFn = symbols.optional("LLVMRunPasses", as: LLVMRunPassesFn.self)
        createPassBuilderOptionsFn = symbols.optional("LLVMCreatePassBuilderOptions", as: LLVMCreatePassBuilderOptionsFn.self)
        disposePassBuilderOptionsFn = symbols.optional("LLVMDisposePassBuilderOptions", as: LLVMDisposePassBuilderOptionsFn.self)
        getErrorMessageFn = symbols.optional("LLVMGetErrorMessage", as: LLVMGetErrorMessageFn.self)
        disposeErrorMessageFn = symbols.optional("LLVMDisposeErrorMessage", as: LLVMDisposeErrorMessageFn.self)
        verifyModuleFn = symbols.optional("LLVMVerifyModule", as: LLVMVerifyModuleFn.self)
        contextCreateFn = contextCreate
        contextDisposeFn = contextDispose
        moduleCreateFn = moduleCreate
        disposeModuleFn = disposeModule
        linkModules2Fn = symbols.optional("LLVMLinkModules2", as: LLVMLinkModules2Fn.self)
        writeBitcodeToFileFn = symbols.optional("LLVMWriteBitcodeToFile", as: LLVMWriteBitcodeToFileFn.self)
        writeBitcodeToMemoryBufferFn = symbols.optional("LLVMWriteBitcodeToMemoryBuffer", as: LLVMWriteBitcodeToMemoryBufferFn.self)
        parseBitcodeInContext2Fn = symbols.optional("LLVMParseBitcodeInContext2", as: LLVMParseBitcodeInContext2Fn.self)
        disposeMemoryBufferFn = symbols.optional("LLVMDisposeMemoryBuffer", as: LLVMDisposeMemoryBufferFn.self)
        printModuleToStringFn = printModule
        disposeMessageFn = disposeMessage
        setTargetFn = setTarget
        setDataLayoutFn = setDataLayout
        setLinkageFn = setLinkage
        setThreadLocalFn = setThreadLocal
        voidTypeFn = symbols.optional("LLVMVoidTypeInContext", as: LLVMVoidTypeInContextFn.self)
        int8TypeInContextFn = int8Type
        int64TypeFn = int64Type
        structTypeInContextFn = symbols.optional("LLVMStructTypeInContext", as: LLVMStructTypeInContextFn.self)
        pointerTypeFn = pointerType
        functionTypeFn = functionType
        addFunctionFn = addFunction
        getNamedFunctionFn = getNamedFunction
        getParamFn = getParam
        getUndefFn = getUndef
        appendBasicBlockFn = appendBasicBlock
        createBuilderFn = createBuilder
        disposeBuilderFn = disposeBuilder
        positionBuilderFn = positionBuilder
        getBasicBlockTerminatorFn = getTerminator
        buildRetFn = buildRet
        buildBrFn = buildBr
        buildCondBrFn = buildCondBr
        buildUnreachableFn = buildUnreachable
        buildAddFn = buildAdd
        buildSubFn = buildSub
        buildMulFn = buildMul
        buildSDivFn = buildSDiv
        buildAndFn = symbols.optional("LLVMBuildAnd", as: LLVMBuildBinaryOpFn.self)
        buildOrFn = symbols.optional("LLVMBuildOr", as: LLVMBuildBinaryOpFn.self)
        buildXorFn = symbols.optional("LLVMBuildXor", as: LLVMBuildBinaryOpFn.self)
        buildShlFn = symbols.optional("LLVMBuildShl", as: LLVMBuildBinaryOpFn.self)
        buildAShrFn = symbols.optional("LLVMBuildAShr", as: LLVMBuildBinaryOpFn.self)
        buildLShrFn = symbols.optional("LLVMBuildLShr", as: LLVMBuildBinaryOpFn.self)
        buildNotFn = symbols.optional("LLVMBuildNot", as: LLVMBuildNotFn.self)
        buildICmpFn = buildICmp
        buildZExtFn = symbols.optional("LLVMBuildZExt", as: LLVMBuildZExtFn.self)
        buildAllocaFn = symbols.optional("LLVMBuildAlloca", as: LLVMBuildAllocaFn.self)
        buildStoreFn = symbols.optional("LLVMBuildStore", as: LLVMBuildStoreFn.self)
        buildLoad2Fn = symbols.optional("LLVMBuildLoad2", as: LLVMBuildLoad2Fn.self)
        buildLoadFn = symbols.optional("LLVMBuildLoad", as: LLVMBuildLoadFn.self)
        buildSelectFn = symbols.optional("LLVMBuildSelect", as: LLVMBuildSelectFn.self)
        buildExtractValueFn = symbols.optional("LLVMBuildExtractValue", as: LLVMBuildExtractValueFn.self)
        buildInsertValueFn = symbols.optional("LLVMBuildInsertValue", as: LLVMBuildInsertValueFn.self)
        typeOfFn = symbols.optional("LLVMTypeOf", as: LLVMTypeOfFn.self)
        getTypeKindFn = symbols.optional("LLVMGetTypeKind", as: LLVMGetTypeKindFn.self)
        buildGlobalStringPtrFn = symbols.optional("LLVMBuildGlobalStringPtr", as: LLVMBuildGlobalStringPtrFn.self)
        buildPtrToIntFn = symbols.optional("LLVMBuildPtrToInt", as: LLVMBuildPtrToIntFn.self)
        buildIntToPtrFn = symbols.optional("LLVMBuildIntToPtr", as: LLVMBuildIntToPtrFn.self)
        buildPointerCastFn = symbols.optional("LLVMBuildPointerCast", as: LLVMBuildPointerCastFn.self)
        buildCall2Fn = buildCall2
        buildCallFn = buildCall
        constIntFn = constInt
        constPointerNullFn = symbols.optional("LLVMConstPointerNull", as: LLVMConstPointerNullFn.self)
        constStructInContextFn = symbols.optional("LLVMConstStructInContext", as: LLVMConstStructInContextFn.self)
        constStringInContextFn = symbols.optional("LLVMConstStringInContext", as: LLVMConstStringInContextFn.self)
        arrayTypeFn = symbols.optional("LLVMArrayType", as: LLVMArrayTypeFn.self)
        setGlobalConstantFn = symbols.optional("LLVMSetGlobalConstant", as: LLVMSetGlobalConstantFn.self)
        setUnnamedAddrFn = symbols.optional("LLVMSetUnnamedAddr", as: LLVMSetUnnamedAddrFn.self)
        buildInBoundsGEP2Fn = symbols.optional("LLVMBuildInBoundsGEP2", as: LLVMBuildInBoundsGEP2Fn.self)
        getDefaultTargetTripleFn = getDefaultTargetTriple
        getTargetFromTripleFn = getTargetFromTriple
        createTargetMachineFn = createTargetMachine
        disposeTargetMachineFn = disposeTargetMachine
        emitToFileFn = emitToFile
        createTargetDataLayoutFn = createTargetDataLayout
        copyStringRepOfTargetDataFn = copyStringRepOfTargetData
        disposeTargetDataFn = disposeTargetData
        initializeX86TargetInfoFn = symbols.optional("LLVMInitializeX86TargetInfo", as: LLVMInitializeTargetFn.self)
        initializeX86TargetFn = symbols.optional("LLVMInitializeX86Target", as: LLVMInitializeTargetFn.self)
        initializeX86TargetMCFn = symbols.optional("LLVMInitializeX86TargetMC", as: LLVMInitializeTargetFn.self)
        initializeX86AsmPrinterFn = symbols.optional("LLVMInitializeX86AsmPrinter", as: LLVMInitializeTargetFn.self)
        initializeAArch64TargetInfoFn = symbols.optional("LLVMInitializeAArch64TargetInfo", as: LLVMInitializeTargetFn.self)
        initializeAArch64TargetFn = symbols.optional("LLVMInitializeAArch64Target", as: LLVMInitializeTargetFn.self)
        initializeAArch64TargetMCFn = symbols.optional("LLVMInitializeAArch64TargetMC", as: LLVMInitializeTargetFn.self)
        initializeAArch64AsmPrinterFn = symbols.optional("LLVMInitializeAArch64AsmPrinter", as: LLVMInitializeTargetFn.self)
        initializeWebAssemblyTargetInfoFn = symbols.optional("LLVMInitializeWebAssemblyTargetInfo", as: LLVMInitializeTargetFn.self)
        initializeWebAssemblyTargetFn = symbols.optional("LLVMInitializeWebAssemblyTarget", as: LLVMInitializeTargetFn.self)
        initializeWebAssemblyTargetMCFn = symbols.optional("LLVMInitializeWebAssemblyTargetMC", as: LLVMInitializeTargetFn.self)
        initializeWebAssemblyAsmPrinterFn = symbols.optional("LLVMInitializeWebAssemblyAsmPrinter", as: LLVMInitializeTargetFn.self)
        addGlobalFn = symbols.optional("LLVMAddGlobal", as: LLVMAddGlobalFn.self)
        setInitializerFn = symbols.optional("LLVMSetInitializer", as: LLVMSetInitializerFn.self)
        positionBuilderBeforeFn = symbols.optional("LLVMPositionBuilderBefore", as: LLVMPositionBuilderBeforeFn.self)
        getFirstInstructionFn = symbols.optional("LLVMGetFirstInstruction", as: LLVMGetFirstInstructionFn.self)
        createDIBuilderFn = symbols.optional("LLVMCreateDIBuilder", as: LLVMCreateDIBuilderFn.self)
        disposeDIBuilderFn = symbols.optional("LLVMDisposeDIBuilder", as: LLVMDisposeDIBuilderFn.self)
        diBuilderFinalizeFn = symbols.optional("LLVMDIBuilderFinalize", as: LLVMDIBuilderFinalizeFn.self)
        diBuilderCreateFileFn = symbols.optional("LLVMDIBuilderCreateFile", as: LLVMDIBuilderCreateFileFn.self)
        diBuilderCreateCompileUnitFn = symbols.optional("LLVMDIBuilderCreateCompileUnit", as: LLVMDIBuilderCreateCompileUnitFn.self)
        diBuilderCreateSubroutineTypeFn = symbols.optional("LLVMDIBuilderCreateSubroutineType", as: LLVMDIBuilderCreateSubroutineTypeFn.self)
        diBuilderCreateFunctionFn = symbols.optional("LLVMDIBuilderCreateFunction", as: LLVMDIBuilderCreateFunctionFn.self)
        setSubprogramFn = symbols.optional("LLVMSetSubprogram", as: LLVMSetSubprogramFn.self)
        addModuleFlagFn = symbols.optional("LLVMAddModuleFlag", as: LLVMAddModuleFlagFn.self)
        valueAsMetadataFn = symbols.optional("LLVMValueAsMetadata", as: LLVMValueAsMetadataFn.self)
        int32TypeFn = symbols.optional("LLVMInt32TypeInContext", as: LLVMInt32TypeInContextFn.self)
        setCurrentDebugLocation2Fn = symbols.optional("LLVMSetCurrentDebugLocation2", as: LLVMSetCurrentDebugLocation2Fn.self)
        diBuilderCreateDebugLocationFn = symbols.optional("LLVMDIBuilderCreateDebugLocation", as: LLVMDIBuilderCreateDebugLocationFn.self)
        diBuilderCreateBasicTypeFn = symbols.optional("LLVMDIBuilderCreateBasicType", as: LLVMDIBuilderCreateBasicTypeFn.self)
        diBuilderCreateParameterVariableFn = symbols.optional("LLVMDIBuilderCreateParameterVariable", as: LLVMDIBuilderCreateParameterVariableFn.self)
        diBuilderCreateAutoVariableFn = symbols.optional("LLVMDIBuilderCreateAutoVariable", as: LLVMDIBuilderCreateAutoVariableFn.self)
        diBuilderInsertDeclareAtEndFn = symbols.optional("LLVMDIBuilderInsertDeclareAtEnd", as: LLVMDIBuilderInsertDeclareAtEndFn.self)
        diBuilderCreateExpressionFn = symbols.optional("LLVMDIBuilderCreateExpression", as: LLVMDIBuilderCreateExpressionFn.self)
    }

    deinit {
        dlclose(handle)
    }
}
