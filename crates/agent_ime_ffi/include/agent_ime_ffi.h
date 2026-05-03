#ifndef AGENT_IME_FFI_H
#define AGENT_IME_FFI_H

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AgentImeEngine AgentImeEngine;

AgentImeEngine *agent_ime_engine_load_from_file(const char *path);
AgentImeEngine *agent_ime_engine_load_from_files(const char *template_path, const char *usage_path);
void agent_ime_engine_free(AgentImeEngine *engine);
char *agent_ime_query_candidates_json(const AgentImeEngine *engine, const char *input);
bool agent_ime_record_template_usage(const AgentImeEngine *engine, const char *template_id);
char *agent_ime_expand_template(const AgentImeEngine *engine, const char *template_id);
char *agent_ime_last_error_message(void);
void agent_ime_string_free(char *value);

#ifdef __cplusplus
}
#endif

#endif
