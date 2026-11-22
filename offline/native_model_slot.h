// One large model resident at a time on Switch 2: the image model (~1.8 GB)
// and the text model (~3.7 GB) never coexist with the running game.
// Every transition comes from native_model_slot_table.h, generated from the
// proved Policy.bend (laws in LAWS.bend); this file only applies it atomically.
#pragma once
#include <atomic>
#include "native_model_slot_table.h"
extern std::atomic<int> ns2_model_slot;
// The text model stays resident between NPC replies (reloading 3.7 GB from
// the SD card takes tens of seconds); the image model evicts it on demand.
// Set by the text bridge; waits for an in-progress reply, then unloads.
extern void (*ns2_text_evict)();

// Opens the slot for owner (NS2_SLOT_IMAGE or NS2_SLOT_TEXT). Returns false
// when the proved policy refuses (text while the image model is resident).
inline bool ns2_slot_acquire(int owner) {
 const int req = owner == NS2_SLOT_IMAGE ? NS2_REQ_OPEN_IMAGE : NS2_REQ_OPEN_TEXT;
 for (;;) {
  int cur = ns2_model_slot.load();
  if (ns2_slot_evicts[cur][req]) {
   if (!ns2_text_evict) return false;
   ns2_text_evict(); // releases the text slot through ns2_slot_release
   continue;
  }
  const int next = ns2_slot_next[cur][req];
  if (next != owner) return false;
  if (ns2_model_slot.compare_exchange_strong(cur, next)) return true;
 }
}

inline void ns2_slot_release(int owner) {
 const int req = owner == NS2_SLOT_IMAGE ? NS2_REQ_CLOSE_IMAGE : NS2_REQ_CLOSE_TEXT;
 int cur = ns2_model_slot.load();
 while (!ns2_model_slot.compare_exchange_strong(cur, ns2_slot_next[cur][req])) {}
}
