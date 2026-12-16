#!/usr/bin/env bats

setup() {
  export TEST_ENV="bats-core"

  source ./src/scripts/install/install_ksm.sh

  prepareEnvOnAlpine() {
    echo "prepareEnvOnAlpine"
  }

  isLinux() {
    echo "true"
  }

  getLatestVersion() {
    echo "1.0.8"
  }

  isVersionAlreadyInstalled() {
    return 1
  }

  fetchBinary() {
    echo "fetch $1"
  }
}

teardown() {
    rm -f /tmp/bashenv
    rm -f /tmp/keeper.ini
}

@test "InstallKsm should install KSM when running on Alpine Linux" {
  readOsReleaseFile() {
    echo "ID=alpine"
  }

  expected=$(
  cat << EOF
prepareEnvOnAlpine
➡️ Install KSM from https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-alpine-linux-1.0.8.tar.gz
fetch https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-alpine-linux-1.0.8.tar.gz
EOF
  )

  result=$(InstallKsm)

  [ "$result" == "$expected" ]
}

@test "InstallKsm should install KSM when not running on Alpine Linux" {
  readOsReleaseFile() {
    echo "ID=other"
  }

  expected=$(
  cat << EOF
➡️ Install KSM from https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-linux-1.0.8.tar.gz
fetch https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-linux-1.0.8.tar.gz
EOF
  )

  result=$(InstallKsm)
  [ "$result" == "$expected" ]
}

@test "InstallKsm should install KSM with binary when /etc/os-release file does not exist" {
  readOsReleaseFile() {
    echo ""
  }

  expected=$(
  cat << EOF
➡️ Install KSM from https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-linux-1.0.8.tar.gz
fetch https://github.com/Keeper-Security/secrets-manager/releases/download/ksm-cli-1.0.8/keeper-secrets-manager-cli-linux-1.0.8.tar.gz
EOF
  )

  result=$(InstallKsm)
  [ "$result" == "$expected" ]
}

@test "InstallKsm should not install KSM version already installed" {
  isVersionAlreadyInstalled() {
    return 0
  }

  result=$(InstallKsm)
  [ "$result" == "➡️ Version 1.0.8 is already installed" ]
}

@test "download should retry on a server error and succeed" {
  sleep() { :; }
  curl() {
    count=$(($(cat /tmp/ksm_curl_calls 2>/dev/null || echo 0) + 1))
    echo "$count" > /tmp/ksm_curl_calls
    if [ "$count" -lt 3 ]; then printf 504; return 22; fi
    printf 200
  }
  rm -f /tmp/ksm_curl_calls

  run download "https://example.com/ksm.tar.gz" /tmp/ksm.tar.gz

  [ "$status" -eq 0 ]
  [ "$(cat /tmp/ksm_curl_calls)" -eq 3 ]
  rm -f /tmp/ksm_curl_calls
}

@test "download should give up after the maximum number of attempts" {
  sleep() { :; }
  curl() {
    count=$(($(cat /tmp/ksm_curl_calls 2>/dev/null || echo 0) + 1))
    echo "$count" > /tmp/ksm_curl_calls
    printf 504; return 22
  }
  rm -f /tmp/ksm_curl_calls

  KSM_DOWNLOAD_ATTEMPTS=4 run download "https://example.com/ksm.tar.gz" /tmp/ksm.tar.gz

  [ "$status" -eq 1 ]
  [ "$(cat /tmp/ksm_curl_calls)" -eq 4 ]
  rm -f /tmp/ksm_curl_calls
}

@test "download should not retry on a client error" {
  sleep() { :; }
  curl() {
    count=$(($(cat /tmp/ksm_curl_calls 2>/dev/null || echo 0) + 1))
    echo "$count" > /tmp/ksm_curl_calls
    printf 404; return 22
  }
  rm -f /tmp/ksm_curl_calls

  run download "https://example.com/ksm.tar.gz" /tmp/ksm.tar.gz

  [ "$status" -eq 1 ]
  [ "$(cat /tmp/ksm_curl_calls)" -eq 1 ]
  rm -f /tmp/ksm_curl_calls
}

@test "fetchBinary should append the install dir to the PATH a later step has when it sources BASH_ENV" {
  source ./src/scripts/install/install_ksm.sh
  archive_src=$(mktemp -d)
  target=$(mktemp -d)
  touch "$archive_src/ksm"
  download() { tar -czf "$2" -C "$archive_src" ksm; }
  BASH_ENV=/tmp/bashenv

  fetchBinary "https://example.com/ksm.tar.gz" "$target"

  [ -f "$target/ksm" ]
  # A step after install-node: its PATH starts with what that step prepended.
  run env BASH_ENV= PATH="/opt/node/v22/bin:$PATH" sh -c '. /tmp/bashenv && echo "$PATH"'
  [ "$output" == "/opt/node/v22/bin:$PATH:$target" ]
  rm -rf "$archive_src" "$target"
}

fake_ksm() {
  mkdir -p "$1"
  printf '#!/bin/sh\necho "CLI Version: %s"\n' "$2" > "$1/ksm"
  chmod +x "$1/ksm"
}

@test "isVersionAlreadyInstalled should find the version in the install dir when the install dir is not on PATH" {
  source ./src/scripts/install/install_ksm.sh
  INSTALL_PATH=$(mktemp -d)
  fake_ksm "$INSTALL_PATH" 1.3.0
  VERSION=1.3.0

  run isVersionAlreadyInstalled

  [ "$status" -eq 0 ]
  rm -rf "$INSTALL_PATH"
}

@test "isVersionAlreadyInstalled should fail when the install dir holds another version" {
  source ./src/scripts/install/install_ksm.sh
  INSTALL_PATH=$(mktemp -d)
  fake_ksm "$INSTALL_PATH" 1.2.0
  VERSION=1.3.0

  run isVersionAlreadyInstalled

  [ "$status" -eq 1 ]
  rm -rf "$INSTALL_PATH"
}

@test "isVersionAlreadyInstalled should fail when the version is on PATH but not in the install dir" {
  source ./src/scripts/install/install_ksm.sh
  INSTALL_PATH=$(mktemp -d)
  on_path=$(mktemp -d)
  fake_ksm "$on_path" 1.3.0
  VERSION=1.3.0

  PATH="$on_path:$PATH" run isVersionAlreadyInstalled

  [ "$status" -eq 1 ]
  rm -rf "$INSTALL_PATH" "$on_path"
}
