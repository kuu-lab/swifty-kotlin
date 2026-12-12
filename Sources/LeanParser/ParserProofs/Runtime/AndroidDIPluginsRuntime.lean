import ParserProofs.AndroidDIPlugins

set_option warningAsError true

/- Record-shaped call application plan for the generated word binding. -/

namespace ParserProofs.Runtime.HiltViewModelCallPlan

open ParserProofs.HiltViewModel

structure Input where
  hasExplicitOwner : UInt8
  hasComposer : UInt8
  hasReifiedType : UInt8
  parameterCount : UInt64
  defaultIndex : UInt64
  maskBitWidth : UInt64

structure Result where
  apply : UInt8
  error : UInt64
  ownerSource : UInt64
  useLocalNullCheck : UInt8
  keyIsNull : UInt8
  extrasAreNull : UInt8
  defaultMask : UInt64
  defaultMaskWord : UInt64

def errorTag : CallError → UInt64
  | .none => 0
  | .missingComposerOrType => 1
  | .invalidDefaultMask => 2

def ownerTag : OwnerSource → UInt64
  | .none => 0
  | .explicit => 1
  | .local => 2

def encode (plan : CallPlan) : Result :=
  ⟨if plan.error == .none then 1 else 0,
   errorTag plan.error,
   ownerTag plan.ownerSource,
   if plan.useLocalNullCheck then 1 else 0,
   if plan.keyIsNull then 1 else 0,
   if plan.extrasAreNull then 1 else 0,
   UInt64.ofNat plan.defaultMask,
   UInt64.ofNat plan.defaultMaskWord⟩

-- @describe word ParserProofs.Runtime.HiltViewModelCallPlan.run
def run (input : Input) : Result :=
  encode (planCall {
    hasExplicitOwner := input.hasExplicitOwner != 0
    hasComposer := input.hasComposer != 0
    hasReifiedType := input.hasReifiedType != 0
    parameterCount := input.parameterCount.toNat
    defaultIndex := input.defaultIndex.toNat
    maskBitWidth := input.maskBitWidth.toNat
  })

end ParserProofs.Runtime.HiltViewModelCallPlan

/- Typed scan bridge for AndroidX Hilt classpath compatibility. The byte
   stream is little-endian. Strings are UInt64 byte lengths followed by UTF-8
   bytes. Method flags are bit 0 static, bit 1 protected, bit 2 package-private. -/

namespace ParserProofs.Runtime.HiltViewModelClasspath

open ParserProofs.HiltViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  compatible : UInt8
  version : UInt64
  rejection : UInt64
  reifiedPlusOne : UInt64
  ownerPlusOne : UInt64
  factoryPlusOne : UInt64
  modelPlusOne : UInt64
  observations : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else none

def hasBit (flags bit : Nat) : Bool :=
  bit != 0 && (flags / bit) % 2 == 1

def readMethod (bytes : List UInt8) (pos : Nat) : Option (MethodRow × Nat) := do
  let (name, afterName) ← readString bytes pos
  let (descriptor, afterDescriptor) ← readString bytes afterName
  let (flags, finish) ← readU64 bytes afterDescriptor
  some (⟨name, descriptor, hasBit flags 1, hasBit flags 2, hasBit flags 4⟩, finish)

def readMethods (bytes : List UInt8) (pos : Nat) : Nat → Option (List MethodRow × Nat)
  | 0 => some ([], pos)
  | count + 1 => do
    let (method, next) ← readMethod bytes pos
    let (methods, finish) ← readMethods bytes next count
    some (method :: methods, finish)

def statusOf (present : Bool) : Nat → FacadeStatus
  | 1 => .nonKotlin
  | 2 => .kotlinNonFile
  | 3 => .kotlinFile
  | _ => if present then .nonKotlin else .missing

def readClassInput (bytes : List UInt8) (pos : Nat) : Option (ClassInput × Nat) := do
  let (presentWord, afterPresent) ← readU64 bytes pos
  if presentWord != 0 && presentWord != 1 then none
  let present := presentWord == 1
  let (statusWord, afterStatus) ← readU64 bytes afterPresent
  let (owner, afterOwner) ← readString bytes afterStatus
  let (methodCount, afterCount) ← readU64 bytes afterOwner
  let (methods, finish) ← readMethods bytes afterCount methodCount
  some (⟨present, statusOf present statusWord, owner, methods⟩, finish)

def parseInput (bytes : List UInt8) : Option ClasspathFacts := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (composeWord, afterCompose) ← readU64 bytes afterSchema
  if composeWord != 0 && composeWord != 1 then none
  let (hiltFacade, afterHilt) ← readClassInput bytes afterCompose
  let (localOwner, afterLocal) ← readClassInput bytes afterHilt
  let (viewModelFacade, finish) ← readClassInput bytes afterLocal
  if finish == bytes.length then
    some ⟨composeWord == 1, hiltFacade, localOwner, viewModelFacade⟩
  else none

def versionTag : Version → UInt64
  | .none => 0
  | .legacy => 1
  | .keyed => 2

def rejectionTag : Rejection → UInt64
  | .none => 0
  | .noComposeRuntime => 1
  | .incompleteFacade => 2
  | .reifiedWrongStaticness => 3
  | .reifiedInaccessible => 4
  | .unsupportedKeyedVersion => 5
  | .missingReified => 6
  | .missingOwnerAccessor => 7
  | .missingFactory => 8
  | .missingViewModel => 9

def plusOne : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

def encode (wellFormed : UInt8) (selection : Selection) : ScanResult :=
  ⟨wellFormed,
   if selection.compatible then 1 else 0,
   versionTag selection.version,
   rejectionTag selection.rejection,
   plusOne selection.reifiedIndex,
   plusOne selection.ownerIndex,
   plusOne selection.factoryIndex,
   plusOne selection.modelIndex,
   UInt64.ofNat selection.observations⟩

def malformed : ScanResult :=
  encode 0 (incomplete .missingReified 0)

-- @describe word ParserProofs.Runtime.HiltViewModelClasspath.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => malformed
  | some facts => encode 1 (selectClasspath facts)

end ParserProofs.Runtime.HiltViewModelClasspath

/- Typed scan bridge for classifying one candidate `hiltViewModel` method.
   The byte stream is little-endian: schema, owner, method name, descriptor.
   Strings are UInt64 byte lengths followed by UTF-8 bytes. -/

namespace ParserProofs.Runtime.HiltViewModelMethodIdentity

open ParserProofs.HiltViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  version : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else none

def parseInput (bytes : List UInt8) : Option (String × String × String) := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (owner, afterOwner) ← readString bytes afterSchema
  let (name, afterName) ← readString bytes afterOwner
  let (descriptor, finish) ← readString bytes afterName
  if finish == bytes.length then some (owner, name, descriptor) else none

def versionTag : Version → UInt64
  | .none => 0
  | .legacy => 1
  | .keyed => 2

-- @describe word ParserProofs.Runtime.HiltViewModelMethodIdentity.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0⟩
  | some (owner, name, descriptor) => ⟨1, versionTag (classifyReified owner name descriptor)⟩

end ParserProofs.Runtime.HiltViewModelMethodIdentity

namespace ParserProofs.Runtime.MetroEntrySelection

open ParserProofs.MetroEntrySelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else none

def readNats (bytes : List UInt8) (pos : Nat) : Nat → Option (List Nat × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readU64 bytes pos with
    | none => none
    | some (value, next) =>
      match readNats bytes next count with
      | none => none
      | some (values, finish) => some (value :: values, finish)

def readMethod (bytes : List UInt8) (pos : Nat) : Option (MethodInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (id, afterId) =>
    match readString bytes afterId with
    | none => none
    | some (key, afterKey) =>
      match readU64 bytes afterKey with
      | none => none
      | some (flags, afterFlags) =>
        match readU64 bytes afterFlags with
        | none => none
        | some (parameterCount, finish) =>
          some (⟨id, key, (flags / 1) % 2 == 1, (flags / 2) % 2 == 1, parameterCount, (flags / 4) % 2 == 1⟩, finish)

def readMethods (bytes : List UInt8) (pos : Nat) : Nat → Option (List MethodInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readMethod bytes pos with
    | none => none
    | some (method, next) =>
      match readMethods bytes next count with
      | none => none
      | some (methods, finish) => some (method :: methods, finish)

def readOwner (bytes : List UInt8) (pos : Nat) : Option (OwnerInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (interfaceCount, afterInterfaces) =>
    match readNats bytes afterInterfaces interfaceCount with
    | none => none
    | some (interfaces, afterInterfaceList) =>
      match readU64 bytes afterInterfaceList with
      | none => none
      | some (methodCount, afterMethods) =>
        match readMethods bytes afterMethods methodCount with
        | none => none
        | some (methods, finish) => some (⟨interfaces, methods⟩, finish)

def readOwners (bytes : List UInt8) (pos : Nat) : Nat → Option (List OwnerInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readOwner bytes pos with
    | none => none
    | some (owner, next) =>
      match readOwners bytes next count with
      | none => none
      | some (owners, finish) => some (owner :: owners, finish)

def parseInput (bytes : List UInt8) : Option (List OwnerInput) :=
  match readU64 bytes 0 with
  | none => none
  | some (ownerCount, afterCount) =>
    match readOwners bytes afterCount ownerCount with
    | none => none
    | some (owners, finish) => if finish == bytes.length then some owners else none

def packSuccess (methods : List MethodInput) : Array UInt64 :=
  methods.foldl (fun acc method => acc.push (UInt64.ofNat method.id)) #[1, UInt64.ofNat methods.length]

-- @describe word ParserProofs.Runtime.MetroEntrySelection.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[2]⟩
  | some owners =>
    match firstInvalid owners with
    | some method => ⟨#[0, UInt64.ofNat method.id]⟩
    | none => ⟨packSuccess (selectEntries owners)⟩

end ParserProofs.Runtime.MetroEntrySelection

/-
Byte-array Metro qualifier key canonicalization for the generated word binding.
-/

namespace ParserProofs.Runtime.MetroQualifierKey

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def packOutput (bytes : List UInt8) : Array UInt64 := Id.run do
  let arr := bytes.toArray
  let total := arr.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| (arr[idx]!.toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word ParserProofs.Runtime.MetroQualifierKey.run
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput ((ParserProofs.MetroQualifierKey.canonicalQualifierKey input.bytes.toList).getD [])⟩

end ParserProofs.Runtime.MetroQualifierKey

/-
Glance activity-call ABI planning for the generated word binding.
-/

namespace ParserProofs.Runtime.GlanceActivityActionCall

open ParserProofs.GlanceActivityAction

structure CallInput where
  hasTypeArgument : Bool
  isConcreteClass : Bool
  hasParametersArgument : Bool

structure CallResult where
  requiresDiagnostic : Bool
  route : UInt64
  argumentCount : UInt64
  firstArgument : UInt64
  secondArgument : UInt64
  thirdArgument : UInt64
  fourthArgument : UInt64
  mask : UInt64

def routeCode : ActivityCallRoute → UInt64
  | .none => 0
  | .ordinary => 1
  | .default => 2

def slotCode : ActivityArgumentSlot → UInt64
  | .activity => 0
  | .explicitParameters => 1
  | .zeroParameters => 2
  | .defaultMask => 3
  | .zeroMarker => 4

def nthSlot : List ActivityArgumentSlot → Nat → Option ActivityArgumentSlot
  | [], _ => none
  | slot :: _, 0 => some slot
  | _ :: rest, index + 1 => nthSlot rest index

def encodeSlotAt (arguments : List ActivityArgumentSlot) (index : Nat) : UInt64 :=
  match nthSlot arguments index with
  | some slot => slotCode slot
  | none => 255

-- @describe word ParserProofs.Runtime.GlanceActivityActionCall.run
def run (input : CallInput) : CallResult :=
  let plan := planActivityCall input.hasTypeArgument input.isConcreteClass input.hasParametersArgument
  { requiresDiagnostic := plan.requiresDiagnostic
    route := routeCode plan.route
    argumentCount := UInt64.ofNat plan.arguments.length
    firstArgument := encodeSlotAt plan.arguments 0
    secondArgument := encodeSlotAt plan.arguments 1
    thirdArgument := encodeSlotAt plan.arguments 2
    fourthArgument := encodeSlotAt plan.arguments 3
    mask := UInt64.ofNat plan.mask }

end ParserProofs.Runtime.GlanceActivityActionCall

/-
Length-framed Glance method-table decoding for the generated word binding.
-/

namespace ParserProofs.Runtime.GlanceActivityActionTarget

open ParserProofs.GlanceActivityAction

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readUInt32LE : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest =>
      some (b0.toNat + b1.toNat * 256 + b2.toNat * 65536 + b3.toNat * 16777216, rest)
  | _ => none

def readFrame (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (count, rest) ← readUInt32LE bytes
  if rest.length < count then
    none
  else
    some (rest.take count, rest.drop count)

def parseMethod (bytes : List UInt8) : Option (MethodFacts × List UInt8) := do
  let (owner, afterOwner) ← readFrame bytes
  let (name, afterName) ← readFrame afterOwner
  let (descriptor, afterDescriptor) ← readFrame afterName
  match afterDescriptor with
  | flag :: rest =>
      if flag.toNat <= 1 then
        some ({ owner, name, descriptor, isStatic := flag == 1 }, rest)
      else
        none
  | [] => none

def parseMethods : Nat → List UInt8 → List MethodFacts → Option (List MethodFacts × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | count + 1, bytes, reversed =>
      match parseMethod bytes with
      | none => none
      | some (method, rest) => parseMethods count rest (method :: reversed)

def parseDefaultMethod (bytes : List UInt8) : Option (DefaultMethodFacts × List UInt8) := do
  let (name, afterName) ← readFrame bytes
  let (descriptor, rest) ← readFrame afterName
  some ({ name, descriptor }, rest)

def parseDefaultMethods : Nat → List UInt8 → List DefaultMethodFacts → Option (List DefaultMethodFacts × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | count + 1, bytes, reversed =>
      match parseDefaultMethod bytes with
      | none => none
      | some (method, rest) => parseDefaultMethods count rest (method :: reversed)

def parseInput (bytes : List UInt8) : Option (List MethodFacts × List DefaultMethodFacts) := do
  let (ordinaryCount, afterOrdinaryCount) ← readUInt32LE bytes
  let (ordinary, afterOrdinary) ← parseMethods ordinaryCount afterOrdinaryCount []
  let (defaultCount, afterDefaultCount) ← readUInt32LE afterOrdinary
  let (defaults, rest) ← parseDefaultMethods defaultCount afterDefaultCount []
  if rest.isEmpty then
    some (ordinary, defaults)
  else
    none

def encodeIndex : Option Nat → UInt64
  | some index => UInt64.ofNat (index + 1)
  | none => 0

-- @describe word ParserProofs.Runtime.GlanceActivityActionTarget.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[]⟩
  | some (ordinary, defaults) =>
      let scan := scanTarget ordinary defaults
      ⟨#[encodeIndex scan.reifiedIndex, encodeIndex scan.ordinaryIndex, encodeIndex scan.defaultIndex]⟩

end ParserProofs.Runtime.GlanceActivityActionTarget

namespace ParserProofs.Runtime.ComposeCallbackCarriersFFI

@[export kswiftk_lean_compose_callback_carriers_compute]
def compute (descriptors : Array String) (callbacks : Array Nat) (leading : USize) : Bool :=
  let count := descriptors.size / 2
  ComposeCallbackCarriers.matchesSignature (descriptors.extract 0 count) (descriptors.extract count descriptors.size)
    callbacks leading.toNat

end ParserProofs.Runtime.ComposeCallbackCarriersFFI

/-
Record-shaped compose mask plan for the generated word binding.
-/

namespace ParserProofs.Runtime.ComposeMaskPlan

structure Input where
  paramCount : UInt64
  hasDefault : UInt8
  maskCount : UInt64

structure Result where
  valid : UInt8
  changes : UInt64
  defaults : UInt64

-- @describe word ParserProofs.Runtime.ComposeMaskPlan.run
def run (input : Input) : Result :=
  match ParserProofs.composeMaskPlan input.paramCount.toNat (input.hasDefault != 0) input.maskCount.toNat with
  | some (changes, defaults) => ⟨1, UInt64.ofNat changes, UInt64.ofNat defaults⟩
  | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.ComposeMaskPlan
