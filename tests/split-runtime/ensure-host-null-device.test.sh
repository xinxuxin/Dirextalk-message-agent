#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "$0")" && pwd -P)
helper=$script_dir/ensure-host-null-device.sh
if [ ! -x "$helper" ]; then
  root=$(cd -- "$script_dir/../.." && pwd -P)
  helper=$root/scripts/cloud-init/split/runtime/scripts/ensure-host-null-device.sh
fi
[ -x "$helper" ]
bash -n "$helper"
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "$helper"
fi

# Exercise real character-device replacement in an isolated mount namespace
# when the local Docker fixture is available. The container is disposable and
# never mounts host /dev.
if command -v docker >/dev/null 2>&1 \
  && docker info >/dev/null 2>&1 \
  && docker image inspect bash:5.2 >/dev/null 2>&1; then
  docker run --rm --privileged --entrypoint /usr/local/bin/bash \
    -v "$helper:/ensure-host-null-device.sh:ro" bash:5.2 -c '
      set -euo pipefail
      mount -t tmpfs -o mode=755,nosuid tmpfs /dev
      : >/dev/null
      chmod 0644 /dev/null
      /usr/local/bin/bash /ensure-host-null-device.sh fixture
      [ "$(stat -Lc "%F|%t|%T|%u:%g|%a|%h" /dev/null)" = \
        "character special file|1|3|0:0|666|1" ]

      mount -t tmpfs -o mode=755,nosuid tmpfs /dev
      /usr/local/bin/bash /ensure-host-null-device.sh fixture
      [ "$(stat -Lc "%F|%t|%T|%u:%g|%a|%h" /dev/null)" = \
        "character special file|1|3|0:0|666|1" ]

      mount -t tmpfs -o mode=755,nosuid tmpfs /dev
      mknod /dev/null c 1 3
      chown 1:1 /dev/null
      chmod 0600 /dev/null
      before=$(stat -Lc "%d:%i" /dev/null)
      /usr/local/bin/bash /ensure-host-null-device.sh fixture
      [ "$(stat -Lc "%F|%t|%T|%u:%g|%a|%d:%i" /dev/null)" = \
        "character special file|1|3|0:0|666|$before" ]

      mount -t tmpfs -o mode=755,nosuid tmpfs /dev
      printf unsafe >/dev/null
      if /usr/local/bin/bash /ensure-host-null-device.sh fixture 2>/tmp/nonempty.stderr; then
        echo "non-empty /dev/null replacement was overwritten" >&2
        exit 1
      fi
      [ "$(cat /dev/null)" = unsafe ]
      grep -Fq "not safely repairable automatically" /tmp/nonempty.stderr

      mount -t tmpfs -o mode=755,nosuid tmpfs /dev
      ln -s /tmp/hostile-null /dev/null
      if /usr/local/bin/bash /ensure-host-null-device.sh fixture 2>/tmp/symlink.stderr; then
        echo "symlink /dev/null replacement was overwritten" >&2
        exit 1
      fi
      [ "$(readlink /dev/null)" = /tmp/hostile-null ]
      grep -Fq "symbolic link" /tmp/symlink.stderr
    '
fi

printf 'host null-device repair contract verified\n'
