#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
claude_dir="${CLAUDE_HOME:-$HOME/.claude}"

mkdir -p "$claude_dir/skills"

for skill_dir in "$repo_dir"/skills/*/*/; do
  name="$(basename "$skill_dir")"
  rm -rf "${claude_dir:?}/skills/$name"
  cp -r "$skill_dir" "$claude_dir/skills/$name"
  echo "skill instalada: $name"
done

cp "$repo_dir/CLAUDE.md" "$claude_dir/CLAUDE.md"
echo "CLAUDE.md instalado"
