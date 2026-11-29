# AGENTS.md

Guidelines for AI agents working in this repository.

## 1. Commits and Pushing

- Always commit completed changes in atomic, independent, and meaningful commits that follow the repository's conventional commit style (e.g., `feat(scope): ...`, `fix(scope): ...`, `docs: ...`).
- Always push committed changes to the upstream remote once verified.
- Keep unrelated changes in separate commits rather than bundling them together.

## 2. Verification

- Run relevant tests (e.g., `bash ./utils/ci/run_test.sh tests/specs/fork_core_spec.lua`) and verify changes before committing.

## 3. When in Doubt, Ask

- If requirements, scope, commit boundaries, or potentially destructive actions are ambiguous, ask the user before proceeding.
