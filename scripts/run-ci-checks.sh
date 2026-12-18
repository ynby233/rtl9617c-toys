#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Fast lightweight static & hygiene CI suite for rtl9617c-toys.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UCODE_SHA="dcfb42fce160eba72cb351875cf3380d6c00270e"
BUILD_UCODE=0
for arg in "$@"; do
	case "$arg" in
	--build-ucode) BUILD_UCODE=1 ;;
	-h|--help)
		echo "Usage: $0 [--build-ucode]"
		echo "  --build-ucode  Build pinned host ucode ($UCODE_SHA) if not on PATH"
		exit 0
		;;
	*)
		echo "Unknown option: $arg" >&2
		exit 2
		;;
	esac
done

TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT

echo "=== [1/5] Shell scripts (sh -n / bash -n) & uci-defaults /bin/sh gate ==="
sh_count=0
bash_count=0
while IFS= read -r -d '' f; do
	shebang="$(head -n 1 "$f")"
	if printf '%s\n' "$shebang" | grep -Eq '^#![[:space:]]*(/(usr/)?bin/(env[[:space:]]+)?)bash([[:space:]]|$)'; then
		bash -n "$f"
		bash_count=$((bash_count + 1))
	elif printf '%s\n' "$shebang" | grep -Eq '^#![[:space:]]*(/(usr/)?bin/(env[[:space:]]+)?)(sh|ash|dash)([[:space:]]|$)'; then
		sh -n "$f"
		sh_count=$((sh_count + 1))
	elif [[ "$shebang" != '#!'* ]] && { [[ "$f" == *.sh ]] || [[ "$f" == *.init ]] || [[ "$f" == */init.d/* ]] || [[ "$f" == */hotplug.d/* ]]; }; then
		sh -n "$f"
		sh_count=$((sh_count + 1))
	fi
done < <(find "$ROOT" -type f ! -path '*/.git/*' \
	\( -name '*.sh' -o -name '*.init' -o -path '*/init.d/*' -o -path '*/hotplug.d/*' -o -path '*/uci-defaults/*' -o -path '*/usr/libexec/*' -o -path '*/usr/sbin/*' -o -path '*/usr/bin/*' \) \
	-print0)

uci_def_count=0
while IFS= read -r -d '' f; do
	if ! head -n 1 "$f" | grep -q '^#!/bin/sh'; then
		echo "FAIL: uci-defaults script must start with #!/bin/sh: ${f#"$ROOT"/}" >&2
		exit 1
	fi
	sh -n "$f"
	uci_def_count=$((uci_def_count + 1))
done < <(find "$ROOT" -type f -path '*/uci-defaults/*' ! -path '*/.git/*' -print0)
echo "Shell scripts checked: sh=$sh_count, bash=$bash_count, uci-defaults=$uci_def_count (0 errors)"

echo "=== [2/5] JavaScript syntax (node --check) ==="
js_files=()
while IFS= read -r -d '' js; do
	js_files+=("$js")
done < <(find "$ROOT" -type f -name '*.js' ! -path '*/.git/*' -print0 | sort -z)

if [ "${#js_files[@]}" -gt 0 ]; then
	if command -v node >/dev/null 2>&1; then
		for js in "${js_files[@]}"; do
			node --check "$js"
		done
		echo "JS files checked with node --check: ${#js_files[@]} (0 errors)"
	elif [ "${CI:-}" = "true" ]; then
		echo "FAIL: node is required in CI to validate JS syntax" >&2
		exit 1
	else
		echo "node not installed on host; skipping node --check (${#js_files[@]} files)"
	fi
else
	echo "JS files checked: 0"
fi

echo "=== [3/5] ucode syntax check (ucode -c) ==="
uc_files=()
while IFS= read -r -d '' f; do
	if [[ "$f" == *.uc ]] || [[ "$f" == */rpcd/ucode/* ]] || head -n 1 "$f" | grep -q '^#!.*ucode'; then
		uc_files+=("$f")
	fi
done < <(find "$ROOT" -type f ! -path '*/.git/*' -print0 | sort -z)

if [ "${#uc_files[@]}" -gt 0 ]; then
	UCODE_BIN="${UCODE_BIN:-$(command -v ucode || true)}"
	UCODE_SO_ARGS=()
	if [ -z "$UCODE_BIN" ] && [ "$BUILD_UCODE" = "1" ]; then
		echo "Building pinned host ucode ($UCODE_SHA)..."
		git init -q "$TMPD/ucode"
		git -C "$TMPD/ucode" fetch --depth=1 https://github.com/ucode-lang/ucode.git "$UCODE_SHA"
		git -C "$TMPD/ucode" checkout -q FETCH_HEAD
		cmake -S "$TMPD/ucode" -B "$TMPD/ucode-build" \
			-DFS_SUPPORT=ON -DMATH_SUPPORT=ON \
			-DDEBUG_SUPPORT=OFF -DIO_SUPPORT=OFF -DNETADDR_SUPPORT=OFF \
			-DFFI_SUPPORT=OFF -DUBUS_SUPPORT=OFF -DUCI_SUPPORT=OFF \
			-DRTNL_SUPPORT=OFF -DNL80211_SUPPORT=OFF -DRESOLV_SUPPORT=OFF \
			-DSTRUCT_SUPPORT=OFF -DULOOP_SUPPORT=OFF -DLOG_SUPPORT=OFF \
			-DSOCKET_SUPPORT=OFF -DSERIAL_SUPPORT=OFF -DZLIB_SUPPORT=OFF \
			-DDIGEST_SUPPORT=OFF -DDIGEST_SUPPORT_EXTENDED=OFF
		cmake --build "$TMPD/ucode-build" -j"$(nproc)"
		UCODE_BIN="$TMPD/ucode-build/ucode"
		UCODE_SO_ARGS=(-L "$TMPD/ucode-build/*.so")
	fi
	if [ -z "$UCODE_BIN" ]; then
		echo "ERROR: ucode not found (set UCODE_BIN=/path/to/ucode or pass --build-ucode)" >&2
		exit 1
	fi
	mkdir -p "$TMPD/ucode-stubs"
	printf 'export function cursor() { return null; }\n' > "$TMPD/ucode-stubs/uci.uc"
	printf 'export function connect() { return null; }\n' > "$TMPD/ucode-stubs/ubus.uc"

	for f in "${uc_files[@]}"; do
		rel="${f#"$ROOT"/}"
		pkg_root="$ROOT/${rel%%/*}"
		pkg_l_args=("${UCODE_SO_ARGS[@]}" -L "$TMPD/ucode-stubs/*.uc")
		[ -d "$pkg_root/root/usr/share/ucode" ] && pkg_l_args+=(-L "$pkg_root/root/usr/share/ucode/*.uc")
		[ -d "$pkg_root/files/usr/share/ucode" ] && pkg_l_args+=(-L "$pkg_root/files/usr/share/ucode/*.uc")
		if [[ "$f" == */usr/share/ucode/*.uc ]]; then
			"$UCODE_BIN" "${pkg_l_args[@]}" -cmodule -o "$TMPD/uc.out" "$f"
		else
			"$UCODE_BIN" "${pkg_l_args[@]}" -c -o "$TMPD/uc.out" "$f"
		fi
	done
	echo "ucode files syntax-checked: ${#uc_files[@]} (0 errors)"

	uc_test_count=0
	while IFS= read -r -d '' t; do
		rel="${t#"$ROOT"/}"
		pkg_root="$ROOT/${rel%%/*}"
		pkg_l_args=("${UCODE_SO_ARGS[@]}" -L "$TMPD/ucode-stubs/*.uc")
		[ -d "$pkg_root/root/usr/share/ucode" ] && pkg_l_args+=(-L "$pkg_root/root/usr/share/ucode/*.uc")
		[ -d "$pkg_root/files/usr/share/ucode" ] && pkg_l_args+=(-L "$pkg_root/files/usr/share/ucode/*.uc")
		"$UCODE_BIN" "${pkg_l_args[@]}" "$t"
		uc_test_count=$((uc_test_count + 1))
	done < <(find "$ROOT" -type f -path '*/tests/test_*.uc' ! -path '*/.git/*' -print0 | sort -z)
	echo "ucode unit test suites run: $uc_test_count (0 errors)"
else
	echo "ucode files checked: 0"
fi

echo "=== [4/5] JSON validity & PO catalog checks ==="
po_count=0
while IFS= read -r -d '' po; do
	msgfmt -c -o /dev/null "$po"
	po_count=$((po_count + 1))
done < <(find "$ROOT" -type f -name '*.po' ! -path '*/.git/*' -print0)

ROOT="$ROOT" python3 - <<'PY'
import glob, json, os, sys

root = os.environ["ROOT"]
json_files = [
    p for p in glob.glob(os.path.join(root, "**", "*.json"), recursive=True)
    if "/.git/" not in p
]
for p in json_files:
    with open(p, encoding="utf-8") as f:
        json.load(f)
print(f"JSON files validated: {len(json_files)} (0 errors)")

# Guard against overwriting upstream-owned LuCI/system files
forbidden_suffixes = (
    "/view/status/include/10_system.js",
    "/view/status/include/40_dhcp.js",
    "/rpcd/acl.d/luci-mod-status-index.json",
    "/etc/config/network",
    "/etc/config/firewall",
    "/etc/config/dhcp",
    "/etc/config/omcproxy",
)
violations = []
for dirpath, dirnames, filenames in os.walk(root):
    if "/.git" in dirpath:
        continue
    for fn in filenames:
        full = os.path.join(dirpath, fn).replace("\\", "/")
        rel = os.path.relpath(full, root).replace("\\", "/")
        for suf in forbidden_suffixes:
            if ("/" + rel).endswith(suf):
                violations.append(f"{rel} (conflicts with upstream {suf})")
if violations:
    print("FAIL: upstream file-conflict guard triggered:", file=sys.stderr)
    for v in violations:
        print("  " + v, file=sys.stderr)
    sys.exit(1)
print("Upstream zero-conflict guard: PASS")

# Guard against OpenWrt include/scan.mk silently skipping luci.mk packages
# that omit the '# call BuildPackage - OpenWrt buildroot signature' line.
import re
scan_re = re.compile(r"call (?:Build/DefaultTargets|BuildPackage|BuildContainer|BuildCompose|KernelPackage)")
scan_missing = []
scan_checked = 0
for mk in sorted(glob.glob(os.path.join(root, "**", "Makefile"), recursive=True)):
    if "/.git/" in mk:
        continue
    txt = open(mk, encoding="utf-8", errors="replace").read()
    if "rules.mk" not in txt:
        continue
    scan_checked += 1
    if not scan_re.search(txt):
        scan_missing.append(os.path.relpath(mk, root))
if scan_missing:
    print("FAIL: OpenWrt scan.mk buildroot signature missing:", file=sys.stderr)
    for m in scan_missing:
        print(f"  {m} (add '# call BuildPackage - OpenWrt buildroot signature' after luci.mk)", file=sys.stderr)
    sys.exit(1)
print(f"OpenWrt scan.mk signature check across {scan_checked} package Makefiles: PASS")
PY
echo "PO catalogs validated with msgfmt -c: $po_count (0 errors)"

echo "=== [5/5] Binary/artifact hygiene ==="
bad_bins="$(git -C "$ROOT" ls-files '*.ko' '*.o' '*.apk' '*.ipk' '*.bin' '*.elf' '*.so' '*.a' '*.lmo' '*.out' || true)"
if [ -n "$bad_bins" ]; then
	echo "FAIL: tracked build artifacts found:" >&2
	echo "$bad_bins" >&2
	exit 1
fi
echo "Binary/artifact hygiene: PASS"

echo "=== ALL rtl9617c-toys CI CHECKS PASSED ==="
