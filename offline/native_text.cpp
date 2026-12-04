// LuaJIT C module for on-device text generation through llama.cpp (Dory
// fork, built on the image engine's ggml). The model is Qwen3.5 0.8B on the
// CPU: Dory 1.0 4B on the Switch 2 GPU crashed the console on its first
// request (system error, no log; 2026-11-27), and Dory is too slow on the CPU.
// Used from LOVE worker threads by the Fakemon and NPC chat mods and Rillwright.
//   ns2text.ready() -> bool                 model file present
//   ns2text.open([loops]) -> "vulkan"|"cpu" loads the model (loops: Dory only)
//   ns2text.generate{prompt=, max_tokens=, temperature=, top_p=, seed=, grammar=} -> text
//   ns2text.close()                         frees it (the image model can then load)
// Prompts arrive already in the model's chat format; every call starts from
// an empty KV cache, so conversation history lives in the prompt.
#include <functional>
#include <llama.h>
#include <ggml-backend.h>
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
#include <cmath>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>
#include <sys/stat.h>
#include <stdexcept>
#include "native_model_slot.h"
#include "native_gpu.h"
#include "native_trace.h"

std::atomic<int> ns2_model_slot{NS2_SLOT_FREE};
void (*ns2_text_evict)()=nullptr;

static std::mutex inference;
static llama_model *model=nullptr;
static llama_context *context=nullptr;
static std::string device;
static const char *model_path="sdmc:/switch/gen1recomp/models/qwen3.5-0.8b-q4_k_m.gguf";
static const char *cpu_marker="sdmc:/switch/gen1recomp/models/text.cpu-only";
// GPU text generation stays off until the Switch 2 crash is understood; the
// GPU policy below still applies if a build turns it back on.
#ifndef NS2_TEXT_GPU
#define NS2_TEXT_GPU 0
#endif
static const int cpu_threads=4;
static const int context_tokens=4096;

#include <cstdlib>
// Host testing only: NS2TEXT_MODEL points at a local copy of the same file.
static const char *model_file(){const char *e=std::getenv("NS2TEXT_MODEL");return e&&*e?e:model_path;}
static bool exists(const char *p){struct stat st;return stat(p,&st)==0&&S_ISREG(st.st_mode)&&st.st_size>0;}
static void quiet(ggml_log_level level,const char *text,void *){ if(level>=GGML_LOG_LEVEL_ERROR) fputs(text,stderr); }

static int ready(lua_State *L){lua_pushboolean(L,exists(model_file()));return 1;}

// Frees the model and context; the slot stays with the text model.
static void free_model(){
 if(context){llama_free(context);context=nullptr;}
 if(model){llama_model_free(model);model=nullptr;}
 device.clear();
}

static void unload(){
 if(model) ns2_trace("ns2text","Unloading text model");
 free_model();
 ns2_slot_release(NS2_SLOT_TEXT);
}

static int open_loops=0;

static bool load(bool gpu,int loops){
 llama_model_params mp=llama_model_default_params();
 // Zero GPU layers alone still lets llama.cpp initialize accelerator backends.
 static ggml_backend_dev_t cpu_only_devices[] = {nullptr};
 if(!gpu) mp.devices=cpu_only_devices;
 mp.n_gpu_layers=gpu?-1:0;
 ns2_trace("ns2text","Loading text model on %s",gpu?"Vulkan":"CPU");
 mp.load_mode=LLAMA_LOAD_MODE_NONE; // Horizon has no mmap: plain reads
 llama_model_kv_override ov[2]; std::memset(ov,0,sizeof ov);
 if(loops>0){ov[0].tag=LLAMA_KV_OVERRIDE_TYPE_INT;std::strcpy(ov[0].key,"dory.num_loops");ov[0].val_i64=loops;mp.kv_overrides=ov;}
 model=llama_model_load_from_file(model_file(),mp);
 if(!model) return false;
 llama_context_params cp=llama_context_default_params();
 if(!gpu){cp.offload_kqv=false;cp.op_offload=false;}
 cp.n_ctx=context_tokens; cp.n_batch=512; cp.n_threads=cpu_threads; cp.n_threads_batch=cpu_threads;
 // Short GPU micro-batches keep every operation far inside the channel
 // timeout (text_ubatch, dory_*_fits_timeout in LAWS.bend).
 cp.n_ubatch=gpu?NS2_TEXT_GPU_UBATCH:512;
 context=llama_init_from_model(model,cp);
 if(!context){llama_model_free(model);model=nullptr;return false;}
 device=gpu?"vulkan":"cpu";
 ns2_trace("ns2text","Text model ready on %s",device.c_str());
 return true;
}

// Host tests only: NS2_GPU_FAULT_TEST=load|generate makes the GPU step fail
// as a lost device would, to exercise the CPU takeover.
static bool test_fault(const char *where){
 const char *e=std::getenv("NS2_GPU_FAULT_TEST");
 return e&&std::strcmp(e,where)==0;
}

// GPU first when the proved device policy allows it; a GPU load that fails
// is a GPU fault and the CPU loads instead.
static bool load_any(int loops){
 const bool present=NS2_TEXT_GPU&&ns2_gpu_present();
 if(present&&ns2_gpu_device(cpu_marker,present)==NS2_DEV_GPU){
  ns2_gpu_event(NS2_EV_START);
  bool ok=false;
  try{ ok=!test_fault("load")&&load(true,loops); }catch(...){ ok=false; }
  if(ok){ ns2_gpu_event(NS2_EV_FINISH); return true; }
  free_model();
  ns2_gpu_event(NS2_EV_FAULT);
 }
 return load(false,loops);
}

static void evict();
static int open_model(lua_State *L){
 int loops=(int)luaL_optinteger(L,1,0);
 std::string name,error;
 try{
  std::lock_guard<std::mutex> lock(inference);
  if(!model){
   if(loops<0||loops>4) error="Loop count must be 1..4";
   else if(!exists(model_file())) error="Local text model is missing";
   else if(!ns2_slot_acquire(NS2_SLOT_TEXT)) error="Image model is loaded; close it first";
   else{
    static bool init=false;
    if(!init){ns2_gpu_env();llama_log_set(quiet,nullptr);llama_backend_init();ns2_text_evict=evict;init=true;}
    open_loops=loops;
    if(!load_any(loops)){unload();error="Local text model could not be loaded";}
   }
  }
  name=device;
 }catch(...){unload();error="Text model load exception";}
 if(!error.empty()){lua_pushnil(L);lua_pushstring(L,error.c_str());return 2;}
 lua_pushstring(L,name.c_str());return 1;
}

static int close_model(lua_State *){std::lock_guard<std::mutex> lock(inference);unload();return 0;}
static void evict(){std::lock_guard<std::mutex> lock(inference);unload();}

struct Request{const char *prompt,*grammar;size_t prompt_len,grammar_len;lua_Number max_tokens,temperature,top_p,seed;};

static const char *read_request(lua_State *L,Request &r){
 if(!lua_istable(L,1)) return "generate expects a table";
 auto str=[&](const char *k,const char *&o,size_t &n){lua_getfield(L,1,k);o=lua_type(L,-1)==LUA_TSTRING?lua_tolstring(L,-1,&n):nullptr;lua_pop(L,1);};
 auto num=[&](const char *k,lua_Number &o,lua_Number d){lua_getfield(L,1,k);o=lua_type(L,-1)==LUA_TNUMBER?lua_tonumber(L,-1):d;lua_pop(L,1);};
 str("prompt",r.prompt,r.prompt_len);str("grammar",r.grammar,r.grammar_len);
 num("max_tokens",r.max_tokens,256);num("temperature",r.temperature,0.7);num("top_p",r.top_p,0.9);num("seed",r.seed,0);
 if(!r.prompt||r.prompt_len==0||r.prompt_len>32768||std::strlen(r.prompt)!=r.prompt_len) return "Invalid prompt";
 if(r.grammar&&(r.grammar_len>65536||std::strlen(r.grammar)!=r.grammar_len)) return "Invalid grammar";
 if(!(r.max_tokens>=1&&r.max_tokens<=2048)) return "max_tokens must be 1..2048";
 if(!(r.temperature>=0&&r.temperature<=2)) return "Invalid temperature";
 if(!(r.top_p>0&&r.top_p<=1)) return "Invalid top_p";
 if(!(r.seed>=0&&r.seed<=4294967295.0&&r.seed==std::floor(r.seed))) return "Invalid seed";
 return nullptr;
}

enum RunStatus { RUN_OK, RUN_INVALID, RUN_FAULT };

// One generation on the open model. RUN_INVALID: the request itself cannot be
// answered (no device would do better); RUN_FAULT: the computation failed.
// Optional per-piece observer: returns false to stop generating early.
using Observer=std::function<bool(const char *,int)>;
static RunStatus run(const Request &r,std::string &out,std::string &error,const Observer &observe){
 const llama_vocab *vocab=llama_model_get_vocab(model);
 llama_memory_clear(llama_get_memory(context),true);
 int n=-llama_tokenize(vocab,r.prompt,(int)r.prompt_len,nullptr,0,true,true);
 std::vector<llama_token> tokens(n>0?n:0);
 if(n<=0||llama_tokenize(vocab,r.prompt,(int)r.prompt_len,tokens.data(),n,true,true)!=n){error="Tokenization failed";return RUN_INVALID;}
 if(n+(int)r.max_tokens>context_tokens){error="Prompt too long for the context";return RUN_INVALID;}
 // Sampling chain without the grammar; the grammar is checked lazily on
 // the chosen token and only filters the whole vocabulary when it rejects
 // it (checking every token every step made generation ~100x slower).
 llama_sampler *grammar=nullptr;
 if(r.grammar){
  grammar=llama_sampler_init_grammar(vocab,r.grammar,"root");
  if(!grammar){error="Invalid grammar";return RUN_INVALID;}
 }
 llama_sampler *chain=llama_sampler_chain_init(llama_sampler_chain_default_params());
 llama_sampler_chain_add(chain,llama_sampler_init_penalties(llama_vocab_n_tokens(vocab),64,1.1f,0.0f,0.0f));
 llama_sampler_chain_add(chain,llama_sampler_init_top_k(40));
 llama_sampler_chain_add(chain,llama_sampler_init_top_p((float)r.top_p,1));
 llama_sampler_chain_add(chain,llama_sampler_init_temp((float)r.temperature));
 llama_sampler_chain_add(chain,llama_sampler_init_dist((uint32_t)r.seed));
 RunStatus status=RUN_OK;
 try{
  const int n_vocab=llama_vocab_n_tokens(vocab);
  std::vector<llama_token_data> candidates(n_vocab);
  auto pick=[&](bool constrained)->llama_token{
   const float *logits=llama_get_logits_ith(context,-1);
   for(int i=0;i<n_vocab;i++) candidates[i]={i,logits[i],0.0f};
   llama_token_data_array arr{candidates.data(),(size_t)n_vocab,-1,false};
   if(constrained) llama_sampler_apply(grammar,&arr);
   llama_sampler_apply(chain,&arr);
   return arr.selected>=0?arr.data[arr.selected].id:-1;
  };
  if(device=="vulkan"&&test_fault("generate")) throw std::runtime_error("test fault");
  // Prompt in n_batch-sized pieces, then one token at a time.
  ns2_trace("ns2text","Prompt: %d tokens",n);
  for(int i=0;status==RUN_OK&&i<n;i+=512){
   int len=std::min(512,n-i);
   if(llama_decode(context,llama_batch_get_one(tokens.data()+i,len))!=0){error="Prompt evaluation failed";status=RUN_FAULT;}
  }
  ns2_trace("ns2text","Prompt evaluated");
  for(int produced=0;status==RUN_OK&&produced<(int)r.max_tokens;produced++){
   llama_token t=pick(false);
   if(grammar&&t>=0){
    llama_token_data one{t,1.0f,0.0f};
    llama_token_data_array single{&one,1,-1,false};
    llama_sampler_apply(grammar,&single);
    if(std::isinf(one.logit)&&one.logit<0) t=pick(true);
   }
   if(t<0){error="Sampling failed";status=RUN_INVALID;break;}
   llama_sampler_accept(chain,t);
   if(grammar) llama_sampler_accept(grammar,t);
   if(llama_vocab_is_eog(vocab,t)) break;
   char piece[256]; int m=llama_token_to_piece(vocab,t,piece,sizeof piece,0,false);
   if(m>0){out.append(piece,m);if(observe&&!observe(piece,m)) break;}
   if(llama_decode(context,llama_batch_get_one(&t,1))!=0){error="Decoding failed";status=RUN_FAULT;}
  }
 }catch(...){error="Text inference exception";status=RUN_FAULT;}
 if(grammar) llama_sampler_free(grammar);
 llama_sampler_free(chain);
 return status;
}

static int generate(lua_State *L){
 Request r{};
 if(const char *bad=read_request(L,r)){lua_pushnil(L);lua_pushstring(L,bad);return 2;}
 // params.on_piece(piece) streams each decoded piece; on_piece(nil) means the
 // pieces so far are discarded (CPU retry). Returning false stops generation.
 // Errors are contained by lua_pcall so they never unwind through C++ frames.
 lua_settop(L,1);
 lua_getfield(L,1,"on_piece");
 const bool streaming=lua_isfunction(L,2);
 auto notify=[&](const char *piece,int n)->bool{
  lua_pushvalue(L,2);
  if(piece) lua_pushlstring(L,piece,n); else lua_pushnil(L);
  if(lua_pcall(L,1,1,0)!=0){lua_pop(L,1);return false;}
  bool keep=!(lua_isboolean(L,-1)&&!lua_toboolean(L,-1));
  lua_pop(L,1);return keep;
 };
 Observer observe;
 if(streaming) observe=[&](const char *p,int n){return notify(p,n);};
 std::string out,error;
 try{
  std::unique_lock<std::mutex> lock(inference,std::try_to_lock);
  if(!lock.owns_lock()) error="Text inference busy";
  else if(!context) error="Text model is not open";
  else{
   const int dev=device=="vulkan"?NS2_DEV_GPU:NS2_DEV_CPU;
   // Recorded before the GPU works: a crash or hang here is counted next launch.
   if(dev==NS2_DEV_GPU) ns2_gpu_event(NS2_EV_START);
   ns2_trace("ns2text","Request start: prompt %zu bytes, max %d tokens, grammar %s",
             r.prompt_len,(int)r.max_tokens,r.grammar?"yes":"no");
   RunStatus status=run(r,out,error,observe);
   ns2_trace("ns2text","Request end: %s, %zu bytes out%s%s",
             status==RUN_OK?"ok":status==RUN_INVALID?"invalid":"fault",out.size(),
             error.empty()?"":", ",error.c_str());
   if(dev==NS2_DEV_GPU) ns2_gpu_event(status==RUN_FAULT?NS2_EV_FAULT:NS2_EV_FINISH);
   if(status==RUN_FAULT&&ns2_gpu_after[dev][1]==NS2_ACT_RETRY_CPU){
    fprintf(stderr,"[ns2text] %s on the GPU; answering on the CPU\n",error.c_str());
    free_model(); out.clear(); error.clear();
    if(streaming) notify(nullptr,0);
    if(!load(false,open_loops)){free_model();error="Local text model could not be loaded";}
    else status=run(r,out,error,observe);
   }
   if(status!=RUN_OK&&error.empty()) error="Text generation failed";
   if(status!=RUN_OK) out.clear();
  }
 }catch(...){error="Text inference exception";out.clear();}
 if(!error.empty()){lua_pushnil(L);lua_pushstring(L,error.c_str());return 2;}
 lua_pushlstring(L,out.data(),out.size());return 1;
}

static int device_name(lua_State *L){lua_pushstring(L,device.c_str());return 1;}

extern "C" int luaopen_ns2text(lua_State *L){
 static const luaL_Reg api[]={{"ready",ready},{"open",open_model},{"generate",generate},{"close",close_model},{"device",device_name},{nullptr,nullptr}};
 luaL_register(L,"ns2text",api);return 1;
}
