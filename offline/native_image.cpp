// Run from a LOVE worker thread. A model is loaded for one generation and freed
// before returning, avoiding permanent competition with the game/text model.
#include <stable-diffusion.h>
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
#include <cstdlib>
#include <cmath>
#include <cstring>
#include <mutex>
#include <memory>
#include <string>
#include <sys/stat.h>
static std::mutex inference;
static const char *model_path="sdmc:/switch/gen1recomp/models/regional-sprites.safetensors";
static int ready(lua_State *L) {
 struct stat st; lua_pushboolean(L,stat(model_path,&st)==0 && S_ISREG(st.st_mode) && st.st_size>0); return 1;
}
static int generate(lua_State *L) {
 size_t length=0; const char *prompt=luaL_checklstring(L,1,&length);
 lua_Number seed=luaL_checknumber(L,2);
 if(length==0 || length>2048 || std::strlen(prompt)!=length || !std::isfinite(seed) || seed<0 || seed>2147483647 || seed!=(int64_t)seed) {
  lua_pushnil(L);lua_pushliteral(L,"Invalid image prompt or seed");return 2;
 }
 std::string pixels,error;
 try {
  std::unique_lock<std::mutex> lock(inference,std::try_to_lock);
  if(!lock.owns_lock()) error="Image inference busy";
  else {
   sd_ctx_opt_t *load=sd_ctx_opt_create(); sd_img_gen_opt_t *gen=sd_img_gen_opt_create();
   std::unique_ptr<sd_opt_t,decltype(&sd_opt_free)> load_owner(load,sd_opt_free), gen_owner(gen,sd_opt_free);
   sd_ctx_t *ctx=nullptr; sd_result_t *result=nullptr;
   bool ok=load && gen;
   if(ok) ok=sd_opt_set_string(load,"model_path",model_path)==SD_STATUS_OK &&
    sd_opt_set_int(load,"n_threads",2)==SD_STATUS_OK &&
    sd_opt_set_bool(load,"enable_mmap",false)==SD_STATUS_OK &&
    sd_opt_set_string(load,"backend","cpu")==SD_STATUS_OK &&
    sd_opt_set_string(gen,"prompt",prompt)==SD_STATUS_OK &&
    sd_opt_set_int(gen,"width",512)==SD_STATUS_OK &&
    sd_opt_set_int(gen,"height",512)==SD_STATUS_OK &&
    sd_opt_set_int(gen,"seed",(int64_t)seed)==SD_STATUS_OK;
   if(ok) ok=sd_ctx_create(load,&ctx)==SD_STATUS_OK;
   std::unique_ptr<sd_ctx_t,decltype(&sd_ctx_free)> ctx_owner(ctx,sd_ctx_free);
   if(ok) ok=sd_generate_image(ctx,gen,&result)==SD_STATUS_OK;
   std::unique_ptr<sd_result_t,decltype(&sd_result_free)> result_owner(result,sd_result_free);
   if(ok && sd_result_get_image_count(result)==1) {
    const sd_tensor_t *t=sd_result_get_image(result,0);
    if(t && sd_tensor_type(t)==SD_TENSOR_U8 && sd_tensor_rank(t)==3 &&
       sd_tensor_dim(t,0)==3 && sd_tensor_dim(t,1)==512 && sd_tensor_dim(t,2)==512 &&
       sd_tensor_byte_size(t)==512*512*3) pixels.assign((const char*)sd_tensor_data(t),512*512*3);
    else error="Unexpected image tensor dimensions";
   } else { const char *detail=sd_get_last_error(); error=detail ? detail : "Local inference failed"; }

  }
 }
 catch (...) { lua_pushnil(L);lua_pushliteral(L,"Local image inference exception");return 2; }
 // Do not call Lua while owning the lock/native handles: Lua may longjmp.
 if(pixels.empty()){lua_pushnil(L);lua_pushstring(L,error.empty()?"Local image generation failed":error.c_str());return 2;}
 lua_pushlstring(L,pixels.data(),pixels.size());return 1;
}
extern "C" int luaopen_ns2image(lua_State *L) {
 static const luaL_Reg api[]={{"ready",ready},{"generate",generate},{nullptr,nullptr}};
 luaL_register(L,"ns2image",api);return 1;
}
