#!/usr/bin/env bash
# Builds the Linux print agent for the CPU of the machine (or container) it runs on:
#   dist/linux/restro-print-agent-<version>-linux-<arch>.tar.gz
# containing one executable with Node.js built in, plus install.sh / uninstall.sh.
#
# Needs Linux with Node.js 20+ (the executable bundles this Node runtime, so
# use an official nodejs.org / Docker "node" build: they run on glibc 2.28+).
# From Windows or macOS use `npm run build:linux`, which runs this in Docker.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${OUT_DIR:-$ROOT/dist/linux}"
cd "$ROOT"

version="$(node -p "require('./package.json').version")"
node_major="$(node -p "process.versions.node.split('.')[0]")"
case "$(node -p process.arch)" in
  x64) arch=x64 ;;
  arm64) arch=arm64 ;;
  arm) arch=armv7l ;;
  *) echo "Unsupported CPU: $(node -p process.arch)" >&2; exit 1 ;;
esac
if [ "$node_major" -lt 20 ]; then
  echo "Node.js 20 or newer is required to build (found $(node -v))." >&2
  exit 1
fi

step() { printf '==> %s\n' "$*"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pkg="restro-print-agent-$version-linux-$arch"
stage="$work/$pkg"
mkdir -p "$stage" "$OUT"

step "Installing build dependencies"
npm ci --no-audit --no-fund --loglevel=error

step "Bundling agent into one file"
# ws (used by socket.io-client) optionally loads these native add-ons and works without them.
npx esbuild src/index.js --bundle --platform=node "--target=node$node_major" --format=cjs \
  --outfile="$work/agent.cjs" --external:bufferutil --external:utf-8-validate --log-level=warning

step "Creating Node single-executable blob"
cat > "$work/sea-config.json" <<EOF
{ "main": "$work/agent.cjs", "output": "$work/sea-prep.blob", "disableExperimentalSEAWarning": true }
EOF
node --experimental-sea-config "$work/sea-config.json"

step "Building restro-print-agent ($arch)"
cp "$(command -v node)" "$stage/restro-print-agent"
chmod 755 "$stage/restro-print-agent"
npx postject "$stage/restro-print-agent" NODE_SEA_BLOB "$work/sea-prep.blob" \
  --sentinel-fuse NODE_SEA_FUSE_fce680ab2cc467b6e072b8b5df1996b2 >/dev/null

step "Checking the executable runs"
reported="$("$stage/restro-print-agent" --version)"
if [ "$reported" != "$version" ]; then
  echo "restro-print-agent --version printed '$reported', expected '$version'." >&2
  exit 1
fi

step "Packaging"
for f in install.sh uninstall.sh restro-print-agent.service README.txt; do
  # Strip CR in case the files were checked out on Windows.
  sed 's/\r$//' "installer/linux/$f" > "$stage/$f"
done
chmod 755 "$stage/install.sh" "$stage/uninstall.sh"
chmod 644 "$stage/restro-print-agent.service" "$stage/README.txt"
echo "$version" > "$stage/VERSION"

tar -czf "$OUT/$pkg.tar.gz" -C "$work" "$pkg"
(cd "$OUT" && sha256sum "$pkg.tar.gz" > "$pkg.tar.gz.sha256")
if [ -n "${HOST_UID:-}" ]; then chown "$HOST_UID:${HOST_GID:-$HOST_UID}" "$OUT/$pkg.tar.gz" "$OUT/$pkg.tar.gz.sha256" 2>/dev/null || true; fi

size="$(du -h "$OUT/$pkg.tar.gz" | cut -f1)"
echo "Done: $OUT/$pkg.tar.gz ($size)"
