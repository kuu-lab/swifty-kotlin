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
import ParserProofs.Runtime.WatchIncremental
import ParserProofs.Runtime.LombokPropertySelection
import ParserProofs.Runtime.FingerprintIDNormalization
import ParserProofs.Runtime.AnnotationMemberType
import ParserProofs.Runtime.ReflectionMetadataSerialization
import ParserProofs.Runtime.ParcelMethodSelection
import ParserProofs.Runtime.AllOpenSelection
import ParserProofs.Runtime.LinkerArgumentTokenize
import ParserProofs.Runtime.ContinuationBoundary
namespace ParserProofs.Runtime.TypedDispatch
@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (ctx : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit
@[export kswiftk_typed_compute]
def compute (ctx : USize) (size : UInt64) : IO UInt64 := do
  let key := readWord ctx 0
  match key >>> 60 with
  | 0 =>
    match key with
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
    | 182606473874823794 =>
      if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
      let count := (size.toNat - 1) / 1
      for i in [0:count] do
        let result := ParserProofs.Runtime.ProjectionComposition.run {
          unused := (readWord ctx (1 + i * 1 + 0).toUInt64).toUInt8
        }
        writeWord ctx (i * 1 + 0).toUInt64 result.table
      return (count * 1).toUInt64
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
    | _ => return 0xffffffffffffffff
  | 1 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 2 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 3 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 4 =>
    match key with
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
    | 5252126003937777924 =>
      let byteCount := (readWord ctx 1).toNat
      let packedWords := (byteCount + 7) / 8
      if size.toNat != 2 + packedWords + 1 then return 0xffffffffffffffff
      let mut arr : Array UInt8 := #[]
      for j in [0:byteCount] do
        arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
      let byteArray := ByteArray.mk arr
      let result := ParserProofs.Runtime.WatchIncremental.run {
        bytes := byteArray
        isJVM := ((readWord ctx (2 + packedWords + 0).toUInt64) == 1)
      }
      writeWord ctx (0 : UInt64) (if result.valid then 1 else 0)
      writeWord ctx (1 : UInt64) (if result.shouldAppend then 1 else 0)
      return (2 : UInt64)
    | _ => return 0xffffffffffffffff
  | 5 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 6 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 7 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 8 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 9 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 10 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 11 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 12 =>
    match key with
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
    | _ => return 0xffffffffffffffff
  | 13 =>
    match key with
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
    | 15033606114387024505 =>
      let byteCount := (readWord ctx 1).toNat
      let packedWords := (byteCount + 7) / 8
      if size.toNat != 2 + packedWords + 0 then return 0xffffffffffffffff
      let mut arr : Array UInt8 := #[]
      for j in [0:byteCount] do
        arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8
      let byteArray := ByteArray.mk arr
      let result := ParserProofs.Runtime.ParcelMethodSelection.run {
        bytes := byteArray
      }
      let outCount := result.words.size
      for j in [0:outCount] do
        writeWord ctx (0 + j).toUInt64 (result.words.getD j 0)
      return ((0 + outCount) : Nat).toUInt64
    | _ => return 0xffffffffffffffff
  | 14 =>
    match key with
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
    | 17084693209204832906 =>
      let byteCount := (readWord ctx 1).toNat
      let packedWords := byteCount
      if size.toNat != 2 + packedWords + 3 then return 0xffffffffffffffff
      let mut values : List Nat := []
      for j in [0:byteCount] do
        values := (readWord ctx (1 + byteCount - j).toUInt64).toNat :: values
      let result := ParserProofs.Runtime.ContinuationBoundary.run {
        previous := values
        nextFirst := (readWord ctx (2 + packedWords + 0).toUInt64)
        nextSecond := (readWord ctx (2 + packedWords + 1).toUInt64)
        oracle := (readWord ctx (2 + packedWords + 2).toUInt64)
      }
      writeWord ctx (0 : UInt64) (if result.continues then 1 else 0)
      return (1 : UInt64)
    | _ => return 0xffffffffffffffff
  | 15 =>
    match key with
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
    | 17721492685737159837 =>
      if (size.toNat - 1) % 1 != 0 then return 0xffffffffffffffff
      let count := (size.toNat - 1) / 1
      for i in [0:count] do
        let result := ParserProofs.Runtime.DeclarationVisibilityPlan.run {
          mask := (readWord ctx (1 + i * 1 + 0).toUInt64).toUInt8
        }
        writeWord ctx (i * 1 + 0).toUInt64 result.packed
      return (count * 1).toUInt64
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
    | _ => return 0xffffffffffffffff
  | _ => return 0xffffffffffffffff
end ParserProofs.Runtime.TypedDispatch
