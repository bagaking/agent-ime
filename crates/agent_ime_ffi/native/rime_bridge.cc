#include "rime_bridge.h"

#include <rime_api.h>

#include <algorithm>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::once_flag setup_once;
std::mutex rime_mutex;
std::string setup_shared_data_dir;
std::string setup_user_data_dir;
std::string setup_prebuilt_data_dir;
std::string setup_staging_data_dir;

char* copy_string(const char* value) {
  if (!value) {
    value = "";
  }
  const size_t size = std::strlen(value) + 1;
  char* copy = new char[size];
  std::memcpy(copy, value, size);
  return copy;
}

void write_error(char* error, size_t error_len, const std::string& message) {
  if (!error || error_len == 0) {
    return;
  }

  const size_t copied = std::min(error_len - 1, message.size());
  std::memcpy(error, message.data(), copied);
  error[copied] = '\0';
}

void clear_error(char* error, size_t error_len) {
  write_error(error, error_len, "");
}

RimeTraits traits_for(const char* shared_data_dir,
                      const char* user_data_dir,
                      const char* prebuilt_data_dir,
                      const char* staging_dir) {
  RimeTraits traits;
  std::memset(&traits, 0, sizeof(traits));
  RIME_STRUCT_INIT(RimeTraits, traits);
  traits.shared_data_dir = shared_data_dir;
  traits.user_data_dir = user_data_dir;
  traits.distribution_name = "AgentIME";
  traits.distribution_code_name = "agent_ime";
  traits.distribution_version = "0.1.0";
  traits.app_name = "rime.agent-ime";
  traits.min_log_level = 2;
  traits.log_dir = "";
  traits.prebuilt_data_dir = prebuilt_data_dir;
  traits.staging_dir = staging_dir;
  return traits;
}

RimeApi* api() {
  return rime_get_api();
}

bool context_candidates(RimeSessionId session,
                        size_t limit,
                        AgentImeRimeCandidateList* output) {
  RimeCandidateListIterator iterator;
  std::memset(&iterator, 0, sizeof(iterator));
  if (!api()->candidate_list_begin(session, &iterator)) {
    return false;
  }

  std::vector<AgentImeRimeCandidate> candidates;
  candidates.reserve(limit);
  while (candidates.size() < limit && api()->candidate_list_next(&iterator)) {
    if (!iterator.candidate.text || std::strlen(iterator.candidate.text) == 0) {
      continue;
    }

    candidates.push_back({
        copy_string(iterator.candidate.text),
        copy_string(iterator.candidate.comment),
    });
  }
  api()->candidate_list_end(&iterator);

  output->count = candidates.size();
  output->candidates = output->count == 0 ? nullptr : new AgentImeRimeCandidate[output->count];
  for (size_t i = 0; i < output->count; ++i) {
    output->candidates[i] = candidates[i];
  }
  return true;
}

bool prepare_input(RimeSessionId session, const char* input) {
  api()->clear_composition(session);
  return api()->set_input(session, input);
}

}  // namespace

struct AgentImeRimeEngine {
  std::string shared_data_dir;
  std::string user_data_dir;
  std::string prebuilt_data_dir;
  std::string staging_data_dir;
  std::string schema_id;
  RimeSessionId session = 0;
};

namespace {

bool initialized_paths_match(const AgentImeRimeEngine& engine) {
  return engine.shared_data_dir == setup_shared_data_dir &&
         engine.user_data_dir == setup_user_data_dir &&
         engine.prebuilt_data_dir == setup_prebuilt_data_dir &&
         engine.staging_data_dir == setup_staging_data_dir;
}

}  // namespace

AgentImeRimeEngine* agent_ime_rime_engine_create(const char* shared_data_dir,
                                                 const char* user_data_dir,
                                                 const char* schema_id,
                                                 char* error,
                                                 size_t error_len) {
  if (!shared_data_dir || !user_data_dir || !schema_id) {
    write_error(error, error_len, "rime create received a null path or schema");
    return nullptr;
  }

  std::lock_guard<std::mutex> lock(rime_mutex);
  auto* engine = new AgentImeRimeEngine();
  engine->shared_data_dir = shared_data_dir;
  engine->user_data_dir = user_data_dir;
  engine->prebuilt_data_dir = engine->user_data_dir + "/prebuilt";
  engine->staging_data_dir = engine->user_data_dir + "/build";
  engine->schema_id = schema_id;

  std::call_once(setup_once, [&]() {
    setup_shared_data_dir = engine->shared_data_dir;
    setup_user_data_dir = engine->user_data_dir;
    setup_prebuilt_data_dir = engine->prebuilt_data_dir;
    setup_staging_data_dir = engine->staging_data_dir;

    RimeTraits traits = traits_for(setup_shared_data_dir.c_str(),
                                   setup_user_data_dir.c_str(),
                                   setup_prebuilt_data_dir.c_str(),
                                   setup_staging_data_dir.c_str());
    api()->setup(&traits);
    api()->initialize(&traits);
    api()->start_maintenance(True);
    api()->join_maintenance_thread();
  });

  if (!initialized_paths_match(*engine)) {
    delete engine;
    write_error(error, error_len,
                "rime is already initialized with different data directories");
    return nullptr;
  }

  engine->session = api()->create_session();
  if (!engine->session) {
    delete engine;
    write_error(error, error_len, "rime failed to create session");
    return nullptr;
  }

  if (!api()->select_schema(engine->session, engine->schema_id.c_str())) {
    api()->destroy_session(engine->session);
    delete engine;
    write_error(error, error_len, "rime failed to select schema");
    return nullptr;
  }

  clear_error(error, error_len);
  return engine;
}

void agent_ime_rime_engine_free(AgentImeRimeEngine* engine) {
  if (!engine) {
    return;
  }

  std::lock_guard<std::mutex> lock(rime_mutex);
  if (engine->session) {
    api()->destroy_session(engine->session);
  }
  delete engine;
}

AgentImeRimeCandidateList agent_ime_rime_engine_candidates(
    AgentImeRimeEngine* engine,
    const char* input,
    size_t limit,
    char* error,
    size_t error_len) {
  AgentImeRimeCandidateList output = {0, nullptr, false};
  if (!engine || !input) {
    write_error(error, error_len, "rime candidates received null input");
    return output;
  }

  std::lock_guard<std::mutex> lock(rime_mutex);
  if (!prepare_input(engine->session, input)) {
    write_error(error, error_len, "rime failed to set input");
    return output;
  }

  if (!context_candidates(engine->session, limit, &output)) {
    write_error(error, error_len, "rime failed to read context");
    return output;
  }

  output.ok = true;
  clear_error(error, error_len);
  return output;
}

char* agent_ime_rime_engine_select(AgentImeRimeEngine* engine,
                                   const char* input,
                                   size_t index,
                                   char* error,
                                   size_t error_len) {
  if (!engine || !input) {
    write_error(error, error_len, "rime select received null input");
    return nullptr;
  }

  std::lock_guard<std::mutex> lock(rime_mutex);
  if (!prepare_input(engine->session, input)) {
    write_error(error, error_len, "rime failed to set input");
    return nullptr;
  }
  if (!api()->select_candidate(engine->session, index)) {
    write_error(error, error_len, "rime failed to select candidate");
    return nullptr;
  }

  RimeCommit commit;
  std::memset(&commit, 0, sizeof(commit));
  RIME_STRUCT_INIT(RimeCommit, commit);
  if (!api()->get_commit(engine->session, &commit)) {
    write_error(error, error_len, "rime did not produce commit text");
    return nullptr;
  }

  char* result = copy_string(commit.text);
  api()->free_commit(&commit);
  clear_error(error, error_len);
  return result;
}

void agent_ime_rime_candidate_list_free(AgentImeRimeCandidateList list) {
  if (!list.candidates) {
    return;
  }

  for (size_t i = 0; i < list.count; ++i) {
    delete[] list.candidates[i].text;
    delete[] list.candidates[i].comment;
  }
  delete[] list.candidates;
}

void agent_ime_rime_string_free(char* value) {
  delete[] value;
}
