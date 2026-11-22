import Base
import ./Policy.bend as P
import ./LAWS.bend as L
def L.no_missing_model(front, back): {==}
def L.no_missing_front(model, back):
  match model:
    case False{}: {==}
    case True{}: {==}
def L.no_missing_back(model, front):
  match model:
    case False{}: {==}
    case True{}:
      match front:
        case False{}: {==}
        case True{}: {==}
def L.valid_publish(): {==}

def L.image_open_always_gets_slot(s):
  match s:
    case P.SlotFree{}: {==}
    case P.SlotImage{}: {==}
    case P.SlotText{}: {==}
def L.text_never_preempts_image(): {==}
def L.text_opens_when_no_image(): {==}
def L.text_reopen_keeps_slot(): {==}
def L.image_close_frees_only_image(): {==}
def L.text_close_frees_only_text(): {==}
def L.image_close_keeps_text(): {==}
def L.text_close_keeps_image(): {==}
def L.closing_image_when_free_is_noop(): {==}
def L.closing_text_when_free_is_noop(): {==}
def L.evicts_text_for_image(): {==}
def L.no_eviction_when_free(r): {==}
def L.no_eviction_when_image(r): {==}
def L.opening_text_never_evicts(s):
  match s:
    case P.SlotFree{}: {==}
    case P.SlotImage{}: {==}
    case P.SlotText{}: {==}
def L.local_success_is_used(hosted): {==}
def L.no_local_without_double_hosted(ready, ok):
  match ready:
    case False{}: {==}
    case True{}: {==}
def L.no_local_without_double_procedural(ready, ok):
  match ready:
    case False{}: {==}
    case True{}: {==}
def L.no_local_without_model_hosted(double, ok): {==}
def L.no_local_without_model_procedural(double, ok): {==}
def L.failed_local_prefers_hosted(): {==}
def L.failed_local_without_hosted_is_procedural(): {==}
def L.local_text_first(key): {==}
def L.hosted_needs_key(): {==}
def L.hosted_with_key(): {==}
