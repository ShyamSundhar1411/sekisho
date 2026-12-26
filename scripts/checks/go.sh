#!/usr/bin/env bash
# Go checks for the module in the current directory.
#
#   go.sh fmt      gofmt over tracked .go files (vendor/ excluded)
#   go.sh vet      go vet ./...
#   go.sh lint     golangci-lint (the repository's config when it has one)
#   go.sh vuln     govulncheck ./...
#   go.sh test     go test ./...   (SEKISHO_GO_TEST_ARGS, default -race)
#   go.sh build    go build ./...
set -eo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

case "${1:?usage: go.sh fmt|vet|lint|vuln|test|build}" in
  fmt)
    files=()
    while IFS= read -r file; do files+=("$file"); done < <(git ls-files '*.go' ':!:vendor/**')
    if [ "${#files[@]}" -eq 0 ]; then exit 0; fi
    unformatted="$(gofmt -l "${files[@]}")"
    if [ -n "$unformatted" ]; then
      echo "Files need gofmt:"
      echo "$unformatted"
      gofmt -d "${files[@]}"
      if [ -n "${GITHUB_ACTIONS:-}" ]; then
        echo "$unformatted" | while IFS= read -r file; do echo "::error file=$file,title=gofmt::not gofmt-formatted"; done
      fi
      exit 1
    fi
    ;;
  vet) go vet ./... ;;
  lint)
    need golangci-lint
    golangci-lint run ./...
    ;;
  vuln)
    need govulncheck
    govulncheck ./...
    ;;
  test)
    read -ra args <<<"${SEKISHO_GO_TEST_ARGS--race}"
    go test ${args[@]+"${args[@]}"} ./...
    ;;
  build) go build ./... ;;
  *)
    echo "unknown step: $1" >&2
    exit 2
    ;;
esac
