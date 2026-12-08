namespace ParserProofs.Runtime.JVMLocalFunctionCapture

structure CaptureInput where
  hasLocal : Bool
  hasLocalSymbol : Bool
  receiverCount : UInt64
  hasExtensionReceiver : Bool
  hasReifiedClass : Bool
  hasReifiedNullable : Bool
  hasReifiedMutableKind : Bool

structure CaptureResult where
  localLookup : UInt8
  sources : Array UInt64

inductive Source where
  | cell | localValue | extensionReceiver | reifiedClass | reifiedNullable | reifiedMutableKind
  | contextualReceiver (index : Nat)

private def Source.encode : Source → UInt64
  | .cell => 0
  | .localValue => 1
  | .extensionReceiver => 2
  | .reifiedClass => 3
  | .reifiedNullable => 4
  | .reifiedMutableKind => 5
  | .contextualReceiver index => 6 + index.toUInt64

private def reifiedSource (input : CaptureInput) : Option Source :=
  if input.hasReifiedClass then some .reifiedClass
  else if input.hasReifiedNullable then some .reifiedNullable
  else if input.hasReifiedMutableKind then some .reifiedMutableKind
  else none

-- @describe word
def run (input : CaptureInput) : CaptureResult :=
  if input.hasLocal then
    ⟨if input.hasLocalSymbol then 2 else 1, #[Source.cell.encode, Source.localValue.encode]⟩
  else
    let contextual := (Array.range input.receiverCount.toNat).map (fun index => (Source.contextualReceiver index).encode)
    let withExtension :=
      if input.hasExtensionReceiver then contextual.push Source.extensionReceiver.encode else contextual
    let sources := match reifiedSource input with
      | some source => withExtension.push source.encode
      | none => withExtension
    ⟨0, sources⟩

theorem local_shadows_all_other_sources (input : CaptureInput) (h : input.hasLocal = true) :
    run input = ⟨if input.hasLocalSymbol then 2 else 1, #[0, 1]⟩ := by
  simp [run, h, Source.encode]

theorem receiver_order_before_class_token (input : CaptureInput)
    (hLocal : input.hasLocal = false) (hExt : input.hasExtensionReceiver = true)
    (hClass : input.hasReifiedClass = true) :
    (run input).sources =
      (((Array.range input.receiverCount.toNat).map (fun i => 6 + i.toUInt64)).push 2).push 3 := by
  simp [run, hLocal, hExt, reifiedSource, hClass, Source.encode]

theorem nullable_token_before_mutable_kind (input : CaptureInput)
    (hClass : input.hasReifiedClass = false) (hNullable : input.hasReifiedNullable = true) :
    reifiedSource input = some .reifiedNullable := by
  simp [reifiedSource, hClass, hNullable]

end ParserProofs.Runtime.JVMLocalFunctionCapture
