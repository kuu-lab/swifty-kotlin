import ParserProofs.Runtime.ClosureCapturePlan
import ParserProofs.Runtime.CharacterLiteralRecovery
import ParserProofs.Runtime.BacktickedIdentifier
import ParserProofs.Runtime.LexerTrivia
import ParserProofs.Runtime.BoxingDecision
import ParserProofs.Runtime.MethodUpperBoundSets
import ParserProofs.Runtime.MethodTypeParameterBounds
import ParserProofs.Runtime.SuppressionRange
import ParserProofs.Runtime.LocalSlotAllocation
import ParserProofs.Runtime.ClosureWritesPreserve
import ParserProofs.Runtime.FunctionSubtype
import ParserProofs.Runtime.MaxStackBound
import ParserProofs.Runtime.SpillSlotLayout
import ParserProofs.Runtime.LoopExitInitialization
import ParserProofs.Runtime.ExceptionGuard
import ParserProofs.Runtime.InlineThrowRoute
import ParserProofs.Runtime.FlatStringArgument
import ParserProofs.Runtime.LabeledLambdaBinding
import ParserProofs.Runtime.TypeAliasCycles
import ParserProofs.Runtime.KIRLabelVerification
import ParserProofs.Runtime.ProtoVarint
import ParserProofs.Runtime.IntegerLiteral
import ParserProofs.Runtime.LambdaBodyPlanStatement
import ParserProofs.Runtime.LambdaBodyPlanBlock
import ParserProofs.Runtime.LambdaBodyRanges
import ParserProofs.Runtime.LambdaDestructuringClose
import ParserProofs.Runtime.LambdaDestructuring
import ParserProofs.Runtime.LambdaParamSegment
import ParserProofs.Runtime.ControlFlowBlocks
import ParserProofs.Runtime.KlibIrIndex
import ParserProofs.Runtime.KlibUVarint
import ParserProofs.Runtime.KlibBinaryEncoding
import ParserProofs.Runtime.ProtoFixed32
import ParserProofs.Runtime.JVMBranchPatch
import ParserProofs.Runtime.ProjectionComposition
import ParserProofs.Runtime.IndexedAccessControl
import ParserProofs.Runtime.DeclarationVisibilityPlan
import ParserProofs.Runtime.ComposeMaskPlan
import ParserProofs.Runtime.LEB128Unsigned
import ParserProofs.Runtime.LEB128Signed
import ParserProofs.Runtime.DefaultMaskLayout
import ParserProofs.Runtime.VerificationTypeTag
import ParserProofs.Runtime.ValueClassCarrier
import ParserProofs.Runtime.SuspendArgumentReshape
import ParserProofs.Runtime.AdaptedReferenceRouting
import ParserProofs.Runtime.GCFrameExit
import ParserProofs.Runtime.CoroutineReachabilityScan
import ParserProofs.Runtime.FreshFlowOwnership
import ParserProofs.Runtime.GCRootClearanceScan
import ParserProofs.Runtime.ConstantIntegerArithmetic
import ParserProofs.Runtime.InlineExpansionBudget
import ParserProofs.Runtime.WasmControlFlowIntervalsScan
import ParserProofs.Runtime.WasmTypeImportFunctionScan
import ParserProofs.Runtime.PropertyAccessorSlotsScan
import ParserProofs.Runtime.StackMapFramesScan
import ParserProofs.Runtime.JVMClassSignatureScan
import ParserProofs.Runtime.DoWhileScan
import ParserProofs.Runtime.EnumHeaderScan
import ParserProofs.Runtime.NamedTypeScan
import ParserProofs.Runtime.InlineAccessorScan
import ParserProofs.Runtime.ObjectAccessorScan
import ParserProofs.Runtime.InlineBodyScan
import ParserProofs.Runtime.ContextParamsScan
import ParserProofs.Runtime.MangledTypeParameterIDs
import ParserProofs.Runtime.JvmOverloadsPlan
import ParserProofs.Runtime.MetroQualifierKey
import ParserProofs.Runtime.ErasedBridgeChecks
import ParserProofs.Runtime.IntroducedAtPlans
import ParserProofs.Runtime.ComparableCharComponents
import ParserProofs.Runtime.DeprecationSeverity
import ParserProofs.Runtime.OptInFirstDiagnostics
import ParserProofs.Runtime.InterpreterGraph
import ParserProofs.Runtime.EntryPointSelection
import ParserProofs.Runtime.IntroducedAtVersion
import ParserProofs.Runtime.PluginOptions
import ParserProofs.Runtime.LombokPropertySelection
import ParserProofs.Runtime.FingerprintIDNormalization
import ParserProofs.Runtime.AnnotationMemberType
import ParserProofs.Runtime.ReflectionMetadataSerialization
import ParserProofs.Runtime.AllOpenSelection
import ParserProofs.Runtime.LinkerArgumentTokenize
import ParserProofs.Runtime.AnonymousFunctionStart
import ParserProofs.Runtime.BlockCommentScan
import ParserProofs.Runtime.CRC32
import ParserProofs.Runtime.CatchParameter
import ParserProofs.Runtime.ContinuationBoundary
import ParserProofs.Runtime.DoBodyScan
import ParserProofs.Runtime.ExplicitTypeArgsScan
import ParserProofs.Runtime.ForHeaderBoundary
import ParserProofs.Runtime.FunctionTypeCallableReceiver
import ParserProofs.Runtime.InnermostExpr
import ParserProofs.Runtime.JSONRPCFrame
import ParserProofs.Runtime.JavaProperties
import ParserProofs.Runtime.KlibCompatibility
import ParserProofs.Runtime.KlibFunctionTypeShape
import ParserProofs.Runtime.KlibWobblyTF8
import ParserProofs.Runtime.LSPEditRangeConst
import ParserProofs.Runtime.LSPEditRangeOverride
import ParserProofs.Runtime.LayoutKeySlots
import ParserProofs.Runtime.ManifestWrap
import ParserProofs.Runtime.PostfixDispatch
import ParserProofs.Runtime.PrefixUnaryDispatch
import ParserProofs.Runtime.ProtoFields
import ParserProofs.Runtime.RawStringQuoteRun
import ParserProofs.Runtime.SerializerMask
import ParserProofs.Runtime.StatementKind
import ParserProofs.Runtime.StatementRanges
import ParserProofs.Runtime.StringBodyScan
import ParserProofs.Runtime.TailScan
import ParserProofs.Runtime.TemplateScan
import ParserProofs.Runtime.TrailingLambdaAcceptance
import ParserProofs.Runtime.TryHandlerDecision
import ParserProofs.Runtime.TypeArgumentsEnd
import ParserProofs.Runtime.UnclosedStatementDelimiter
import ParserProofs.Runtime.WhenBranchBodyEnd
import ParserProofs.Runtime.WhenBranchHeader
import ParserProofs.Runtime.XMLEntity
import ParserProofs.Runtime.ASTModifiers
import ParserProofs.Runtime.ConstructorDelegation
import ParserProofs.Runtime.DeflateHuffman
import ParserProofs.Runtime.ExternalCalleeEntryKey
import ParserProofs.Runtime.FinallyCleanupPlan
import ParserProofs.Runtime.InterfaceMethodSelection
import ParserProofs.Runtime.SignatureVariancePrefix
import ParserProofs.Runtime.BlockNormalization
import ParserProofs.Runtime.JVMNameHash
import ParserProofs.Runtime.CompactMetadataIndex
import ParserProofs.Runtime.InlineExprAliasResolution
import ParserProofs.Runtime.WasmTableSlots
import ParserProofs.Runtime.WasmLocalSlots
import ParserProofs.Runtime.NativeNameMangling
import ParserProofs.Runtime.LinkerForceLoadPlan
import ParserProofs.Runtime.InlineRecursiveCallees
import ParserProofs.Runtime.InlineMandatoryExpansion
import ParserProofs.Runtime.DeclarationReferenceEdges
import ParserProofs.Runtime.ConstraintBoundInsert
import ParserProofs.Runtime.StdlibPackageInclusion
import ParserProofs.Runtime.AndroidSDKVersion
import ParserProofs.Runtime.DeclarationInvalidation
import ParserProofs.Runtime.TopLevelFunctionReachability
import ParserProofs.Runtime.ObjectLiteralMemberRanges
import ParserProofs.Runtime.MavenVersion
import ParserProofs.Runtime.DependencyRecompilation
import ParserProofs.Runtime.KlibLambdaCaptures
import ParserProofs.Runtime.MavenManagedVersions
import ParserProofs.Runtime.MavenPOMExpansion
import ParserProofs.Runtime.MavenRequests
import ParserProofs.Runtime.VirtualCallPlan
import ParserProofs.Runtime.KIRReadInput
import ParserProofs.Runtime.ExternalPhysicalSignature
import ParserProofs.Runtime.InlineLabelRelocation
import ParserProofs.Runtime.SignatureClassRefs
import ParserProofs.Runtime.GCRootFramePlan
import ParserProofs.Runtime.KlibDynamicCodeLengths
import ParserProofs.Runtime.KlibOverlapCopy
import ParserProofs.Runtime.KlibStoredBlock
import ParserProofs.Runtime.KotlinMetadata
import ParserProofs.Runtime.LocalDestructuring
import ParserProofs.Runtime.RuntimeVariant
import ParserProofs.Runtime.SerializerProperties
import ParserProofs.Runtime.SourceLineStarts
import ParserProofs.Runtime.StdlibTemplate
import ParserProofs.Runtime.TestInheritance
import ParserProofs.Runtime.WhenCoverage
namespace ParserProofs.Runtime.TypedDispatch
set_option maxHeartbeats 0
@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (ctx : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit
@[export kswiftk_typed_compute]
def compute (ctx : USize) (size : UInt64) : IO UInt64 := do
  match readWord ctx 0 with
  | 1294062907229134177 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.ClosureCapturePlan.run {
        captureCount := (readWord ctx (1 + i * 2 + 0).toUInt64)
        captureIndex := (readWord ctx (1 + i * 2 + 1).toUInt64)
      }
      writeWord ctx (i * 3 + 0).toUInt64 result.slotCount
      writeWord ctx (i * 3 + 1).toUInt64 result.fieldOffset
      writeWord ctx (i * 3 + 2).toUInt64 (if result.valid then 1 else 0)
    return (count * 3).toUInt64
  | 14222732957695217171 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.CharacterLiteralRecovery.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.consumed
    writeWord ctx (1 : UInt64) result.closed.toUInt64
    return (2 : UInt64)
  | 16870875517430478101 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.BacktickedIdentifier.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.endOffset
    writeWord ctx (1 : UInt64) result.needsDiagnostic.toUInt64
    return (2 : UInt64)
  | 15709737217319429540 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.LexerTrivia.run {
      bytes := byteArray
      start := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.endOffset
    writeWord ctx (1 : UInt64) result.kind.toUInt64
    return (2 : UInt64)
  | 16804026629742304917 =>
    if (size.toNat - 1) % 6 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 6
    for i in [0:count] do
      let result := ParserProofs.Runtime.BoxingDecision.run {
        sourceCategory := (readWord ctx (1 + i * 6 + 0).toUInt64).toNat
        sourcePrimitive := (readWord ctx (1 + i * 6 + 1).toUInt64).toNat
        targetIsPrimitiveNonNull := ((readWord ctx (1 + i * 6 + 2).toUInt64) == 1)
        targetPrimitive := (readWord ctx (1 + i * 6 + 3).toUInt64).toNat
        targetIsPrimitiveNullable := ((readWord ctx (1 + i * 6 + 4).toUInt64) == 1)
        targetIsNonNullStringStruct := ((readWord ctx (1 + i * 6 + 5).toUInt64) == 1)
      }
      writeWord ctx (i * 2 + 0).toUInt64 (if result.unbox then 1 else 0)
      writeWord ctx (i * 2 + 1).toUInt64 (if result.boxForCopy then 1 else 0)
    return (count * 2).toUInt64
  | 345967369388628441 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MethodUpperBoundSets.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.matched.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 8762642886675331088 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MethodTypeParameterBounds.run {
      words := byteArray
      binderCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      classBinderCount := (readWord ctx (2 + packedWords + 1).toUInt64)
      defaultBound := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    writeWord ctx (0 : UInt64) (if result.valid then 1 else 0)
    let outCount := result.bounds.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.bounds.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 17052541033665175041 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.SuppressionRange.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.suppressed.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 5849262259798153089 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.LocalSlotAllocation.run {
        nextSlot := (readWord ctx (1 + i * 2 + 0).toUInt64)
        width := (readWord ctx (1 + i * 2 + 1).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.next
    return (count * 1).toUInt64
  | 15545482074951423740 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ClosureWritesPreserve.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.preserve.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 16326184891845560551 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.FunctionSubtype.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.accepted.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 2986402764778945864 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MaxStackBound.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.requirement
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 16472874716453999839 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.SpillSlotLayout.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.slots.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.slots.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 8348370860810269784 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LoopExitInitialization.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.confirmed.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 10823673108182649471 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ExceptionGuard.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 5893828295119246019 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineThrowRoute.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.actions.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.actions.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11232821174509915809 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.FlatStringArgument.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 14403812676728744935 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LabeledLambdaBinding.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.binds.toUInt64
    writeWord ctx (1 : UInt64) result.valid.toUInt64
    return (2 : UInt64)
  | 13830894723004922954 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.TypeAliasCycles.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.cyclic.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.cyclic.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11037578596896942424 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KIRLabelVerification.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.failures.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.failures.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 4512014057383992475 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ProtoVarint.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.outcome.toUInt64
    writeWord ctx (1 : UInt64) result.consumed
    writeWord ctx (2 : UInt64) result.value
    return (3 : UInt64)
  | 17311552618003623356 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.IntegerLiteral.run {
      bytes := byteArray
      kind := (readWord ctx (2 + packedWords + 0).toUInt64).toUInt8
    }
    writeWord ctx (0 : UInt64) result.outcome.toUInt64
    writeWord ctx (1 : UInt64) result.bits
    return (2 : UInt64)
  | 7287165317301730202 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.LambdaBodyPlanStatement.run {
      bytes := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 1109888659837467762 =>
    if (size.toNat - 1) % 5 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 5
    for i in [0:count] do
      let result := ParserProofs.Runtime.LambdaBodyPlanBlock.run {
        rangeCount := (readWord ctx (1 + i * 5 + 0).toUInt64)
        statementCount := (readWord ctx (1 + i * 5 + 1).toUInt64)
        hasStatementOnly := (readWord ctx (1 + i * 5 + 2).toUInt64).toUInt8
        firstRangeAtZero := (readWord ctx (1 + i * 5 + 3).toUInt64).toUInt8
        firstPlainExpression := (readWord ctx (1 + i * 5 + 4).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.action.toUInt64
    return (count * 1).toUInt64
  | 6116241429627070565 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LambdaBodyRanges.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 3503495807558582278 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LambdaDestructuringClose.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 18197023041187162046 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LambdaDestructuring.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 3418057007006831410 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LambdaParamSegment.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 12643035627050710322 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ControlFlowBlocks.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 8072820372479788234 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibIrIndex.run {
      words := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 4059520099265529508 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.KlibUVarint.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.outcome.toUInt64
    writeWord ctx (1 : UInt64) result.consumed
    writeWord ctx (2 : UInt64) result.value.toUInt64
    return (3 : UInt64)
  | 6046108913638086756 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.KlibBinaryEncoding.run {
        code := (readWord ctx (1 + i * 2 + 0).toUInt64)
        usesZigZag := (readWord ctx (1 + i * 2 + 1).toUInt64).toUInt8
      }
      writeWord ctx (i * 7 + 0).toUInt64 result.first
      writeWord ctx (i * 7 + 1).toUInt64 result.second
      writeWord ctx (i * 7 + 2).toUInt64 result.start
      writeWord ctx (i * 7 + 3).toUInt64 result.finish
      writeWord ctx (i * 7 + 4).toUInt64 result.projectionIsStar
      writeWord ctx (i * 7 + 5).toUInt64 result.projectionOrdinal
      writeWord ctx (i * 7 + 6).toUInt64 result.projectionTypeIndex
    return (count * 7).toUInt64
  | 6805157903309526678 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ProtoFixed32.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) (if result.success then 1 else 0)
    writeWord ctx (1 : UInt64) result.consumed.toUInt64
    writeWord ctx (2 : UInt64) result.value.toUInt64
    return (3 : UInt64)
  | 12930696519606037797 =>
    if (size.toNat - 1) % 4 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 4
    for i in [0:count] do
      let result := ParserProofs.Runtime.JVMBranchPatch.run {
        codeSize := (readWord ctx (1 + i * 4 + 0).toUInt64)
        opcodePC := (readWord ctx (1 + i * 4 + 1).toUInt64)
        targetPC := (readWord ctx (1 + i * 4 + 2).toUInt64)
        wide := (readWord ctx (1 + i * 4 + 3).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.operand
    return (count * 1).toUInt64
  | 182606473874823794 =>
    if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 1
    for i in [0:count] do
      let result := ParserProofs.Runtime.ProjectionComposition.run {
        unused := (readWord ctx (1 + i * 1 + 0).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.table
    return (count * 1).toUInt64
  | 12334117907138675854 =>
    if (size.toNat - 1) % 5 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 5
    for i in [0:count] do
      let result := ParserProofs.Runtime.IndexedAccessControl.run {
        stage := (readWord ctx (1 + i * 5 + 0).toUInt64).toUInt8
        atClose := (readWord ctx (1 + i * 5 + 1).toUInt64).toUInt8
        atComma := (readWord ctx (1 + i * 5 + 2).toUInt64).toUInt8
        parseSucceeded := (readWord ctx (1 + i * 5 + 3).toUInt64).toUInt8
        hasIndices := (readWord ctx (1 + i * 5 + 4).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.packed
    return (count * 1).toUInt64
  | 17721492685737159837 =>
    if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 1
    for i in [0:count] do
      let result := ParserProofs.Runtime.DeclarationVisibilityPlan.run {
        mask := (readWord ctx (1 + i * 1 + 0).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.packed
    return (count * 1).toUInt64
  | 4776138465240879231 =>
    if (size.toNat - 1) % 3 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 3
    for i in [0:count] do
      let result := ParserProofs.Runtime.ComposeMaskPlan.run {
        paramCount := (readWord ctx (1 + i * 3 + 0).toUInt64)
        hasDefault := (readWord ctx (1 + i * 3 + 1).toUInt64).toUInt8
        maskCount := (readWord ctx (1 + i * 3 + 2).toUInt64)
      }
      writeWord ctx (i * 3 + 0).toUInt64 result.valid.toUInt64
      writeWord ctx (i * 3 + 1).toUInt64 result.changes
      writeWord ctx (i * 3 + 2).toUInt64 result.defaults
    return (count * 3).toUInt64
  | 16968313062170967476 =>
    if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 1
    for i in [0:count] do
      let result := ParserProofs.Runtime.LEB128Unsigned.run {
        value := (readWord ctx (1 + i * 1 + 0).toUInt64)
      }
      writeWord ctx (i * 11 + 0).toUInt64 result.b0
      writeWord ctx (i * 11 + 1).toUInt64 result.b1
      writeWord ctx (i * 11 + 2).toUInt64 result.b2
      writeWord ctx (i * 11 + 3).toUInt64 result.b3
      writeWord ctx (i * 11 + 4).toUInt64 result.b4
      writeWord ctx (i * 11 + 5).toUInt64 result.b5
      writeWord ctx (i * 11 + 6).toUInt64 result.b6
      writeWord ctx (i * 11 + 7).toUInt64 result.b7
      writeWord ctx (i * 11 + 8).toUInt64 result.b8
      writeWord ctx (i * 11 + 9).toUInt64 result.b9
      writeWord ctx (i * 11 + 10).toUInt64 result.count
    return (count * 11).toUInt64
  | 12897882972493653605 =>
    if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 1
    for i in [0:count] do
      let result := ParserProofs.Runtime.LEB128Signed.run {
        bits := (readWord ctx (1 + i * 1 + 0).toUInt64)
      }
      writeWord ctx (i * 11 + 0).toUInt64 result.b0
      writeWord ctx (i * 11 + 1).toUInt64 result.b1
      writeWord ctx (i * 11 + 2).toUInt64 result.b2
      writeWord ctx (i * 11 + 3).toUInt64 result.b3
      writeWord ctx (i * 11 + 4).toUInt64 result.b4
      writeWord ctx (i * 11 + 5).toUInt64 result.b5
      writeWord ctx (i * 11 + 6).toUInt64 result.b6
      writeWord ctx (i * 11 + 7).toUInt64 result.b7
      writeWord ctx (i * 11 + 8).toUInt64 result.b8
      writeWord ctx (i * 11 + 9).toUInt64 result.b9
      writeWord ctx (i * 11 + 10).toUInt64 result.count
    return (count * 11).toUInt64
  | 16809554280500871807 =>
    if size.toNat != 1 + 2 then return 0xffffffffffffffff
    let result := ParserProofs.Runtime.DefaultMaskLayout.run {
      paramCount := (readWord ctx (1 + 0).toUInt64)
      layoutCount := (readWord ctx (1 + 1).toUInt64)
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 14382438247092984508 =>
    if (size.toNat - 1) % 4 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 4
    for i in [0:count] do
      let result := ParserProofs.Runtime.VerificationTypeTag.run {
        isHandlerSlot := (readWord ctx (1 + i * 4 + 0).toUInt64).toUInt8
        uninitializedCell := (readWord ctx (1 + i * 4 + 1).toUInt64)
        isThis := (readWord ctx (1 + i * 4 + 2).toUInt64).toUInt8
        kindCell := (readWord ctx (1 + i * 4 + 3).toUInt64)
      }
      writeWord ctx (i * 2 + 0).toUInt64 result.tag
      writeWord ctx (i * 2 + 1).toUInt64 result.aux
    return (count * 2).toUInt64
  | 9920228075447826070 =>
    if (size.toNat - 1) % 3 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 3
    for i in [0:count] do
      let result := ParserProofs.Runtime.ValueClassCarrier.run {
        nullable := (readWord ctx (1 + i * 3 + 0).toUInt64).toUInt8
        underlyingIsReference := (readWord ctx (1 + i * 3 + 1).toUInt64).toUInt8
        underlyingIsNullable := (readWord ctx (1 + i * 3 + 2).toUInt64).toUInt8
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.code
    return (count * 1).toUInt64
  | 1465266273601132497 =>
    if size.toNat != 1 + 2 then return 0xffffffffffffffff
    let result := ParserProofs.Runtime.SuspendArgumentReshape.run {
      argCount := (readWord ctx (1 + 0).toUInt64)
      masks := (readWord ctx (1 + 1).toUInt64)
    }
    let outCount := result.indices.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.indices.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 4632581626650194045 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.AdaptedReferenceRouting.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.routes.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.routes.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 9190388684566313210 =>
    if size.toNat != 1 + 3 then return 0xffffffffffffffff
    let result := ParserProofs.Runtime.GCFrameExit.run {
      rootFrameInstalled := (readWord ctx (1 + 0).toUInt64).toUInt8
      handoffReturn := (readWord ctx (1 + 1).toUInt64).toUInt8
      exceptional := (readWord ctx (1 + 2).toUInt64).toUInt8
    }
    writeWord ctx (0 : UInt64) result.exitCount
    writeWord ctx (1 : UInt64) result.handoffPending.toUInt64
    let outCount := result.events.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.events.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 4303118205301977077 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.CoroutineReachabilityScan.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.order.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.order.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 12448573159248661856 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.FreshFlowOwnership.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.functions.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.functions.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 6526750172027351032 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.GCRootClearanceScan.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.plan.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.plan.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 10771543634227364679 =>
    if (size.toNat - 1) % 4 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 4
    for i in [0:count] do
      let result := ParserProofs.Runtime.ConstantIntegerArithmetic.run {
        widthCode := (readWord ctx (1 + i * 4 + 0).toUInt64).toUInt8
        opCode := (readWord ctx (1 + i * 4 + 1).toUInt64).toUInt8
        lhs := (readWord ctx (1 + i * 4 + 2).toUInt64)
        rhs := (readWord ctx (1 + i * 4 + 3).toUInt64)
      }
      writeWord ctx (i * 2 + 0).toUInt64 result.valid.toUInt64
      writeWord ctx (i * 2 + 1).toUInt64 result.value
    return (count * 2).toUInt64
  | 15228766566595348770 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineExpansionBudget.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 138207344957605903 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WasmControlFlowIntervalsScan.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 3932378943695951840 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WasmTypeImportFunctionScan.run {
      words := byteArray
      sectionID := (readWord ctx (2 + packedWords + 0).toUInt64).toUInt8
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.bytes.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.bytes.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11832405168233213330 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.PropertyAccessorSlotsScan.run {
      values := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 13880741780360779189 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StackMapFramesScan.run {
      pcs := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 17940427228140854148 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.JVMClassSignatureScan.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid.toUInt64
    let outCount := result.spans.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.spans.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 8159048640086741376 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DoWhileScan.run {
      tokens := byteArray
      startIndex := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.encoded
    return (1 : UInt64)
  | 2405547649894285522 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.EnumHeaderScan.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.bodyFound.toUInt64
    writeWord ctx (1 : UInt64) result.index
    return (2 : UInt64)
  | 18348698888876936725 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.NamedTypeScan.run {
      pairs := byteArray
    }
    writeWord ctx (0 : UInt64) result.success.toUInt64
    writeWord ctx (1 : UInt64) result.consumed
    writeWord ctx (2 : UInt64) result.nullable.toUInt64
    writeWord ctx (3 : UInt64) result.segments
    return (4 : UInt64)
  | 7491024883668192756 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineAccessorScan.run {
      tokens := byteArray
      sibling := (readWord ctx (2 + packedWords + 0).toUInt64).toUInt8
    }
    writeWord ctx (0 : UInt64) result.position
    return (1 : UInt64)
  | 3236807803844973920 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ObjectAccessorScan.run {
      tokens := byteArray
      startIndex := (readWord ctx (2 + packedWords + 0).toUInt64)
      allowIncomplete := (readWord ctx (2 + packedWords + 1).toUInt64).toUInt8
    }
    writeWord ctx (0 : UInt64) result.position
    return (1 : UInt64)
  | 3139977521502276204 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineBodyScan.run {
      words := byteArray
      flags := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.consumed
    return (1 : UInt64)
  | 10346090222278497750 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ContextParamsScan.run {
      tokens := byteArray
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 1298536050020693771 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.MangledTypeParameterIDs.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 10089655275913813761 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.JvmOverloadsPlan.run {
      bytes := byteArray
      parameterCount := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 181598225460661376 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.MetroQualifierKey.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 11133429230300298603 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ErasedBridgeChecks.run {
      bytes := byteArray
      nodeCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      startRaw := (readWord ctx (2 + packedWords + 1).toUInt64)
      mode := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 17369894736282960507 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.IntroducedAtPlans.run {
      bytes := byteArray
      parameterCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      versionCount := (readWord ctx (2 + packedWords + 1).toUInt64)
      hasJvmOverloads := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 5725094308085006713 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ComparableCharComponents.run {
      bytes := byteArray
      candidateCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      edgeCount := (readWord ctx (2 + packedWords + 1).toUInt64)
      badCount := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 17475751234448686791 =>
    if size.toNat != 1 + 6 then return 0xffffffffffffffff
    let result := ParserProofs.Runtime.DeprecationSeverity.run {
      apiVersion := (readWord ctx (1 + 0).toUInt64)
      explicitLevel := (readWord ctx (1 + 1).toUInt64)
      thresholdsPresent := (readWord ctx (1 + 2).toUInt64)
      warningSince := (readWord ctx (1 + 3).toUInt64)
      errorSince := (readWord ctx (1 + 4).toUInt64)
      hiddenSince := (readWord ctx (1 + 5).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 7533346091423418855 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.OptInFirstDiagnostics.run {
      bytes := byteArray
      requirementCount := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 780433323971533884 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.InterpreterGraph.run {
      bytes := byteArray
      functionCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      entryIndex := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 16717103165025579330 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.EntryPointSelection.run {
      bytes := byteArray
      hasExplicit := (readWord ctx (2 + packedWords + 0).toUInt64)
      candidateCount := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 13349461975393858628 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.IntroducedAtVersion.run {
      bytes := byteArray
      leftLength := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 18186418062207522707 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.PluginOptions.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 10552698999520536290 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.LombokPropertySelection.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 9165971876522533824 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.FingerprintIDNormalization.run {
      bytes := byteArray
      exprCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      labelCount := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 1166553164766236722 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.AnnotationMemberType.run {
      bytes := byteArray
      nodeCount := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 644319983633374454 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ReflectionMetadataSerialization.run {
      bytes := byteArray
      recordCount := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 10217733514112187720 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.AllOpenSelection.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 16989377432427935423 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.LinkerArgumentTokenize.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 1895075383454800444 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.AnonymousFunctionStart.run {
      tokens := byteArray
    }
    writeWord ctx (0 : UInt64) (if result.accepted then 1 else 0)
    return (1 : UInt64)
  | 2955394942127453546 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.BlockCommentScan.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) (if result.terminated then 1 else 0)
    writeWord ctx (1 : UInt64) result.consumed
    return (2 : UInt64)
  | 6744305272216236012 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.CRC32.run {
      bytes := byteArray
      checksum := (readWord ctx (2 + packedWords + 0).toUInt64).toUInt32
    }
    writeWord ctx (0 : UInt64) result.checksum
    return (1 : UInt64)
  | 5884842517625818279 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.CatchParameter.run {
      tokens := byteArray
      annotationWidth := (readWord ctx (2 + packedWords + 0).toUInt64)
      typeWidth := (readWord ctx (2 + packedWords + 1).toUInt64)
      typeSuccess := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    writeWord ctx (0 : UInt64) (if result.hasOpenParen then 1 else 0)
    writeWord ctx (1 : UInt64) (if result.namePresent then 1 else 0)
    writeWord ctx (2 : UInt64) (if result.colonPresent then 1 else 0)
    writeWord ctx (3 : UInt64) (if result.diagDeclare then 1 else 0)
    writeWord ctx (4 : UInt64) (if result.diagExpectColon then 1 else 0)
    writeWord ctx (5 : UInt64) (if result.diagExpectType then 1 else 0)
    writeWord ctx (6 : UInt64) (if result.diagExpectClose then 1 else 0)
    writeWord ctx (7 : UInt64) result.consumed
    return (8 : UInt64)
  | 8027504259269846367 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ContinuationBoundary.run {
      prevClasses := byteArray
      nextFirst := (readWord ctx (2 + packedWords + 0).toUInt64)
      nextSecond := (readWord ctx (2 + packedWords + 1).toUInt64)
      oracle := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    writeWord ctx (0 : UInt64) (if result.decision then 1 else 0)
    return (1 : UInt64)
  | 10114066583875911189 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DoBodyScan.run {
      tokens := byteArray
    }
    writeWord ctx (0 : UInt64) result.consumed
    return (1 : UInt64)
  | 12242028661670786765 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ExplicitTypeArgsScan.run {
      tokens := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.consumed
    let outCount := result.positions.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.positions.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 4653884612121239021 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ForHeaderBoundary.run {
      tokens := byteArray
    }
    writeWord ctx (0 : UInt64) result.stopCode
    writeWord ctx (1 : UInt64) result.stopOffset
    let outCount := result.commas.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.commas.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 14177750914958309874 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.FunctionTypeCallableReceiver.run {
      tokens := byteArray
    }
    writeWord ctx (0 : UInt64) (if result.matched then 1 else 0)
    writeWord ctx (1 : UInt64) result.closeIndex
    return (2 : UInt64)
  | 1555798876263869849 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InnermostExpr.run {
      entries := byteArray
      offset := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.exprID
    return (2 : UInt64)
  | 17526751765135361781 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.JSONRPCFrame.run {
      bytes := byteArray
      maxBody := (readWord ctx (2 + packedWords + 0).toUInt64)
      maxHeader := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.action
    writeWord ctx (1 : UInt64) result.first
    writeWord ctx (2 : UInt64) result.second
    writeWord ctx (3 : UInt64) result.third
    return (4 : UInt64)
  | 7459984761685964769 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.JavaProperties.run {
      units := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 14608468946234447958 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibCompatibility.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.reason
    return (2 : UInt64)
  | 7954474842283596035 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibFunctionTypeShape.run {
      units := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.arity
    writeWord ctx (2 : UInt64) result.isSuspend
    return (3 : UInt64)
  | 7495898853030068315 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibWobblyTF8.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    let outCount := result.units.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.units.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 14069052550029808533 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LSPEditRangeConst.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.first
    writeWord ctx (2 : UInt64) result.second
    return (3 : UInt64)
  | 1964331844474156620 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LSPEditRangeOverride.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.pos
    return (2 : UInt64)
  | 341371741530639762 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.LayoutKeySlots.run {
      bytes := byteArray
      separator := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 5040675871388700524 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ManifestWrap.run {
      bytes := byteArray
      hasMain := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    let outCount := result.manifest.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.manifest.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 4525367945330180129 =>
    if (size.toNat - 1) % 3 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 3
    for i in [0:count] do
      let result := ParserProofs.Runtime.PostfixDispatch.run {
        current := (readWord ctx (1 + i * 3 + 0).toUInt64)
        next := (readWord ctx (1 + i * 3 + 1).toUInt64)
        third := (readWord ctx (1 + i * 3 + 2).toUInt64)
      }
      writeWord ctx (i * 2 + 0).toUInt64 result.action
      writeWord ctx (i * 2 + 1).toUInt64 result.suffixStart
    return (count * 2).toUInt64
  | 12134759912211725400 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.PrefixUnaryDispatch.run {
        current := (readWord ctx (1 + i * 2 + 0).toUInt64)
        next := (readWord ctx (1 + i * 2 + 1).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.action
    return (count * 1).toUInt64
  | 3292694370595107726 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.ProtoFields.run {
      bytes := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 8008259891665985044 =>
    if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 1
    for i in [0:count] do
      let result := ParserProofs.Runtime.RawStringQuoteRun.run {
        length := (readWord ctx (1 + i * 1 + 0).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.bodyEnd
    return (count * 1).toUInt64
  | 15029622875119945515 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.SerializerMask.run {
      flags := byteArray
    }
    writeWord ctx (0 : UInt64) result.allMask
    writeWord ctx (1 : UInt64) result.optionalMask
    writeWord ctx (2 : UInt64) result.requiredMask
    return (3 : UInt64)
  | 3599184528723130398 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StatementKind.run {
      children := byteArray
      leadClass := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.encoded
    return (1 : UInt64)
  | 16044527581573763000 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StatementRanges.run {
      tokens := byteArray
    }
    let outCount := result.ranges.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.ranges.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 16461947436670302454 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StringBodyScan.run {
      bytes := byteArray
    }
    writeWord ctx (0 : UInt64) (if result.terminated then 1 else 0)
    writeWord ctx (1 : UInt64) result.consumed
    let outCount := result.events.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.events.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 17182349986404703039 =>
    if (size.toNat - 1) % 5 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 5
    for i in [0:count] do
      let result := ParserProofs.Runtime.TailScan.run {
        mode := (readWord ctx (1 + i * 5 + 0).toUInt64)
        tokenBits := (readWord ctx (1 + i * 5 + 1).toUInt64)
        nextTokenBits := (readWord ctx (1 + i * 5 + 2).toUInt64)
        stateBits := (readWord ctx (1 + i * 5 + 3).toUInt64)
        oracleBits := (readWord ctx (1 + i * 5 + 4).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.encoded
    return (count * 1).toUInt64
  | 8680750743435145680 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.TemplateScan.run {
      bytes := byteArray
      pos := (readWord ctx (2 + packedWords + 0).toUInt64)
      depth := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.stopReason
    writeWord ctx (1 : UInt64) result.depthAtStop
    let outCount := result.events.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.events.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 15497111474930731852 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.TrailingLambdaAcceptance.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.accept
    return (1 : UInt64)
  | 9804668784315260291 =>
    if (size.toNat - 1) % 2 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 2
    for i in [0:count] do
      let result := ParserProofs.Runtime.TryHandlerDecision.run {
        current := (readWord ctx (1 + i * 2 + 0).toUInt64)
        next := (readWord ctx (1 + i * 2 + 1).toUInt64)
      }
      writeWord ctx (i * 2 + 0).toUInt64 result.isHandlerKeyword
      writeWord ctx (i * 2 + 1).toUInt64 result.accepts
    return (count * 2).toUInt64
  | 762211780007632494 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.TypeArgumentsEnd.run {
      tokens := byteArray
      startPos := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.endIndex
    return (1 : UInt64)
  | 5048054804818543636 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.UnclosedStatementDelimiter.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.unclosed
    return (1 : UInt64)
  | 14441710429805594704 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WhenBranchBodyEnd.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.endOffset
    return (1 : UInt64)
  | 11817967067220597830 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WhenBranchHeader.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.accept
    return (1 : UInt64)
  | 16841777485051131175 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.XMLEntity.run {
      scalars := byteArray
      start := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.scalar
    writeWord ctx (2 : UInt64) result.next
    return (3 : UInt64)
  | 8678409372846283736 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ASTModifiers.run {
      words := byteArray
      site := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.status
    let outCount := result.triples.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.triples.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 4552872973132618392 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ConstructorDelegation.run {
      words := byteArray
      hasPrimarySyntax := (readWord ctx (2 + packedWords + 0).toUInt64)
      hasSuperclass := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    let outCount := result.diagnostics.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.diagnostics.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 17721092747583225449 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DeflateHuffman.run {
      words := byteArray
    }
    let outCount := result.cells.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.cells.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 8877210739550935899 =>
    if (size.toNat - 1) % 4 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 4
    for i in [0:count] do
      let result := ParserProofs.Runtime.ExternalCalleeEntryKey.run {
        rawKey := (readWord ctx (1 + i * 4 + 0).toUInt64)
        canonicalStringLengthKey := (readWord ctx (1 + i * 4 + 1).toUInt64)
        kind := (readWord ctx (1 + i * 4 + 2).toUInt64)
        argumentCount := (readWord ctx (1 + i * 4 + 3).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.key
    return (count * 1).toUInt64
  | 13659040178295282960 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.FinallyCleanupPlan.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.plan.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.plan.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 10973153775660692599 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InterfaceMethodSelection.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.selection.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.selection.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 8640726525905042594 =>
    if (size.toNat - 1) % 4 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 4
    for i in [0:count] do
      let result := ParserProofs.Runtime.SignatureVariancePrefix.run {
        kind := (readWord ctx (1 + i * 4 + 0).toUInt64)
        declVariance := (readWord ctx (1 + i * 4 + 1).toUInt64)
        parameterPosition := (readWord ctx (1 + i * 4 + 2).toUInt64)
        suppressed := (readWord ctx (1 + i * 4 + 3).toUInt64)
      }
      writeWord ctx (i * 1 + 0).toUInt64 result.code
    return (count * 1).toUInt64
  | 2309078424500592945 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.BlockNormalization.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.entries.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.entries.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 6910070989278069954 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.JVMNameHash.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.bytes.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.bytes.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 359321644107398311 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.CompactMetadataIndex.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.recordCount
    writeWord ctx (2 : UInt64) result.stringCount
    writeWord ctx (3 : UInt64) result.tableStart
    writeWord ctx (4 : UInt64) result.bodyStart
    let outCount := result.stringRanges.size
    for j in [0:outCount] do
      writeWord ctx (5 + j).toUInt64 (result.stringRanges.getD j 0)
    return ((5 + outCount) : Nat).toUInt64
  | 2128449315747221573 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineExprAliasResolution.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.resolved
    return (2 : UInt64)
  | 1843935932167900146 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WasmTableSlots.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.slot
    writeWord ctx (2 : UInt64) result.tableCount
    let outCount := result.table.size
    for j in [0:outCount] do
      writeWord ctx (3 + j).toUInt64 (result.table.getD j 0)
    return ((3 + outCount) : Nat).toUInt64
  | 12656731002211670523 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WasmLocalSlots.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 4706188780455207040 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.NativeNameMangling.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.bytes.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.bytes.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 102972488926041639 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LinkerForceLoadPlan.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 4205348396761865519 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineRecursiveCallees.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.positions.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.positions.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11149712947330518972 =>
    if (size.toNat - 1) % 7 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 7
    for i in [0:count] do
      let result := ParserProofs.Runtime.InlineMandatoryExpansion.run {
        hasKnown := (readWord ctx (1 + i * 7 + 0).toUInt64)
        knownBodyless := (readWord ctx (1 + i * 7 + 1).toUInt64)
        declaredExists := (readWord ctx (1 + i * 7 + 2).toUInt64)
        declaredMatches := (readWord ctx (1 + i * 7 + 3).toUInt64)
        externalMatches := (readWord ctx (1 + i * 7 + 4).toUInt64)
        candidateCount := (readWord ctx (1 + i * 7 + 5).toUInt64)
        uniqueCandidateBodyless := (readWord ctx (1 + i * 7 + 6).toUInt64)
      }
      writeWord ctx (i * 2 + 0).toUInt64 result.valid
      writeWord ctx (i * 2 + 1).toUInt64 result.result
    return (count * 2).toUInt64
  | 415089839061388094 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DeclarationReferenceEdges.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 17007104556631629164 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ConstraintBoundInsert.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 1832968487685592976 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StdlibPackageInclusion.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 1858352299269785161 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.AndroidSDKVersion.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.result
    return (2 : UInt64)
  | 7802773605249179243 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DeclarationInvalidation.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.invalidated.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.invalidated.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 7031059537693326217 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.TopLevelFunctionReachability.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.omitted.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.omitted.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 5464024260909270776 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ObjectLiteralMemberRanges.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 5112877521900493535 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MavenVersion.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.comparison
    return (2 : UInt64)
  | 4607129726810301526 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.DependencyRecompilation.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.positions.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.positions.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 2300461052575745994 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibLambdaCaptures.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.captures.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.captures.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11067534317031236700 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MavenManagedVersions.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 12910305719884424645 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MavenPOMExpansion.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 12746343681178315752 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.MavenRequests.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    writeWord ctx (1 : UInt64) result.position
    return (2 : UInt64)
  | 7754305492109232277 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.VirtualCallPlan.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 11115542005711525382 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KIRReadInput.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 480397971195134358 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.ExternalPhysicalSignature.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 17569341607533152484 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.InlineLabelRelocation.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 3622340320897020544 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.SignatureClassRefs.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.valid
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.output.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 12995246945659156292 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.GCRootFramePlan.run {
      words := byteArray
      parameterCount := (readWord ctx (2 + packedWords + 0).toUInt64)
      expressionCount := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    let outCount := result.assignments.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.assignments.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 12625166570871188339 =>
    if size.toNat != 1 + 5 then return 0xffffffffffffffff
    let result := ParserProofs.Runtime.KlibDynamicCodeLengths.run {
      target := (readWord ctx (1 + 0).toUInt64)
      position := (readWord ctx (1 + 1).toUInt64)
      previous := (readWord ctx (1 + 2).toUInt64)
      symbol := (readWord ctx (1 + 3).toUInt64)
      extra := (readWord ctx (1 + 4).toUInt64)
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 17969168639729177503 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KlibOverlapCopy.run {
      words := byteArray
      length := (readWord ctx (2 + packedWords + 0).toUInt64)
      distance := (readWord ctx (2 + packedWords + 1).toUInt64)
      outputLimit := (readWord ctx (2 + packedWords + 2).toUInt64)
    }
    let outCount := result.output.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.output.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 11550580916147375984 =>
    if (size.toNat - 1) % 8 != 0 then return 0xffffffffffffffff
    let count := (size.toNat - 1) / 8
    for i in [0:count] do
      let result := ParserProofs.Runtime.KlibStoredBlock.run {
        bitCount := (readWord ctx (1 + i * 8 + 0).toUInt64)
        index := (readWord ctx (1 + i * 8 + 1).toUInt64)
        inputCount := (readWord ctx (1 + i * 8 + 2).toUInt64)
        outputRemaining := (readWord ctx (1 + i * 8 + 3).toUInt64)
        lenLo := (readWord ctx (1 + i * 8 + 4).toUInt64)
        lenHi := (readWord ctx (1 + i * 8 + 5).toUInt64)
        nlenLo := (readWord ctx (1 + i * 8 + 6).toUInt64)
        nlenHi := (readWord ctx (1 + i * 8 + 7).toUInt64)
      }
      writeWord ctx (i * 6 + 0).toUInt64 result.status
      writeWord ctx (i * 6 + 1).toUInt64 result.alignedPosition
      writeWord ctx (i * 6 + 2).toUInt64 result.length
      writeWord ctx (i * 6 + 3).toUInt64 result.copyStart
      writeWord ctx (i * 6 + 4).toUInt64 result.copyEnd
      writeWord ctx (i * 6 + 5).toUInt64 result.nextPosition
    return (count * 6).toUInt64
  | 1000026740586275028 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.KotlinMetadata.run {
      words := byteArray
      firstChunkNonempty := (readWord ctx (2 + packedWords + 0).toUInt64)
      limit := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.status
    let outCount := result.bytes.size
    for j in [0:outCount] do
      writeWord ctx (1 + j).toUInt64 (result.bytes.getD j 0)
    return ((1 + outCount) : Nat).toUInt64
  | 2679050050315756395 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 2 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.LocalDestructuring.run {
      words := byteArray
      afterKeyword := (readWord ctx (2 + packedWords + 0).toUInt64)
      bareFullForm := (readWord ctx (2 + packedWords + 1).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.opening
    writeWord ctx (2 : UInt64) result.closing
    writeWord ctx (3 : UInt64) result.initializerStart
    let outCount := result.entries.size
    for j in [0:outCount] do
      writeWord ctx (4 + j).toUInt64 (result.entries.getD j 0)
    return ((4 + outCount) : Nat).toUInt64
  | 17562269664671114564 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.RuntimeVariant.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.position
    return (2 : UInt64)
  | 11121491958982844806 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.SerializerProperties.run {
      words := byteArray
    }
    let outCount := result.words.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 6777414324960773492 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := (byteCount + 7) / 8
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt8 := #[]
    for j in [0:byteCount] do
      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
    let byteArray := ByteArray.mk arr
    let result := ParserProofs.Runtime.SourceLineStarts.run {
      bytes := byteArray
    }
    let outCount := result.starts.size
    for j in [0:outCount] do
      writeWord ctx (0 + j).toUInt64 (result.starts.getD j 0)
    return ((0 + outCount) : Nat).toUInt64
  | 2755719116915017874 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.StdlibTemplate.run {
      words := byteArray
    }
    writeWord ctx (0 : UInt64) result.status
    writeWord ctx (1 : UInt64) result.line
    writeWord ctx (2 : UInt64) result.reason
    let outCount := result.triples.size
    for j in [0:outCount] do
      writeWord ctx (3 + j).toUInt64 (result.triples.getD j 0)
    return ((3 + outCount) : Nat).toUInt64
  | 12345701366637135790 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 9 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.TestInheritance.run {
      methods := byteArray
      declNameId := (readWord ctx (2 + packedWords + 0).toUInt64)
      declOverride := (readWord ctx (2 + packedWords + 1).toUInt64)
      declParamsEmpty := (readWord ctx (2 + packedWords + 2).toUInt64)
      declReceiverNil := (readWord ctx (2 + packedWords + 3).toUInt64)
      declContextEmpty := (readWord ctx (2 + packedWords + 4).toUInt64)
      declTags := (readWord ctx (2 + packedWords + 5).toUInt64)
      testBit := (readWord ctx (2 + packedWords + 6).toUInt64)
      ignoreBit := (readWord ctx (2 + packedWords + 7).toUInt64)
      lifecycleMask := (readWord ctx (2 + packedWords + 8).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.kept
    writeWord ctx (1 : UInt64) result.annotations
    let outCount := result.removeIds.size
    for j in [0:outCount] do
      writeWord ctx (2 + j).toUInt64 (result.removeIds.getD j 0)
    return ((2 + outCount) : Nat).toUInt64
  | 17660082056971984107 =>
    let byteCount := (readWord ctx 1).toNat
    let packedWords := byteCount
    if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
    let mut arr : Array UInt64 := #[]
    for j in [0:byteCount] do
      arr := arr.push (readWord ctx (2 + j).toUInt64)
    let byteArray := arr
    let result := ParserProofs.Runtime.WhenCoverage.run {
      words := byteArray
      hasElse := (readWord ctx (2 + packedWords + 0).toUInt64)
    }
    writeWord ctx (0 : UInt64) result.exhaustive
    return (1 : UInt64)
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
