#!/bin/sh
set -eu
cd "$(dirname "$0")"

# JAVA_CMD can point to a JDK runtime when java is not on PATH. A complete JDK
# may expose its compiler module even when no standalone javac launcher exists.
java_cmd=${JAVA_CMD:-java}
if ! command -v "$java_cmd" >/dev/null 2>&1; then
    if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/java" ]; then
        java_cmd="$JAVA_HOME/bin/java"
    else
        echo "A JDK 17+ is required. Set JAVA_CMD or JAVA_HOME." >&2
        exit 1
    fi
fi
mkdir -p .tests-build
# Use source/target because a runtime with jdk.compiler may omit ct.sym, which
# --release needs. This checks Java syntax/bytecode and behavior, not Android APIs.
"$java_cmd" -m jdk.compiler/com.sun.tools.javac.Main -source 17 -target 17 -d .tests-build \
    app/src/main/java/jp/jarvis/dopagakiguard/Budget.java \
    app/src/main/java/jp/jarvis/dopagakiguard/AdSession.java \
    app/src/main/java/jp/jarvis/dopagakiguard/AudioFocusGate.java \
    tests/BudgetTest.java tests/AdSessionTest.java tests/AudioFocusGateTest.java
"$java_cmd" -cp .tests-build BudgetTest
"$java_cmd" -cp .tests-build AdSessionTest
"$java_cmd" -cp .tests-build AudioFocusGateTest
