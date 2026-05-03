use std::cmp::Ordering;

use crate::normalization::normalize_command;
use crate::{Candidate, MatchKind, Template};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct TemplateMatch {
    kind: MatchKind,
    matched_len: usize,
}

pub fn candidates_for_templates(templates: &[Template], input: &str) -> Vec<Candidate> {
    let query = normalize_command(input);
    if query.is_empty() {
        return Vec::new();
    }

    let mut candidates = templates
        .iter()
        .filter_map(|template| candidate_for_template(template, &query))
        .collect::<Vec<_>>();

    rank_candidates(&mut candidates);
    candidates
}

pub fn rank_candidates(candidates: &mut [Candidate]) {
    candidates.sort_by(candidate_order);
}

pub fn candidate_order(left: &Candidate, right: &Candidate) -> Ordering {
    right
        .score
        .cmp(&left.score)
        .then_with(|| {
            left.trigger
                .chars()
                .count()
                .cmp(&right.trigger.chars().count())
        })
        .then_with(|| left.title.cmp(&right.title))
        .then_with(|| left.template_id.as_str().cmp(right.template_id.as_str()))
}

fn candidate_for_template(template: &Template, query: &str) -> Option<Candidate> {
    let template_match = best_match(template, query)?;
    // Ranking starts with match kind and uses shorter matched triggers/aliases
    // as a small preference so compact commands win deterministic ties.
    let score = template_match.kind.base_score() - template_match.matched_len as i64;

    Some(Candidate {
        template_id: template.id.clone(),
        title: template.title.clone(),
        trigger: template.trigger.clone(),
        preview: template.body.preview(),
        score,
        match_kind: template_match.kind,
    })
}

fn best_match(template: &Template, query: &str) -> Option<TemplateMatch> {
    let trigger = normalize_command(&template.trigger);
    let trigger_len = trigger.chars().count();

    if trigger == query {
        return Some(TemplateMatch {
            kind: MatchKind::ExactTrigger,
            matched_len: trigger_len,
        });
    }

    if let Some(alias_len) = matching_alias_len(&template.aliases, |alias| alias == query) {
        return Some(TemplateMatch {
            kind: MatchKind::ExactAlias,
            matched_len: alias_len,
        });
    }

    if trigger.starts_with(query) {
        return Some(TemplateMatch {
            kind: MatchKind::PrefixTrigger,
            matched_len: trigger_len,
        });
    }

    if let Some(alias_len) = matching_alias_len(&template.aliases, |alias| alias.starts_with(query))
    {
        return Some(TemplateMatch {
            kind: MatchKind::PrefixAlias,
            matched_len: alias_len,
        });
    }

    None
}

fn matching_alias_len(aliases: &[String], predicate: impl Fn(&str) -> bool) -> Option<usize> {
    aliases
        .iter()
        .map(|alias| normalize_command(alias))
        .filter(|alias| predicate(alias))
        .map(|alias| alias.chars().count())
        .min()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{TemplateBody, TemplateId};

    fn template(id: &str, title: &str, trigger: &str) -> Template {
        Template {
            id: TemplateId::new(id),
            title: title.to_string(),
            trigger: trigger.to_string(),
            aliases: Vec::new(),
            body: TemplateBody::Text(format!("{title} body")),
            description: None,
            tags: Vec::new(),
        }
    }

    #[test]
    fn ranking_is_independent_of_input_order() {
        let left = vec![
            template("gamma", "Gamma", "rocket"),
            template("alpha", "Alpha", "review"),
            template("beta", "Beta", "report"),
        ];
        let mut right = left.clone();
        right.reverse();

        let left_ids = candidates_for_templates(&left, "r")
            .into_iter()
            .map(|candidate| candidate.template_id)
            .collect::<Vec<_>>();
        let right_ids = candidates_for_templates(&right, "r")
            .into_iter()
            .map(|candidate| candidate.template_id)
            .collect::<Vec<_>>();

        assert_eq!(left_ids, right_ids);
        assert_eq!(
            left_ids,
            vec![
                TemplateId::new("alpha"),
                TemplateId::new("beta"),
                TemplateId::new("gamma")
            ]
        );
    }
}
