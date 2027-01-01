#!/usr/bin/env bash
# bluetti-pie deploy: fetch the Bluetti integrations, install them, start Home Assistant.
# Safe to re-run after editing repos.conf:   sudo /opt/bluetti-stack/deploy.sh
set -euo pipefail
BASE=/opt/bluetti-stack
SRC=$BASE/src
CFG=$BASE/ha-config
CONF=$BASE/repos.conf

# "name|url|ref"   ref = branch, tag, commit hash, or pr/<number>
# Defaults; /opt/bluetti-stack/repos.conf overrides them per repo (url or ref may be left empty).
REPOS=(
  "hassio-bluetti-modbus|https://github.com/bluetti-community/hassio-bluetti-modbus.git|3.8.2"
  "hassio-bluetti-bt|https://github.com/Patrick762/hassio-bluetti-bt.git|main"
)

declare -A URL REF
NAMES=()
for entry in "${REPOS[@]}"; do
  IFS='|' read -r n u r <<< "$entry"
  NAMES+=("$n"); URL[$n]=$u; REF[$n]=$r
done
if [ -f "$CONF" ]; then
  while IFS='|' read -r n u r || [ -n "${n:-}" ]; do
    n="${n//[[:space:]]/}"; u="${u:-}"; u="${u//[[:space:]]/}"; r="${r:-}"; r="${r//[[:space:]]/}"
    case "$n" in ''|'#'*) continue ;; esac
    if [ -z "${URL[$n]+x}" ]; then
      echo "WARN: unknown repo '$n' in $CONF - ignored" >&2
      continue
    fi
    if [ -n "$u" ]; then URL[$n]=$u; fi
    if [ -n "$r" ]; then REF[$n]=$r; fi
  done < "$CONF"
fi

MIN_KB=5242880   # 5 GiB, only checked before the first image pull
if ! docker images -q ghcr.io/home-assistant/home-assistant 2>/dev/null | grep -q .; then
  AVAIL_KB=$(df --output=avail -k /var/lib | tail -1 | tr -d ' ')
  if [ "$AVAIL_KB" -lt "$MIN_KB" ]; then
    echo "PREFLIGHT FAIL: only $((AVAIL_KB/1024)) MiB free on /var/lib, need $((MIN_KB/1024)) MiB" >&2
    exit 1
  fi
  echo "preflight ok: $((AVAIL_KB/1024)) MiB free"
fi

mkdir -p "$SRC" "$CFG/custom_components" "$CFG/dashboards"

checkout_ref() {
  local dir=$1 ref=$2 target
  case "$ref" in
    pr/[0-9]*) git -C "$dir" fetch -q origin "+refs/pull/${ref#pr/}/head:refs/remotes/origin/$ref" ;;
  esac
  if git -C "$dir" rev-parse --verify -q "refs/remotes/origin/$ref^{commit}" >/dev/null; then
    target="refs/remotes/origin/$ref"
  elif git -C "$dir" rev-parse --verify -q "refs/tags/$ref^{commit}" >/dev/null; then
    target="refs/tags/$ref"
  elif git -C "$dir" rev-parse --verify -q "$ref^{commit}" >/dev/null; then
    target="$ref"
  else
    echo "ERROR: '$ref' is not a branch, tag, commit or pr/<number> in $dir" >&2
    return 1
  fi
  git -C "$dir" checkout -q --detach "$target"
}

for name in "${NAMES[@]}"; do
  dir="$SRC/$name"
  # A copy fetched from another address still holds that code (old branches, tags and commits),
  # and a ref that only exists there would be used without complaint. Start again from the new address.
  if [ -d "$dir/.git" ] && [ "$(git -C "$dir" config --get remote.origin.url 2>/dev/null)" != "${URL[$name]}" ]; then
    echo "address of $name changed: fetching a fresh copy from ${URL[$name]}"
    rm -rf "$dir"
  fi
  if [ -d "$dir/.git" ]; then
    git -C "$dir" remote set-url origin "${URL[$name]}"
  else
    rm -rf "$dir"   # a half-finished copy (power cut during the first fetch) would stop git clone every time
    git clone -q "${URL[$name]}" "$dir"
  fi
  git -C "$dir" fetch -q --prune --tags --force origin '+refs/heads/*:refs/remotes/origin/*'
  checkout_ref "$dir" "${REF[$name]}"
  echo "using $name ${REF[$name]} @ $(git -C "$dir" rev-parse --short HEAD) from ${URL[$name]}"
done

# The flag outlives a run that stops half-way, so the next run still restarts Home Assistant.
RESTART_FLAG="$BASE/.ha-restart-needed"
install_component() {
  local repo=$1 comp=$2
  local from="$SRC/$repo/custom_components/$comp" to="$CFG/custom_components/$comp"
  if [ ! -d "$from" ]; then
    echo "WARN: $from not found, skipping $comp" >&2
    return 0
  fi
  if [ ! -d "$to" ] || ! diff -rq -x __pycache__ "$from" "$to" >/dev/null 2>&1; then
    touch "$RESTART_FLAG"
    rm -rf "$to.new"
    cp -a "$from" "$to.new"
    rm -rf "$to"
    mv "$to.new" "$to"
  fi
  if [ ! -f "$to/manifest.json" ]; then
    echo "ERROR: $to has no manifest.json, so Home Assistant cannot load $comp" >&2
    return 1
  fi
}
install_component hassio-bluetti-modbus bluetti_modbus
install_component hassio-bluetti-bt bluetti_bt

if [ ! -f "$CFG/configuration.yaml" ]; then
cat > "$CFG/configuration.yaml" <<'YAML'
default_config:

lovelace:
  dashboards:
    bluetti-overview:
      mode: yaml
      title: Bluetti
      icon: mdi:battery-charging-high
      show_in_sidebar: true
      filename: dashboards/bluetti.yaml

recorder:
  commit_interval: 30
  purge_keep_days: 30

logger:
  default: warning
  logs:
    custom_components.bluetti_bt: info
    custom_components.bluetti_modbus: info
YAML
fi

# Dashboard is generated from the HA registries; re-runs automatically via
# bluetti-dashboard.path/.timer whenever devices are added.
python3 "$BASE/update_dashboard.py" --cfg "$CFG" || echo "dashboard generation failed (non-fatal)"

WAS_RUNNING=$(docker ps -q -f name='^homeassistant$' | wc -l)
docker compose -f "$BASE/compose.yaml" up -d
if [ -e "$RESTART_FLAG" ] && [ "$WAS_RUNNING" -gt 0 ]; then
  echo "integration files changed: restarting Home Assistant"
  docker restart homeassistant
fi
rm -f "$RESTART_FLAG"
docker ps
echo "DEPLOY OK"
