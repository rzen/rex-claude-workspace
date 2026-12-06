# version.sh — rcw_version <repo root>: print "rex-claude-workspace <version>",
# the version being the first line of <root>/VERSION. In a git clone that is
# not exactly at the release tag v<version> (commits after it, or no tag
# yet) the short hash follows in parentheses. Plain sh, sourced by zsh and sh
# scripts alike; without git, or outside a clone of this repo, only the
# number is printed.

rcw_version() {
  _v_root=$1
  _v_num=$(head -n1 "$_v_root/VERSION" 2>/dev/null | tr -d '[:space:]') || _v_num=
  printf 'rex-claude-workspace %s' "${_v_num:-unknown}"
  if command -v git >/dev/null 2>&1 &&
     [ "$(git -C "$_v_root" rev-parse --show-toplevel 2>/dev/null)" = "$(cd "$_v_root" && pwd -P)" ]; then
    _v_head=$(git -C "$_v_root" rev-parse --short HEAD 2>/dev/null) || _v_head=
    _v_tag=$(git -C "$_v_root" rev-parse --short "v$_v_num^{commit}" 2>/dev/null) || _v_tag=
    if [ -n "$_v_head" ] && [ "$_v_head" != "$_v_tag" ]; then
      printf ' (%s)' "$_v_head"
    fi
  fi
  printf '\n'
}
