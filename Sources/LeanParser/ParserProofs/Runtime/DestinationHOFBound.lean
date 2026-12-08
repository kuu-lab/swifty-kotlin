import ParserProofs.DestinationHOFBound

namespace ParserProofs.Runtime.DestinationHOFBound

open ParserProofs.DestinationHOFBound

structure Input where
  callee : UInt8
  isMapReceiver : Bool
  argumentCount : UInt64
  projection0 : UInt8
  projection1 : UInt8

structure Result where
  bound : UInt8
  arity : UInt64
  argument0 : UInt8
  argument1 : UInt8
  valid : Bool

def calleeFromCode : Nat → Option Callee
  | 0 => some .filterTo
  | 1 => some .filterNotTo
  | 2 => some .mapTo
  | 3 => some .flatMapTo
  | 4 => some .mapNotNullTo
  | 5 => some .mapIndexedTo
  | 6 => some .mapIndexedNotNullTo
  | 7 => some .flatMapIndexedTo
  | 8 => some .associateTo
  | 9 => some .filterIndexedTo
  | 10 => some .mapKeysTo
  | 11 => some .mapValuesTo
  | _ => none

def projectionFromCode : Nat → Option Projection
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .«in»
  | 3 => some .star
  | 4 => some .missing
  | _ => none

def boundCode : Bound → UInt8
  | .mutableCollection => 0
  | .mutableMap => 1

def argumentCode : ArgumentPlan → UInt8
  | .useProjection => 0
  | .nothing => 1
  | .unused => 2

-- @describe word
def run (input : Input) : Result :=
  match calleeFromCode input.callee.toNat,
        projectionFromCode input.projection0.toNat,
        projectionFromCode input.projection1.toNat with
  | some callee, some first, some second =>
    let planned := ParserProofs.DestinationHOFBound.plan
      callee input.isMapReceiver input.argumentCount.toNat first second
    ⟨boundCode planned.bound, UInt64.ofNat planned.arity,
      argumentCode planned.argument0, argumentCode planned.argument1, true⟩
  | _, _, _ => ⟨0, 0, 0, 0, false⟩

end ParserProofs.Runtime.DestinationHOFBound
