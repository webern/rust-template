#!/usr/bin/env bash
# Downloads a tool that is released as a binary on GitHub and not on crates.io, at the version
# the Makefile names, into the bin directory given. It knows shellcheck and actionlint.
set -euo pipefail

tool=${1:?usage: fetch-release-tool.sh <shellcheck|actionlint> <version> <bin directory>}
version=${2:?usage: fetch-release-tool.sh <shellcheck|actionlint> <version> <bin directory>}
bin=${3:?usage: fetch-release-tool.sh <shellcheck|actionlint> <version> <bin directory>}

os=$(uname -s)
arch=$(uname -m)
case "$os" in
    Darwin | Linux) ;;
    *)
        echo "fetch-release-tool.sh: no $tool download for $os" >&2
        exit 1
        ;;
esac
case "$arch" in
    arm64 | aarch64) arch=aarch64 ;;
    x86_64 | amd64) arch=x86_64 ;;
    *)
        echo "fetch-release-tool.sh: no $tool download for $arch" >&2
        exit 1
        ;;
esac

# Each project has its own names for the system and the processor.
case "$tool" in
    shellcheck)
        lower=$(echo "$os" | tr '[:upper:]' '[:lower:]')
        url="https://github.com/koalaman/shellcheck/releases/download/v$version/shellcheck-v$version.$lower.$arch.tar.gz"
        member="shellcheck-v$version/shellcheck"
        ;;
    actionlint)
        lower=$(echo "$os" | tr '[:upper:]' '[:lower:]')
        case "$arch" in
            aarch64) go_arch=arm64 ;;
            *) go_arch=amd64 ;;
        esac
        url="https://github.com/rhysd/actionlint/releases/download/v$version/actionlint_${version}_${lower}_$go_arch.tar.gz"
        member="actionlint"
        ;;
    *)
        echo "fetch-release-tool.sh: unknown tool '$tool'" >&2
        exit 1
        ;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Downloading $tool $version"
curl --fail --silent --show-error --location --retry 3 --output "$work/archive.tar.gz" "$url"
tar -xzf "$work/archive.tar.gz" -C "$work" "$member"
mkdir -p "$bin"
mv "$work/$member" "$bin/$tool"
chmod +x "$bin/$tool"
