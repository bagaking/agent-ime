#ifndef AGENT_IME_RIME_BRIDGE_H
#define AGENT_IME_RIME_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AgentImeRimeEngine AgentImeRimeEngine;

typedef struct AgentImeRimeCandidate {
  char* text;
  char* comment;
} AgentImeRimeCandidate;

typedef struct AgentImeRimeCandidateList {
  size_t count;
  AgentImeRimeCandidate* candidates;
  bool ok;
} AgentImeRimeCandidateList;

AgentImeRimeEngine* agent_ime_rime_engine_create(const char* shared_data_dir,
                                                 const char* user_data_dir,
                                                 const char* schema_id,
                                                 char* error,
                                                 size_t error_len);
void agent_ime_rime_engine_free(AgentImeRimeEngine* engine);
AgentImeRimeCandidateList agent_ime_rime_engine_candidates(
    AgentImeRimeEngine* engine,
    const char* input,
    size_t limit,
    char* error,
    size_t error_len);
char* agent_ime_rime_engine_select(AgentImeRimeEngine* engine,
                                   const char* input,
                                   size_t index,
                                   char* error,
                                   size_t error_len);
void agent_ime_rime_candidate_list_free(AgentImeRimeCandidateList list);
void agent_ime_rime_string_free(char* value);

#ifdef __cplusplus
}
#endif

#endif
