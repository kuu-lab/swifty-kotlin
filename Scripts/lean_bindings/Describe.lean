import Lean
import ParserProofs.Runtime.ParcelMethodSelection
import ParserProofs.Runtime.AllOpenSelection
import ParserProofs.Runtime.CaptureVariance
import ParserProofs.Runtime.GlbDecision
import ParserProofs.Runtime.LubNullability
import ParserProofs.Runtime.NullabilitySubtype
import ParserProofs.Runtime.ProjectionSubtype
import ParserProofs.Runtime.NominalAlignment
import ParserProofs.Runtime.ClosureCapturePlan
import ParserProofs.Runtime.SafeMemberCall
import ParserProofs.Runtime.CoroutineResumePlan
import ParserProofs.Runtime.NullAssertPlan
import ParserProofs.Runtime.SubstituteNullability
import ParserProofs.Runtime.SubtypeDecomposition
import ParserProofs.Runtime.SuspendConversion
import ParserProofs.Runtime.FlatStringReturn
import ParserProofs.Runtime.PhysicalRepr
import ParserProofs.Runtime.PhysicalFieldIndex
import ParserProofs.Runtime.ValueClassReadPlan
import ParserProofs.Runtime.SymbolRecognition
import ParserProofs.Runtime.ExternalCalleeNames
import ParserProofs.Runtime.EnumEntriesRewrite
import ParserProofs.Runtime.CharacterLiteralRecovery
import ParserProofs.Runtime.BacktickedIdentifier
import ParserProofs.Runtime.LexerTrivia
import ParserProofs.Runtime.MethodUpperBoundSets
import ParserProofs.Runtime.MethodTypeParameterBounds
import ParserProofs.Runtime.SuppressionRange
import ParserProofs.Runtime.DiagnosticOverflow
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
import ParserProofs.Runtime.IntegerNarrowing
import ParserProofs.Runtime.JVMNumericConversion
import ParserProofs.Runtime.JVMAnnotationPrimitive
import ParserProofs.Runtime.JVMNarrowingOpcode
import ParserProofs.Runtime.JVMMetadataMemberSignature
import ParserProofs.Runtime.OverrideVisibility
import ParserProofs.Runtime.ExpressionStart
import ParserProofs.Runtime.BinaryOperator
import ParserProofs.Runtime.BinaryPrecedence
import ParserProofs.Runtime.AnnotationUseSiteTarget
import ParserProofs.Runtime.BinaryRightAssociative
import ParserProofs.Runtime.JVMBranchPatch
import ParserProofs.Runtime.JVMInverseBranch
import ParserProofs.Runtime.ThrownChannelPlan
import ParserProofs.Runtime.ProjectionComposition
import ParserProofs.Runtime.IndexedAccessControl
import ParserProofs.Runtime.DeclarationVisibilityPlan
import ParserProofs.Runtime.AccessorVisibility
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
import ParserProofs.Runtime.BoxingDecision
import ParserProofs.Runtime.PoolPlacement
import ParserProofs.Runtime.ReifiedPatchPlan
import ParserProofs.Runtime.JVMReifiedType
import ParserProofs.Runtime.MangledTypeParameterIDs
import ParserProofs.Runtime.JvmOverloadsPlan
import ParserProofs.Runtime.MetroQualifierKey
import ParserProofs.Runtime.ErasedBridgeChecks
import ParserProofs.Runtime.IntroducedAtPlans
import ParserProofs.Runtime.InterpreterGraph
import ParserProofs.Runtime.EntryPointSelection
import ParserProofs.Runtime.FingerprintIDNormalization
import ParserProofs.Runtime.ComparableCharComponents
import ParserProofs.Runtime.DeprecationSeverity
import ParserProofs.Runtime.OptInFirstDiagnostics
import ParserProofs.Runtime.AnnotationMemberType
import ParserProofs.Runtime.IntroducedAtVersion
import ParserProofs.Runtime.PluginOptions
import ParserProofs.Runtime.WatchIncremental
import ParserProofs.Runtime.LombokPropertySelection
import ParserProofs.Runtime.ReflectionMetadataSerialization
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

open Lean Meta Elab Command

private def describeRecord (name : Name) : MetaM Json := do
  let some info := getStructureInfo? (← getEnv) name
    | throwError "{name} must be a record"
  let fields ← info.fieldNames.mapM fun field => do
    let type := (← getConstInfo (name ++ field)).type.getForallBody
    match type with
    | .const scalar [] =>
      unless [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64, ``ByteArray].contains scalar do
        throwError "unsupported field {field}: {type}"
      return Json.arr #[toJson field.toString, toJson scalar.toString]
    | .app (.const arr _) (.const elem []) =>
      if arr == ``Array && elem == ``UInt64 then
        return Json.arr #[toJson field.toString, toJson "Array UInt64"]
      else throwError "unsupported field {field}: {type}"
    | _ => throwError "unsupported field {field}: {type}"
  if fields.isEmpty then throwError "empty record {name}"
  return Json.mkObj [("name", toJson name.toString), ("fields", Json.arr fields)]

elab "#describe " abi:ident fn:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let .forallE _ (.const arg []) (.const result []) _ := (← getConstInfo name).type
    | throwError "expected one record parameter and one record result"
  let schema := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
    ("input", ← describeRecord arg), ("output", ← describeRecord result)]
  IO.println schema.compress

#describe scalar ParserProofs.Runtime.CaptureVariance.run
#describe scalar ParserProofs.Runtime.GlbDecision.run
#describe scalar ParserProofs.Runtime.LubNullability.run
#describe scalar ParserProofs.Runtime.NullabilitySubtype.run
#describe scalar ParserProofs.Runtime.ProjectionSubtype.run
#describe scalar ParserProofs.Runtime.NominalAlignment.run
#describe scalar ParserProofs.Runtime.SafeMemberCall.run
#describe word ParserProofs.Runtime.ClosureCapturePlan.run
#describe scalar ParserProofs.Runtime.CoroutineResumePlan.run
#describe scalar ParserProofs.Runtime.NullAssertPlan.run
#describe scalar ParserProofs.Runtime.SubstituteNullability.run
#describe scalar ParserProofs.Runtime.SubtypeDecomposition.run
#describe scalar ParserProofs.Runtime.SuspendConversion.run
#describe scalar ParserProofs.Runtime.FlatStringReturn.run
#describe scalar ParserProofs.Runtime.PhysicalRepr.run
#describe scalar ParserProofs.Runtime.PhysicalFieldIndex.run
#describe scalar ParserProofs.Runtime.ValueClassReadPlan.run
#describe scalar ParserProofs.Runtime.SymbolRecognition.run
#describe scalar ParserProofs.Runtime.ExternalCalleeNames.run
#describe scalar ParserProofs.Runtime.EnumEntriesRewrite.run
#describe word ParserProofs.Runtime.CharacterLiteralRecovery.run
#describe word ParserProofs.Runtime.BacktickedIdentifier.run
#describe word ParserProofs.Runtime.LexerTrivia.run
#describe word ParserProofs.Runtime.BoxingDecision.run
#describe scalar ParserProofs.Runtime.PoolPlacement.run#describe word ParserProofs.Runtime.MethodUpperBoundSets.run
#describe word ParserProofs.Runtime.MethodTypeParameterBounds.run
#describe word ParserProofs.Runtime.SuppressionRange.run
#describe scalar ParserProofs.Runtime.DiagnosticOverflow.run
#describe word ParserProofs.Runtime.LocalSlotAllocation.run
#describe word ParserProofs.Runtime.ClosureWritesPreserve.run
#describe word ParserProofs.Runtime.FunctionSubtype.run
#describe word ParserProofs.Runtime.MaxStackBound.run
#describe word ParserProofs.Runtime.SpillSlotLayout.run
#describe word ParserProofs.Runtime.LoopExitInitialization.run
#describe word ParserProofs.Runtime.ExceptionGuard.run
#describe word ParserProofs.Runtime.InlineThrowRoute.run
#describe word ParserProofs.Runtime.FlatStringArgument.run
#describe word ParserProofs.Runtime.LabeledLambdaBinding.run
#describe word ParserProofs.Runtime.TypeAliasCycles.run
#describe word ParserProofs.Runtime.KIRLabelVerification.run
#describe word ParserProofs.Runtime.ProtoVarint.run
#describe word ParserProofs.Runtime.IntegerLiteral.run
#describe scalar ParserProofs.Runtime.ReifiedPatchPlan.run
#describe scalar ParserProofs.Runtime.JVMReifiedType.run
#describe word ParserProofs.Runtime.LambdaBodyPlanStatement.run
#describe word ParserProofs.Runtime.LambdaBodyPlanBlock.run
#describe word ParserProofs.Runtime.LambdaBodyRanges.run
#describe word ParserProofs.Runtime.LambdaDestructuringClose.run
#describe word ParserProofs.Runtime.LambdaDestructuring.run
#describe word ParserProofs.Runtime.LambdaParamSegment.run
#describe word ParserProofs.Runtime.ControlFlowBlocks.run
#describe word ParserProofs.Runtime.KlibIrIndex.run
#describe word ParserProofs.Runtime.KlibUVarint.run
#describe word ParserProofs.Runtime.KlibBinaryEncoding.run
#describe word ParserProofs.Runtime.ProtoFixed32.run
#describe scalar ParserProofs.Runtime.IntegerNarrowing.run
#describe scalar ParserProofs.Runtime.JVMNumericConversion.run
#describe scalar ParserProofs.Runtime.JVMAnnotationPrimitive.run
#describe scalar ParserProofs.Runtime.JVMNarrowingOpcode.run
#describe scalar ParserProofs.Runtime.JVMMetadataMemberSignature.run
#describe scalar ParserProofs.Runtime.OverrideVisibility.run
#describe scalar ParserProofs.Runtime.ExpressionStart.run
#describe scalar ParserProofs.Runtime.BinaryOperator.run
#describe scalar ParserProofs.Runtime.BinaryPrecedence.run
#describe scalar ParserProofs.Runtime.AnnotationUseSiteTarget.run
#describe scalar ParserProofs.Runtime.BinaryRightAssociative.run
#describe word ParserProofs.Runtime.JVMBranchPatch.run
#describe scalar ParserProofs.Runtime.ThrownChannelPlan.run
#describe word ParserProofs.Runtime.ProjectionComposition.run
#describe word ParserProofs.Runtime.IndexedAccessControl.run
#describe word ParserProofs.Runtime.DeclarationVisibilityPlan.run
#describe scalar ParserProofs.Runtime.AccessorVisibility.run
#describe word ParserProofs.Runtime.ComposeMaskPlan.run
#describe word ParserProofs.Runtime.LEB128Unsigned.run
#describe word ParserProofs.Runtime.LEB128Signed.run
#describe word ParserProofs.Runtime.DefaultMaskLayout.run
#describe word ParserProofs.Runtime.VerificationTypeTag.run
#describe word ParserProofs.Runtime.ValueClassCarrier.run
#describe word ParserProofs.Runtime.SuspendArgumentReshape.run
#describe word ParserProofs.Runtime.AdaptedReferenceRouting.run
#describe word ParserProofs.Runtime.GCFrameExit.run
#describe word ParserProofs.Runtime.CoroutineReachabilityScan.run
#describe word ParserProofs.Runtime.FreshFlowOwnership.run
#describe word ParserProofs.Runtime.GCRootClearanceScan.run
#describe word ParserProofs.Runtime.ConstantIntegerArithmetic.run
#describe word ParserProofs.Runtime.InlineExpansionBudget.run
#describe word ParserProofs.Runtime.WasmControlFlowIntervalsScan.run
#describe word ParserProofs.Runtime.WasmTypeImportFunctionScan.run
#describe word ParserProofs.Runtime.PropertyAccessorSlotsScan.run
#describe word ParserProofs.Runtime.StackMapFramesScan.run
#describe word ParserProofs.Runtime.JVMClassSignatureScan.run
#describe word ParserProofs.Runtime.DoWhileScan.run
#describe word ParserProofs.Runtime.EnumHeaderScan.run
#describe word ParserProofs.Runtime.NamedTypeScan.run
#describe word ParserProofs.Runtime.InlineAccessorScan.run
#describe word ParserProofs.Runtime.ObjectAccessorScan.run
#describe word ParserProofs.Runtime.InlineBodyScan.run
#describe word ParserProofs.Runtime.ContextParamsScan.run
#describe word ParserProofs.Runtime.MangledTypeParameterIDs.run
#describe word ParserProofs.Runtime.JvmOverloadsPlan.run
#describe word ParserProofs.Runtime.MetroQualifierKey.run
#describe word ParserProofs.Runtime.ErasedBridgeChecks.run
#describe word ParserProofs.Runtime.IntroducedAtPlans.run
#describe word ParserProofs.Runtime.ComparableCharComponents.run
#describe word ParserProofs.Runtime.DeprecationSeverity.run
#describe word ParserProofs.Runtime.OptInFirstDiagnostics.run
#describe word ParserProofs.Runtime.InterpreterGraph.run
#describe word ParserProofs.Runtime.EntryPointSelection.run
#describe word ParserProofs.Runtime.IntroducedAtVersion.run
#describe word ParserProofs.Runtime.PluginOptions.run
#describe word ParserProofs.Runtime.WatchIncremental.run
#describe word ParserProofs.Runtime.LombokPropertySelection.run
#describe word ParserProofs.Runtime.FingerprintIDNormalization.run
#describe word ParserProofs.Runtime.AnnotationMemberType.run
#describe word ParserProofs.Runtime.ReflectionMetadataSerialization.run
#describe word ParserProofs.Runtime.ParcelMethodSelection.run
#describe word ParserProofs.Runtime.AllOpenSelection.run
#describe word ParserProofs.Runtime.LinkerArgumentTokenize.run
#describe scalar ParserProofs.Runtime.JVMInverseBranch.run
#describe word ParserProofs.Runtime.AnonymousFunctionStart.run
#describe word ParserProofs.Runtime.BlockCommentScan.run
#describe word ParserProofs.Runtime.CRC32.run
#describe word ParserProofs.Runtime.CatchParameter.run
#describe word ParserProofs.Runtime.ContinuationBoundary.run
#describe word ParserProofs.Runtime.DoBodyScan.run
#describe word ParserProofs.Runtime.ExplicitTypeArgsScan.run
#describe word ParserProofs.Runtime.ForHeaderBoundary.run
#describe word ParserProofs.Runtime.FunctionTypeCallableReceiver.run
#describe word ParserProofs.Runtime.InnermostExpr.run
#describe word ParserProofs.Runtime.JSONRPCFrame.run
#describe word ParserProofs.Runtime.JavaProperties.run
#describe word ParserProofs.Runtime.KlibCompatibility.run
#describe word ParserProofs.Runtime.KlibFunctionTypeShape.run
#describe word ParserProofs.Runtime.KlibWobblyTF8.run
#describe word ParserProofs.Runtime.LSPEditRangeConst.run
#describe word ParserProofs.Runtime.LSPEditRangeOverride.run
#describe word ParserProofs.Runtime.LayoutKeySlots.run
#describe word ParserProofs.Runtime.ManifestWrap.run
#describe word ParserProofs.Runtime.PostfixDispatch.run
#describe word ParserProofs.Runtime.PrefixUnaryDispatch.run
#describe word ParserProofs.Runtime.ProtoFields.run
#describe word ParserProofs.Runtime.RawStringQuoteRun.run
#describe word ParserProofs.Runtime.SerializerMask.run
#describe word ParserProofs.Runtime.StatementKind.run
#describe word ParserProofs.Runtime.StatementRanges.run
#describe word ParserProofs.Runtime.StringBodyScan.run
#describe word ParserProofs.Runtime.TailScan.run
#describe word ParserProofs.Runtime.TemplateScan.run
#describe word ParserProofs.Runtime.TrailingLambdaAcceptance.run
#describe word ParserProofs.Runtime.TryHandlerDecision.run
#describe word ParserProofs.Runtime.TypeArgumentsEnd.run
#describe word ParserProofs.Runtime.UnclosedStatementDelimiter.run
#describe word ParserProofs.Runtime.WhenBranchBodyEnd.run
#describe word ParserProofs.Runtime.WhenBranchHeader.run
#describe word ParserProofs.Runtime.XMLEntity.run
#describe word ParserProofs.Runtime.ASTModifiers.run
#describe word ParserProofs.Runtime.ConstructorDelegation.run
#describe word ParserProofs.Runtime.DeflateHuffman.run
#describe word ParserProofs.Runtime.ExternalCalleeEntryKey.run
#describe word ParserProofs.Runtime.FinallyCleanupPlan.run
#describe word ParserProofs.Runtime.InterfaceMethodSelection.run
#describe word ParserProofs.Runtime.SignatureVariancePrefix.run
#describe word ParserProofs.Runtime.BlockNormalization.run
#describe word ParserProofs.Runtime.JVMNameHash.run
#describe word ParserProofs.Runtime.CompactMetadataIndex.run
#describe word ParserProofs.Runtime.InlineExprAliasResolution.run
#describe word ParserProofs.Runtime.WasmTableSlots.run
#describe word ParserProofs.Runtime.WasmLocalSlots.run
#describe word ParserProofs.Runtime.NativeNameMangling.run
#describe word ParserProofs.Runtime.LinkerForceLoadPlan.run
#describe word ParserProofs.Runtime.InlineRecursiveCallees.run
#describe word ParserProofs.Runtime.InlineMandatoryExpansion.run
#describe word ParserProofs.Runtime.DeclarationReferenceEdges.run
#describe word ParserProofs.Runtime.ConstraintBoundInsert.run
#describe word ParserProofs.Runtime.StdlibPackageInclusion.run
#describe word ParserProofs.Runtime.AndroidSDKVersion.run
#describe word ParserProofs.Runtime.DeclarationInvalidation.run
#describe word ParserProofs.Runtime.TopLevelFunctionReachability.run
#describe word ParserProofs.Runtime.ObjectLiteralMemberRanges.run
#describe word ParserProofs.Runtime.MavenVersion.run
#describe word ParserProofs.Runtime.DependencyRecompilation.run
#describe word ParserProofs.Runtime.KlibLambdaCaptures.run
#describe word ParserProofs.Runtime.MavenManagedVersions.run
#describe word ParserProofs.Runtime.MavenPOMExpansion.run
#describe word ParserProofs.Runtime.MavenRequests.run
#describe word ParserProofs.Runtime.VirtualCallPlan.run
#describe word ParserProofs.Runtime.KIRReadInput.run
#describe word ParserProofs.Runtime.ExternalPhysicalSignature.run
#describe word ParserProofs.Runtime.InlineLabelRelocation.run
#describe word ParserProofs.Runtime.SignatureClassRefs.run
#describe word ParserProofs.Runtime.GCRootFramePlan.run
#describe word ParserProofs.Runtime.KlibDynamicCodeLengths.run
#describe word ParserProofs.Runtime.KlibOverlapCopy.run
#describe word ParserProofs.Runtime.KlibStoredBlock.run
#describe word ParserProofs.Runtime.KotlinMetadata.run
#describe word ParserProofs.Runtime.LocalDestructuring.run
#describe word ParserProofs.Runtime.RuntimeVariant.run
#describe word ParserProofs.Runtime.SerializerProperties.run
#describe word ParserProofs.Runtime.SourceLineStarts.run
#describe word ParserProofs.Runtime.StdlibTemplate.run
#describe word ParserProofs.Runtime.TestInheritance.run
#describe word ParserProofs.Runtime.WhenCoverage.run
