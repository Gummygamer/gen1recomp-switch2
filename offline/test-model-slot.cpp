// Host test: the C++ slot follows the proved policy table.
// g++ -std=c++17 -I. test-model-slot.cpp -o /tmp/t && /tmp/t
#include <cassert>
#include <cstdio>
#include "native_model_slot.h"
std::atomic<int> ns2_model_slot{NS2_SLOT_FREE};
static int evictions = 0;
static void evict_text(){ evictions++; ns2_slot_release(NS2_SLOT_TEXT); }
void (*ns2_text_evict)() = evict_text;
int main(){
 assert(ns2_slot_acquire(NS2_SLOT_TEXT) && ns2_model_slot == NS2_SLOT_TEXT);
 assert(ns2_slot_acquire(NS2_SLOT_TEXT));                       // reopen keeps it
 assert(ns2_slot_acquire(NS2_SLOT_IMAGE) && evictions == 1);    // image evicts text
 assert(ns2_model_slot == NS2_SLOT_IMAGE);
 assert(!ns2_slot_acquire(NS2_SLOT_TEXT));                      // text never preempts
 ns2_slot_release(NS2_SLOT_TEXT);  assert(ns2_model_slot == NS2_SLOT_IMAGE); // not its slot
 ns2_slot_release(NS2_SLOT_IMAGE); assert(ns2_model_slot == NS2_SLOT_FREE);
 ns2_slot_release(NS2_SLOT_IMAGE); assert(ns2_model_slot == NS2_SLOT_FREE);  // no-op
 ns2_text_evict = nullptr;
 assert(ns2_slot_acquire(NS2_SLOT_TEXT));
 assert(!ns2_slot_acquire(NS2_SLOT_IMAGE));                     // cannot evict: refuse
 std::puts("model slot follows the proved policy");
}
