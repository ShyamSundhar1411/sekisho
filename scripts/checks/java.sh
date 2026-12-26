#!/usr/bin/env bash
# Java and Kotlin checks for the Gradle or Maven build in the current directory.
#
#   java.sh build   gradle build, or mvn verify: compiles, runs the tests and
#                   every check the build configures (Spotless, Checkstyle,
#                   detekt, ktlint and so on)
#
#   SEKISHO_JAVA_TOOL   gradle or maven
#   SEKISHO_JAVA_ARGS   extra arguments for Gradle or Maven
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

read -ra extra <<<"${SEKISHO_JAVA_ARGS:-}"

case "${1:?usage: java.sh build}" in
  build)
    case "${SEKISHO_JAVA_TOOL:-}" in
      gradle)
        if [ -f gradlew ]; then gradle=(bash ./gradlew); else gradle=(gradle); fi
        "${gradle[@]}" build --no-daemon --console=plain ${extra[@]+"${extra[@]}"}
        ;;
      maven)
        if [ -f mvnw ]; then maven=(bash ./mvnw); else maven=(mvn); fi
        "${maven[@]}" --batch-mode --no-transfer-progress verify ${extra[@]+"${extra[@]}"}
        ;;
      *)
        echo "SEKISHO_JAVA_TOOL must be gradle or maven" >&2
        exit 2
        ;;
    esac
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
