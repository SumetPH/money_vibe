#!/bin/bash

resolve_flutter_env() {
  local requested_env="${1:-${APP_ENV:-prod}}"

  case "$requested_env" in
    dev|prod) ;;
    *)
      echo "APP_ENV must be dev or prod. Received: ${requested_env}" >&2
      exit 1
      ;;
  esac

  local config_file="./config/neon.json"
  if [[ "$requested_env" == prod ]]; then
    config_file="./config/neon.prod.json"
  fi
  if [[ ! -f "$config_file" ]]; then
    echo "Create $config_file from ${config_file%.json}.example.json and set the Neon endpoints." >&2
    exit 1
  fi
  dart tool/neon/check_config.dart "$config_file" "$requested_env" || exit 1

  FLUTTER_ENV_NAME="$requested_env"
  FLUTTER_ENV_CONFIG_FILE="$config_file"
  FLUTTER_ENV_ARGS=(--dart-define-from-file="$config_file")
  # web ไม่รองรับ --flavor จึงแยกไว้ใช้เฉพาะ build Android/iOS
  FLUTTER_FLAVOR_ARGS=(--flavor "$requested_env")

  echo "🌿 Using ${FLUTTER_ENV_NAME} config: ${FLUTTER_ENV_CONFIG_FILE}"
}

resolve_flutter_build_version() {
  if [[ "$(git rev-parse --is-shallow-repository)" == "true" ]]; then
    echo "❌ Cannot calculate a reliable build number from a shallow clone."
    echo "   Run: git fetch --unshallow"
    exit 1
  fi

  local app_version
  app_version=$(awk '$1 == "version:" { print $2; exit }' pubspec.yaml)

  if [[ -z "$app_version" ]]; then
    echo "❌ Missing version in pubspec.yaml."
    exit 1
  fi

  FLUTTER_BUILD_NAME="${app_version%%+*}"
  FLUTTER_BUILD_NUMBER=$(git rev-list --count HEAD)
  FLUTTER_BUILD_VERSION_ARGS=(
    "--build-name=$FLUTTER_BUILD_NAME"
    "--build-number=$FLUTTER_BUILD_NUMBER"
  )

  echo "🏷️  Version: $FLUTTER_BUILD_NAME+$FLUTTER_BUILD_NUMBER"
}
