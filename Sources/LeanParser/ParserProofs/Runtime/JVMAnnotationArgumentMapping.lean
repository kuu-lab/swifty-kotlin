/-
Word-array JVM annotation-constructor argument mapping for the generated typed
binding.  Input words are parameter-symbol presence bits followed by one
three-word row per argument: explicit-binding flag, binding parameter, spread
flag.
-/
import ParserProofs.JVMAnnotationArgumentMapping

namespace ParserProofs.Runtime.JVMAnnotationArgumentMapping

structure ScanInput where
  words : Array UInt64
  argumentCount : UInt64
  valueParameterCount : UInt64

structure ScanResult where
  words : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def isFlag (word : UInt64) : Bool :=
  word == 0 || word == 1

private def validInput (words : Array UInt64) (argumentCount parameterCount : Nat) : Bool :=
  words.size == parameterCount + 3 * argumentCount
    && (List.range parameterCount).all (fun index => isFlag (wordAt words index))
    && (List.range argumentCount).all (fun index =>
      let base := parameterCount + 3 * index
      isFlag (wordAt words base) && isFlag (wordAt words (base + 2)))

private def decodeParameters (words : Array UInt64) (parameterCount : Nat) : List Bool :=
  (List.range parameterCount).map (fun index => wordAt words index == 1)

private def decodeArguments (words : Array UInt64) (parameterCount argumentCount : Nat) :
    List ParserProofs.JVMAnnotationArgumentMapping.Argument :=
  (List.range argumentCount).map fun index =>
    let base := parameterCount + 3 * index
    { hasBinding := wordAt words base == 1
      bindingParameter := (wordAt words (base + 1)).toNat
      spread := wordAt words (base + 2) == 1 }

private def reasonCode : ParserProofs.JVMAnnotationArgumentMapping.InvalidReason → UInt64
  | .spread => 1
  | .outOfRange => 2
  | .duplicate => 3
  | .missingSymbol => 4

private def encodeRow : ParserProofs.JVMAnnotationArgumentMapping.Row → List UInt64
  | .valid parameter => [1, UInt64.ofNat parameter, 0]
  | .invalid parameter reason => [0, UInt64.ofNat parameter, reasonCode reason]

private def encodeRows : List ParserProofs.JVMAnnotationArgumentMapping.Row → List UInt64
  | [] => []
  | row :: rest => encodeRow row ++ encodeRows rest

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let argumentCount := input.argumentCount.toNat
  let parameterCount := input.valueParameterCount.toNat
  if !validInput input.words argumentCount parameterCount then
    ⟨#[]⟩
  else
    let parameters := decodeParameters input.words parameterCount
    let arguments := decodeArguments input.words parameterCount argumentCount
    let rows := ParserProofs.JVMAnnotationArgumentMapping.plan parameters arguments
    let complete := rows.length == arguments.length && rows.all ParserProofs.JVMAnnotationArgumentMapping.Row.isValid
    let encoded : List UInt64 :=
      [if complete then 1 else 0, UInt64.ofNat rows.length] ++ encodeRows rows
    ⟨encoded.toArray⟩

end ParserProofs.Runtime.JVMAnnotationArgumentMapping
