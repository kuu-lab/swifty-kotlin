import ParserProofs.LinkerArgumentShape

/-!
Word-plan FFI for macOS linker `-force_load` pair planning.
Input layout: `[argumentCount]`, followed by each argument as
`[byteCount, byte0, byte1, ...]`. Output layout: `[valid, pathCount,
keptCount]`, followed by the extracted paths and then the kept arguments in
the same length-plus-byte-word encoding.
-/

namespace ParserProofs.Runtime.LinkerForceLoadPlanFFI

open ParserProofs.LinkerForceLoadPlan

private def invalidInput : UInt64 := 18446744073709551615

@[extern "kswiftk_lean_word_plan_read_input"]
opaque lfReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque lfWriteOutput (context : USize) (index value : UInt64) : IO Unit

def lfEncodeArgument (bytes : LFArgument) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

def lfEncodeArguments (arguments : List LFArgument) : List UInt64 :=
  arguments.flatMap lfEncodeArgument

def lfEncodePlan (plan : LFPlan) : List UInt64 :=
  [(if plan.valid then 1 else 0 : UInt64),
   UInt64.ofNat plan.forceLoadedPaths.length,
   UInt64.ofNat plan.keptArguments.length] ++
  lfEncodeArguments plan.forceLoadedPaths ++
  lfEncodeArguments plan.keptArguments

def lfBytesAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

def lfParseArguments : Nat → List UInt64 → List LFArgument → Option (List LFArgument)
  | 0, words, reversed =>
    if words.isEmpty then some reversed.reverse else none
  | count + 1, lengthWord :: rest, reversed =>
    let byteCount := lengthWord.toNat
    let (byteWords, tail) := rest.splitAt byteCount
    if byteWords.length == byteCount && lfBytesAreValid byteWords then
      let bytes := byteWords.map fun word => word.toUInt8
      lfParseArguments count tail (bytes :: reversed)
    else
      none
  | _ + 1, [], _ => none

def lfParseInput (words : List UInt64) : Option (List LFArgument) :=
  match words with
  | [] => none
  | countWord :: rest => lfParseArguments countWord.toNat rest []

def lfReadAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (lfReadInput context index.toUInt64)
  return words.toList

def lfWriteWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    lfWriteOutput context index.toUInt64 word
    lfWriteWords context rest (index + 1)

@[export kswiftk_lean_linker_force_load_plan_compute]
def lfCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let input ← lfReadAll context inputCount.toNat
  match lfParseInput input with
  | none => return invalidInput
  | some arguments =>
    let encoded := lfEncodePlan (lfPlan arguments)
    lfWriteWords context encoded 0
    return UInt64.ofNat encoded.length

/--
Input: `[fromDriver, executableInitial]`, then the shared length-prefixed
encoding for the path component, output marker, argument initials, and arguments.
Each initial is the first Swift Character's ASCII value, or zero.
Output: one word recording acceptance.
-/
@[export kswiftk_lean_linker_argument_shape_compute]
def shapeCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let input ← lfReadAll context inputCount.toNat
  let fromDriver :: executableInitial :: rest := input | return invalidInput
  let some (pathComponent :: marker :: argumentInitials :: arguments) := lfParseInput rest
    | return invalidInput
  if fromDriver > 1 || executableInitial > 127 || argumentInitials.length != arguments.length then
    return invalidInput
  let accepted := LinkerArgumentShape.accepts executableInitial.toUInt8 pathComponent marker
    argumentInitials (fromDriver == 1) arguments
  lfWriteOutput context 0 (if accepted then 1 else 0)
  return 1

end ParserProofs.Runtime.LinkerForceLoadPlanFFI
