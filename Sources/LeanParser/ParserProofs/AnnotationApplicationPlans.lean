import Std.Data.HashSet.Lemmas

/-! Annotation application: factory phases and duplicate/repeatability decisions. -/

section
set_option warningAsError true

namespace ParserProofs.AnnotationFactoryStages

inductive Phase where
  | record
  | typeCheck
  | runtimeFactory
  deriving DecidableEq

inductive Decision where
  | skip
  | metadata
  | dedicatedJSValidation
  | resolveConstruction
  | continueTypeChecking
  | createRuntimeFactory
  deriving DecidableEq

structure Input where
  phase : Phase
  recordFQName : List UInt8
  resolvedFQName : List UInt8
  argumentCount : Nat
  useSiteTarget : List UInt8
  factoryAlreadyExists : Bool
  annotationClassExists : Bool
  constructionTokensExist : Bool
  availableConstructorExists : Bool
  typeCheckSucceeded : Bool
  runtimeRetention : Bool
  deriving DecidableEq

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

def hasDedicatedJSValidation (input : Input) : Bool :=
  let name := input.resolvedFQName
  let hasArguments := input.argumentCount > 0
  if name == utf8 "kotlin.js.JsFileName" then true
  else if name == utf8 "kotlin.js.JsExport" || name == utf8 "kotlin.js.ExperimentalJsExport" ||
      name == utf8 "kotlin.js.JsStatic" || name == utf8 "kotlin.js.ExperimentalJsStatic" then hasArguments
  else name == utf8 "kotlin.js.ExperimentalJsFileName" &&
      input.useSiteTarget == utf8 "file" && hasArguments

def decide (input : Input) : Decision :=
  match input.phase with
  | .record =>
    if input.factoryAlreadyExists then .skip
    else if input.recordFQName == utf8 "kotlin.Metadata" then .metadata
    else .resolveConstruction
  | .typeCheck =>
    if input.factoryAlreadyExists then .skip
    else if !input.annotationClassExists || !input.constructionTokensExist || !input.availableConstructorExists then .skip
    else if hasDedicatedJSValidation input then .dedicatedJSValidation
    else .continueTypeChecking
  | .runtimeFactory =>
    if input.factoryAlreadyExists || !input.typeCheckSucceeded || !input.runtimeRetention then .skip
    else .createRuntimeFactory

private def ordinary : Input := {
  phase := .typeCheck
  recordFQName := utf8 "sample.Tag"
  resolvedFQName := utf8 "sample.Tag"
  argumentCount := 0
  useSiteTarget := utf8 ""
  factoryAlreadyExists := false
  annotationClassExists := true
  constructionTokensExist := true
  availableConstructorExists := true
  typeCheckSucceeded := false
  runtimeRetention := false
}

theorem metadata_is_handled_before_construction_resolution :
    decide { ordinary with phase := .record, recordFQName := utf8 "kotlin.Metadata" } = .metadata := by
  decide +kernel

theorem existing_factory_skips_repeated_type_check :
    decide { ordinary with factoryAlreadyExists := true } = .skip := by
  decide +kernel

theorem js_export_arguments_use_dedicated_validation :
    decide { ordinary with resolvedFQName := utf8 "kotlin.js.JsExport", argumentCount := 1 } =
      .dedicatedJSValidation := by
  decide +kernel

theorem js_file_name_is_always_dedicated :
    decide { ordinary with resolvedFQName := utf8 "kotlin.js.JsFileName" } = .dedicatedJSValidation := by
  decide +kernel

theorem experimental_js_file_name_is_dedicated_only_on_file :
    decide { ordinary with
      resolvedFQName := utf8 "kotlin.js.ExperimentalJsFileName"
      argumentCount := 1
      useSiteTarget := utf8 "file" } = .dedicatedJSValidation ∧
    decide { ordinary with
      resolvedFQName := utf8 "kotlin.js.ExperimentalJsFileName"
      argumentCount := 1
      useSiteTarget := utf8 "class" } = .continueTypeChecking := by
  decide +kernel

theorem eligible_ordinary_annotation_continues_type_checking :
    decide ordinary = .continueTypeChecking := by
  decide +kernel

theorem runtime_factory_requires_success_and_runtime_retention :
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := true
      runtimeRetention := true } = .createRuntimeFactory ∧
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := false
      runtimeRetention := true } = .skip ∧
    decide { ordinary with
      phase := .runtimeFactory
      typeCheckSucceeded := true
      runtimeRetention := false } = .skip ∧
    decide { ordinary with
      phase := .runtimeFactory
      factoryAlreadyExists := true
      typeCheckSucceeded := true
      runtimeRetention := true } = .skip := by
  decide +kernel

end ParserProofs.AnnotationFactoryStages
end

section
namespace ParserProofs.AnnotationRepeatability

abbrev UseSite := UInt64 × UInt64

private def markDuplicate (state : Std.HashSet UseSite × Array Bool) (use : UseSite) :
    Std.HashSet UseSite × Array Bool :=
  let (duplicate, seen) := state.1.containsThenInsert use
  (seen, state.2.push duplicate)

def duplicateMask (uses : Array UseSite) : Array Bool :=
  (uses.foldl markDuplicate (∅, #[])).2

def duplicateMaskSpec (seen : List UseSite) : List UseSite → List Bool
  | [] => []
  | use :: rest => seen.contains use :: duplicateMaskSpec (use :: seen) rest

private theorem fold_matches (uses seen : List UseSite) (set : Std.HashSet UseSite)
    (h : ∀ key, set.contains key = seen.contains key) (out : Array Bool) :
    (uses.foldl markDuplicate (set, out)).2.toList = out.toList ++ duplicateMaskSpec seen uses := by
  induction uses generalizing seen set out with
  | nil => simp [duplicateMaskSpec]
  | cons use rest ih =>
    simp only [List.foldl_cons, markDuplicate, Std.HashSet.containsThenInsert_fst,
      Std.HashSet.containsThenInsert_snd]
    rw [ih (use :: seen) (set.insert use) ?_ (out.push (set.contains use))]
    · simp [duplicateMaskSpec, h]
    · intro key
      rw [Std.HashSet.contains_insert, h]
      by_cases same : use = key
      · subst key
        simp
      · simp [same, Ne.symm same]

theorem duplicateMask_eq_spec (uses : Array UseSite) :
    (duplicateMask uses).toList = duplicateMaskSpec [] uses.toList := by
  rw [duplicateMask, ← Array.foldl_toList, fold_matches uses.toList [] ∅ (by simp)]
  rfl

def rejectDuplicate (hasRepeatable hasJvmRepeatable : Bool) : Bool :=
  !hasRepeatable && !hasJvmRepeatable

theorem rejectDuplicate_iff (hasRepeatable hasJvmRepeatable : Bool) :
    rejectDuplicate hasRepeatable hasJvmRepeatable = true ↔
      hasRepeatable = false ∧ hasJvmRepeatable = false := by
  cases hasRepeatable <;> cases hasJvmRepeatable <;> decide

end ParserProofs.AnnotationRepeatability
end
