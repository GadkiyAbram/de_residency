# DE Residency

A microservice-based application for managing residency applications.

The project consists of independently maintained application repositories, coordinated through a central orchestration repository.

## Project Structure

```text
de_residency/
│
├── services/
│   ├── auth/                 # Java authentication service
│   ├── users/                # Kotlin user service (planned)
│   └── applicants/           # C++ applicants service
│
├── frontend/                 # React + TypeScript frontend
│
├── infrastructure/           # Infrastructure configuration
│
├── docker-compose.yaml        # Project-level orchestration
├── repositories.conf          # List of application repositories
├── update-repositories.sh     # Clone and update repositories
├── .gitignore
└── README.md
```

## Git Repositories

Each application is maintained in its own Git repository.

| Repository | Technology | Local directory |
|---|---|---|
| `de_residency` | Infrastructure and orchestration | Project root |
| `de_auth` | Java | `services/auth` |
| `de_applicants` | C++ | `services/applicants` |
| `de_users` | Kotlin | `services/users` |
| `de_frontend` | React, TypeScript, Vite | `frontend` |

Application source code is not committed to the parent `de_residency` repository. Each application has its own Git history, branches, commits, and release lifecycle.

## Requirements

Make sure the following tools are installed:

- Git
- Bash
- GitHub account with access to the required repositories

For private repositories, configure GitHub authentication before running the script.

## Repository Configuration

The file `repositories.conf` contains the list of repositories managed by the update script.

Format:

```text
OWNER/REPOSITORY|LOCAL_DIRECTORY
```

Example:

```text
GadkiyAbram/de_auth|services/auth
GadkiyAbram/de_applicants|services/applicants
GadkiyAbram/de_frontend|frontend
```

To register another application, add a new line.

For example, when the Kotlin User Service repository is created:

```text
GadkiyAbram/de_users|services/users
```

Comments can be added using `#`.

## Updating Repositories

The `update-repositories.sh` script automatically clones or updates all repositories listed in `repositories.conf`.

### 1. Make the script executable

Run this once:

```bash
chmod +x update-repositories.sh
```

### 2. Execute the script

From the project root:

```bash
./update-repositories.sh
```

The script can also be executed from another working directory because it resolves the project root from its own location.

### 3. Script behavior

For each configured repository:

| Condition | Action |
|---|---|
| Repository is not present locally | Clone repository |
| Repository exists and has no local changes | Fetch and fast-forward pull |
| Working tree contains uncommitted changes | Skip repository |
| Destination exists but is not a Git repository | Report failure |
| GitHub authentication or network error | Report failure |
| Local and remote branches have diverged | Report failure; no forced reset |

The script creates the `services/` and `frontend/` directories if they do not exist.

### 4. Status output

Each repository receives one of the following statuses:

- `SUCCESS` — repository cloned or updated successfully.
- `FAILED` — operation could not be completed.
- `SKIPPED` — repository has uncommitted local changes.

At the end, the script prints a summary:

```text
========================================
             SUMMARY
========================================
Successful: 3
Failed:     0
Skipped:    0
========================================
```

The script returns a non-zero exit code if at least one repository fails.

## Working with Individual Services

Always perform application-level Git operations inside the corresponding repository.

For example, to commit a change to the Java Auth Service:

```bash
cd services/auth

git status
git add .
git commit -m "Describe your changes"
git push
```

For the C++ Applicants Service:

```bash
cd services/applicants

git status
git add .
git commit -m "Describe your changes"
git push
```

For the frontend:

```bash
cd frontend

git status
git add .
git commit -m "Describe your changes"
git push
```

Each application repository is independent of the parent repository.

## Parent Repository Responsibilities

The `de_residency` repository is responsible for project-level configuration and orchestration, including:

- Docker Compose configuration.
- Repository management configuration.
- Repository update scripts.
- Infrastructure and deployment configuration.
- Project documentation.

Changes to individual applications should be committed and pushed in their respective repositories.

## Important Notes

1. Do not commit `node_modules/`, build directories, compiled binaries, or other generated artifacts.
2. Do not commit `.env` files or credentials. Use `.env.example` for configuration templates.
3. Do not run `git add .` from the parent repository expecting to commit application source code.
4. Before updating repositories, commit or stash your local application changes.
5. The update script uses fast-forward-only pulls. It will not automatically overwrite local commits or resolve merge conflicts.
