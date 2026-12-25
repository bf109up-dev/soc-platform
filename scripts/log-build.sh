#!/usr/bin/env bash
# Shared helper to record build start/end timestamps, duration, and exit code.
set -euo pipefail

TARGET="${1:-unknown}"
shift || true

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${ROOT_DIR}/out/logs"
HISTORY_FILE="${ROOT_DIR}/out/build-history.tsv"

mkdir -p "${LOG_DIR}"

if [[ ! -f "${HISTORY_FILE}" ]]; then
    printf "target\tstart_kst\tend_kst\tduration_sec\tduration_human\texit_code\tlog_file\n" > "${HISTORY_FILE}"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
RUN_LOG="${LOG_DIR}/${TARGET}-${STAMP}.log"
START_EPOCH="$(date +%s)"
START_KST="$(TZ=Asia/Seoul date '+%Y-%m-%d %H:%M:%S')"

echo "=== [${TARGET}] BUILD START: ${START_KST} KST ===" | tee "${RUN_LOG}"

set +e
"$@" 2>&1 | tee -a "${RUN_LOG}"
EXIT_CODE="${PIPESTATUS[0]}"
set -e

END_EPOCH="$(date +%s)"
END_KST="$(TZ=Asia/Seoul date '+%Y-%m-%d %H:%M:%S')"
ELAPSED=$((END_EPOCH - START_EPOCH))
MINS=$((ELAPSED / 60))
SECS=$((ELAPSED % 60))
HUMAN="${MINS}m ${SECS}s"

echo "=== [${TARGET}] BUILD END: ${END_KST} KST (duration: ${HUMAN}, exit: ${EXIT_CODE}) ===" | tee -a "${RUN_LOG}"
printf "%s\t%s\t%s\t%d\t%s\t%d\t%s\n" \
    "${TARGET}" "${START_KST}" "${END_KST}" "${ELAPSED}" "${HUMAN}" "${EXIT_CODE}" "out/logs/${TARGET}-${STAMP}.log" \
    >> "${HISTORY_FILE}"

exit "${EXIT_CODE}"
