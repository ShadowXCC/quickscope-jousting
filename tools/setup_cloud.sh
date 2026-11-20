#!/usr/bin/env bash
# Fetches the M25 cloud toolchain into .tools/ (gitignored), each pinned and checked against its
# publisher's checksum, the way tools/setup_dev.sh pins Godot. Nothing is installed system-wide;
# tools/cloud_env.sh keeps every tool's config and caches inside .tools/ too.
#
#   .NET SDK 10.0.404 (runtime 10.0.15, LTS)  .tools/dotnet/        the service and its tests
#   Terraform 1.17.2                          .tools/terraform/     the Azure infrastructure
#   GitHub CLI 2.105.0                        .tools/gh/            the repo, Actions, Releases
#   Azure CLI 2.93.0 (pip, own venv)          .tools/azure-cli/     sign-in, bootstrap, checks
#   openskill 6.2.0 (pip, own venv)           .tools/openskill-ref/ M26: the ratings' reference
#
# Re-running is safe; it skips what is already in place. ONLY="dotnet tf" fetches a subset.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ONLY="${ONLY:-dotnet tf gh az os}"

DOTNET_SDK=10.0.404
DOTNET_URL="https://builds.dotnet.microsoft.com/dotnet/Sdk/$DOTNET_SDK/dotnet-sdk-$DOTNET_SDK-linux-x64.tar.gz"
# From .NET's release metadata (dotnetcli.blob.core.windows.net/dotnet/release-metadata/10.0/releases.json).
DOTNET_SHA512=577d0eb17fec33d029104c5c63a1ab0accc3e28776274abef2218dbac5af18d2109b5406d26b31d76f5c245215e3ba0926a94c20246c672c41847c9e1eb1dc50

TF=1.17.2
TF_URL="https://releases.hashicorp.com/terraform/$TF/terraform_${TF}_linux_amd64.zip"
# From terraform_1.17.2_SHA256SUMS on releases.hashicorp.com.
TF_SHA256=e6f16b2f0b137ee5729caa8c4e79a3bae4ee261acd198a1fcfa8584a6296605b

GH=2.105.0
GH_URL="https://github.com/cli/cli/releases/download/v$GH/gh_${GH}_linux_amd64.tar.gz"
# From gh_2.105.0_checksums.txt on the release.
GH_SHA256=79e7ab5db738c48777b696e374f8b428f0647debfb424f44d2f426370407fe2f

AZ=2.93.0
OPENSKILL=6.2.0

want() { [[ " $ONLY " == *" $1 "* ]]; }

check() { # $1 algo, $2 file, $3 expected
	local got
	got="$("${1}sum" "$2" | awk '{print $1}')"
	if [[ "$got" != "$3" ]]; then
		echo "Checksum mismatch for $(basename "$2")" >&2
		exit 1
	fi
	echo "   checksum ok: $(basename "$2")"
}

if want dotnet; then
	if [[ -x "$TOOLS/dotnet/dotnet" ]] && "$TOOLS/dotnet/dotnet" --list-sdks 2>/dev/null | grep -q "^$DOTNET_SDK "; then
		echo ".NET SDK $DOTNET_SDK is already in .tools/dotnet"
	else
		echo "== fetching .NET SDK $DOTNET_SDK (~230 MB)"
		curl -fsSL -o "$WORK/dotnet.tgz" "$DOTNET_URL"
		check sha512 "$WORK/dotnet.tgz" "$DOTNET_SHA512"
		mkdir -p "$TOOLS/dotnet"
		tar -xzf "$WORK/dotnet.tgz" -C "$TOOLS/dotnet"
	fi
fi

if want tf; then
	if [[ -x "$TOOLS/terraform/terraform" ]] && "$TOOLS/terraform/terraform" version | grep -q "v$TF\$"; then
		echo "Terraform $TF is already in .tools/terraform"
	else
		echo "== fetching Terraform $TF (~30 MB)"
		curl -fsSL -o "$WORK/tf.zip" "$TF_URL"
		check sha256 "$WORK/tf.zip" "$TF_SHA256"
		mkdir -p "$TOOLS/terraform/plugin-cache"
		unzip -q -o "$WORK/tf.zip" terraform -d "$TOOLS/terraform"
	fi
fi

if want gh; then
	if [[ -x "$TOOLS/gh/bin/gh" ]] && "$TOOLS/gh/bin/gh" --version | grep -q "version $GH "; then
		echo "GitHub CLI $GH is already in .tools/gh"
	else
		echo "== fetching GitHub CLI $GH (~15 MB)"
		curl -fsSL -o "$WORK/gh.tgz" "$GH_URL"
		check sha256 "$WORK/gh.tgz" "$GH_SHA256"
		rm -rf "$TOOLS/gh"
		mkdir -p "$TOOLS/gh"
		tar -xzf "$WORK/gh.tgz" -C "$TOOLS/gh" --strip-components=1
	fi
fi

if want az; then
	if [[ -x "$TOOLS/azure-cli/bin/python" ]] && "$TOOLS/azure-cli/bin/python" -m pip show azure-cli 2>/dev/null | grep -q "^Version: $AZ\$"; then
		echo "Azure CLI $AZ is already in .tools/azure-cli"
	else
		# Microsoft ships the CLI for Linux as distro packages (apt/rpm) or from PyPI. PyPI into its own
		# venv keeps it out of the system; pip checks each wheel against the index's hashes.
		echo "== installing Azure CLI $AZ into its own venv (~700 MB)"
		python3 -m venv "$TOOLS/azure-cli"
		PIP_CACHE_DIR="$WORK/pip-cache" "$TOOLS/azure-cli/bin/python" -m pip install -q --disable-pip-version-check "azure-cli==$AZ"
	fi
fi

if want os; then
	if [[ -x "$TOOLS/openskill-ref/bin/python" ]] && "$TOOLS/openskill-ref/bin/python" -m pip show openskill 2>/dev/null | grep -q "^Version: $OPENSKILL\$"; then
		echo "openskill $OPENSKILL is already in .tools/openskill-ref"
	else
		# The ratings' reference (M26): openskill.py, which tools/openskill_ref.py runs to check the
		# service's own Plackett-Luce. Pure Python, a few MB.
		echo "== installing openskill $OPENSKILL into its own venv"
		python3 -m venv "$TOOLS/openskill-ref"
		PIP_CACHE_DIR="$WORK/pip-cache" "$TOOLS/openskill-ref/bin/python" -m pip install -q --disable-pip-version-check "openskill==$OPENSKILL"
	fi
fi

# shellcheck source=tools/cloud_env.sh
source "$ROOT/tools/cloud_env.sh"
mkdir -p "$DOTNET_CLI_HOME" "$NUGET_PACKAGES" "$AZURE_CONFIG_DIR" "$GH_CONFIG_DIR" "$XDG_STATE_HOME" "$TF_PLUGIN_CACHE_DIR"
echo "== in place:"
want dotnet && echo "   dotnet $("$TOOLS/dotnet/dotnet" --version)"
want tf && echo "   $("$TOOLS/terraform/terraform" version | head -1)"
want gh && echo "   $("$TOOLS/gh/bin/gh" --version | head -1)"
want az && echo "   azure-cli $("$TOOLS/azure-cli/bin/python" -m pip show azure-cli | sed -n 's/^Version: //p')"
want os && echo "   openskill $("$TOOLS/openskill-ref/bin/python" -m pip show openskill | sed -n 's/^Version: //p')"
exit 0
