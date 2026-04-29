---
name: commit
description: This prompt is used to write a commit message after making changes to the codebase. The commit message should be concise and descriptive, summarizing the changes made in the commit.
---

when you finished the task:

- run the bash command `typecheck` to check for any type errors in the codebase. If there are any errors, fix them before proceeding.
- run the bash command `lint:fix` to check for any linting errors in the codebase. If there are any errors, fix them before proceeding.
- write a commit message inside `.github/hooks/commit_message.txt`. The commit message should follow the conventional commit format, which includes a type, an optional scope, and a description. (like the angular commit convention)
