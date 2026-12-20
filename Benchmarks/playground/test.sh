#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
work=$(mktemp -d "Benchmarks/playground/.run.XXXXXX")
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 -parse-as-library -O \
  Sources/Wisp/{Intent,Goals,Access,Input,Context}.swift \
  Benchmarks/playground/Playground.swift -o "$work/runner"
"$work/runner" "$@"
