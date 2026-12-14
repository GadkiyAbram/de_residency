
#!/usr/bin/env bash

set -uo pipefail

# Resolve the project root from this script's location.
ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$ROOT_DIR/repositories.conf"

SUCCESS=0
FAILED=0
SKIPPED=0

# Print a status message.
report() {
    local status="$1"
    local repo="$2"
    local message="$3"

    printf '[%-7s] %-35s %s\n' "$status" "$repo" "$message"
}

# Process one repository.
process_repository() {
    local repo="$1"
    local destination="$2"
    local target="$ROOT_DIR/$destination"
    local remote_url="https://github.com/$repo.git"

    echo
    echo "Processing: $repo"

    # Validate the repository name.
    if [[ ! "$repo" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then
        report "FAILED" "$repo" "Invalid repository name."
        FAILED=$((FAILED + 1))
        return
    fi

    # Only allow frontend or services/... destinations.
    if [[ "$destination" != "frontend" && "$destination" != services/* ]]; then
        report "FAILED" "$repo" "Invalid destination: $destination"
        FAILED=$((FAILED + 1))
        return
    fi

    if [[ "$destination" == /* || "$destination" == *".."* ]]; then
        report "FAILED" "$repo" "Unsafe destination path."
        FAILED=$((FAILED + 1))
        return
    fi

    # If the directory doesn't exist, clone the repository.
    if [[ ! -e "$target" ]]; then
        mkdir -p "$(dirname "$target")"

        if git clone "$remote_url" "$target"; then
            report "SUCCESS" "$repo" "Cloned into $destination"
            SUCCESS=$((SUCCESS + 1))
        else
            report "FAILED" "$repo" "Clone failed."
            FAILED=$((FAILED + 1))
        fi

        return
    fi

    # An existing directory must be a Git repository.
    if ! git -C "$target" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        if [[ -z "$(find "$target" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
            # The directory exists but is empty. Clone into it.
            if git clone "$remote_url" "$target"; then
                report "SUCCESS" "$repo" "Cloned into $destination"
                SUCCESS=$((SUCCESS + 1))
            else
                report "FAILED" "$repo" "Clone failed."
                FAILED=$((FAILED + 1))
            fi
        else
            report "FAILED" "$repo" "Destination exists but is not a Git repository."
            FAILED=$((FAILED + 1))
        fi

        return
    fi

    # Verify that origin points to the expected GitHub repository.
    local actual_remote
    actual_remote="$(git -C "$target" remote get-url origin 2>/dev/null || true)"
    actual_remote="${actual_remote%.git}"

    local expected_https="https://github.com/$repo"
    local expected_ssh="git@github.com:$repo"

    if [[ "$actual_remote" != "$expected_https" && "$actual_remote" != "$expected_ssh" ]]; then
        report "FAILED" "$repo" "Origin URL does not match: $actual_remote"
        FAILED=$((FAILED + 1))
        return
    fi

    # Don't overwrite local modifications.
    if [[ -n "$(git -C "$target" status --porcelain --untracked-files=all)" ]]; then
        report "SKIPPED" "$repo" "Working tree has uncommitted changes."
        SKIPPED=$((SKIPPED + 1))
        return
    fi

    # Don't pull into a detached HEAD.
    local branch
    branch="$(git -C "$target" branch --show-current)"

    if [[ -z "$branch" ]]; then
        report "FAILED" "$repo" "Detached HEAD; checkout a branch first."
        FAILED=$((FAILED + 1))
        return
    fi

    # Fetch and fast-forward the current branch.
    if ! git -C "$target" fetch origin; then
        report "FAILED" "$repo" "Fetch failed."
        FAILED=$((FAILED + 1))
        return
    fi

    local upstream
    upstream="$(git -C "$target" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"

    # If no upstream is configured, try origin/<current branch>.
    if [[ -z "$upstream" ]]; then
        if git -C "$target" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
            if ! git -C "$target" branch --set-upstream-to="origin/$branch" "$branch" >/dev/null; then
                report "FAILED" "$repo" "Could not configure branch upstream."
                FAILED=$((FAILED + 1))
                return
            fi
        else
            report "FAILED" "$repo" "No upstream or matching origin branch for $branch."
            FAILED=$((FAILED + 1))
            return
        fi
    fi

    if git -C "$target" pull --ff-only; then
        report "SUCCESS" "$repo" "Updated branch $branch"
        SUCCESS=$((SUCCESS + 1))
    else
        report "FAILED" "$repo" "Pull failed; check for divergent commits."
        FAILED=$((FAILED + 1))
    fi
}

# Check configuration.
if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "ERROR: Configuration file not found: $CONFIG_FILE"
    exit 1
fi

# Create the top-level directories.
mkdir -p "$ROOT_DIR/services" "$ROOT_DIR/frontend"

echo "========================================"
echo "       RESIDENCY PROJECT UPDATE"
echo "========================================"

# Read configuration line by line.
while IFS='|' read -r repo destination || [[ -n "${repo:-}${destination:-}" ]]; do

    # Remove whitespace around fields.
    repo="${repo//[[:space:]]/}"
    destination="${destination//[[:space:]]/}"

    # Skip empty lines and comments.
    [[ -z "$repo" || "$repo" == \#* ]] && continue

    if [[ -z "$destination" ]]; then
        report "FAILED" "$repo" "Missing destination in configuration."
        FAILED=$((FAILED + 1))
        continue
    fi

    process_repository "$repo" "$destination"

done < "$CONFIG_FILE"

echo
echo "========================================"
echo "             SUMMARY"
echo "========================================"
echo "Successful: $SUCCESS"
echo "Failed:     $FAILED"
echo "Skipped:    $SKIPPED"
echo "========================================"

# Return a non-zero exit code if any repository failed.
if (( FAILED > 0 )); then
    exit 1
fi
