#!/usr/bin/env bash
# Restore the standard host /dev/null device when its state is unambiguously
# recoverable. Refuse ambiguous replacements instead of overwriting data or a
# caller-controlled path.

dirextalk_null_device_error() {
  printf '%s: %s\n' "${1:-host null-device repair}" "$2" >&2
  return 1
}

dirextalk_ensure_host_null_device() {
  local label=${1:-host null-device repair}
  local dev=/dev null=/dev/null dev_fs dev_identity current identity
  local file_type device_major device_minor owner mode size links
  local repair_dir='' candidate='' expected_target=''

  [ -d "$dev" ] && [ ! -L "$dev" ] \
    || dirextalk_null_device_error "$label" '/dev is not a real directory' || return 1
  dev_fs=$(stat -fc '%T' -- "$dev") \
    || dirextalk_null_device_error "$label" '/dev filesystem metadata is unavailable' || return 1
  case "$dev_fs" in
    devtmpfs|tmpfs) ;;
    *) dirextalk_null_device_error "$label" "/dev uses an unexpected filesystem: $dev_fs"; return 1 ;;
  esac
  dev_identity=$(stat -Lc '%d:%i:%u:%g:%a' -- "$dev") \
    || dirextalk_null_device_error "$label" '/dev identity is unavailable' || return 1

  if [ -L "$null" ]; then
    dirextalk_null_device_error "$label" '/dev/null is a symbolic link; refusing automatic repair'
    return 1
  fi

  if [ -e "$null" ]; then
    current=$(stat -Lc '%F|%t|%T|%u:%g|%a|%s|%h|%d:%i' -- "$null") \
      || dirextalk_null_device_error "$label" '/dev/null metadata is unavailable' || return 1
    IFS='|' read -r file_type device_major device_minor owner mode size links identity <<<"$current"
    if [ "$file_type" = 'character special file' ] \
      && [ "$device_major:$device_minor" = 1:3 ]; then
      if [ "$owner:$mode" != '0:0:666' ]; then
        [ "$(id -u)" -eq 0 ] \
          || dirextalk_null_device_error "$label" '/dev/null metadata repair requires root' || return 1
        current=$(stat -Lc '%F|%t|%T|%d:%i' -- "$null") \
          || dirextalk_null_device_error "$label" '/dev/null identity changed before metadata repair' || return 1
        [ "$current" = "character special file|1|3|$identity" ] \
          || dirextalk_null_device_error "$label" '/dev/null identity changed before metadata repair' || return 1
        chown 0:0 -- "$null" \
          || dirextalk_null_device_error "$label" '/dev/null owner repair failed' || return 1
        chmod 0666 -- "$null" \
          || dirextalk_null_device_error "$label" '/dev/null mode repair failed' || return 1
      fi
      current=$(stat -Lc '%F|%t|%T|%u:%g|%a|%d:%i' -- "$null") \
        || dirextalk_null_device_error "$label" '/dev/null post-repair metadata is unavailable' || return 1
      [ "$current" = "character special file|1|3|0:0|666|$identity" ] \
        || dirextalk_null_device_error "$label" '/dev/null post-repair identity is not canonical' || return 1
      return 0
    fi

    [ "$file_type" = 'regular empty file' ] && [ "$size" = 0 ] && [ "$links" = 1 ] \
      || dirextalk_null_device_error "$label" '/dev/null is not safely repairable automatically' || return 1
    expected_target=$identity
  else
    expected_target=missing
  fi

  [ "$(id -u)" -eq 0 ] \
    || dirextalk_null_device_error "$label" '/dev/null device repair requires root' || return 1
  repair_dir=$(mktemp -d -- "$dev/.dirextalk-null-repair.XXXXXX") \
    || dirextalk_null_device_error "$label" 'could not create a protected repair directory' || return 1
  candidate=$repair_dir/null
  if [ "$(stat -Lc '%d:%i:%u:%g:%a' -- "$dev")" != "$dev_identity" ] \
    || [ "$(stat -Lc '%u:%g:%a' -- "$repair_dir")" != '0:0:700' ]; then
    rmdir -- "$repair_dir" || true
    dirextalk_null_device_error "$label" '/dev identity changed while preparing repair'
    return 1
  fi
  if ! mknod -- "$candidate" c 1 3 \
    || ! chown 0:0 -- "$candidate" \
    || ! chmod 0666 -- "$candidate"; then
    [ ! -e "$candidate" ] || unlink -- "$candidate" || true
    rmdir -- "$repair_dir" || true
    dirextalk_null_device_error "$label" 'could not create the replacement character device'
    return 1
  fi
  if [ "$(stat -Lc '%F|%t|%T|%u:%g|%a|%h' -- "$candidate")" \
      != 'character special file|1|3|0:0|666|1' ]; then
    unlink -- "$candidate" || true
    rmdir -- "$repair_dir" || true
    dirextalk_null_device_error "$label" 'replacement character device validation failed'
    return 1
  fi

  current=$(stat -Lc '%d:%i:%u:%g:%a' -- "$dev") \
    || current=changed
  if [ "$current" != "$dev_identity" ]; then
    unlink -- "$candidate" || true
    rmdir -- "$repair_dir" || true
    dirextalk_null_device_error "$label" '/dev identity changed before repair commit'
    return 1
  fi
  if [ "$expected_target" = missing ]; then
    if [ -e "$null" ] || [ -L "$null" ]; then
      unlink -- "$candidate" || true
      rmdir -- "$repair_dir" || true
      dirextalk_null_device_error "$label" '/dev/null appeared before repair commit'
      return 1
    fi
  else
    current=$(stat -Lc '%F|%s|%h|%d:%i' -- "$null") \
      || current=changed
    if [ "$current" != "regular empty file|0|1|$expected_target" ] || [ -L "$null" ]; then
      unlink -- "$candidate" || true
      rmdir -- "$repair_dir" || true
      dirextalk_null_device_error "$label" '/dev/null identity changed before repair commit'
      return 1
    fi
  fi

  if ! mv -T -- "$candidate" "$null"; then
    [ ! -e "$candidate" ] || unlink -- "$candidate" || true
    rmdir -- "$repair_dir" || true
    dirextalk_null_device_error "$label" '/dev/null atomic repair commit failed'
    return 1
  fi
  rmdir -- "$repair_dir" \
    || dirextalk_null_device_error "$label" 'repair directory cleanup failed' || return 1
  current=$(stat -Lc '%F|%t|%T|%u:%g|%a|%h' -- "$null") \
    || dirextalk_null_device_error "$label" '/dev/null post-repair metadata is unavailable' || return 1
  [ "$current" = 'character special file|1|3|0:0|666|1' ] \
    || dirextalk_null_device_error "$label" '/dev/null post-repair identity is not canonical' || return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  dirextalk_ensure_host_null_device "${1:-host null-device repair}"
fi
