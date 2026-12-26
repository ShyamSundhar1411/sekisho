#!/usr/bin/env bash
# PHP checks for the composer.json in the current directory.
#
#   php.sh install   composer validate and composer install
#   php.sh syntax    php -l over every tracked .php file
#   php.sh lint      PHP-CS-Fixer or PHP_CodeSniffer, when installed and configured
#   php.sh analyse   PHPStan or Psalm, when installed and configured
#   php.sh test      the composer "test" script, else PHPUnit or Pest with a config
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

export COMPOSER_NO_INTERACTION=1
bin="vendor/bin"

has_script() {
  python3 -c 'import json, sys; sys.exit(0 if sys.argv[1] in json.load(open("composer.json")).get("scripts", {}) else 1)' "$1"
}

case "${1:?usage: php.sh install|syntax|lint|analyse|test}" in
  install)
    composer validate --no-check-publish
    composer install --no-progress --prefer-dist
    ;;
  syntax)
    status=0
    while IFS= read -r -d '' file; do
      php -l "$file" >/dev/null || status=1
    done < <(git ls-files -z -- '*.php' ':!:vendor/**')
    exit "$status"
    ;;
  lint)
    if [ -x "$bin/php-cs-fixer" ] && ls .php-cs-fixer.php .php-cs-fixer.dist.php >/dev/null 2>&1; then
      "$bin/php-cs-fixer" fix --dry-run --diff
    elif [ -x "$bin/phpcs" ] && ls phpcs.xml phpcs.xml.dist .phpcs.xml .phpcs.xml.dist >/dev/null 2>&1; then
      "$bin/phpcs"
    else
      echo "No configured PHP-CS-Fixer or PHP_CodeSniffer; skipped."
    fi
    ;;
  analyse)
    if [ -x "$bin/phpstan" ] && ls phpstan.neon phpstan.neon.dist phpstan.dist.neon >/dev/null 2>&1; then
      "$bin/phpstan" analyse --no-progress
    elif [ -x "$bin/psalm" ] && ls psalm.xml psalm.xml.dist >/dev/null 2>&1; then
      "$bin/psalm" --no-progress
    else
      echo "No configured PHPStan or Psalm; skipped."
    fi
    ;;
  test)
    if has_script test; then
      composer run-script test
    elif [ -x "$bin/pest" ]; then
      "$bin/pest"
    elif [ -x "$bin/phpunit" ] && ls phpunit.xml phpunit.xml.dist phpunit.dist.xml >/dev/null 2>&1; then
      "$bin/phpunit"
    else
      echo "No test script and no configured PHPUnit or Pest; no tests to run."
    fi
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
