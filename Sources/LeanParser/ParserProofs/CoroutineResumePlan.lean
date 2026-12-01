namespace ParserProofs

inductive ExceptionRoute where
  | copyIntoThrownSlot
  | exitContinuationAndRethrow
  deriving DecidableEq, Repr

inductive SlotSource where
  | none
  | plan
  | override
  deriving DecidableEq, Repr

structure ResumeInput where
  isFirstBlock : Bool
  hasTransition : Bool
  hasThrownResultSlot : Bool
  isMutexAcquisition : Bool
  hasOverrideSlot : Bool
  hasPlanSlot : Bool
  deriving DecidableEq, Repr

def needsDispatcherEntry (input : ResumeInput) : Bool :=
  input.isFirstBlock || input.hasTransition

def exceptionRoute (input : ResumeInput) : ExceptionRoute :=
  if input.hasThrownResultSlot then
    .copyIntoThrownSlot
  else
    .exitContinuationAndRethrow

def skipCancellationCheck (input : ResumeInput) : Bool :=
  input.isMutexAcquisition

def slotSource (input : ResumeInput) : SlotSource :=
  if input.hasOverrideSlot then
    .override
  else if input.hasPlanSlot then
    .plan
  else
    .none

def encodeInput (input : ResumeInput) : UInt64 :=
  (if input.isFirstBlock then 1 else 0) +
  (if input.hasTransition then 2 else 0) +
  (if input.hasThrownResultSlot then 4 else 0) +
  (if input.isMutexAcquisition then 8 else 0) +
  (if input.hasOverrideSlot then 16 else 0) +
  (if input.hasPlanSlot then 32 else 0)

def decodeInput (flags : UInt64) : ResumeInput := {
  isFirstBlock := flags &&& 1 != 0
  hasTransition := flags &&& 2 != 0
  hasThrownResultSlot := flags &&& 4 != 0
  isMutexAcquisition := flags &&& 8 != 0
  hasOverrideSlot := flags &&& 16 != 0
  hasPlanSlot := flags &&& 32 != 0
}

def encodeRoute : ExceptionRoute → UInt64
  | .copyIntoThrownSlot => 0
  | .exitContinuationAndRethrow => 1

def encodeSlotSource : SlotSource → UInt64
  | .none => 0
  | .plan => 1
  | .override => 2

def encodeDecision (input : ResumeInput) : UInt64 :=
  (if needsDispatcherEntry input then 1 else 0) +
  encodeRoute (exceptionRoute input) * 2 +
  (if skipCancellationCheck input then 4 else 0) +
  encodeSlotSource (slotSource input) * 8

theorem first_block_always_needs_dispatcher_entry (input : ResumeInput)
    (h : input.isFirstBlock = true) :
    needsDispatcherEntry input = true := by
  simp [needsDispatcherEntry, h]

theorem transition_block_needs_dispatcher_entry (input : ResumeInput)
    (h : input.hasTransition = true) :
    needsDispatcherEntry input = true := by
  simp [needsDispatcherEntry, h]

theorem ordinary_block_has_no_dispatcher_entry (input : ResumeInput)
    (hfirst : input.isFirstBlock = false) (htrans : input.hasTransition = false) :
    needsDispatcherEntry input = false := by
  simp [needsDispatcherEntry, hfirst, htrans]

theorem thrown_slot_routes_exception_into_slot (input : ResumeInput)
    (h : input.hasThrownResultSlot = true) :
    exceptionRoute input = .copyIntoThrownSlot := by
  simp [exceptionRoute, h]

theorem no_thrown_slot_exits_and_rethrows (input : ResumeInput)
    (h : input.hasThrownResultSlot = false) :
    exceptionRoute input = .exitContinuationAndRethrow := by
  simp [exceptionRoute, h]

theorem mutex_acquisition_skips_cancellation (input : ResumeInput)
    (h : input.isMutexAcquisition = true) :
    skipCancellationCheck input = true := by
  simp [skipCancellationCheck, h]

theorem non_mutex_checks_cancellation (input : ResumeInput)
    (h : input.isMutexAcquisition = false) :
    skipCancellationCheck input = false := by
  simp [skipCancellationCheck, h]

theorem override_slot_wins_over_plan (input : ResumeInput)
    (h : input.hasOverrideSlot = true) :
    slotSource input = .override := by
  simp [slotSource, h]

theorem plan_slot_used_without_override (input : ResumeInput)
    (ho : input.hasOverrideSlot = false) (hp : input.hasPlanSlot = true) :
    slotSource input = .plan := by
  simp [slotSource, ho, hp]

theorem no_slot_without_override_or_plan (input : ResumeInput)
    (ho : input.hasOverrideSlot = false) (hp : input.hasPlanSlot = false) :
    slotSource input = .none := by
  simp [slotSource, ho, hp]

theorem decode_encode_input_roundtrip (input : ResumeInput) :
    decodeInput (encodeInput input) = input := by
  cases input with
  | mk f t r m o p =>
    cases f <;> cases t <;> cases r <;> cases m <;> cases o <;> cases p <;>
      native_decide

end ParserProofs
