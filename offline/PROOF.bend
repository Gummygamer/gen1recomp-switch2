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

def L.fresh_build_tries_gpu(): {==}
def L.manual_marker_forces_cpu(present, failed, unfinished): {==}
def L.no_gpu_means_cpu(manual, failed, unfinished):
  match manual:
    case False{}: {==}
    case True{}: {==}
def L.fault_means_cpu(manual, present, unfinished):
  match manual:
    case False{}:
      match present:
        case False{}: {==}
        case True{}: {==}
    case True{}: {==}
def L.three_unfinished_means_cpu(manual, present, failed, n):
  match manual:
    case False{}:
      match present:
        case False{}: {==}
        case True{}:
          match failed:
            case False{}: {==}
            case True{}: {==}
    case True{}: {==}
def L.interrupted_gpu_gets_another_try(): {==}
def L.third_interrupted_start_gives_up(): {==}
def L.fault_is_permanent(s, e):
  match s:
    case P.GpuState{failed, unfinished}:
      match e:
        case P.EvStart{}: {==}
        case P.EvFinish{}: {==}
        case P.EvFault{}: {==}
def L.finish_clears_unfinished(s):
  match s:
    case P.GpuState{failed, unfinished}: {==}
def L.start_counts_an_attempt(s):
  match s:
    case P.GpuState{failed, unfinished}: {==}
def L.gpu_fault_retries_on_cpu(): {==}
def L.cpu_never_retries(o):
  match o:
    case P.OutOk{}: {==}
    case P.OutFault{}: {==}
def L.success_is_done(d):
  match d:
    case P.DevGpu{}: {==}
    case P.DevCpu{}: {==}
def L.submit_cap_fits_timeout(): {==}
def L.text_ubatch_in_range(): {==}
def L.dory_feed_forward_fits_timeout(): {==}
def L.dory_attention_fits_timeout(): {==}
def L.sprite_attention_fits_timeout(): {==}
def L.sprite_convolution_fits_timeout(): {==}
def L.current_map_first(a, b):
  match a:
    case True{}:
      match b:
        case True{}: {==}
        case False{}: {==}
    case False{}:
      match b:
        case True{}: {==}
        case False{}: {==}
def L.first_creature_first(current):
  match current:
    case True{}: {==}
    case False{}: {==}
def L.reuse_at_most_two(n):
  match n:
    case 0n: {==}
    case 1n+a:
      match a:
        case 0n: {==}
        case 1n+b: {==}
def L.reuse_saturates(n): {==}
def L.roster_makes_wilds_fakemon(own, k):
  match own:
    case 0n:
      match k:
        case 0n: {==}
        case 1n+j: {==}
    case 1n+a: {==}
def L.own_creature_makes_wilds_fakemon(k, reused): {==}
def L.empty_pool_stays_vanilla(): {==}
