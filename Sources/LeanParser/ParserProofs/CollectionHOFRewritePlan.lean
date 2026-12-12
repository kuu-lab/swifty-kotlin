namespace ParserProofs.CollectionHOFRewritePlan

def operationZip : UInt8 := 1
def operationZipWithNext : UInt8 := 2
def operationUnzip : UInt8 := 3

def rewriteNone : UInt8 := 0
def rewriteZip : UInt8 := 1
def rewriteZipTransform : UInt8 := 2
def rewriteUnzip : UInt8 := 3
def rewriteZipWithNext : UInt8 := 4
def rewriteZipWithNextTransform : UInt8 := 5

def noArgument : UInt8 := 255

structure Input where
  operation : UInt8
  argumentCount : UInt8
  receiverIsTrackedList : UInt8
  otherIsGenericKotlinArray : UInt8
  hasResult : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  deriving Repr, DecidableEq

structure Result where
  rewriteCode : UInt8
  otherArgumentIndex : UInt8
  transformArgumentIndex : UInt8
  environmentArgumentIndex : UInt8
  bridgeCanThrow : UInt8
  forwardThrownResult : UInt8
  resultActions : UInt8
  deriving Repr, DecidableEq

def rewriteCode (input : Input) : UInt8 :=
  if input.receiverIsTrackedList == 0 then rewriteNone else
  match input.operation.toNat, input.argumentCount.toNat with
  | 1, 2 => if input.otherIsGenericKotlinArray == 0 then rewriteZip else rewriteNone
  | 1, 3 => if input.otherIsGenericKotlinArray == 0 then rewriteZipTransform else rewriteNone
  | 1, 4 => if input.otherIsGenericKotlinArray == 0 then rewriteZipTransform else rewriteNone
  | 2, 1 => rewriteZipWithNext
  | 2, 2 => rewriteZipWithNextTransform
  | 2, 3 => rewriteZipWithNextTransform
  | 3, 1 => rewriteUnzip
  | _, _ => rewriteNone

def isTransformRewrite (code : UInt8) : Bool :=
  code == rewriteZipTransform || code == rewriteZipWithNextTransform

def tracksListResult (code : UInt8) : Bool :=
  code == rewriteZip || code == rewriteZipTransform ||
    code == rewriteZipWithNext || code == rewriteZipWithNextTransform

def run (input : Input) : Result :=
  let code := rewriteCode input
  let zipTransform := code == rewriteZipTransform
  let nextTransform := code == rewriteZipWithNextTransform
  let hasSuppliedEnvironment := (zipTransform && input.argumentCount == 4) ||
    (nextTransform && input.argumentCount == 3)
  let synthesizeEnvironment := (zipTransform && input.argumentCount == 3) ||
    (nextTransform && input.argumentCount == 2)
  let resultActions :=
    (if synthesizeEnvironment then 1 else 0) +
    (if input.hasResult != 0 && tracksListResult code then 2 else 0) +
    (if input.hasResult != 0 && code != rewriteNone then 4 else 0)
  {
    rewriteCode := code
    otherArgumentIndex := if code == rewriteZip || zipTransform then 1 else noArgument
    transformArgumentIndex :=
      if zipTransform then 2 else if nextTransform then 1 else noArgument
    environmentArgumentIndex :=
      if hasSuppliedEnvironment then
        if zipTransform then 3 else 2
      else noArgument
    bridgeCanThrow := if isTransformRewrite code && input.canThrow != 0 then 1 else 0
    forwardThrownResult := if isTransformRewrite code && input.hasThrownResult != 0 then 1 else 0
    resultActions := resultActions
  }

theorem zip_list_receiver_uses_list_bridge :
    (run ⟨operationZip, 2, 1, 0, 1, 0, 0⟩).rewriteCode = rewriteZip := by
  rfl

theorem zip_array_argument_keeps_generic_call :
    (run ⟨operationZip, 2, 1, 1, 1, 0, 0⟩).rewriteCode = rewriteNone := by
  rfl

theorem zip_untracked_receiver_keeps_generic_call :
    (run ⟨operationZip, 2, 0, 0, 1, 0, 0⟩).rewriteCode = rewriteNone := by
  rfl

theorem zip_transform_adds_missing_environment_and_preserves_throw_channel :
    let result := run ⟨operationZip, 3, 1, 0, 1, 1, 1⟩
    result.rewriteCode = rewriteZipTransform ∧
      result.transformArgumentIndex = 2 ∧
      result.environmentArgumentIndex = noArgument ∧
      result.bridgeCanThrow = 1 ∧
      result.forwardThrownResult = 1 ∧
      result.resultActions = 7 := by
  decide

theorem zip_transform_uses_supplied_environment :
    let result := run ⟨operationZip, 4, 1, 0, 0, 1, 1⟩
    result.environmentArgumentIndex = 3 ∧ result.resultActions = 0 := by
  decide

theorem unzip_copies_without_list_tracking :
    let result := run ⟨operationUnzip, 1, 1, 0, 1, 0, 0⟩
    result.rewriteCode = rewriteUnzip ∧ result.resultActions = 4 := by
  decide

theorem zip_with_next_transform_tracks_and_forwards_exceptions :
    let result := run ⟨operationZipWithNext, 2, 1, 0, 1, 1, 1⟩
    result.rewriteCode = rewriteZipWithNextTransform ∧
      result.transformArgumentIndex = 1 ∧
      result.forwardThrownResult = 1 ∧
      result.resultActions = 7 := by
  decide

end ParserProofs.CollectionHOFRewritePlan
