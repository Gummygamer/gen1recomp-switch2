// LuaJIT C module for stable-diffusion.cpp, run from a LOVE worker thread.
// open() loads the form-sprite model once for a front/back pair (Switch 2 GPU
// through OunceVK first, CPU fallback), generate() runs one image-to-image
// view, close() frees everything before text inference or gameplay needs RAM.
#include <stable-diffusion.h>
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include <ggml-backend.h>
#include "native_model_slot.h"
#include "native_gpu.h"
static std::mutex inference;
static sd_ctx_t *context=nullptr;
static std::string active_backend;
static const char *model_path="sdmc:/switch/gen1recomp/models/form-sprites-q8_0.gguf";
// Creating this file forces the CPU backend if the GPU path misbehaves.
static const char *cpu_marker="sdmc:/switch/gen1recomp/models/form-sprites.cpu-only";
static const int cpu_threads=4; // leave Switch 2 cores for the game and audio

static int ready(lua_State *L) {
 struct stat st; lua_pushboolean(L,stat(model_path,&st)==0 && S_ISREG(st.st_mode) && st.st_size>0); return 1;
}

static sd_ctx_t *load(const char *backend) {
 sd_ctx_opt_t *opt=sd_ctx_opt_create(); if(!opt) return nullptr;
 std::unique_ptr<sd_opt_t,decltype(&sd_opt_free)> owner(opt,sd_opt_free);
 bool cpu=std::strcmp(backend,"cpu")==0;
 bool ok=sd_opt_set_string(opt,"model_path",model_path)==SD_STATUS_OK &&
  sd_opt_set_string(opt,"backend",backend)==SD_STATUS_OK &&
  sd_opt_set_string(opt,"params_backend",backend)==SD_STATUS_OK &&
  sd_opt_set_bool(opt,"enable_mmap",false)==SD_STATUS_OK &&
  sd_opt_set_bool(opt,"flash_attn",true)==SD_STATUS_OK &&
  (!cpu || sd_opt_set_int(opt,"n_threads",cpu_threads)==SD_STATUS_OK);
 sd_ctx_t *ctx=nullptr;
 if(ok && sd_ctx_create(opt,&ctx)==SD_STATUS_OK) return ctx;
 return nullptr;
}

// GPU first when the proved device policy (native_gpu.h) allows it; a GPU
// load that fails is a GPU fault and the CPU loads instead.
static sd_ctx_t *load_any() {
 ns2_gpu_env();
 const bool present=ns2_gpu_present();
 if(ns2_gpu_device(cpu_marker,present)==NS2_DEV_GPU) {
  ns2_gpu_event(NS2_EV_START);
  sd_ctx_t *ctx=nullptr;
  try { ctx=load("vulkan0"); } catch(...) { ctx=nullptr; }
  if(ctx){ ns2_gpu_event(NS2_EV_FINISH); active_backend="vulkan0"; return ctx; }
  ns2_gpu_event(NS2_EV_FAULT);
 }
 sd_ctx_t *ctx=load("cpu");
 if(ctx) active_backend="cpu";
 return ctx;
}

// Returns the backend name actually opened ("vulkan0" or "cpu").
static int open_model(lua_State *L) {
 std::string name,error;
 try {
  std::lock_guard<std::mutex> lock(inference);
  // Evicts a resident text model first (proved slot policy).
  if(!context && !ns2_slot_acquire(NS2_SLOT_IMAGE)) error="Model slot unavailable";
  else if(!context) {
   context=load_any();
   if(!context){const char *d=sd_get_last_error(); error=d?d:"Model could not be loaded"; ns2_slot_release(NS2_SLOT_IMAGE);}
  }
  name=active_backend;
 } catch(...) { error="Model load exception"; }
 if(!error.empty()){lua_pushnil(L);lua_pushstring(L,error.c_str());return 2;}
 lua_pushstring(L,name.c_str());return 1;
}

static int close_model(lua_State *) {
 std::lock_guard<std::mutex> lock(inference);
 if(context){sd_ctx_free(context);context=nullptr;active_backend.clear();ns2_slot_release(NS2_SLOT_IMAGE);}
 return 0;
}

struct ViewRequest { const char *prompt,*negative,*init,*sampler; size_t prompt_len,negative_len,init_len;
 lua_Number seed,size,strength,steps,cfg; };

// Reads the request without raising Lua errors (no longjmp past C++ objects).
static const char *read_request(lua_State *L,ViewRequest &r) {
 if(!lua_istable(L,1)) return "generate expects a table";
 auto str=[&](const char *k,const char *&out,size_t &len){lua_getfield(L,1,k);out=lua_type(L,-1)==LUA_TSTRING?lua_tolstring(L,-1,&len):nullptr;lua_pop(L,1);};
 auto num=[&](const char *k,lua_Number &out){lua_getfield(L,1,k);out=lua_type(L,-1)==LUA_TNUMBER?lua_tonumber(L,-1):NAN;lua_pop(L,1);};
 size_t sampler_len=0;
 str("prompt",r.prompt,r.prompt_len);str("negative",r.negative,r.negative_len);
 str("init",r.init,r.init_len);str("sampler",r.sampler,sampler_len);
 num("seed",r.seed);num("canvas",r.size);num("strength",r.strength);num("steps",r.steps);num("cfg",r.cfg);
 // Strings stay valid: the request table (stack slot 1) keeps them referenced.
 if(!r.prompt||r.prompt_len==0||r.prompt_len>2048||std::strlen(r.prompt)!=r.prompt_len) return "Invalid prompt";
 if(r.negative&&(r.negative_len>2048||std::strlen(r.negative)!=r.negative_len)) return "Invalid negative prompt";
 if(!(r.seed>=0&&r.seed<=2147483647&&r.seed==std::floor(r.seed))) return "Invalid seed";
 // 512 is the largest canvas the timeout laws cover (sprite_*_fits_timeout).
 if(!(r.size==256||r.size==384||r.size==512)) return "Invalid canvas size";
 if(!r.init||r.init_len!=(size_t)(r.size*r.size*3)) return "Init image must be canvas RGB";
 if(!(r.strength>0&&r.strength<=1)) return "Invalid strength";
 if(!(r.steps>=1&&r.steps<=50&&r.steps==std::floor(r.steps))) return "Invalid step count";
 if(!(r.cfg>=1&&r.cfg<=15)) return "Invalid guidance scale";
 if(!r.sampler||(std::strcmp(r.sampler,"lcm")&&std::strcmp(r.sampler,"euler_a"))) return "Unsupported sampler";
 return nullptr;
}

enum ViewStatus { VIEW_OK, VIEW_INVALID, VIEW_FAULT };

// One view on the open context. VIEW_INVALID: the options were refused;
// VIEW_FAULT: the computation failed (a device fault on the GPU).
static ViewStatus run_view(const ViewRequest &r,std::string &pixels,std::string &error) {
 const int size=(int)r.size;
 sd_img_gen_opt_t *gen=sd_img_gen_opt_create();
 std::unique_ptr<sd_opt_t,decltype(&sd_opt_free)> gen_owner(gen,sd_opt_free);
 const int64_t shape[3]={3,size,size};
 sd_tensor_t *init=sd_tensor_create(SD_TENSOR_U8,3,shape,r.init,r.init_len);
 std::unique_ptr<sd_tensor_t,decltype(&sd_tensor_free)> init_owner(init,sd_tensor_free);
 bool ok=gen&&init&&
  sd_opt_set_string(gen,"prompt",r.prompt)==SD_STATUS_OK &&
  sd_opt_set_string(gen,"negative_prompt",r.negative?r.negative:"")==SD_STATUS_OK &&
  sd_opt_set_tensor(gen,"init_image",init)==SD_STATUS_OK &&
  sd_opt_set_float(gen,"strength",r.strength)==SD_STATUS_OK &&
  sd_opt_set_int(gen,"width",size)==SD_STATUS_OK &&
  sd_opt_set_int(gen,"height",size)==SD_STATUS_OK &&
  sd_opt_set_int(gen,"seed",(int64_t)r.seed)==SD_STATUS_OK &&
  sd_opt_set_int(gen,"sample.steps",(int64_t)r.steps)==SD_STATUS_OK &&
  sd_opt_set_float(gen,"sample.guidance.txt_cfg",r.cfg)==SD_STATUS_OK &&
  sd_opt_set_string(gen,"sample.method",r.sampler)==SD_STATUS_OK;
 if(!ok){error="Image options were refused";return VIEW_INVALID;}
 sd_result_t *result=nullptr;
 try { ok=sd_generate_image(context,gen,&result)==SD_STATUS_OK; }
 catch(...) { error="Local image inference exception"; return VIEW_FAULT; }
 std::unique_ptr<sd_result_t,decltype(&sd_result_free)> result_owner(result,sd_result_free);
 if(ok && sd_result_get_image_count(result)==1) {
  const sd_tensor_t *t=sd_result_get_image(result,0);
  const size_t bytes=(size_t)size*size*3;
  if(t && sd_tensor_type(t)==SD_TENSOR_U8 && sd_tensor_rank(t)==3 && sd_tensor_dim(t,0)==3 &&
     sd_tensor_dim(t,1)==size && sd_tensor_dim(t,2)==size && sd_tensor_byte_size(t)==bytes) {
   pixels.assign((const char*)sd_tensor_data(t),bytes);
   return VIEW_OK;
  }
  error="Unexpected image tensor dimensions";
  return VIEW_INVALID;
 }
 const char *detail=sd_get_last_error(); error=detail?detail:"Local inference failed";
 return VIEW_FAULT;
}

static int generate(lua_State *L) {
 ViewRequest r{};
 if(const char *bad=read_request(L,r)){lua_pushnil(L);lua_pushstring(L,bad);return 2;}
 std::string pixels,error;
 try {
  std::unique_lock<std::mutex> lock(inference,std::try_to_lock);
  if(!lock.owns_lock()) error="Image inference busy";
  else if(!context) error="Model is not open";
  else {
   const int dev=active_backend=="cpu"?NS2_DEV_CPU:NS2_DEV_GPU;
   // Recorded before the GPU works: a crash or hang here is counted next launch.
   if(dev==NS2_DEV_GPU) ns2_gpu_event(NS2_EV_START);
   ViewStatus status=run_view(r,pixels,error);
   if(dev==NS2_DEV_GPU) ns2_gpu_event(status==VIEW_FAULT?NS2_EV_FAULT:NS2_EV_FINISH);
   if(status==VIEW_FAULT&&ns2_gpu_after[dev][1]==NS2_ACT_RETRY_CPU) {
    std::fprintf(stderr,"[ns2image] %s on the GPU; drawing on the CPU\n",error.c_str());
    sd_ctx_free(context); pixels.clear(); error.clear();
    context=load("cpu");
    if(context){ active_backend="cpu"; status=run_view(r,pixels,error); }
    else { active_backend.clear(); ns2_slot_release(NS2_SLOT_IMAGE); error="Model could not be reloaded on the CPU"; }
   }
   if(status!=VIEW_OK) pixels.clear();
  }
 } catch(...) { error="Local image inference exception"; pixels.clear(); }
 // Do not call Lua while owning the lock/native handles: Lua may longjmp.
 if(pixels.empty()){lua_pushnil(L);lua_pushstring(L,error.empty()?"Local image generation failed":error.c_str());return 2;}
 lua_pushlstring(L,pixels.data(),pixels.size());return 1;
}

extern "C" int luaopen_ns2image(lua_State *L) {
 static const luaL_Reg api[]={{"ready",ready},{"open",open_model},{"generate",generate},{"close",close_model},{nullptr,nullptr}};
 luaL_register(L,"ns2image",api);return 1;
}
