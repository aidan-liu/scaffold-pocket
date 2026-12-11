/*
 * Copyright 2026 Async-IO.org
 * Modified 2026 by Scaffold LLC for Scaffold Pocket.
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not
 * use this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
 * WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 * License for the specific language governing permissions and limitations under
 * the License.
 */
// ABOUTME: `run_pocket` orchestrator — ties discovery + resolve + lockfile + compose + run_sample.
// ABOUTME: Top-level entry point for bare `pocket-run` and `pocket-run --config <PATH>`.

use std::collections::HashMap;
use std::error::Error as StdError;
use std::path::{Path, PathBuf};

use tracing::{error, info, warn};

use crate::error::{Result, chain};
use crate::pocket::compose::{ComposedSample, build_dir_for, compose_needed, compose_sample};
use crate::pocket::discover::discover_pocket_config;
use crate::pocket::error::PocketError;
use crate::pocket::lock::{
    FreshnessVerdict, LockfileMode, check_lockfile_fresh, enforce_freshness, read_lockfile,
    regenerate_lockfile, write_lockfile,
};
use crate::pocket::resolve::{ResolvedArchetype, resolve_archetype};
use crate::pocket::run_io::{
    RunTotals, SampleStatus, SampleVerdict, load_and_apply_local_overrides, load_config,
    project_root_for_config, resolve_home_root, write_summary_full,
};
use crate::pocket::run_options::{AfterCompose, ComposeMode, PocketRunOptions};
use crate::pocket::run_selection::{
    ensure_selection_runs_something, select_set, set_filtered_entries,
};
use crate::parser::lockfile::Lockfile;
use crate::parser::pocket::{PocketConfig, PlanEntry, PlanEntrySource};
use crate::parser::scenario_set::ScenarioSet;
use crate::replay_context::ReplayRoots;
use crate::replay_sample::run_sample;
use crate::verdict::RunVerdict;

/// Run the full `.pocket/` pipeline against `config_path`.
///
/// Behavior:
/// 1. Load `pocket.yaml` + optional `pocket.local.yaml`.
/// 2. Load `pocket.lock` if present; otherwise treat as missing.
/// 3. Determine freshness; enforce per `options.lockfile_mode`. Auto-regenerate
///    in `Default` mode if stale.
/// 4. Resolve archetype references against `$HOME/.pocket/skills/` and the
///    project's `.pocket/archetypes/`.
/// 5. Resolve the scenario set and refuse the run outright when it would
///    replay nothing — see [`ensure_selection_runs_something`].
/// 6. Compose each selected plan entry (per archetype source files + plan
///    vars/boot) into `<repo>/.pocket/.build/<entry.name>/`. Local entries
///    pass through; entries the set filtered out are recorded as `skipped`.
/// 7. For each composed sample (unless `--compose-only`): invoke
///    [`run_sample`] using the existing `ScenarioSet::MustPass` (or as
///    selected) machinery.
/// 8. Emit the summary JSON to `summary_path` and return
///    [`PocketError::PlanFailures`] when any sample failed (exit 66 when
///    every failed sample failed only on inconclusive scenes),
///    [`PocketError::NothingReplayed`] when every selected entry was skipped,
///    or [`RunVerdict::Drift`] when none failed and at least one drifted.
///
/// # Errors
///
/// Returns any error from the underlying discovery / parse / resolve /
/// compose / replay layers, plus the lockfile-mode enforcement variants and
/// the selection refusals, [`PocketError::SelectionMatchedNothing`],
/// [`PocketError::PlanEmpty`], and [`PocketError::NothingReplayed`].
pub async fn run_pocket(
    config_path: &Path,
    set: Option<ScenarioSet>,
    options: PocketRunOptions,
    summary_path: &Path,
    roots: ReplayRoots<'_>,
) -> Result<RunVerdict> {
    info!(config = %config_path.display(), "loading Scaffold Pocket config");
    let mut config = load_config(config_path)?;
    let project_root = project_root_for_config(config_path)?;

    if !options.no_local {
        load_and_apply_local_overrides(&project_root, &mut config)?;
    }

    let home_root = resolve_home_root()?;

    let lockfile_path = config_path
        .parent()
        .map_or_else(|| PathBuf::from("pocket.lock"), |p| p.join("pocket.lock"));
    let lockfile_opt = ensure_lockfile(
        &lockfile_path,
        &config,
        &project_root,
        &home_root,
        options.lockfile_mode,
    )?;

    let resolved_archetypes =
        resolve_all_archetypes(&config, &project_root, &home_root, lockfile_opt.as_ref())?;

    let selected_set = select_set(config.default_set, set);
    ensure_selection_runs_something(config_path, &config.plan, selected_set)?;
    let composed = build_composed_samples(
        &config,
        &resolved_archetypes,
        &project_root,
        options.compose,
        selected_set.includes_nice_to_pass(),
    )?;

    // Entries the scenario set left out never reach compose or replay. They
    // are still the plan's, so they are reported as `skipped` rather than
    // dropped: a summary that lists fewer samples than the plan declares
    // cannot be read as an account of the plan. They sit in the plan's
    // `nice_to_pass` tier, so appending them after the composed entries is
    // plan order.
    let filtered: Vec<SampleVerdict> = set_filtered_entries(&config.plan, selected_set)
        .iter()
        .map(|entry| SampleVerdict {
            name: entry.name.clone(),
            verdict: SampleStatus::Skipped,
            error: Some(format!(
                "not selected by scenario set `{}`",
                selected_set.label()
            )),
        })
        .collect();
    let mut totals = RunTotals {
        skipped: filtered.len(),
        ..RunTotals::default()
    };
    // Failed entries whose every failure was an inconclusive scene. The
    // summary records them as `fail`; only the exit code tells them apart.
    let mut inconclusive = 0usize;
    let mut verdicts: Vec<SampleVerdict> = Vec::with_capacity(composed.len() + filtered.len());

    if options.after_compose == AfterCompose::Stop {
        info!(
            samples = composed.len(),
            "compose-only mode; nothing replayed, so nothing passed"
        );
        // Every composed sample is `composed`, and the pass / fail / drift
        // counts are all zero: --compose-only builds the tree and stops, so no
        // scenario has a verdict yet. Counting the composed samples as passed
        // would report a green run for work that never executed. The
        // set-filtered entries are appended after them, still `skipped`.
        verdicts.extend(composed.iter().map(|(entry, _)| SampleVerdict {
            name: entry.name.clone(),
            verdict: SampleStatus::Composed,
            error: None,
        }));
        verdicts.extend(filtered);
        write_summary_full(summary_path, config_path, verdicts, totals)?;
        return Ok(RunVerdict::Pass);
    }

    for (entry, sample) in composed {
        if entry.skip {
            totals.skipped += 1;
            verdicts.push(SampleVerdict {
                name: entry.name.clone(),
                verdict: SampleStatus::Skipped,
                error: None,
            });
            continue;
        }
        info!(sample = %entry.name, dir = %sample.directory.display(), set = ?selected_set, "running sample");
        match run_sample(&sample.directory, selected_set, roots).await {
            Ok(RunVerdict::Pass) => {
                totals.passed += 1;
                verdicts.push(SampleVerdict {
                    name: entry.name.clone(),
                    verdict: SampleStatus::Pass,
                    error: None,
                });
            }
            Ok(RunVerdict::Drift) => {
                totals.drifted += 1;
                warn!(sample = %entry.name, "sample drifted; see .harness/drift-log.md");
                verdicts.push(SampleVerdict {
                    name: entry.name.clone(),
                    verdict: SampleStatus::Drift,
                    error: Some(
                        "structurally green; at least one drift metric moved past its threshold — see .harness/drift-log.md"
                            .to_owned(),
                    ),
                });
            }
            Err(err) => {
                totals.failed += 1;
                if err.is_inconclusive() {
                    inconclusive += 1;
                }
                let msg = chain(&err);
                error!(
                    sample = %entry.name,
                    error = &err as &dyn StdError,
                    "sample failed"
                );
                verdicts.push(SampleVerdict {
                    name: entry.name.clone(),
                    verdict: SampleStatus::Fail,
                    error: Some(msg),
                });
            }
        }
    }

    verdicts.extend(filtered);
    let total = verdicts.len();
    let failed = totals.failed;
    let drifted = totals.drifted;
    let replayed = totals.passed + failed + drifted;
    write_summary_full(summary_path, config_path, verdicts, totals)?;

    if failed > 0 {
        return Err(PocketError::PlanFailures {
            failed,
            inconclusive,
            total,
        }
        .into());
    }
    // The selection guard counts entries the set *selects*; an entry marked
    // `skip: true` is selected and then never replayed. When that covers every
    // selected entry, the run replayed nothing, and nothing is not a pass.
    if replayed == 0 {
        return Err(PocketError::NothingReplayed { total }.into());
    }
    if drifted > 0 {
        return Ok(RunVerdict::Drift);
    }
    Ok(RunVerdict::Pass)
}

fn ensure_lockfile(
    lockfile_path: &Path,
    config: &PocketConfig,
    project_root: &Path,
    home_root: &Path,
    mode: LockfileMode,
) -> Result<Option<Lockfile>> {
    if !lockfile_path.is_file() {
        match mode {
            // Frozen specifically guarantees a hermetic, network-free run, which
            // requires a committed lockfile — surface that distinctly from the
            // plain locked-but-missing case.
            LockfileMode::Frozen => {
                return Err(PocketError::FrozenViolation {
                    reason: format!(
                        "lockfile {} is absent; --frozen requires a committed pocket.lock (no regeneration, no network fetch)",
                        lockfile_path.display()
                    ),
                }.into());
            }
            LockfileMode::Locked => {
                return Err(PocketError::LockfileMissing {
                    path: lockfile_path.to_path_buf(),
                }
                .into());
            }
            LockfileMode::Default => {
                let regenerated = regenerate_lockfile(config, project_root, home_root)?;
                write_lockfile(lockfile_path, &regenerated)?;
                warn!(
                    path = %lockfile_path.display(),
                    "lockfile was missing; wrote a fresh one"
                );
                return Ok(Some(regenerated));
            }
        }
    }
    let lockfile = read_lockfile(lockfile_path)?;
    let verdict = check_lockfile_fresh(config, &lockfile);
    if matches!(verdict, FreshnessVerdict::Stale { .. }) && matches!(mode, LockfileMode::Default) {
        let reasons = match &verdict {
            FreshnessVerdict::Stale { reasons } => reasons.join("; "),
            FreshnessVerdict::Fresh => String::new(),
        };
        let regenerated = regenerate_lockfile(config, project_root, home_root)?;
        write_lockfile(lockfile_path, &regenerated)?;
        warn!(reasons = %reasons, "regenerated stale lockfile");
        return Ok(Some(regenerated));
    }
    enforce_freshness(&verdict, mode, &lockfile, project_root, home_root)?;
    Ok(Some(lockfile))
}

fn resolve_all_archetypes(
    config: &PocketConfig,
    project_root: &Path,
    home_root: &Path,
    lockfile: Option<&Lockfile>,
) -> Result<HashMap<String, ResolvedArchetype>> {
    let mut out = HashMap::new();
    for entry in config
        .plan
        .must_pass
        .iter()
        .chain(config.plan.nice_to_pass.iter())
    {
        if let PlanEntrySource::Archetype { reference } = &entry.source {
            let ref_str = reference.to_string();
            let locked_version = lockfile
                .and_then(|l| l.archetypes.iter().find(|a| a.reference == ref_str))
                .and_then(|a| a.resolved.version.clone());
            let resolved = resolve_archetype(
                reference,
                project_root,
                home_root,
                locked_version.as_deref(),
            )?;
            out.insert(entry.name.clone(), resolved);
        }
    }
    Ok(out)
}

fn build_composed_samples<'a>(
    config: &'a PocketConfig,
    resolved_archetypes: &HashMap<String, ResolvedArchetype>,
    project_root: &Path,
    compose: ComposeMode,
    include_nice_to_pass: bool,
) -> Result<Vec<(&'a PlanEntry, ComposedSample)>> {
    let mut out = Vec::new();
    let tiers: Vec<&[PlanEntry]> = if include_nice_to_pass {
        vec![
            config.plan.must_pass.as_slice(),
            config.plan.nice_to_pass.as_slice(),
        ]
    } else {
        vec![config.plan.must_pass.as_slice()]
    };
    for tier in tiers {
        for entry in tier {
            let resolved = resolved_archetypes.get(&entry.name);
            let reuse = match (compose, resolved) {
                // Reuse existing .build/<entry.name>/ as-is.
                (ComposeMode::Reuse, _) => {
                    matches!(entry.source, PlanEntrySource::Archetype { .. })
                }
                (ComposeMode::Fresh, _) | (ComposeMode::Incremental, None) => false,
                (ComposeMode::Incremental, Some(res)) => !compose_needed(entry, res, project_root)?,
            };
            let composed = if reuse {
                ComposedSample {
                    directory: build_dir_for(entry, project_root),
                    local: false,
                }
            } else {
                compose_sample(entry, &config.env, resolved, project_root)?
            };
            out.push((entry, composed));
        }
    }
    Ok(out)
}

/// Convenience: discover + run. Used by bare `pocket-run` invocation.
///
/// # Errors
///
/// Propagates [`PocketError::ConfigNotFound`] when discovery fails,
/// plus anything [`run_pocket`] returns.
pub async fn run_pocket_autodiscover(
    cwd: &Path,
    set: Option<ScenarioSet>,
    options: PocketRunOptions,
    summary_path: &Path,
    roots: ReplayRoots<'_>,
) -> Result<RunVerdict> {
    let config_path = discover_pocket_config(cwd)?;
    run_pocket(&config_path, set, options, summary_path, roots).await
}

#[cfg(test)]
mod tests {
    use std::error::Error as StdError;
    use std::path::Path;
    use std::result::Result as StdResult;

    use super::ensure_lockfile;
    use crate::error::RunnerError;
    use crate::pocket::error::PocketError;
    use crate::pocket::lock::LockfileMode;
    use crate::parser::pocket::parse_pocket_config;

    #[test]
    fn frozen_missing_lockfile_is_frozen_violation() -> StdResult<(), Box<dyn StdError>> {
        let cfg = parse_pocket_config("test", "version: 1\nplan:\n  must_pass: []\n")?;
        let res = ensure_lockfile(
            Path::new("/nonexistent/pocket.lock"),
            &cfg,
            Path::new("/tmp"),
            Path::new("/tmp"),
            LockfileMode::Frozen,
        );
        assert!(
            matches!(
                res,
                Err(RunnerError::Pocket(PocketError::FrozenViolation { .. }))
            ),
            "frozen + missing lockfile must be a frozen violation, got {res:?}"
        );
        Ok(())
    }

    #[test]
    fn locked_missing_lockfile_is_plain_missing() -> StdResult<(), Box<dyn StdError>> {
        let cfg = parse_pocket_config("test", "version: 1\nplan:\n  must_pass: []\n")?;
        let res = ensure_lockfile(
            Path::new("/nonexistent/pocket.lock"),
            &cfg,
            Path::new("/tmp"),
            Path::new("/tmp"),
            LockfileMode::Locked,
        );
        assert!(
            matches!(
                res,
                Err(RunnerError::Pocket(PocketError::LockfileMissing { .. }))
            ),
            "locked + missing lockfile must be PocketLockfileMissing, got {res:?}"
        );
        Ok(())
    }
}
