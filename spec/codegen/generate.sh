#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SPEC_PATH="$(cd "${SCRIPT_DIR}/.." && pwd)/openapi.yaml"
KIOTA_CONFIG="${SCRIPT_DIR}/kiota-config.json"

usage() {
  cat >&2 <<'EOF'
Usage: ./spec/codegen/generate.sh <generator> <output-dir>

Generate a DoodStream API client from spec/openapi.yaml using OpenAPI Generator
or Microsoft Kiota.

Arguments:
  <generator>   OpenAPI Generator name (e.g. cpp-restsdk, scala-akka, ocaml, perl)
                or Kiota target prefixed with "kiota:" (e.g. kiota:CSharp, kiota:Go)
  <output-dir>  Directory where generated client source will be written
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -ne 2 || -z "${1:-}" || -z "${2:-}" ]]; then
  usage
  exit 1
fi

GENERATOR="$1"
RAW_OUTPUT_DIR="$2"

if [[ ! -f "${SPEC_PATH}" ]]; then
  echo "Error: Canonical OpenAPI spec not found at ${SPEC_PATH}" >&2
  exit 1
fi

if [[ "${GENERATOR}" == kiota:* ]]; then
  KIOTA_LANG="${GENERATOR#kiota:}"
  if [[ -z "${KIOTA_LANG}" ]]; then
    echo "Error: Missing Kiota target language after 'kiota:' (e.g. kiota:CSharp)" >&2
    usage
    exit 1
  fi

  if ! command -v kiota >/dev/null 2>&1; then
    cat >&2 <<'EOF'
Error: Microsoft Kiota CLI ('kiota') is not installed or not on PATH.
Install it with one of:
  dotnet tool install --global Microsoft.OpenApi.Kiota
  brew install kiota
Or download a release from https://learn.microsoft.com/openapi/kiota/install
EOF
    exit 1
  fi

  mkdir -p "${RAW_OUTPUT_DIR}"
  OUTPUT_DIR="$(cd "${RAW_OUTPUT_DIR}" && pwd)"

  CLIENT_CLASS="DoodStreamApiClient"
  CLIENT_NAMESPACE="DoodStream.Generated"
  if [[ -f "${KIOTA_CONFIG}" ]] && command -v python3 >/dev/null 2>&1; then
    CLIENT_CLASS="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["clientClassName"])' "${KIOTA_CONFIG}")"
    CLIENT_NAMESPACE="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["clientNamespaceName"])' "${KIOTA_CONFIG}")"
  fi

  echo "Generating Kiota client (${KIOTA_LANG}) into ${OUTPUT_DIR}..."
  exec kiota generate \
    -d "${SPEC_PATH}" \
    -l "${KIOTA_LANG}" \
    -c "${CLIENT_CLASS}" \
    -n "${CLIENT_NAMESPACE}" \
    -o "${OUTPUT_DIR}"
else
  if command -v openapi-generator-cli >/dev/null 2>&1; then
    OT_BIN="openapi-generator-cli"
  elif command -v openapi-generator >/dev/null 2>&1; then
    OT_BIN="openapi-generator"
  else
    cat >&2 <<'EOF'
Error: OpenAPI Generator CLI ('openapi-generator-cli' or 'openapi-generator') is not installed or not on PATH.
Install it with one of:
  npm install -g @openapitools/openapi-generator-cli
  brew install openapi-generator
Or run via npx/Docker using spec/codegen/openapitools.json.
EOF
    exit 1
  fi

  mkdir -p "${RAW_OUTPUT_DIR}"
  OUTPUT_DIR="$(cd "${RAW_OUTPUT_DIR}" && pwd)"

  echo "Generating OpenAPI Generator client (${GENERATOR}) into ${OUTPUT_DIR}..."
  cd "${SCRIPT_DIR}"
  exec "${OT_BIN}" generate \
    -i "${SPEC_PATH}" \
    -g "${GENERATOR}" \
    -o "${OUTPUT_DIR}"
fi
