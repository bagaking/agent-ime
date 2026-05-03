use std::fs;
use std::io;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

use crate::{Candidate, EngineError, TemplateId};

const MAX_USAGE_BOOST: i64 = 50;
const BOOST_PER_USE: i64 = 10;

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UsageCache {
    #[serde(default)]
    entries: Vec<UsageEntry>,
}

impl UsageCache {
    pub fn from_json_file(path: impl AsRef<Path>) -> Result<Self, EngineError> {
        let bytes = fs::read(path)?;
        let cache = serde_json::from_slice(&bytes)?;
        Ok(cache)
    }

    pub fn save_json_file(&self, path: impl AsRef<Path>) -> Result<(), EngineError> {
        let path = path.as_ref();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).map_err(EngineError::UsageIo)?;
        }

        let bytes = serde_json::to_vec_pretty(self).map_err(EngineError::SerializeUsage)?;
        write_atomic(path, &bytes).map_err(EngineError::UsageIo)?;
        Ok(())
    }

    pub fn record(&mut self, template_id: &TemplateId) {
        let now = unix_time_seconds();
        if let Some(entry) = self
            .entries
            .iter_mut()
            .find(|entry| entry.template_id == *template_id)
        {
            entry.uses = entry.uses.saturating_add(1);
            entry.last_used_unix_seconds = now;
            return;
        }

        self.entries.push(UsageEntry {
            template_id: template_id.clone(),
            uses: 1,
            last_used_unix_seconds: now,
        });
    }

    pub fn apply_boosts(&self, candidates: &mut [Candidate]) {
        for candidate in candidates {
            candidate.score = candidate
                .score
                .saturating_add(self.boost_for(&candidate.template_id));
        }
    }

    pub fn boost_for(&self, template_id: &TemplateId) -> i64 {
        let uses = self
            .entries
            .iter()
            .find(|entry| entry.template_id == *template_id)
            .map(|entry| entry.uses)
            .unwrap_or(0);

        let boost = uses.saturating_mul(BOOST_PER_USE as u64);
        std::cmp::min(boost, MAX_USAGE_BOOST as u64) as i64
    }

    pub fn entries(&self) -> &[UsageEntry] {
        &self.entries
    }
}

fn write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let temp_path = path.with_extension(format!(
        "json.{}.{}.tmp",
        std::process::id(),
        unix_time_nanos()
    ));
    fs::write(&temp_path, bytes)?;
    fs::rename(temp_path, path)?;
    Ok(())
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UsageEntry {
    pub template_id: TemplateId,
    pub uses: u64,
    pub last_used_unix_seconds: u64,
}

fn unix_time_seconds() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs())
        .unwrap_or(0)
}

fn unix_time_nanos() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::TemplateId;

    #[test]
    fn boost_is_capped_and_does_not_store_input_text() {
        let mut cache = UsageCache::default();
        let template_id = TemplateId::new("review_zh");

        for _ in 0..10 {
            cache.record(&template_id);
        }

        assert_eq!(cache.entries().len(), 1);
        assert_eq!(cache.entries()[0].template_id, template_id);
        assert_eq!(cache.entries()[0].uses, 10);
        assert_eq!(cache.boost_for(&TemplateId::new("review_zh")), 50);
    }
}
