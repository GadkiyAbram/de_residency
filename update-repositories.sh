
#!/usr/bin/env bash

set -uo pipefail

# ============================================================
# CONFIGURATION
# ============================================================

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$ROOT_DIR/repositories.conf"

SUCCESS=0
FAILED=0
SKIPPED=0

# ============================================================
# HELPER FUNCTIONS
# ============================================================

report() {
    local status="$1"
    local repo="$2"
    local message="$3"

    printf '[%-7s] %-35s %s\n' "$status" "$repo" "$message"
}

# Explicitly configure origin.
configure_origin() {
    local target="$1"
    local remote_url="$2"

    if git -C "$target" remote get-url origin >/dev/null 2>&1; then
        git -C "$target" remote set-url origin "$remote_url"
    else
        git -C "$target" remote add origin "$remote_url"
    fi
}

# Clone a repository into its configured destination.
clone_repository() {
    local repo="$1"
    local destination="$2"

    local target="$ROOT_DIR/$destination"
    local remote_url="https://github.com/$repo.git"

    mkdir -p "$(dirname "$target")"

    echo "Cloning $repo into $destination..."

    if ! git clone "$remote_url" "$target"; then
        report "FAILED" "$repo" "Clone failed."
        FAILED=$((FAILED + 1))
        return 1
    fi

    # Explicitly configure origin.
    if ! configure_origin "$target" "$remote_url"; then
        report "FAILED" "$repo" "Clone succeeded, but origin configuration failed."
        FAILED=$((FAILED + 1))
        return 1
    fi

    report "SUCCESS" "$repo" "Cloned into $destination; origin configured."
    SUCCESS=$((SUCCESS + 1))

    return 0
}

# ============================================================
# REPOSITORY PROCESSING
# ============================================================

process_repository() {
    local repo="$1"
    local destination="$2"

    local target="$ROOT_DIR/$destination"
    local remote_url="https://github.com/$repo.git"

    echo
    echo "Processing: $repo"

    # --------------------------------------------------------
    # Validate repository name.
    # --------------------------------------------------------

    if [[ ! "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
        report "FAILED" "$repo" "Invalid repository name."
        FAILED=$((FAILED + 1))
        return
    fi

    # --------------------------------------------------------
    # Validate destination.
    # --------------------------------------------------------

    if [[ "$destination" != "frontend" &&
          ! "$destination" =~ ^services/[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$ ]]; then

        report "FAILED" "$repo" "Invalid destination: $destination"
        FAILED=$((FAILED + 1))
        return
    fi

    # --------------------------------------------------------
    # Clone if destination doesn't exist.
    # --------------------------------------------------------

    if [[ ! -e "$target" ]]; then
        clone_repository "$repo" "$destination"
        return
    fi

    # --------------------------------------------------------
    # Verify independent Git repository.
    #
    # IMPORTANT:
    # Git searches parent directories for .git.
    # We must ensure the Git root is exactly the target.
    # --------------------------------------------------------

    local git_root
    local target_real

    git_root="$(git -C "$target" rev-parse --show-toplevel 2>/dev/null || true)"
    target_real="$(cd "$target" && pwd -P)"

    if [[ "$git_root" != "$target_real" ]]; then

        # Allow cloning into an existing empty directory.
        if [[ -z "$(find "$target" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then

            clone_repository "$repo" "$destination"

        else

            report "FAILED" "$repo" \
                "Destination is not an independent Git repository. Git root: ${git_root:-not found}"

            FAILED=$((FAILED + 1))
        fi

        return
    fi

    # --------------------------------------------------------
    # Verify origin URL.
    # --------------------------------------------------------

    local actual_remote

    actual_remote="$(git -C "$target" remote get-url origin 2>/dev/null || true)"
    actual_remote="${actual_remote%.git}"

    local expected_https="https://github.com/$repo"
    local expected_ssh="git@github.com:$repo"

    if [[ "$actual_remote" != "$expected_https" &&
          "$actual_remote" != "$expected_ssh" ]]; then

        report "FAILED" "$repo" "Origin URL does not match: $actual_remote"
        FAILED=$((FAILED + 1))
        return
    fi

    # --------------------------------------------------------
    # Check for uncommitted changes.
    # --------------------------------------------------------

    if [[ -n "$(git -C "$target" status --porcelain --untracked-files=all)" ]]; then

        report "SKIPPED" "$repo" "Working tree has uncommitted changes."
        SKIPPED=$((SKIPPED + 1))
        return
    fi

    # --------------------------------------------------------
    # Check current branch.
    # --------------------------------------------------------

    local branch

    branch="$(git -C "$target" branch --show-current)"

    if [[ -z "$branch" ]]; then

        report "FAILED" "$repo" "Detached HEAD; checkout a branch first."
        FAILED=$((FAILED + 1))
        return
    fi

    # --------------------------------------------------------
    # Fetch remote changes.
    # --------------------------------------------------------

    if ! git -C "$target" fetch origin; then

        report "FAILED" "$repo" "Fetch failed."
        FAILED=$((FAILED + 1))
        return
    fi

    # --------------------------------------------------------
    # Check upstream.
    # --------------------------------------------------------

    local upstream

    upstream="$(git -C "$target" rev-parse \
        --abbrev-ref \
        --symbolic-full-name '@{u}' 2>/dev/null || true)"

    if [[ -z "$upstream" ]]; then

        if git -C "$target" show-ref \
            --verify \
            --quiet "refs/remotes/origin/$branch"; then

            if ! git -C "$target" branch \
                --set-upstream-to="origin/$branch" \
                "$branch" >/dev/null; then

                report "FAILED" "$repo" "Could not configure branch upstream."
                FAILED=$((FAILED + 1))
                return
            fi

        else

            report "FAILED" "$repo" "No matching remote branch for $branch."
            FAILED=$((FAILED + 1))
            return
        fi
    fi

    # --------------------------------------------------------
    # Pull using fast-forward only.
    # --------------------------------------------------------

    if git -C "$target" pull --ff-only; then

        report "SUCCESS" "$repo" "Updated branch $branch."
        SUCCESS=$((SUCCESS + 1))

    else

        report "FAILED" "$repo" "Pull failed; check for divergent commits."
        FAILED=$((FAILED + 1))
    fi
}

# ============================================================
# MAIN
# ============================================================

# Verify configuration file.
if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "ERROR: Configuration file not found: $CONFIG_FILE"
    exit 1
fi

# Create top-level directories.
mkdir -p "$ROOT_DIR/services" "$ROOT_DIR/frontend"

echo "========================================"
echo "       RESIDENCY PROJECT UPDATE"
echo "========================================"

# Read configuration.
while IFS='|' read -r repo destination || [[ -n "${repo:-}${destination:-}" ]]; do

    # Remove whitespace.
    repo="${repo//[[:space:]]/}"
    destination="${destination//[[:space:]]/}"

    # Skip empty lines and comments.
    [[ -z "$repo" || "$repo" == \#* ]] && continue

    # Validate destination field.
    if [[ -z "$destination" ]]; then

        report "FAILED" "$repo" "Missing destination."
        FAILED=$((FAILED + 1))
        continue
    fi

    process_repository "$repo" "$destination"

done < "$CONFIG_FILE"

# ============================================================
# SUMMARY
# ============================================================

echo
echo "========================================"
echo "                SUMMARY"
echo "========================================"

echo "Successful: $SUCCESS"
echo "Failed:     $FAILED"
echo "Skipped:    $SKIPPED"

echo "========================================"

if (( FAILED > 0 )); then
    exit 1
fi
