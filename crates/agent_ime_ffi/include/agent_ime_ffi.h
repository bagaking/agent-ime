#ifndef AGENT_IME_FFI_H
#define AGENT_IME_FFI_H

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AgentImeEngine AgentImeEngine;

AgentImeEngine *agent_ime_engine_load_from_file(const char *path);
AgentImeEngine *agent_ime_engine_load_from_files(const char *template_path, const char *usage_path);
AgentImeEngine *agent_ime_engine_load_from_all(
    const char *template_path,
    const char *usage_path,
    const char *rime_shared_data_dir,
    const char *rime_user_data_dir);
void agent_ime_engine_free(AgentImeEngine *engine);
char *agent_ime_query_candidates_json(const AgentImeEngine *engine, const char *input);
char *agent_ime_query_input_candidates_json(AgentImeEngine *engine, const char *input);
char *agent_ime_select_rime_candidate(AgentImeEngine *engine, const char *input, size_t index);
char *agent_ime_rime_smoke_candidates_json(
    const char *shared_data_dir,
    const char *user_data_dir,
    const char *schema_id,
    const char *input);
bool agent_ime_record_template_usage(const AgentImeEngine *engine, const char *template_id);
char *agent_ime_expand_template(const AgentImeEngine *engine, const char *template_id);
char *agent_ime_last_error_message(void);
void agent_ime_string_free(char *value);

#ifdef __cplusplus
}
#endif

#endif
