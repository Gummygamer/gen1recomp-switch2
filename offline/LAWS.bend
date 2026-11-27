import Base
import ./Policy.bend as P
law no_missing_model:
  for front: Bool
  for back: Bool
  {P.publish(False{}, front, back) == False{} : Bool}
law no_missing_front:
  for model: Bool
  for back: Bool
  {P.publish(model, False{}, back) == False{} : Bool}
law no_missing_back:
  for model: Bool
  for front: Bool
  {P.publish(model, front, False{}) == False{} : Bool}
law valid_publish:
  {P.publish(True{}, True{}, True{}) == True{} : Bool}

# Model residency: the image model can always start; it never shares memory
# with the text model, which never preempts it; each side frees only its own.
law image_open_always_gets_slot:
  for s: P.Slot
  {P.slot(s, P.ReqOpenImage{}) == P.SlotImage{} : P.Slot}
law text_never_preempts_image:
  {P.slot(P.SlotImage{}, P.ReqOpenText{}) == P.SlotImage{} : P.Slot}
law text_opens_when_no_image:
  {P.slot(P.SlotFree{}, P.ReqOpenText{}) == P.SlotText{} : P.Slot}
law text_reopen_keeps_slot:
  {P.slot(P.SlotText{}, P.ReqOpenText{}) == P.SlotText{} : P.Slot}
law image_close_frees_only_image:
  {P.slot(P.SlotImage{}, P.ReqCloseImage{}) == P.SlotFree{} : P.Slot}
law text_close_frees_only_text:
  {P.slot(P.SlotText{}, P.ReqCloseText{}) == P.SlotFree{} : P.Slot}
law image_close_keeps_text:
  {P.slot(P.SlotText{}, P.ReqCloseImage{}) == P.SlotText{} : P.Slot}
law text_close_keeps_image:
  {P.slot(P.SlotImage{}, P.ReqCloseText{}) == P.SlotImage{} : P.Slot}
law closing_image_when_free_is_noop:
  {P.slot(P.SlotFree{}, P.ReqCloseImage{}) == P.SlotFree{} : P.Slot}
law closing_text_when_free_is_noop:
  {P.slot(P.SlotFree{}, P.ReqCloseText{}) == P.SlotFree{} : P.Slot}

# Eviction happens exactly when the image model replaces the text model.
law evicts_text_for_image:
  {P.evicts(P.SlotText{}, P.ReqOpenImage{}) == True{} : Bool}
law no_eviction_when_free:
  for r: P.SlotReq
  {P.evicts(P.SlotFree{}, r) == False{} : Bool}
law no_eviction_when_image:
  for r: P.SlotReq
  {P.evicts(P.SlotImage{}, r) == False{} : Bool}
law opening_text_never_evicts:
  for s: P.Slot
  {P.evicts(s, P.ReqOpenText{}) == False{} : Bool}

# Artwork: local only with a body double and a successful local run; hosted
# art next when configured; procedural art only as the last resort.
law local_success_is_used:
  for hosted: Bool
  {P.art(True{}, True{}, True{}, hosted) == P.ArtLocal{} : P.Art}
law no_local_without_double_hosted:
  for ready: Bool
  for ok: Bool
  {P.art(ready, False{}, ok, True{}) == P.ArtHosted{} : P.Art}
law no_local_without_double_procedural:
  for ready: Bool
  for ok: Bool
  {P.art(ready, False{}, ok, False{}) == P.ArtProcedural{} : P.Art}
law no_local_without_model_hosted:
  for double: Bool
  for ok: Bool
  {P.art(False{}, double, ok, True{}) == P.ArtHosted{} : P.Art}
law no_local_without_model_procedural:
  for double: Bool
  for ok: Bool
  {P.art(False{}, double, ok, False{}) == P.ArtProcedural{} : P.Art}
law failed_local_prefers_hosted:
  {P.art(True{}, True{}, False{}, True{}) == P.ArtHosted{} : P.Art}
law failed_local_without_hosted_is_procedural:
  {P.art(True{}, True{}, False{}, False{}) == P.ArtProcedural{} : P.Art}

# Text: the on-device model always answers first (nothing goes to the
# network); hosted NIM only with a key; otherwise the request is refused.
law local_text_first:
  for key: Bool
  {P.route(True{}, key) == P.RouteLocal{} : P.Route}
law hosted_needs_key:
  {P.route(False{}, False{}) == P.RouteRefuse{} : P.Route}
law hosted_with_key:
  {P.route(False{}, True{}) == P.RouteHosted{} : P.Route}

# GPU health (native_gpu.h, both bridges). A fresh build tries the GPU; a
# manual cpu-only marker, a missing GPU, a GPU fault or three unfinished GPU
# attempts send the model to the CPU.
law fresh_build_tries_gpu:
  {P.device(False{}, True{}, P.gpu_failed(P.gpu_fresh()), P.gpu_unfinished(P.gpu_fresh())) == P.DevGpu{} : P.Device}
law manual_marker_forces_cpu:
  for present: Bool
  for failed: Bool
  for unfinished: Nat
  {P.device(True{}, present, failed, unfinished) == P.DevCpu{} : P.Device}
law no_gpu_means_cpu:
  for manual: Bool
  for failed: Bool
  for unfinished: Nat
  {P.device(manual, False{}, failed, unfinished) == P.DevCpu{} : P.Device}
law fault_means_cpu:
  for manual: Bool
  for present: Bool
  for unfinished: Nat
  {P.device(manual, present, True{}, unfinished) == P.DevCpu{} : P.Device}
law three_unfinished_means_cpu:
  for manual: Bool
  for present: Bool
  for failed: Bool
  for n: Nat
  {P.device(manual, present, failed, 3n+n) == P.DevCpu{} : P.Device}
law interrupted_gpu_gets_another_try:
  {P.device(False{}, True{}, False{}, P.gpu_unfinished(P.gpu_next(P.gpu_next(P.gpu_fresh(), P.EvStart{}), P.EvStart{}))) == P.DevGpu{} : P.Device}
law third_interrupted_start_gives_up:
  {P.device(False{}, True{}, False{}, P.gpu_unfinished(P.gpu_next(P.gpu_next(P.gpu_next(P.gpu_fresh(), P.EvStart{}), P.EvStart{}), P.EvStart{}))) == P.DevCpu{} : P.Device}
# Once a fault is recorded no later event forgets it, so this build never
# uses the GPU again.
law fault_is_permanent:
  for s: P.GpuState
  for e: P.GpuEvent
  {P.gpu_failed(P.gpu_next(P.gpu_next(s, P.EvFault{}), e)) == True{} : Bool}
law finish_clears_unfinished:
  for s: P.GpuState
  {P.gpu_unfinished(P.gpu_next(s, P.EvFinish{})) == 0n : Nat}
law start_counts_an_attempt:
  for s: P.GpuState
  {P.gpu_unfinished(P.gpu_next(s, P.EvStart{})) == 1n+P.gpu_unfinished(s) : Nat}

# A request that faults on the GPU is answered again on the CPU; one that
# fails on the CPU is not retried (at most one retry, never a loop).
law gpu_fault_retries_on_cpu:
  {P.after(P.DevGpu{}, P.OutFault{}) == P.ActRetryCpu{} : P.Action}
law cpu_never_retries:
  for o: P.Outcome
  {P.is_retry(P.after(P.DevCpu{}, o)) == False{} : Bool}
law success_is_done:
  for d: P.Device
  {P.after(d, P.OutOk{}) == P.ActDone{} : P.Action}

# GPU work fits OunceVK's channel timeout with the safety margin, assuming the
# worst-case rate in Policy.bend: a full submission, and a submission carrying
# each model's largest single operation.
law submit_cap_fits_timeout:
  {P.submit_fits(0) == True{} : Bool}
law text_ubatch_in_range:
  {(P.text_ubatch() <= 4096 : U32) == True{} : Bool}
law dory_feed_forward_fits_timeout:
  {P.submit_fits(P.text_node_mflop()) == True{} : Bool}
law dory_attention_fits_timeout:
  {P.submit_fits(P.text_attention_mflop()) == True{} : Bool}
law sprite_attention_fits_timeout:
  {P.submit_fits(P.image_attention_mflop()) == True{} : Bool}
law sprite_convolution_fits_timeout:
  {P.submit_fits(P.image_conv_mflop()) == True{} : Bool}

# Fakemon scheduling: every job for the player's map runs before any job for
# another map, and a map's first creature before a second one.
law current_map_first:
  for a: Bool
  for b: Bool
  {Nat.is_lt(P.job_rank(True{}, a), P.job_rank(False{}, b)) == True{} : Bool}
law first_creature_first:
  for current: Bool
  {Nat.is_lt(P.job_rank(current, True{}), P.job_rank(current, False{})) == True{} : Bool}
# A map borrows at most two creatures from other maps, and as soon as any
# other creature exists, entering a map turns its wild encounters into
# Fakemon (no vanilla wilds while the map's own pair is still being made).
law reuse_at_most_two:
  for n: Nat
  {Nat.is_le(P.reuse_target(n), 2n) == True{} : Bool}
law reuse_saturates:
  for n: Nat
  {P.reuse_target(2n+n) == 2n : Nat}
law roster_makes_wilds_fakemon:
  for own: Nat
  for k: Nat
  {P.wild_fakemon(own, P.reuse_target(1n+k)) == True{} : Bool}
law own_creature_makes_wilds_fakemon:
  for k: Nat
  for reused: Nat
  {P.wild_fakemon(1n+k, reused) == True{} : Bool}
law empty_pool_stays_vanilla:
  {P.wild_fakemon(0n, P.reuse_target(0n)) == False{} : Bool}
