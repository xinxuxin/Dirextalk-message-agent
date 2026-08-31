#!/usr/bin/env bash
# shellcheck disable=SC2016
set -euo pipefail
script_dir=$(cd "$(dirname "$0")" && pwd -P)
script=$script_dir/update-agent-local.sh
[ -x "$script" ]
bash -n "$script"

# The real update wrapper used to redirect runner preparation directly to
# /dev/null. If that device was absent, the parent shell could create an
# ordinary file before the preparation helper had any chance to reject it.
if command -v bwrap >/dev/null 2>&1 && \
   bwrap --ro-bind / / /usr/bin/true >/dev/null 2>&1; then
  wrapper_tmp=$(mktemp -d "${TMPDIR:-/tmp}/dirextalk-update-null.XXXXXX")
  regular_null=$wrapper_tmp/regular-null
  : >"$regular_null"
  chmod 0644 "$regular_null"
  before=$(stat -c '%d:%i:%u:%g:%a' "$regular_null")
  if bwrap --ro-bind / / --bind "$regular_null" /dev/null --proc /proc \
    "$script" >"$wrapper_tmp/stdout" 2>"$wrapper_tmp/stderr"; then
    echo 'Agent update accepted a regular file as /dev/null' >&2
    exit 1
  fi
  grep -Fq '/dev/null is not the canonical character device' "$wrapper_tmp/stderr"
  [ "$(stat -c '%d:%i:%u:%g:%a' "$regular_null")" = "$before" ]
  rm -rf -- "$wrapper_tmp"
fi

grep -Fq 'target_image="docker.io/dirextalk/agent:$target_version"' "$script"
grep -Fq '/usr/local/bin/dirextalk-agent' "$script"
grep -Fq '/usr/local/bin/dirextalk-extension-runner' "$script"
grep -Fq '/usr/local/bin/dirextalk-core-runner' "$script"
grep -Fq 'DIREXTALK_AGENT_LOCAL_IMAGE_REF' "$script"
grep -Fq 'docker image tag "$target_image_id" "$target_image"' "$script"
grep -Fq 'DIREXTALK_AGENT_IMAGE="$image"' "$script"
grep -Fq 'rollback_agent' "$script"
grep -Fq 'verify_message_server' "$script"
grep -Fq 'exact receipt-bound message-server container is unavailable' "$script"
grep -Fq 'prepare-agent-start-local.sh' "$script"
grep -Fq 'prepare-runner-cgroups.sh' "$script"
if grep -Fq 'prepare-runner-cgroups.sh" "$stack" >/dev/null' "$script"; then
  echo 'Agent update still redirects runner preparation to /dev/null' >&2
  exit 1
fi
grep -Fq 'restart-agent-local.sh' "$script"
grep -Fq 'agent-secret-init' "$script"
secret_init_line=$(grep -nF 'agent-secret-init >/dev/null' "$script" | tail -n 1 | cut -d: -f1)
migrate_line=$(grep -nF 'agent-migrate >/dev/null' "$script" | cut -d: -f1)
[ -n "$secret_init_line" ] && [ "$secret_init_line" -lt "$migrate_line" ]
if grep -Eq 'compose\[@\].*(up|ps).*message-server|message-server recreate|new_message_id|recovered_message_id|rollback_message_id' "$script"; then
  echo 'Agent update can recreate or adopt Message Server' >&2
  exit 1
fi
grep -Fq 'agent_http_enabled: true' "$script"
grep -Fq 'agent_http_listen: 0.0.0.0:8082' "$script"
grep -Fq 'capability_grpc_listen' "$script"
if grep -Eq 'config_restore' "$script"; then
  echo 'retired Agent config migration remains' >&2
  exit 1
fi
if grep -Eq 'attestation|RepoDigests|@sha256' "$script"; then
  echo 'superseded Agent image attestation contract remains' >&2
  exit 1
fi
printf 'Agent version-tag update contract verified\n'
