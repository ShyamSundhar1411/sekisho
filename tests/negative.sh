#!/usr/bin/env bash
# shellcheck disable=SC2329 # cases are called by name, through case_"$name"
# Prove the checks fail: each case builds a throwaway repository with one
# known defect, runs the check script CI runs, and passes only when that
# script exits non-zero and its output names the defect.
#
#   tests/negative.sh            run every case
#   tests/negative.sh go-fmt     run the named cases
#
# Defects are written at run time, so sekisho's own scans never see a fake
# secret or a vulnerable lock file. Needs git, python3 and uv; a case whose
# toolchain (go, cargo, node, mvn, gradle, dotnet, bundle, composer, mix,
# swift, cmake, dart) is missing is skipped, or fails when
# SEKISHO_NEGATIVE_STRICT=true, as in the self-test. osv-scanner, Semgrep and
# the package managers need network access.
set -uo pipefail

checks="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts/checks" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
results=()
failed=0
strict="${SEKISHO_NEGATIVE_STRICT:-false}"

# needs TOOL...: skip the case (exit 3) unless every tool is installed.
needs() {
  local tool
  for tool in "$@"; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      echo "$tool is not installed"
      exit 3
    fi
  done
}

# repo NAME: create and enter a fresh repository for a case.
repo() {
  mkdir "$work/$1"
  cd "$work/$1" || exit 1
  git init -q
  git config user.email negative@sekisho.invalid
  git config user.name "sekisho negative test"
  git config commit.gpgsign false
}

commit() {
  git add -A
  git commit -q -m defect
}

# expect_failure MARKER SCRIPT [ARG...]: run a check outside GitHub's
# environment (no annotations, whole-history scans) and require it to fail
# with MARKER in its output.
expect_failure() {
  local marker="$1" output status=0
  shift
  output="$(env -u GITHUB_ACTIONS -u GITHUB_EVENT_NAME -u GITHUB_STEP_SUMMARY \
    bash "$checks/$1" "${@:2}" 2>&1)" || status=$?
  if [ "$status" -eq 0 ]; then
    echo "$output"
    echo "expected $1 to fail, but it passed"
    return 1
  fi
  if ! grep -qF -- "$marker" <<<"$output"; then
    echo "$output"
    echo "$1 failed, but its output does not mention '$marker'"
    return 1
  fi
}

case_hygiene() {
  repo hygiene
  printf 'trailing  \n' >notes.txt
  commit
  expect_failure "trailing whitespace" hygiene.sh
}

case_secrets() {
  repo secrets
  # A token in GitHub's format, random so no real or reused value is committed.
  token="ghp_$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 36)"
  printf 'token = "%s"\n' "$token" >config.py
  commit
  expect_failure "github-pat" secrets.sh
}

case_dependencies() {
  repo dependencies
  printf 'jinja2==2.4.1\n' >requirements.txt
  commit
  expect_failure "jinja2" dependencies.sh
}

case_sast() {
  repo sast
  printf 'import subprocess\n\nsubprocess.run(input(), shell=True)\n' >run.py
  commit
  expect_failure "subprocess-shell-true" sast.sh
}

case_workflows() {
  repo workflows
  mkdir -p .github/workflows
  # shellcheck disable=SC2016 # the expression is the defect under test
  printf '%s\n' \
    'on: issues' \
    'permissions: {}' \
    'jobs:' \
    '  greet:' \
    '    runs-on: ubuntu-latest' \
    '    steps:' \
    '      - run: echo "${{ github.event.issue.title }}"' >.github/workflows/greet.yml
  commit
  expect_failure "github.event.issue.title" workflows.sh
}

case_pre_commit() {
  repo pre-commit
  printf '%s\n' \
    'repos:' \
    '  - repo: local' \
    '    hooks:' \
    '      - id: no-todo-files' \
    '        name: no TODO files' \
    '        language: fail' \
    '        entry: TODO files are not allowed' \
    '        files: ^TODO$' >.pre-commit-config.yaml
  printf 'later\n' >TODO
  commit
  expect_failure "TODO files are not allowed" pre-commit.sh
}

case_ruff() {
  repo ruff
  printf 'import os\n' >unused.py
  commit
  expect_failure "F401" python.sh ruff
}

case_pytest() {
  repo pytest
  printf '%s\n' \
    '[project]' \
    'name = "negative"' \
    'version = "0"' \
    'requires-python = ">=3.10"' \
    '[dependency-groups]' \
    'dev = ["pytest"]' >pyproject.toml
  mkdir tests
  printf 'def test_fails():\n    assert 1 + 1 == 3\n' >tests/test_math.py
  commit
  bash "$checks/python.sh" env >/dev/null 2>&1 || {
    echo "could not install the project"
    return 1
  }
  expect_failure "FAILED tests/test_math.py::test_fails" python.sh test
}

case_go_fmt() {
  needs go
  repo go-fmt
  printf 'module example.com/negative\n\ngo 1.22\n' >go.mod
  printf 'package main\nfunc main(){}\n' >main.go
  commit
  expect_failure "main.go" go.sh fmt
}

case_go_vet() {
  needs go
  repo go-vet
  printf 'module example.com/negative\n\ngo 1.22\n' >go.mod
  printf 'package main\n\nimport "fmt"\n\nfunc main() {\n\tfmt.Printf("%%d\\n", "text")\n}\n' >main.go
  commit
  expect_failure "Printf format %d" go.sh vet
}

case_rust_fmt() {
  needs cargo
  repo rust-fmt
  printf '[package]\nname = "negative"\nversion = "0.0.0"\nedition = "2021"\n' >Cargo.toml
  mkdir src
  printf 'fn main(){println!("x");}\n' >src/main.rs
  commit
  expect_failure "Diff in" rust.sh fmt
}

case_rust_clippy() {
  needs cargo
  repo rust-clippy
  printf '[package]\nname = "negative"\nversion = "0.0.0"\nedition = "2021"\n' >Cargo.toml
  mkdir src
  printf 'fn main() {\n    let s = String::from("x");\n    println!("{}", s.len() == 0);\n}\n' >src/main.rs
  commit
  expect_failure "is_empty" rust.sh clippy
}

case_node_test() {
  needs node npm
  repo node-test
  printf '{"name": "negative", "private": true, "scripts": {"test": "node --test"}}\n' >package.json
  printf 'const test = require("node:test");\nconst assert = require("node:assert");\ntest("adds", () => assert.strictEqual(1 + 1, 3));\n' >math.test.js
  npm install --package-lock-only --no-fund --no-audit >/dev/null 2>&1
  commit
  SEKISHO_LOCKED=true bash "$checks/node.sh" install >/dev/null 2>&1 || {
    echo "could not install the package"
    return 1
  }
  expect_failure "fail 1" node.sh test
}

case_maven() {
  needs mvn
  repo maven
  printf '%s\n' '<project xmlns="http://maven.apache.org/POM/4.0.0">' '  <modelVersion>4.0.0</modelVersion>' \
    '  <groupId>negative</groupId><artifactId>negative</artifactId><version>0</version>' \
    '  <properties><maven.compiler.release>17</maven.compiler.release></properties>' '</project>' >pom.xml
  mkdir -p src/main/java
  printf 'public class Broken { int x = undefinedName; }\n' >src/main/java/Broken.java
  commit
  export SEKISHO_JAVA_TOOL=maven
  expect_failure "cannot find symbol" java.sh build
}

case_gradle() {
  needs gradle
  repo gradle
  printf 'rootProject.name = "negative"\n' >settings.gradle.kts
  printf 'plugins {\n    java\n}\n' >build.gradle.kts
  mkdir -p src/main/java
  printf 'public class Broken { int x = undefinedName; }\n' >src/main/java/Broken.java
  commit
  export SEKISHO_JAVA_TOOL=gradle
  expect_failure "cannot find symbol" java.sh build
}

case_dotnet_format() {
  needs dotnet
  repo dotnet-format
  printf '<Project Sdk="Microsoft.NET.Sdk">\n  <PropertyGroup>\n    <TargetFramework>net10.0</TargetFramework>\n  </PropertyGroup>\n</Project>\n' >Negative.csproj
  printf 'namespace Negative;\npublic static class Greeter\n{\npublic static string Greet( string name )=>name;\n}\n' >Greeter.cs
  commit
  bash "$checks/dotnet.sh" restore >/dev/null 2>&1 || {
    echo "could not restore the project"
    return 1
  }
  expect_failure "WHITESPACE" dotnet.sh format
}

case_ruby_test() {
  needs bundle
  repo ruby-test
  printf 'source "https://rubygems.org"\ngem "minitest"\ngem "rake"\n' >Gemfile
  printf 'require "rake/testtask"\nRake::TestTask.new(:test) { |t| t.test_files = FileList["test/**/*_test.rb"] }\n' >Rakefile
  mkdir test
  printf 'require "minitest/autorun"\nclass MathTest < Minitest::Test\n  def test_adds\n    assert_equal 3, 1 + 1\n  end\nend\n' >test/math_test.rb
  commit
  bash "$checks/ruby.sh" install >/dev/null 2>&1 || {
    echo "could not install the bundle"
    return 1
  }
  expect_failure "1 failures" ruby.sh test
}

case_php_syntax() {
  needs php
  repo php-syntax
  printf '<?php\n\nfunction broken( {\n' >broken.php
  commit
  expect_failure "broken.php" php.sh syntax
}

case_elixir_format() {
  needs mix
  repo elixir-format
  printf 'defmodule Negative.MixProject do\n  use Mix.Project\n  def project, do: [app: :negative, version: "0.0.0", deps: []]\nend\n' >mix.exs
  printf '[inputs: ["{mix,.formatter}.exs", "lib/**/*.ex"]]\n' >.formatter.exs
  mkdir lib
  printf 'defmodule Negative do\ndef greet( name ),do: "hello #{name}"\nend\n' >lib/negative.ex
  commit
  expect_failure "check-formatted" elixir.sh format
}

case_swift_build() {
  needs swift
  repo swift-build
  printf '// swift-tools-version:5.9\nimport PackageDescription\nlet package = Package(name: "Negative", targets: [.target(name: "Negative")])\n' >Package.swift
  mkdir -p Sources/Negative
  printf 'public func greet() -> String { undefinedName }\n' >Sources/Negative/Greet.swift
  commit
  expect_failure "undefinedName" swift.sh build
}

case_cmake_test() {
  needs cmake
  repo cmake-test
  printf 'cmake_minimum_required(VERSION 3.16)\nproject(negative C)\nadd_executable(fails fails.c)\nenable_testing()\nadd_test(NAME fails COMMAND fails)\n' >CMakeLists.txt
  printf 'int main(void) { return 1; }\n' >fails.c
  commit
  bash "$checks/cmake.sh" build >/dev/null 2>&1 || {
    echo "could not build the project"
    return 1
  }
  expect_failure "tests failed" cmake.sh test
}

case_dart_analyze() {
  needs dart
  repo dart-analyze
  printf 'name: negative\nenvironment:\n  sdk: ^3.5.0\n' >pubspec.yaml
  mkdir lib
  printf "String greet() => undefinedName;\n" >lib/negative.dart
  commit
  bash "$checks/dart.sh" install >/dev/null 2>&1 || {
    echo "could not get packages"
    return 1
  }
  expect_failure "undefined_identifier" dart.sh analyze
}

all=(hygiene secrets dependencies sast workflows pre-commit ruff pytest go-fmt go-vet rust-fmt rust-clippy
  node-test maven gradle dotnet-format ruby-test php-syntax elixir-format swift-build cmake-test dart-analyze)
selected=("$@")
if [ "${#selected[@]}" -eq 0 ]; then selected=("${all[@]}"); fi

for name in "${selected[@]}"; do
  log="$work/$name.log"
  echo "::group::$name"
  status=0
  (case_"${name//-/_}") >"$log" 2>&1 || status=$?
  if [ "$status" -eq 0 ]; then
    results+=("pass  $name")
  elif [ "$status" -eq 3 ] && [ "$strict" != true ]; then
    results+=("skip  $name ($(tail -n 1 "$log"))")
  else
    results+=("FAIL  $name")
    failed=1
    cat "$log"
  fi
  echo "::endgroup::"
done

printf '\n'
printf '%s\n' "${results[@]}"
exit "$failed"
