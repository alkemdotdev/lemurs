#!/usr/bin/env bash
# Build in the checkout. Nothing in this script changes the user's rustup settings.
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$PWD/.local/wasm"
mkdir -p "$cache"
target=wasm32-unknown-unknown
rust=1.99.1
bindgen=0.2.131

# Check cached archives too. Hashes come from the rustup archive and the
# wasm-bindgen GitHub release asset digests for the versions above.
fetch() {
    local url="$1" expected="$2" file="$3"
    if [[ ! -f "$file" ]]; then
        curl -fsSL --retry 3 "$url" -o "$file.$$.tmp"
        mv "$file.$$.tmp" "$file"
    fi
    local actual
    actual=$(node --input-type=module - "$file" <<'JS'
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
console.log(createHash('sha256').update(readFileSync(process.argv[2])).digest('hex'));
JS
    )
    if [[ "$actual" != "$expected" ]]; then
        echo "SHA-256 mismatch for $url" >&2
        exit 1
    fi
}

# Prefer the repository toolchain if it already includes the requested target.
# A clean Linux Pages build may have neither rustup nor the WebAssembly stdlib.
has_target() {
    rustup run "$1" rustc -V 2>/dev/null | grep -Fq "rustc $rust " &&
        rustup target list --toolchain "$1" --installed | grep -qx "$target"
}
if has_target stable; then
    toolchain=stable
elif has_target "$rust"; then
    toolchain="$rust"
elif [[ "$(uname -sm)" == 'Linux x86_64' ]]; then
    export RUSTUP_HOME="$cache/rustup" CARGO_HOME="$cache/cargo"
    export PATH="$CARGO_HOME/bin:$PATH"
    if [[ ! -x "$CARGO_HOME/bin/rustup" ]] || ! has_target "$rust"; then
        fetch https://static.rust-lang.org/rustup/archive/1.29.4/x86_64-unknown-linux-gnu/rustup-init \
            dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13 "$cache/rustup-init"
        chmod +x "$cache/rustup-init"
        "$cache/rustup-init" -y --no-modify-path --profile minimal --default-toolchain "$rust" --target "$target"
    fi
    toolchain="$rust"
else
    echo "Install Rust $rust with $target through rustup." >&2
    exit 1
fi

# A shared target directory can reuse an adapter from another worktree.
export CARGO_TARGET_DIR="$cache/target"
# Export the same validated, repository-relative catalog as "lemurs list --json".
# Pages only needs the workspace reader here. Keep the last good file on failure.
registry=site/src/generated/registry.json
mkdir -p "$(dirname "$registry")"
rustup run "$toolchain" cargo run --quiet --locked -p lemurs-workspace --bin lemurs-registry > "$registry.$$.tmp"
mv "$registry.$$.tmp" "$registry"
# Extract the public Rust API while Cargo still targets the native host.
RUSTUP_TOOLCHAIN="$toolchain" node site/scripts/rust-api.ts
# Rust's standard library paths include the host and toolchain alias. The last
# matching remap wins, so the specific sysroot must follow the parent directories.
sysroot=$(rustup run "$toolchain" rustc --print sysroot)
export CARGO_ENCODED_RUSTFLAGS
printf -v CARGO_ENCODED_RUSTFLAGS '%s\037%s\037%s\037%s\037%s' \
    "--remap-path-prefix=$PWD=/project" \
    "--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo" \
    "--remap-path-prefix=${RUSTUP_HOME:-$HOME/.rustup}=/rustup" \
    "--remap-path-prefix=$CARGO_TARGET_DIR=/target" \
    "--remap-path-prefix=$sysroot=/rust-sysroot"
rustup run "$toolchain" cargo build --locked --release --target "$target" -p lemurs-nes-debugger
module="$CARGO_TARGET_DIR/$target/release/lemurs_nes_debugger.wasm"
out=site/src/lib/nes/generated
if command -v wasm-bindgen >/dev/null && [[ "$(wasm-bindgen --version)" == "wasm-bindgen $bindgen" ]]; then
    cli=wasm-bindgen
else
    case "$(uname -sm)" in
        "Darwin arm64") host=aarch64-apple-darwin; sha=b3aa94863df5fda275ba85dd57b3efbe594adf3112d2c21b869d6621da964c0a ;;
        "Darwin x86_64") host=x86_64-apple-darwin; sha=562673e35c0bb5932bcf1ee24596156ad6a4e061f6e8661aea9ad93751626dcf ;;
        "Linux x86_64") host=x86_64-unknown-linux-musl; sha=98086fb6ceb07d67906c476c7d1ea86fa1a0c6b8ccf5d1023acdaf7088fec862 ;;
        "Linux aarch64") host=aarch64-unknown-linux-gnu; sha=53f98cf62011e94bf073516921f15e48498a153677959921280a075797ca4709 ;;
        *) echo "Install wasm-bindgen-cli $bindgen for your platform." >&2; exit 1 ;;
    esac
    package="wasm-bindgen-$bindgen-$host"
    fetch "https://github.com/wasm-bindgen/wasm-bindgen/releases/download/$bindgen/$package.tar.gz" "$sha" "$cache/$package.tar.gz"
    cli="$cache/$package/wasm-bindgen"
    mkdir -p "$cache/$package"
    tar -xOzf "$cache/$package.tar.gz" "$package/wasm-bindgen" > "$cli.$$.tmp"
    chmod +x "$cli.$$.tmp"
    mv "$cli.$$.tmp" "$cli"
fi
"$cli" --target web --out-dir "$out" --out-name debugger "$module"

# Public archives are produced after a successful push check, often later
# than the Pages deployment. Keep local and CI builds reproducible offline.
history=site/src/generated/benchmark-history.json
cp site/src/lib/benchmark-history.json "$history"
if [[ "${CF_PAGES:-}" == 1 && "${CF_PAGES_BRANCH:-}" == main && "${npm_lifecycle_event:-}" == prebuild ]]; then
    if timeout 12s python3 infra/benchmark_history.py --refresh --seconds 9 > "$history.$$.tmp"; then
        mv "$history.$$.tmp" "$history"
    else
        rm -f "$history.$$.tmp"
        echo "Benchmark refresh unavailable. Using the bundled history." >&2
    fi
fi
