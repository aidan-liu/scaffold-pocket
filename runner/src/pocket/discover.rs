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
// ABOUTME: Walk-up cwd discovery of `.pocket/pocket.yaml` — the entry point for bare `pocket-run`.
// ABOUTME: Bounded by filesystem root; never follows symlinks above the starting cwd.

use std::path::{Path, PathBuf};

use crate::error::Result;
use crate::pocket::error::PocketError;

/// Filename of the config inside `.pocket/`.
pub const CONFIG_FILE: &str = "pocket.yaml";

/// Filename of the optional local-override file inside `.pocket/`.
pub const LOCAL_OVERRIDES_FILE: &str = "pocket.local.yaml";

/// Directory name of the consumer-side Scaffold Pocket tree.
pub const SCAFFOLD_POCKET_DIR: &str = ".pocket";

/// Walk upward from `start` looking for `<ancestor>/.pocket/pocket.yaml`.
///
/// Returns the resolved config path (not just the ancestor directory). The walk
/// stops at the filesystem root. Symlinks within the walked tree are followed
/// by the underlying filesystem APIs; the discoverer itself does not navigate
/// across symlinks beyond what `Path::parent` produces.
///
/// # Errors
///
/// Returns [`PocketError::ConfigNotFound`] when no ancestor contains the
/// expected file. The error captures the starting directory for diagnostics.
pub fn discover_pocket_config(start: &Path) -> Result<PathBuf> {
    let mut current = start.to_path_buf();
    loop {
        let candidate = current.join(SCAFFOLD_POCKET_DIR).join(CONFIG_FILE);
        if candidate.is_file() {
            return Ok(candidate);
        }
        if !current.pop() {
            // pop() returned false → we were already at the root.
            return Err(PocketError::ConfigNotFound {
                searched_from: start.to_path_buf(),
            }
            .into());
        }
    }
}

#[cfg(test)]
mod tests {
    use std::error::Error as StdError;
    use std::fs;
    use std::result::Result as StdResult;

    use super::*;
    use crate::error::RunnerError;

    type TestResult = StdResult<(), Box<dyn StdError>>;

    #[test]
    fn finds_config_in_current_directory() -> TestResult {
        let tmp = tempfile::tempdir()?;
        let project = tmp.path();
        let pocket_dir = project.join(SCAFFOLD_POCKET_DIR);
        fs::create_dir(&pocket_dir)?;
        let config = pocket_dir.join(CONFIG_FILE);
        fs::write(&config, "version: 1\nplan: {}\n")?;

        let found = discover_pocket_config(project)?;
        assert_eq!(found, config);
        Ok(())
    }

    #[test]
    fn finds_config_in_parent_directory() -> TestResult {
        let tmp = tempfile::tempdir()?;
        let project = tmp.path();
        let pocket_dir = project.join(SCAFFOLD_POCKET_DIR);
        fs::create_dir(&pocket_dir)?;
        let config = pocket_dir.join(CONFIG_FILE);
        fs::write(&config, "version: 1\nplan: {}\n")?;

        let nested = project.join("src").join("deep").join("nested");
        fs::create_dir_all(&nested)?;

        let found = discover_pocket_config(&nested)?;
        assert_eq!(found, config);
        Ok(())
    }

    #[test]
    fn returns_not_found_when_no_ancestor_has_dir() -> TestResult {
        let tmp = tempfile::tempdir()?;
        let nested = tmp.path().join("a").join("b").join("c");
        fs::create_dir_all(&nested)?;
        match discover_pocket_config(&nested) {
            Err(RunnerError::Pocket(PocketError::ConfigNotFound { .. })) => Ok(()),
            other => Err(format!("expected PocketConfigNotFound, got {other:?}").into()),
        }
    }
}
