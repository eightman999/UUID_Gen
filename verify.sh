#!/bin/bash
# =====================================================================
# UUID_Gen 検証ハーネス（AIエージェント向け）
#
# 使い方:
#   ./verify.sh --check   ツール存在確認と実行予定ステップの表示のみ（数秒）
#   ./verify.sh           高速検証: ./gradlew testDebugUnitTest（目安5分以内）
#   ./verify.sh --full    重い検証: 上記 + ./gradlew lint + ./gradlew assembleDebug
#
# 契約:
#   - 出力は "[n/m] ステップ名" 形式。最後に VERIFY PASS / VERIFY FAIL(exit 1)
#   - ツール欠如時: --check は WARN、無印/--full は SKIP を正直に表示
#   - リポジトリの状態は変更しない（build/ 配下の成果物生成は gradle の通常動作）
#
# リポ構成（実確認済み）:
#   - Android プロジェクトは Android/UUID_Gen/（settings.gradle.kts: ":app" のみ）
#   - AGP 8.5.2 / Kotlin 2.0.21 / Gradle wrapper 8.13 → JDK 17 が必要
#   - タスクは com.android.application 標準の testDebugUnitTest / lint / assembleDebug
#   - 注意: 初回実行は Gradle 配布物と依存のダウンロードが走り、5分を超える場合がある
#
# 互換性: bash 3.2 / BSD ユーティリティ（mapfile・grep -P は不使用）
# =====================================================================
set -euo pipefail
cd "$(cd "$(dirname "$0")" && pwd)"

MODE="fast"
case "${1:-}" in
  --check) MODE="check" ;;
  --full)  MODE="full" ;;
  "")      MODE="fast" ;;
  *)
    echo "不明な引数: ${1}（使用可能: --check / 無印 / --full）"
    exit 2
    ;;
esac

STEP=0
TOTAL=0
RUN_COUNT=0
SKIP_COUNT=0

step() { STEP=$((STEP + 1)); echo "[${STEP}/${TOTAL}] $1"; }
ok()   { RUN_COUNT=$((RUN_COUNT + 1)); echo "  OK: $1"; }
skip() { SKIP_COUNT=$((SKIP_COUNT + 1)); echo "  SKIP: $1"; }
info() { echo "  INFO: $1"; }
fail() {
  echo "  NG: $1"
  echo "VERIFY FAIL"
  exit 1
}
have() { command -v "$1" >/dev/null 2>&1; }

finish() {
  echo "結果: 実行 ${RUN_COUNT} 件 / SKIP ${SKIP_COUNT} 件"
  echo "VERIFY PASS"
  exit 0
}

GRADLE_DIR="Android/UUID_Gen"

# Gradle互換JDKの選択: JAVA_HOME 未設定なら JDK17 を優先使用する
# (システム既定が新しすぎるJava(実測: OpenJDK 25)だと Gradle が起動しない場合があるため)
if [ -z "${JAVA_HOME:-}" ] && /usr/libexec/java_home -v 17 >/dev/null 2>&1; then
  JAVA_HOME="$(/usr/libexec/java_home -v 17)"
  export JAVA_HOME
fi

# JDK: gradlew は JAVA_HOME を優先するため、PATH 上の java か JAVA_HOME の
# どちらかがあれば実行を試みる
JAVA_OK=0
if have java || [ -n "${JAVA_HOME:-}" ]; then JAVA_OK=1; fi

# Android SDK: local.properties か環境変数のどちらかが必要
SDK_OK=0
if [ -f "${GRADLE_DIR}/local.properties" ] || [ -n "${ANDROID_HOME:-}" ] || [ -n "${ANDROID_SDK_ROOT:-}" ]; then
  SDK_OK=1
fi

# gradlew の呼び出し。実行ビットが無くても動くよう sh 経由で呼ぶ
run_gradle() {
  # $1: ログファイル, 残り: gradle タスク
  local log="$1"
  shift
  (cd "$GRADLE_DIR" && sh ./gradlew --console=plain "$@") >"$log" 2>&1
}

if [ "$MODE" = "check" ]; then
  TOTAL=2
  step "ツール存在確認"
  if have java; then
    echo "  ツール java: 有（$(command -v java)。AGP 8.5.2 は JDK 17 が必要）"
  elif [ -n "${JAVA_HOME:-}" ]; then
    echo "  ツール java: 有（JAVA_HOME=${JAVA_HOME}）"
  else
    echo "  ツール java: WARN 見つからない（JDK 17 が必要。gradlew が実行不可）"
  fi
  if [ "$SDK_OK" -eq 1 ]; then
    echo "  Android SDK 設定: 有（local.properties または ANDROID_HOME/ANDROID_SDK_ROOT）"
  else
    echo "  Android SDK 設定: WARN 無し（${GRADLE_DIR}/local.properties も ANDROID_HOME も無い。gradle が失敗する）"
  fi
  if [ -f "${GRADLE_DIR}/gradlew" ]; then
    echo "  gradlew: 有（${GRADLE_DIR}/gradlew, wrapper は Gradle 8.13）"
  else
    echo "  gradlew: WARN 見つからない（${GRADLE_DIR}/gradlew が無い）"
  fi
  step "実行予定ステップ表示"
  echo "  無印 : [1/3] リポ構造確認（${GRADLE_DIR}/ の gradle 構成）"
  echo "         [2/3] 実行環境確認（JDK / Android SDK）"
  echo "         [3/3] ./gradlew testDebugUnitTest（${GRADLE_DIR}/ で実行）"
  echo "  --full: 上記に加えて"
  echo "         [4/5] ./gradlew lint"
  echo "         [5/5] ./gradlew assembleDebug"
  finish
fi

if [ "$MODE" = "full" ]; then TOTAL=5; else TOTAL=3; fi

step "リポ構造確認（${GRADLE_DIR}/）"
HAS_GRADLE=0
if [ -f "${GRADLE_DIR}/gradlew" ] && [ -f "${GRADLE_DIR}/settings.gradle.kts" ] && [ -f "${GRADLE_DIR}/app/build.gradle.kts" ]; then
  HAS_GRADLE=1
  ok "gradlew / settings.gradle.kts / app/build.gradle.kts が存在する"
else
  skip "gradle 構成（${GRADLE_DIR}/gradlew 等）が見つからないため gradle 系ステップをスキップする"
fi

step "実行環境確認（JDK / Android SDK）"
ENV_OK=1
if [ "$JAVA_OK" -eq 1 ]; then
  ok "JDK が見つかった（AGP 8.5.2 / Gradle 8.13 は JDK 17 が必要）"
else
  ENV_OK=0
  info "java も JAVA_HOME も見つからない。JDK 17 の導入が必要"
fi
if [ "$SDK_OK" -eq 1 ]; then
  ok "Android SDK 設定あり（local.properties または環境変数）"
else
  ENV_OK=0
  info "Android SDK 設定が無い（${GRADLE_DIR}/local.properties も ANDROID_HOME/ANDROID_SDK_ROOT も無い）"
fi

step "ユニットテスト: ./gradlew testDebugUnitTest"
if [ "$HAS_GRADLE" -eq 0 ]; then
  skip "gradle 構成が無い"
elif [ "$ENV_OK" -eq 0 ]; then
  skip "JDK / Android SDK が揃っていないため実行しない（上記 INFO 参照）"
else
  info "初回実行は Gradle 配布物と依存のダウンロードで5分を超える場合がある"
  LOG=$(mktemp "${TMPDIR:-/tmp}/uuidgen_verify_test.XXXXXX")
  echo "  実行中（ログ: ${LOG}）..."
  if run_gradle "$LOG" testDebugUnitTest; then
    grep -E "^BUILD (SUCCESSFUL|FAILED)" "$LOG" | tail -n 1 || true
    ok "testDebugUnitTest 成功"
  else
    echo "  --- ログ末尾 ---"
    tail -n 60 "$LOG"
    fail "testDebugUnitTest が失敗した（全ログ: ${LOG}）"
  fi
fi

if [ "$MODE" = "fast" ]; then
  finish
fi

# --- --full 専用ステップ ---------------------------------------------
step "Lint: ./gradlew lint"
if [ "$HAS_GRADLE" -eq 0 ]; then
  skip "gradle 構成が無い"
elif [ "$ENV_OK" -eq 0 ]; then
  skip "JDK / Android SDK が揃っていない"
else
  LOG=$(mktemp "${TMPDIR:-/tmp}/uuidgen_verify_lint.XXXXXX")
  echo "  実行中（ログ: ${LOG}）..."
  if run_gradle "$LOG" lint; then
    ok "lint 成功"
    if [ -f "${GRADLE_DIR}/app/build/reports/lint-results-debug.html" ]; then
      info "レポート: ${GRADLE_DIR}/app/build/reports/lint-results-debug.html"
    fi
  else
    echo "  --- ログ末尾 ---"
    tail -n 60 "$LOG"
    fail "lint が失敗した（全ログ: ${LOG}）"
  fi
fi

step "デバッグビルド: ./gradlew assembleDebug"
if [ "$HAS_GRADLE" -eq 0 ]; then
  skip "gradle 構成が無い"
elif [ "$ENV_OK" -eq 0 ]; then
  skip "JDK / Android SDK が揃っていない"
else
  LOG=$(mktemp "${TMPDIR:-/tmp}/uuidgen_verify_assemble.XXXXXX")
  echo "  実行中（ログ: ${LOG}）..."
  if run_gradle "$LOG" assembleDebug; then
    ok "assembleDebug 成功"
    APK="${GRADLE_DIR}/app/build/outputs/apk/debug/app-debug.apk"
    if [ -f "$APK" ]; then
      info "APK: ${APK}"
    else
      info "APK が既定パス（${APK}）に見つからない。出力先はログを確認"
    fi
  else
    echo "  --- ログ末尾 ---"
    tail -n 60 "$LOG"
    fail "assembleDebug が失敗した（全ログ: ${LOG}）"
  fi
fi

finish
