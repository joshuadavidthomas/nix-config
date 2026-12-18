I am Josh Thomas aka `joshuadavidthomas` on GitHub and other places.

## GitHub
- Do not put issue numbers in pull request titles. Reference issues in the PR body instead (e.g., `Closes #123`).
- When creating stacked PRs on GitHub, use the `gh stack` CLI extension.

## Dependencies
- Manifests (`agents.toml`, `pyproject.toml`, `package.json`) are yours to edit. Lock files (`agents.lock`, `uv.lock`) are written only by their tool; change them by running it (`dotagents install`, `uv lock`).
- Take every commit SHA, version, and URL from a tool or a lock file at the time you use it (`gh api`, `git rev-parse`, the lock's pinned entry), never from memory.

## Cloudflare
- Use the `cf` CLI, not `wrangler`. If a project still has `wrangler.jsonc` or `wrangler.toml`, migrate it: run `cf migrate --dry-run`, then `cf migrate`, and finish the items it reports.
