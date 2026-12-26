#!/usr/bin/env bash
# Ruby checks for the Gemfile in the current directory.
#
#   ruby.sh install   bundle install (frozen to Gemfile.lock when there is one)
#   ruby.sh lint      RuboCop or Standard, when the bundle includes it
#   ruby.sh test      RSpec with a spec/ folder, else rake test with a test/ folder
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# in_bundle GEM: whether Gemfile.lock resolves GEM.
in_bundle() {
  [ -f Gemfile.lock ] && grep -qE "^    $1 \(" Gemfile.lock
}

case "${1:?usage: ruby.sh install|lint|test}" in
  install)
    if [ -f Gemfile.lock ]; then export BUNDLE_FROZEN=true; fi
    bundle install --jobs 4
    ;;
  lint)
    if in_bundle standard; then
      bundle exec standardrb
    elif in_bundle rubocop; then
      bundle exec rubocop
    else
      echo "Neither RuboCop nor Standard is in the bundle; skipped."
    fi
    ;;
  test)
    if [ -d spec ] && in_bundle rspec-core; then
      bundle exec rspec
    elif [ -d test ] && [ -f Rakefile ]; then
      bundle exec rake test
    else
      echo "No spec/ with RSpec and no test/ with a Rakefile; no tests to run."
    fi
    ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
