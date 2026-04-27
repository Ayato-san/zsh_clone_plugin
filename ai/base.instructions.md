## When you finished the task:

- run the `typecheck` command to check for any type errors in the codebase. If there are any errors, fix them before proceeding.
- run the `lint:fix` command to check for any linting errors in the codebase. If there are any errors, fix them before proceeding.
- write a commit message inside `.github/hooks/commit_message.txt`. The commit message should follow the conventional commit format, which includes a type, an optional scope, and a description. (like the angular commit convention)

## Commit message format:

- The `<type>` value must be one of `fix`, `feat`, `build`, `chore`, `ci`, `docs`, `style`, `refactor`, `perf`, or `test`.
- The `<description>` value must be a short Conventional Commit style summary of the patch.

```sh
  <type>(<scope>): <description>
```
