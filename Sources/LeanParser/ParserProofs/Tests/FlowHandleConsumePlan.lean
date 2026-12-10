import ParserProofs.FlowHandleConsumePlan

namespace ParserProofs.Tests.FlowHandleConsumePlan

open ParserProofs.FlowHandleConsumePlan

example : plan {
    isSymbolBacked := true
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := true
    updatedRemainingConsumes := none
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 2
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 1
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := true
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 1
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := some 0
    releaseAfterConsume := true
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := none
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

example : plan {
    isSymbolBacked := false
    remainingConsumes := some 0
    isLiveAfter := false
  } = {
    retainForConsume := false
    updatedRemainingConsumes := none
    releaseAfterConsume := false
  } := by decide

end ParserProofs.Tests.FlowHandleConsumePlan
