#!/usr/bin/env node
/**
 * Builds the Linux print agent packages (dist/linux/*.tar.gz).
 *
 *   npm run build:linux                       x64 and arm64 (Raspberry Pi 4/5, 64-bit OS)
 *   npm run build:linux -- --arch x64
 *   npm run build:linux -- --arch x64,arm64,armv7l --node 22
 *
 * On Windows / macOS (or with --docker) each package is built inside the
 * official Docker "node" image for that CPU, so Docker Desktop must be running.
 * Other CPUs than the host's run under emulation (slower, but no setup needed
 * with Docker Desktop). On Linux, the host's own CPU is built directly with
 * installer/linux/build.sh when Docker is not asked for.
 */
const path = require("path");
const fs = require("fs");
const { spawnSync } = require("child_process");

const root = path.join(__dirname, "..");
const outDir = path.join(root, "dist", "linux");

const PLATFORMS = { x64: "linux/amd64", arm64: "linux/arm64", armv7l: "linux/arm/v7" };
const HOST_ARCH = { x64: "x64", arm64: "arm64", arm: "armv7l" }[process.arch];

function parseArgs(argv) {
  const args = { arch: "x64,arm64", node: "22", docker: false };
  for (let i = 0; i < argv.length; i++) {
    const [key, inline] = argv[i].replace(/^--/, "").split("=");
    if (key === "docker") args.docker = true;
    else if (key in args) args[key] = inline ?? argv[++i];
  }
  return args;
}

function run(cmd, cmdArgs, options = {}) {
  console.log(`$ ${cmd} ${cmdArgs.join(" ")}`);
  const r = spawnSync(cmd, cmdArgs, { stdio: "inherit", ...options });
  if (r.error) throw r.error;
  if (r.status !== 0) throw new Error(`${cmd} exited with code ${r.status}`);
}

function buildInDocker(arch, nodeMajor) {
  const image = `node:${nodeMajor}-bookworm-slim`;
  // Copy the sources into the container, so its npm install never touches this
  // folder's node_modules (esbuild ships a different binary per OS).
  const script = [
    "set -e",
    "mkdir -p /work",
    "cp -r /src/package.json /src/package-lock.json /src/src /src/installer /work/",
    "bash /work/installer/linux/build.sh",
  ].join(" && ");
  const env = [];
  if (process.getuid) env.push("-e", `HOST_UID=${process.getuid()}`, "-e", `HOST_GID=${process.getgid()}`);
  run("docker", [
    "run", "--rm",
    "--platform", PLATFORMS[arch],
    "-v", `${root}:/src:ro`,
    "-v", `${outDir}:/out`,
    "-e", "OUT_DIR=/out",
    ...env,
    image,
    "bash", "-c", script,
  ]);
}

function main() {
  const args = parseArgs(process.argv.slice(2));
  const arches = String(args.arch).split(",").map((a) => a.trim()).filter(Boolean);
  for (const arch of arches) {
    if (!PLATFORMS[arch]) throw new Error(`Unknown --arch "${arch}". Use: ${Object.keys(PLATFORMS).join(", ")}`);
  }
  fs.mkdirSync(outDir, { recursive: true });

  const failed = [];
  for (const arch of arches) {
    console.log(`\n=== Linux ${arch} ===`);
    try {
      if (process.platform === "linux" && !args.docker && arch === HOST_ARCH) {
        run("bash", [path.join(root, "installer", "linux", "build.sh")], { cwd: root });
      } else {
        buildInDocker(arch, args.node);
      }
    } catch (err) {
      console.error(`Linux ${arch} build failed: ${err.message}`);
      failed.push(arch);
    }
  }

  const built = fs.readdirSync(outDir).filter((f) => f.endsWith(".tar.gz"));
  console.log(`\nPackages in ${path.relative(root, outDir)}:`);
  for (const f of built) console.log(`  ${f}  (${(fs.statSync(path.join(outDir, f)).size / 1048576).toFixed(1)} MB)`);
  if (failed.length) {
    console.error(`\nFailed: ${failed.join(", ")}. Is Docker running?`);
    process.exit(1);
  }
}

try {
  main();
} catch (err) {
  console.error(err.message);
  process.exit(1);
}
