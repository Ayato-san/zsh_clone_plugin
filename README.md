# clone

`clone` is an Oh My Zsh plugin that wraps `git worktree` into a shorter workflow for spinning up disposable working copies of the current repository.

The main use case is splitting work without touching the current checkout. Instead of stashing changes, switching branches, or opening a second terminal in the same tree, `clone` creates a sibling worktree in a dedicated clone directory and can optionally copy your in-progress work into it.

## What the plugin does

The plugin defines a single shell command:

```zsh
clone
```

That command supports three flows:

- `clone` or `clone add`: create a new worktree from the current repository
- `clone list`: interactively select and open an existing cloned worktree
- `clone remove`: interactively remove an existing cloned worktree

When a new worktree is created, the plugin:

- creates a new git worktree based on the current `HEAD`
- stores it under `$CLONE_PATH/<repository-name>/<generated-id>`
- copies every `.env` file from the current repository into the new worktree
- copies the repository `.github` folder when it exists
- opens the worktree in Visual Studio Code by default
- can also open the worktree in Windows Terminal with a useful tab title

## Why the `clone` command exists

`git worktree` already solves the underlying problem, but its raw commands are repetitive when you do this often. This plugin turns the common workflow into one command that is optimized for day-to-day branch isolation:

- start a new task in a clean directory without leaving your current branch
- move staged or unstaged changes into that new worktree when needed
- keep repository-specific files like `.env` and `.github` available immediately
- jump between worktrees from an interactive picker
- remove finished worktrees without manually cleaning up folders and branches

In short, `clone` is a convenience layer over `git worktree` for fast context switching.

## Requirements

- Zsh
- Oh My Zsh
- Git
- Visual Studio Code command line launcher (`code`) if you want automatic editor opening
- Windows Terminal (`wt`) if you want terminal tabs opened with `--wt`
- `gum` for the interactive `list` and `remove` selectors
- `CLONE_PATH` set to the base directory where cloned worktrees should be created

Example:

```zsh
export CLONE_PATH="$HOME/clones"
```

## Installation

Place this repository in your Oh My Zsh custom plugins directory and enable it in `.zshrc`:

```zsh
plugins=(... clone)
```

Reload your shell after updating the plugin list.

## Usage

```zsh
clone [add] [options]
clone list [options]
clone remove [options]
clone --help
```

## Create a worktree

Running `clone` with no subcommand is the same as `clone add`.

```zsh
clone
clone add
```

This creates a new worktree from the current repository and opens it in VS Code.

## AI mode

`clone --ai` prepares the new worktree for a Copilot-driven workflow.

It creates or updates these files inside the cloned worktree:

- `.github/instructions/base.instructions.md`
- `.github/hooks/auto_commit.json`
- `.github/hooks/auto_commit.mjs`
- `.github/hooks/commit_message.txt`

The included hook config runs the auto-commit script on stop. If the source repository already has its own `.github/hooks/auto_commit.mjs`, the plugin copies that version into the new worktree; otherwise it uses the template bundled in this plugin.

## Notes

- `clone list` and `clone remove` only work in an interactive terminal because they depend on `gum filter`
- the command must be run from inside a git repository
- if `CLONE_PATH` is missing, the command exits immediately
- Windows Terminal titles are derived from the repository and worktree names so multiple clones are easier to distinguish
