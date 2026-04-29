clone() {
  local subcommand="$1"

  clone_usage() {
    echo "usage: clone [add|<nothing>|remove|list] [options]"
    echo "  add       create a new cloned worktree"
    echo "  nothing   same as add"
    echo "  remove    remove an existing cloned worktree"
    echo "  list      list existing cloned worktrees"
  }

  case "$subcommand" in
    --help)
      clone_usage
      ;;
    add)
      shift
      ___clone_add "$@"
      ;;
    list)
      shift
      ___clone_list "$@"
      ;;
    remove)
      shift
      ___clone_remove "$@"
      ;;
    *)
      ___clone_add "$@"
      ;;
  esac
}

___clone_normalize_path() {
  local path="$1"

  if [[ "$path" == [[:alpha:]]:/* || "$path" == [[:alpha:]]:\\* ]]; then
    print -r -- "$path"
    return 0
  fi

  print -r -- "${path:A}"
}

___clone_repository_name() {
  local repository_root="$1"
  local repository_common_dir

  repository_common_dir="$(git -C "$repository_root" rev-parse --git-common-dir 2>/dev/null)"
  if [[ -z "$repository_common_dir" ]]; then
    return 1
  fi

  if [[ "$repository_common_dir" != /* ]]; then
    repository_common_dir="$repository_root/$repository_common_dir"
  fi

  repository_common_dir="$(___clone_normalize_path "$repository_common_dir")"
  if [[ "${repository_common_dir:t}" == ".git" ]]; then
    echo "${repository_common_dir:h:t}"
  else
    echo "${repository_root:t}"
  fi
}

___clone_wt_title() {
  local repository_root="$1"
  local target_path="$2"
  local clone_name
  local repository_common_dir
  local main_repository_root
  local repository_name

  repository_name="$(___clone_repository_name "$repository_root")" || return 1

  repository_common_dir="$(git -C "$repository_root" rev-parse --git-common-dir 2>/dev/null)"
  if [[ -z "$repository_common_dir" ]]; then
    return 1
  fi

  if [[ "$repository_common_dir" != /* ]]; then
    repository_common_dir="$repository_root/$repository_common_dir"
  fi

  repository_common_dir="$(___clone_normalize_path "$repository_common_dir")"
  if [[ "${repository_common_dir:t}" == ".git" ]]; then
    main_repository_root="$(___clone_normalize_path "${repository_common_dir:h}")"
  else
    main_repository_root="$(___clone_normalize_path "$repository_root")"
  fi

  if [[ "$(___clone_normalize_path "$target_path")" == "$main_repository_root" ]]; then
    echo "$repository_name"
    return 0
  fi

  clone_name="${target_path:t}"
  if [[ "$clone_name" == "$repository_name" ]]; then
    echo "$repository_name"
    return 0
  fi

  echo "$clone_name ($repository_name)"
}

___clone_add() {
  local clone_path="${CLONE_PATH:-}"
  local clone_title=""
  local include_staged=0
  local include_unstaged=0
  local include_ai=0
  local open_vsc=1
  local open_wt=0
  local remove_original=0
  local safe_title
  local worktree_id
  local short_head
  local repository_root
  local repository_common_dir
  local repository_name
  local target_path
  local env_file
  local relative_env_path
  local github_path
  local instruction_dir
  local instruction_file
  local base_instruction_source
  local base_hook_config_source
  local base_hook_script_source
  local hook_dir
  local hook_config_file
  local hook_message_file
  local hook_script_file
  local staged_path
  local unstaged_path
  local untracked_path
  local wt_title

  clone_add_usage() {
    echo "usage: clone [add] [--staged] [--unstaged] [--all] [--remove] [--ai] [--no-vsc] [--wt] [--title <title>]" "$@"
    echo "       clone --help" "$@"
  }

  clone_help() {
    clone_add_usage
    echo "  --staged    copy staged repository files into the new worktree and stage them"
    echo "  --unstaged  copy unstaged repository files into the new worktree"
    echo "  --all       copy staged and unstaged repository files into the new worktree"
    echo "  --remove    discard copied changes from the original repository after cloning"
    echo "  --ai        add Copilot post-patch workflow instructions to the worktree"
    echo "  --no-vsc    do not open the new worktree in Visual Studio Code"
    echo "  --wt        open the new worktree in Windows Terminal"
    echo "  --title     set a custom title for the cloned worktree"
    echo "  --help      display this help message"
  }

  step() {
    printf '\r\033[2K%s' "$1"
  }

  step_done() {
    printf '\r\033[2K'
  }

  if [[ -z "$clone_path" ]]; then
    echo "CLONE_PATH environment variable is not set" >&2
    return 1
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --help)
        clone_help
        return 0
        ;;
      --staged)
        include_staged=1
        shift
        ;;
      --ai)
        include_ai=1
        shift
        ;;
      --no-vsc)
        open_vsc=0
        shift
        ;;
      --wt)
        open_wt=1
        shift
        ;;
      --unstaged)
        include_unstaged=1
        shift
        ;;
      --all)
        include_staged=1
        include_unstaged=1
        shift
        ;;
      --remove)
        remove_original=1
        shift
        ;;
      --title)
        if [[ $# -lt 2 ]]; then
          clone_add_usage >&2
          return 1
        fi

        clone_title="$2"
        shift 2
        ;;
      --title=*)
        clone_title="${1#--title=}"
        shift
        ;;
      *)
        clone_add_usage >&2
        return 1
        ;;
    esac
  done

  if [[ $remove_original -eq 1 && $include_staged -eq 0 && $include_unstaged -eq 0 ]]; then
    echo "--remove requires --staged, --unstaged, or --all" >&2
    return 1
  fi

  repository_root="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [[ -z "$repository_root" ]]; then
    echo "current directory is not inside a git repository" >&2
    return 1
  fi

  short_head="$(git rev-parse --short HEAD 2>/dev/null)"
  if [[ -z "$short_head" ]]; then
    echo "unable to resolve current commit" >&2
    return 1
  fi

  if [[ -n "$clone_title" ]]; then
    safe_title="${clone_title//[[:space:]]/-}"
    safe_title="${safe_title//[^[:alnum:]-]/-}"
    safe_title="${safe_title##-}"
    safe_title="${safe_title%%-}"

    if [[ -z "$safe_title" ]]; then
      echo "title must contain at least one alphanumeric character" >&2
      return 1
    fi
  fi

  worktree_id="$short_head-$(echo -n "$(date +%Y%m%d%H%M%S)" | sha256sum | cut -c 1-8)"
  repository_name="$(___clone_repository_name "$repository_root")"
  if [[ -z "$repository_name" ]]; then
    echo "unable to resolve repository common directory" >&2
    return 1
  fi

  if [[ -n "$clone_title" ]]; then
    worktree_id="$short_head-$safe_title"
  fi

  target_path="$clone_path/$repository_name/$worktree_id"
  wt_title="$(___clone_wt_title "$repository_root" "$target_path")"
  if [[ -z "$wt_title" ]]; then
    echo "unable to resolve Windows Terminal title" >&2
    return 1
  fi

  mkdir -p "$clone_path/$repository_name" || return 1
  step "creating worktree at $target_path"
  if [[ -n "$clone_title" ]]; then
    git worktree add --quiet -b "$safe_title" "$target_path" HEAD || return 1
  else
    git worktree add --quiet -b "$worktree_id" "$target_path" HEAD || return 1
  fi

  step "copying .env files"
  while IFS= read -r -d '' env_file; do
    relative_env_path="${env_file#$repository_root/}"
    mkdir -p "$target_path/${relative_env_path:h}" || return 1
    cp "$env_file" "$target_path/$relative_env_path" || return 1
  done < <(find "$repository_root" -path "$repository_root/.git" -prune -o -type f -name '.env' -print0)

  github_path="$repository_root/.github"
  base_instruction_source="${functions_source[clone]:A:h}/ai/base.instructions.md"
  base_prompt_source="${functions_source[clone]:A:h}/ai/commit.prompt.md"
  base_hook_config_source="${functions_source[clone]:A:h}/ai/auto_commit.json"
  base_hook_script_source="${functions_source[clone]:A:h}/ai/auto_commit.mjs"
  if [[ -d "$github_path" ]]; then
    step "copying .github folder"
    rm -rf "$target_path/.github" || return 1
    cp -R "$github_path" "$target_path/.github" || return 1
  fi

  if [[ $include_ai -eq 1 ]]; then
    step "adding AI instructions"
    instruction_dir="$target_path/.github/instructions"
    instruction_file="$instruction_dir/base.instructions.md"
    prompt_dir="$target_path/.github/prompts"
    prompt_file="$prompt_dir/commit.prompt.md"
    hook_dir="$target_path/.github/hooks"
    hook_config_file="$hook_dir/auto_commit.json"
    hook_message_file="$hook_dir/commit_message.txt"
    hook_script_file="$hook_dir/auto_commit.mjs"

    mkdir -p "$instruction_dir" || return 1
    mkdir -p "$prompt_dir" || return 1
    mkdir -p "$hook_dir" || return 1

    if [[ ! -f "$instruction_file" ]]; then
      cat > "$instruction_file" <<'EOF'
---
description: Load these instructions when working in this repository.
# applyTo: '**/*'
---
EOF
    fi

    if ! grep -Fq "## Git Workflow" "$instruction_file"; then
      if [[ ! -f "$base_instruction_source" ]]; then
        echo "missing AI instruction template at $base_instruction_source" >&2
        return 1
      fi

      printf '\n' >> "$instruction_file" || return 1
      cat "$base_instruction_source" >> "$instruction_file" || return 1
    fi

    : > "$hook_message_file" || return 1

    if [[ -f "$repository_root/.github/prompts/commit.prompt.md" ]]; then
      cp "$repository_root/.github/prompts/commit.prompt.md" "$prompt_file" || return 1
    else
      if [[ ! -f "$base_prompt_source" ]]; then
        echo "missing commit prompt template at $base_prompt_source" >&2
        return 1
      fi

      cp "$base_prompt_source" "$prompt_file" || return 1
    fi

    if [[ -f "$repository_root/.github/hooks/auto_commit.mjs" ]]; then
      cp "$repository_root/.github/hooks/auto_commit.mjs" "$hook_script_file" || return 1
    else
      if [[ ! -f "$base_hook_script_source" ]]; then
        echo "missing auto-commit hook template at $base_hook_script_source" >&2
        return 1
      fi

      cp "$base_hook_script_source" "$hook_script_file" || return 1
    fi

    if [[ ! -f "$base_hook_config_source" ]]; then
      echo "missing auto-commit config template at $base_hook_config_source" >&2
      return 1
    fi

    cp "$base_hook_config_source" "$hook_config_file" || return 1
  fi

  if [[ $include_staged -eq 1 ]]; then
    step "copying staged files"
    while IFS= read -r -d '' staged_path; do
      git -C "$target_path" rm -f --quiet -- "$staged_path" || return 1
    done < <(git -C "$repository_root" diff --cached --name-only --diff-filter=D --relative -z)

    while IFS= read -r -d '' staged_path; do
      mkdir -p "$target_path/${staged_path:h}" || return 1
      git -C "$repository_root" checkout-index --force --prefix="$target_path/" -- "$staged_path" || return 1
      git -C "$target_path" add -- "$staged_path" || return 1
    done < <(git -C "$repository_root" diff --cached --name-only --diff-filter=ACMRTUXB --relative -z)
  fi

  if [[ $include_unstaged -eq 1 ]]; then
    step "copying unstaged files"
    while IFS= read -r -d '' unstaged_path; do
      rm -f "$target_path/$unstaged_path" || return 1
    done < <(git -C "$repository_root" diff --name-only --diff-filter=D --relative -z)

    while IFS= read -r -d '' unstaged_path; do
      mkdir -p "$target_path/${unstaged_path:h}" || return 1
      cp "$repository_root/$unstaged_path" "$target_path/$unstaged_path" || return 1
    done < <(git -C "$repository_root" diff --name-only --diff-filter=ACMRTUXB --relative -z)

    while IFS= read -r -d '' unstaged_path; do
      mkdir -p "$target_path/${unstaged_path:h}" || return 1
      cp "$repository_root/$unstaged_path" "$target_path/$unstaged_path" || return 1
    done < <(git -C "$repository_root" ls-files --others --exclude-standard -z)
  fi

  if [[ $remove_original -eq 1 ]]; then
    step "discarding copied changes from the original repository"
    if [[ $include_staged -eq 1 ]]; then
      while IFS= read -r -d '' staged_path; do
        git -C "$repository_root" restore --source=HEAD --staged --worktree -- "$staged_path" || return 1
      done < <(git -C "$repository_root" diff --cached --name-only --relative -z)
    fi

    if [[ $include_unstaged -eq 1 ]]; then
      while IFS= read -r -d '' unstaged_path; do
        git -C "$repository_root" restore --source=HEAD --worktree -- "$unstaged_path" || return 1
      done < <(git -C "$repository_root" diff --name-only --relative -z)

      while IFS= read -r -d '' untracked_path; do
        rm -f "$repository_root/$untracked_path" || return 1
      done < <(git -C "$repository_root" ls-files --others --exclude-standard -z)
    fi
  fi

  step_done

  if [[ $open_wt -eq 1 ]]; then
    step "opening worktree in Windows Terminal"
    wt -w 0 nt -d "$target_path" --suppressApplicationTitle --title "$wt_title" || return 1
    step_done
  fi

  if [[ $open_vsc -eq 1 ]]; then
    step "opening worktree in Visual Studio Code"
    code "$target_path"
    step_done
  fi

  echo "the worktree is ready at $target_path"
}

___clone_remove(){
  local clone_path="${CLONE_PATH:-}"
  local repository_root
  local repository_name
  local current_root
  local remove_branch=0
  local line
  local worktree_path=""
  local branch_ref=""
  local branch_name
  local worktree_name
  local worktree_label
  local selection
  local selected_name
  local selected_path
  local selected_parent_path
  local -a selector_options
  typeset -A branch_name_by_label
  typeset -A worktree_path_by_label


  clone_remove_usage() {
    echo "usage: clone remove [--branch]" "$@"
    echo "       clone remove --help" "$@"
  }

  clone_remove_help() {
    clone_remove_usage
    echo "  --branch also remove the branch associated with the worktree (if not detached)"
  }
  
  step() {
    printf '\r\033[2K%s' "$1"
  }

  step_done() {
    printf '\r\033[2K'
  }

  clone_remove_add_worktree() {
    if [[ -z "$worktree_path" || "$worktree_path" == "$current_root" ]]; then
      worktree_path=""
      branch_ref=""
      return
    fi

    if [[ "${worktree_path:t}" == "$repository_name" ]]; then
      worktree_path=""
      branch_ref=""
      return
    fi

    branch_name="${branch_ref#refs/heads/}"
    if [[ -z "$branch_name" || "$branch_name" == "$branch_ref" ]]; then
      branch_name="detached"
    fi

    worktree_name="${worktree_path:t}"
    worktree_label="$branch_name ($worktree_name)"
    selector_options+=("$worktree_label")
    branch_name_by_label[$worktree_label]="$branch_name"
    worktree_path_by_label[$worktree_label]="$worktree_path"

    worktree_path=""
    branch_ref=""
  }

  if [[ -z "$clone_path" ]]; then
    echo "CLONE_PATH environment variable is not set" >&2
    return 1
  fi

  if ! command -v gum >/dev/null 2>&1; then
    echo "gum is required" >&2
    return 1
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --branch)
        remove_branch=1
        shift
        ;;
      --help)
        clone_remove_help
        return 0
        ;;
      *)
        clone_remove_help >&2
        return 1
        ;;
    esac
  done

  if [[ ! -t 0 || ! -t 1 ]]; then
    echo "gum requires an interactive terminal" >&2
    return 1
  fi

  repository_root="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [[ -z "$repository_root" ]]; then
    echo "current directory is not inside a git repository" >&2
    return 1
  fi

  repository_name="$(___clone_repository_name "$repository_root")"
  if [[ -z "$repository_name" ]]; then
    echo "unable to resolve repository common directory" >&2
    return 1
  fi

  current_root="$(___clone_normalize_path "$repository_root")"

  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      worktree\ *)
        worktree_path="$(___clone_normalize_path "${line#worktree }")"
        ;;
      branch\ *)
        branch_ref="${line#branch }"
        ;;
      '')
        clone_remove_add_worktree
        ;;
    esac
  done < <(git -C "$repository_root" worktree list --porcelain)

  clone_remove_add_worktree

  if [[ ${#selector_options[@]} -eq 0 ]]; then
    echo "no removable worktrees found" >&2
    return 1
  fi


  selection="$(gum filter --limit=1 --placeholder 'Select worktree to remove' "${selector_options[@]}")"
  if [[ -z "$selection" ]]; then
    return 0
  fi

  selected_path="${worktree_path_by_label[$selection]}"

  if [[ -z "$selected_path" ]]; then
    echo "unable to resolve selected worktree" >&2
    return 1
  fi

  selected_name="${branch_name_by_label[$selection]}"
  selected_parent_path="${selected_path:h}"

  step "removing the folder called $selected_name..."
  rm -rf "$selected_path" || return 1
  step_done
  step "removing the worktree $selected_name from git..."
  git -C "$repository_root" worktree remove "$selected_path" || return 1
  step_done

  if [[ $remove_branch -eq 1 && "$selected_name" != "detached" ]]; then
    step "removing the branch $selected_name..."
    git -C "$repository_root" branch -D "$selected_name" >/dev/null 2>&1 || return 1
    step_done
  fi

  step "removing the parent folder ($selected_parent_path) if it's empty..."
  if [[ -n "$selected_parent_path" && -d "$selected_parent_path" ]]; then
    rmdir "$selected_parent_path" 2>/dev/null || true
  fi
  step_done

  echo "the worktree '$selected_name' has been removed"
}


___clone_list(){
  local clone_path="${CLONE_PATH:-}"
  local repository_root
  local current_root
  local no_vsc=0
  local open_in_wt=0
  local line
  local worktree_path=""
  local branch_ref=""
  local branch_name
  local worktree_name
  local worktree_label
  local selection
  local selected_name
  local selected_path
  local wt_title
  local -a selector_options
  typeset -A branch_name_by_label
  typeset -A worktree_path_by_label


  clone_list_usage() {
    echo "usage: clone list [--no-vsc] [--wt]" "$@"
    echo "       clone list --help" "$@"
  }

  clone_list_help() {
    clone_list_usage
    echo "  --no-vsc do not open the worktree in Visual Studio Code"
    echo "  --wt also open the worktree associated in Windows Terminal"
  }
  
  step() {
    printf '\r\033[2K%s' "$1"
  }

  step_done() {
    printf '\r\033[2K'
  }

  clone_list_add_worktree() {
    if [[ -z "$worktree_path" || "$worktree_path" == "$current_root" ]]; then
      worktree_path=""
      branch_ref=""
      return
    fi

    branch_name="${branch_ref#refs/heads/}"
    if [[ -z "$branch_name" || "$branch_name" == "$branch_ref" ]]; then
      branch_name="detached"
    fi

    worktree_name="${worktree_path:t}"
    worktree_label="$branch_name ($worktree_name)"
    selector_options+=("$worktree_label")
    branch_name_by_label[$worktree_label]="$branch_name"
    worktree_path_by_label[$worktree_label]="$worktree_path"

    worktree_path=""
    branch_ref=""
  }

  if [[ -z "$clone_path" ]]; then
    echo "CLONE_PATH environment variable is not set" >&2
    return 1
  fi

  if ! command -v gum >/dev/null 2>&1; then
    echo "gum is required" >&2
    return 1
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-vsc)
        no_vsc=1
        shift
        ;;
      --wt)
        open_in_wt=1
        shift
        ;;
      --help)
        clone_list_help
        return 0
        ;;
      *)
        clone_list_help >&2
        return 1
        ;;
    esac
  done

  if [[ ! -t 0 || ! -t 1 ]]; then
    echo "gum requires an interactive terminal" >&2
    return 1
  fi

  repository_root="$(git rev-parse --show-toplevel 2>/dev/null)"
  if [[ -z "$repository_root" ]]; then
    echo "current directory is not inside a git repository" >&2
    return 1
  fi

  current_root="$repository_root"

  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      worktree\ *)
        worktree_path="${line#worktree }"
        ;;
      branch\ *)
        branch_ref="${line#branch }"
        ;;
      '')
        clone_list_add_worktree
        ;;
    esac
  done < <(git -C "$repository_root" worktree list --porcelain)

  clone_list_add_worktree

  if [[ ${#selector_options[@]} -eq 0 ]]; then
    echo "no listable worktrees found" >&2
    return 1
  fi

  selection="$(gum filter --limit=1 --placeholder 'Select worktree to open' "${selector_options[@]}")"
  if [[ -z "$selection" ]]; then
    return 0
  fi

  selected_path="${worktree_path_by_label[$selection]}"

  if [[ -z "$selected_path" ]]; then
    echo "unable to resolve selected worktree" >&2
    return 1
  fi

  selected_name="${branch_name_by_label[$selection]}"
  wt_title="$(___clone_wt_title "$repository_root" "$selected_path")"
  if [[ -z "$wt_title" ]]; then
    echo "unable to resolve Windows Terminal title" >&2
    return 1
  fi

  if [[ $open_in_wt -eq 1 ]]; then
    step "opening worktree in Windows Terminal"
    wt -w 0 nt -d "$selected_path" --suppressApplicationTitle --title "$wt_title" || return 1
    step_done
  fi

  if [[ $no_vsc -ne 1 ]]; then
    step "opening worktree in Visual Studio Code"
    code "$selected_path"
    step_done
  fi

  echo "the worktree '$selected_name' has been opened"
}