#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# End-to-end tests for nightcoop-install.sh against a synthetic Steam installation.
# Needs only bash, python3 and coreutils; no Steam, Wine or network access.
#
#   tests/run-tests.sh            run everything (most of an hour)
#   tests/run-tests.sh --quick    only the helpers' tests, in seconds, without the installs (the package's check())
#   KEEP=1 tests/run-tests.sh     keep the temporary folder for inspection

# Assertions are single-quoted strings evaluated by expect(), so variables used only
# inside them look unused to shellcheck.
# shellcheck disable=SC2016,SC2034

set -uo pipefail
QUICK=0
case "${1:-}" in --quick) QUICK=1 ;; "") ;; *) echo "usage: $0 [--quick]" >&2; exit 2 ;; esac
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../nightcoop-install.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/nightcoop-tests.XXXXXX")"
if [ "${KEEP:-0}" = 1 ]; then echo "test folder: $T"; else trap 'rm -rf "$T"' EXIT; fi
FIX="$T/fix"
PASS=0 FAILED=0

pass() { PASS=$((PASS + 1)); printf '  \033[32mpass\033[0m %s\n' "$1"; }
flunk() { FAILED=$((FAILED + 1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/       /' | tail -n 25; }
expect() { if eval "$2"; then pass "$1"; else flunk "$1" "${3:-}"; fi; }   # expect <name> <shell test> [context]
section() { printf '\n\033[1m%s\033[0m\n' "$*"; }

python3 -I "$HERE/mkfixtures.py" archives "$FIX" || { echo "fixture generation failed"; exit 1; }

# The script under test, pointed at local fixtures instead of the network.
NI="$T/nightcoop-install.sh"
sed -e "s#^NIGHTCOOP_SITE=.*#NIGHTCOOP_SITE=\"file://$FIX/site\"#" \
    -e "s#^RED4EXT_VER=.*#RED4EXT_VER=\"1.32.3\"#" \
    -e "s#^RED4EXT_URL=.*#RED4EXT_URL=\"file://$FIX/red4ext-1.32.3.zip\"#" \
    -e "s#^RED4EXT_SHA=.*#RED4EXT_SHA=\"$(cat "$FIX/red4ext.sha256")\"#" \
    -e "s#^VCREDIST_URLS=.*#VCREDIST_URLS=(\"file://$FIX/site/vc_redist.x64.exe\")#" \
    -e "s#^NEXUS_API=.*#NEXUS_API=\"file://$FIX/nexusapi\"#" "$SCRIPT" |
    awk -v table="$FIX/addon-sets.txt" '   # the add-on sets from the fixtures
        /^# >>> add-on sets/ { print; print "ADDON_SETS=\""; while ((getline line < table) > 0) print line; print "\""; skip = 1; next }
        /^# <<< add-on sets/ { skip = 0 }
        !skip' > "$NI"
chmod +x "$NI"
for os in steamos:SteamOS cachyos:CachyOS arch:Arch; do
    printf 'NAME="%s"\nPRETTY_NAME="%s"\nID=%s\nID_LIKE=arch\n' "${os#*:}" "${os#*:}" "${os%%:*}" > "$T/os-${os%%:*}"
done

# Stand-ins for the programs the launch wrappers need, found on NIGHTCOOP_TOOL_PATH instead of
# PATH, so that whatever this machine has installed does not count.
tools() {   # tools <dir> <name>...
    local d="$1" n; shift; mkdir -p "$d"
    for n in "$@"; do printf '#!/bin/sh\nexit 0\n' > "$d/$n"; chmod +x "$d/$n"; done
}
tools "$T/tools-none"
tools "$T/tools-cachy" game-performance powerprofilesctl mangohud
tools "$T/tools-gp" game-performance                        # as cachyos-settings up to 1.4.1 ships it: powerprofilesctl only
tools "$T/tools-tlp-old" game-performance tlpctl
gpnew() {   # gpnew <dir> <name>...: the game-performance of cachyos-settings 1.4.2 and later, which knows tlpctl too
    tools "$@"; printf '#!/bin/sh\n# powerprofilesctl, or else tlpctl\nexit 0\n' > "$1/game-performance"; chmod +x "$1/game-performance"
}
gpnew "$T/tools-gp-new"
gpnew "$T/tools-tlp" tlpctl
tools "$T/tools-deck" mangohud powerprofilesctl
fpstub() {   # fpstub <dir> <branch>: Flatpak's command, Steam on the 26.08 runtime, MangoHud's extension for <branch>
    cat > "$1/flatpak" <<EOF
#!/bin/sh
case "\$*" in
    "info --show-runtime com.valvesoftware.Steam") echo org.freedesktop.Platform/x86_64/26.08 ;;
    "info org.freedesktop.Platform.VulkanLayer.MangoHud"|"info org.freedesktop.Platform.VulkanLayer.MangoHud//$2") echo MangoHud ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "$1/flatpak"
}
# Flatpak Steam with MangoHud's extension for its runtime, or only the one for 25.08; and the
# host's game-performance, which Flatpak Steam cannot run
tools "$T/tools-fp" game-performance powerprofilesctl; fpstub "$T/tools-fp" 26.08
tools "$T/tools-fp-nomh"; fpstub "$T/tools-fp-nomh" 25.08

# The script has the drives write everything out at each step; here that would wait for whatever else this machine still has to
# write. The tests of cut-off installs look at the order of those steps, and run once with the real program.
tools "$T/no-sync" sync; SYNC="$(command -v sync)"; PATH="$T/no-sync:$PATH"

H="" OSR="$T/os-steamos" OUT="" TOOLS="$T/tools-none" RUNENV=() RUNAS=()
run() {   # run <args...> : output in $OUT, status in $RC (RUNENV: more variables for it, NAME=value each;
          # RUNAS: a command to run it under)
    OUT="$(${RUNAS[@]+"${RUNAS[@]}"} env -i PATH="$PATH" HOME="$H" LANG=C.UTF-8 DISPLAY=:0 NIGHTCOOP_ALLOW_ROOT=1 \
           NIGHTCOOP_OS_RELEASE="$OSR" NIGHTCOOP_TOOL_PATH="$TOOLS" ${RUNENV[@]+"${RUNENV[@]}"} bash "$NI" "$@" 2>&1)"; RC=$?
}
hp() { bash "$SCRIPT" __py "$@"; }
newworld() {   # newworld <name> <layout> [options for mkfixtures.py world]
    H="$T/$1" TOOLS="$T/tools-none"; python3 -I "$HERE/mkfixtures.py" world "$H" "$FIX" "${@:2}"
    if [ "$2" = flatpak ]; then STEAM="$H/.var/app/com.valvesoftware.Steam/.local/share/Steam"; LIB="$STEAM"
    else STEAM="$H/.local/share/Steam"; LIB="$H/sdcard"; fi
    G="$LIB/steamapps/common/Cyberpunk 2077"
    PFX="$LIB/steamapps/compatdata/1091500/pfx"
    LC="$STEAM/userdata/12345/config/localconfig.vdf"
}
snapshot() { (cd "$1" && find . -print | sort && find . -type f -print0 | sort -z | xargs -0 sha256sum); }
ini() { awk -v s="[$2]" -v k="$3" '$0 == s { on = 1; next } /^\[/ { on = 0 } on && $1 == k { print $3 }' "$1"; }   # ini <file> <section> <key>
js() { python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(" ".join(json.dumps(d.get(k)) for k in sys.argv[2:]))' "$@"; }   # js <file> <key>...
camei() { local f; f="$(hp findci "$G" "$1" 2>/dev/null)" && grep -q -a -F -- "$2" "$f"; }   # camei <file> <part of a download's name>: came from it (path without case)
fromzips() { grep -r -h -o -a ' from [^"]*\.zip' "$G" 2>/dev/null | sed 's/^ from //' | sort -u; }   # the downloads the game folder's files came from
launch_opts() { sed -n 's/.*"LaunchOptions"[[:space:]]*"\(.*\)"$/\1/p' "$LC"; }
set_lo() { sed -i "s|\"LaunchOptions\"\([[:space:]]*\)\".*\"\$|\"LaunchOptions\"\1\"$1\"|" "$LC"; }   # a value without quotes
REG_KEY='Software\Wine\AppDefaults\Cyberpunk2077.exe\DllOverrides'

tool() { hp ct-get "$STEAM" 1091500 | cut -d$'\x1f' -f1; }
newest_backup() { find "$H/.local/share/nightcoop-linux/backups" -mindepth 1 -maxdepth 1 -type d | sort | tail -n1 | sed "s,$,/,"; }

# ---------------------------------------------------------------- helpers ----
section "Launch options: the script writes the whole line"
lo() { hp lo-merge "$1" "${3:-winmm}" "${4:-}" "${5:-}" | cut -d$'\x1f' -f"$2"; }   # lo <line> <field> [dlls] [args] [wrappers]
expect "empty"                       '[ "$(lo "" 2)" = "WINEDLLOVERRIDES=\"winmm=n,b\" %command%" ]'
expect "with the game arguments it adds" '[ "$(lo "" 2 winmm --launcher-skip)" = "WINEDLLOVERRIDES=\"winmm=n,b\" %command% --launcher-skip" ]'
expect "everything else is replaced: other overrides, variables, wrappers and arguments" '[ "$(lo "WINEDLLOVERRIDES=\"dxgi=n,b\" DXVK_HUD=fps gamemoderun %command% -skipStartScreen" 2 winmm --launcher-skip)" = "WINEDLLOVERRIDES=\"winmm=n,b\" %command% --launcher-skip" ]'
expect "Cyber Engine Tweaks loader joins" '[ "$(lo "WINEDLLOVERRIDES=\"winmm=n,b\" %command%" 2 winmm,version)" = "WINEDLLOVERRIDES=\"winmm,version=n,b\" %command%" ]'
expect "MANGOHUD=1 after the overrides, game-performance right before %command%" '[ "$(lo "prime-run %command%" 2 winmm --launcher-skip +game-performance,+mangohud)" = "WINEDLLOVERRIDES=\"winmm=n,b\" MANGOHUD=1 game-performance %command% --launcher-skip" ]'
expect "unwished, they are left out (the mangohud wrapper and its --dlsym too)" '[ "$(lo "MANGOHUD=1 mangohud --dlsym game-performance %command%" 2 winmm "" -game-performance,-mangohud)" = "WINEDLLOVERRIDES=\"winmm=n,b\" %command%" ]'
expect "the line the script writes is ok" '[ "$(lo "WINEDLLOVERRIDES=\"winmm=n,b\" game-performance %command% --launcher-skip" 1 winmm --launcher-skip +game-performance)" = ok ]'
expect "anything more is not" '[ "$(lo "WINEDLLOVERRIDES=\"winmm=n,b\" gamemoderun %command% --launcher-skip" 1 winmm --launcher-skip)" = missing ]'
expect "nor anything less" '[ "$(lo "WINEDLLOVERRIDES=\"winmm=n,b\" %command%" 1 winmm --launcher-skip)" = missing ]'
expect "an override after %command% is broken" '[ "$(lo "%command% WINEDLLOVERRIDES=winmm=n,b" 1)" = broken ]'
expect "REDmod: -modded after the other game arguments, and the line with it is ok" '[ "$(lo "gamemoderun %command%" 2 winmm "--launcher-skip -modded")" = "WINEDLLOVERRIDES=\"winmm=n,b\" %command% --launcher-skip -modded" ] && [ "$(lo "WINEDLLOVERRIDES=\"winmm=n,b\" %command% --launcher-skip -modded" 1 winmm "--launcher-skip -modded")" = ok ]'
expect "what a line runs: wrappers before %command%, not game arguments or variables" '[ "$(hp lo-uses "MANGOHUD=1 TOOL=/opt/x/game-performance gamescope -- %command% game-performance")" = "MANGOHUD=1 gamescope" ]'
expect "a quoted value is one word" '[ "$(hp lo-uses "DXVK_HUD=\"fps,  game-performance\" mangohud --dlsym %command%")" = mangohud ]'

section "The fixtures' add-on table"
rows() { awk -v n="$2" 'NF == n { $NF = ""; if (n == 9) $(NF - 1) = ""; print }' "$1" | sort; }   # rows <file> <fields>: without source and SHA-256
expect "its GitHub rows are the installer's, but for their URL and SHA-256" '[ "$(rows "$FIX/addon-sets.txt" 9)" = "$(sed -n "/^ADDON_SETS=\"/,/^\"/p" "$SCRIPT" | rows /dev/stdin 9)" ] && [ "$(rows "$FIX/addon-sets.txt" 9 | wc -l)" = 9 ]'
expect "its Nexus rows are the installer's" '[ "$(awk "NF == 8" "$FIX/addon-sets.txt" | sort)" = "$(sed -n "/^ADDON_SETS=\"/,/^\"/p" "$SCRIPT" | awk "NF == 8 {\$1 = \$1; print}" | sort)" ]'

section "Release selection (releases.json, as nightcoop.net publishes it)"
pick() { hp pick "$FIX/site/releases.json" "$1" "https://nightcoop.net" "${2:-}" | tr '\037' '|'; }
expect "2.51 picks the 2.51 archive, for which the site names no RED4ext" '[[ "$(pick 2.51,2.51)" == "ok|0.2.0-beta|https://nightcoop.net/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.51.zip|"*"|2.51|164||1|0" ]]'
expect "2.5 picks the 2.5 archive"    '[[ "$(pick 2.5,2.5)" == "ok|0.2.0-beta|https://nightcoop.net/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.5.zip|"*"|2.5|164|1.31.0|1|0" ]]'
expect "2.31 picks the 2.31 archive"  '[[ "$(pick 2.31)" == "ok|0.2.0-beta|https://nightcoop.net/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.31.zip|"*"|2.31|164|1.30.0|1|0" ]]'
expect "unknown game falls back"      '[[ "$(pick 9.9)" == ok\|0.2.0-beta\|*\|0\|0 ]]'
expect "local archive identified"     '[[ "$(pick 2.51 "$(sha256sum "$FIX/site/dl/0.1.1-beta.2/NightCoop-0.1.1-beta.2.zip" | cut -d" " -f1)")" == match\|0.1.1-beta.2\|* ]]'
hp roots "$FIX" 2> "$T/pipe-err" | true; ST="${PIPESTATUS[0]}"
expect "the helper ends quietly, as failed, when its reader is gone" '[ "$ST" = 1 ] && [ ! -s "$T/pipe-err" ]' "$ST: $(cat "$T/pipe-err")"
expect "yanked build flagged"         '[[ "$(pick 2.51 "$(printf 2%.0s {1..64})")" == match\|0.1.0-beta.1\|*\|1 ]]'
expect "broken JSON reported"         '[[ "$(hp pick /dev/null 2.51 x)" == error* ]]'

section "Game versions and RED4ext pairing"
gv() { hp gamever "$FIX/pe/Cyberpunk2077-$1.exe" "${2:-}" | tr '\037' '|'; }   # gv <patch> [<file version>=<its patch>]
expect "2.51 build read as patch 2.51" '[ "$(gv 2.51)" = "2.51|2.51|3.0.88.65183" ]'
expect "a build whose patch is known goes by its file version, whatever its product version reads; any other by its product version" '[ "$(gv 2.5 3.0.88.46235=9.9)" = "9.9|2.5|3.0.88.46235" ] && [ "$(gv 2.5 3.0.88.65183=2.51)" = "2.5|2.5|3.0.88.46235" ]'
expect "2.5 build read as patch 2.5"   '[ "$(gv 2.5)" = "2.5|2.5|3.0.88.46235" ]'
expect "2.31 build read as patch 2.31" '[ "$(gv 2.31)" = "2.31|2.31|3.0.80.51928" ]'
R4T="$(sed -n 's/^RED4EXT_COMPAT="\(.*\)"/\1/p' "$SCRIPT")"
r4() { hp r4ok "$1" "$2" "$R4T"; }
expect "RED4ext 1.32 runs on 2.51"     'r4 1.32.3 3.0.88.65183'
expect "RED4ext 1.32 refuses 2.5"      '! r4 1.32.3 3.0.88.46235'
expect "RED4ext 1.31 does not run on 2.51" '! r4 1.31.1 3.0.88.65183'
expect "a newer RED4ext is trusted on 2.51" 'r4 1.33.0 3.0.88.65183'

section "Steam's compatibility tool setting (config.vdf)"
CV="$T/ctvdf"; mkdir -p "$CV/config"
printf '"InstallConfigStore"\n{\n\t"Software"\n\t{\n\t\t"Valve"\n\t\t{\n\t\t\t"Steam"\n\t\t\t{\n\t\t\t\t"X"\t\t"1"\n\t\t\t}\n\t\t}\n\t}\n}\n' > "$CV/config/config.vdf"
hp ct-set "$CV" 1091500 proton_experimental >/dev/null
expect "mapping created where none existed" '[ "$(hp ct-get "$CV" 1091500 | cut -d$'"'"'\x1f'"'"' -f1)" = proton_experimental ] && grep -q "\"priority\"[[:space:]]*\"250\"" "$CV/config/config.vdf"'
hp ct-set "$CV" 1091500 proton-cachyos-slr >/dev/null
expect "existing mapping replaced"     '[ "$(hp ct-get "$CV" 1091500 | cut -d$'"'"'\x1f'"'"' -f1)" = proton-cachyos-slr ] && [ "$(grep -c "\"1091500\"" "$CV/config/config.vdf")" = 1 ]'
expect "same value left alone"         '[ "$(hp ct-set "$CV" 1091500 proton-cachyos-slr)" = unchanged ]'
expect "other settings kept"           'grep -q "\"X\"" "$CV/config/config.vdf"'

section "Archive safety and versions"
expect "path traversal refused"       '! hp unzip "$FIX/evil.zip" "$T/evil" 2>/dev/null && [ ! -e "$T/escape.txt" ]'
expect "version compare pads"         'hp vge 1.31 1.31.0 && hp vge 14.51.36247.0 14.51 && ! hp vge 14.44.35211.0 14.51'
mkdir -p "$T/mg/a/r6/x" "$T/mg/b/r6/x"; printf 'a\n' > "$T/mg/a/r6/x/f.txt"; printf 'b\n' > "$T/mg/b/r6/x/f.txt"
hp merge "$T/mg/a" "$T/mg/stage"; hp merge "$T/mg/b" "$T/mg/stage"
expect "staging links each mod's files instead of copying them; a later mod's file replaces an earlier one's, which stays as it was" '[ "$(stat -c %i "$T/mg/stage/r6/x/f.txt")" = "$(stat -c %i "$T/mg/b/r6/x/f.txt")" ] && [ "$(cat "$T/mg/stage/r6/x/f.txt")" = b ] && [ "$(cat "$T/mg/a/r6/x/f.txt")" = a ]'
printf '[S]\nk = 1\n' > "$T/mg/mod.ini"; ln "$T/mg/mod.ini" "$T/mg/staged.ini"
hp cfg ini "$T/mg/staged.ini" "$T/mg/staged.ini" "S"$'\x1f'"k"$'\x1f'"2" >/dev/null
expect "a co-op setting written into a staged file replaces the file, and the mod's own copy it was linked to stays as it was" 'grep -qx "k = 2" "$T/mg/staged.ini" && grep -qx "k = 1" "$T/mg/mod.ini"'
expect "the size a zip unpacks to is read from its index; an unreadable one counts 0" '[ "$(hp zipsize "$FIX/nexus/No Intro Videos-533-0-5-1721546294.zip")" = 4 ] && [ "$(hp zipsize /dev/null)" = 0 ]'
R34Z="$FIX/round12/hycade r34-16570-1-12-1734939448.zip"; cp "$R34Z" "$T/r34-changed.zip"
printf '\xff' | dd of="$T/r34-changed.zip" bs=1 seek=100 conv=notrunc 2>/dev/null   # the same size, one byte changed
nverify() { NIGHTCOOP_NEXUS_KEY=x hp nexus-verify "file://$FIX/nexusapi" 3.7.0 16570 "$(cat "$FIX/nexusapi/no-md5-fid")" "$1" "$(stat -c %s "$1")" "$2" | tr '\037' '|'; }
R34SHA="$(sha256sum "$R34Z" | cut -c1-64)"
expect "a download Nexus Mods' MD5 index lacks is taken when its SHA-256 is the one Nexus Mods recorded for the upload; refused with another, none, or one byte changed" '[ "$(nverify "$R34Z" "$R34SHA")" = ok ] && [ "$(nverify "$R34Z" "$(printf "%064d" 0)")" = "bad|no file on Nexus Mods has its MD5" ] && [ "$(nverify "$R34Z" "")" = "bad|no file on Nexus Mods has its MD5" ] && [ "$(nverify "$T/r34-changed.zip" "$R34SHA")" = "bad|no file on Nexus Mods has its MD5" ]' "$(nverify "$R34Z" "$R34SHA")"
python3 -I -c '
import http.server
class H(http.server.BaseHTTPRequestHandler):   # every request answered as Cloudflare did on 11 November 2026
    def do_GET(self):
        self.send_response(525); self.end_headers(); self.wfile.write(b"error code: 525")
    def log_message(self, *a): pass
s = http.server.HTTPServer(("127.0.0.1", 0), H); print(s.server_address[1], flush=True); s.serve_forever()' > "$T/525.port" &
S525=$!; for _ in $(seq 100); do [ -s "$T/525.port" ] && break; sleep 0.1; done
NV525() { no_proxy=127.0.0.1 NO_PROXY=127.0.0.1 NIGHTCOOP_NEXUS_KEY=x hp nexus-verify "http://127.0.0.1:$(cat "$T/525.port")" 3.8.0 16570 1 "$R34Z" "$(stat -c %s "$R34Z")" "$1" | tr '\037' '|'; }
expect "a download with the SHA-256 Nexus Mods recorded for its upload needs no MD5 lookup, so it is taken while that lookup fails (500, 525); without one it cannot be checked then, and the fault is named as Nexus Mods'" '[ "$(NV525 "$R34SHA")" = ok ] && [ "$(NV525 "")" = "error|it could not be checked: Nexus Mods answered 525, a fault on its side (run the script again later)" ]' "$(NV525 "$R34SHA"; NV525 "")"
kill "$S525" 2>/dev/null; wait "$S525" 2>/dev/null

section "Nexus files once a newer game patch is out: the rows of the older one take no build for it (2.5 and 2.51 here)"
NU="2.5=2026-12-08T11:11Z"   # when the first files for 2.51 came
ND="$T/nu"; mkdir -p "$ND"   # downloads named as Nexus Mods names them: one from before 2.51 came out, two from after
for n in "Duo Fix 36738 1.0.1 2026-11-03T12-47Z HncQn2Ysm.zip" "Duo Fix (2.5) 36738 1.0.2 2026-12-09T05-28Z NEnvE3d8K.zip" \
         "Duo Fix (2.51) 36738 1.0.2 2026-12-09T05-35Z tvQTvsHw2.zip"; do printf x > "$ND/$n"; done
nf() { basename "$(hp nexus-find 36738 "$1" - - "$2" "$ND" | head -n 1 | cut -d$'\x1f' -f1)"; }   # nf <prefer> <cut-off>: the file taken
expect "2.51, the newest patch, has no cut-off" 'grep -qx "NEXUS_UNTIL=\"\"" "$SCRIPT"'
until_of() { (eval "$(sed -n '/^nexus_until()/,/^}/p' "$SCRIPT")"; NEXUS_UNTIL="2.4=2026-01-02T03:04Z $NU" nexus_until "$1"); }   # with 2.4 and 2.5 replaced
expect "an older patch's cut-off is found in that list" '[ "$(until_of 2.5)" = "$NU" ] && [ "$(until_of 2.51)" = - ]'
expect "for 2.5, the newest upload from before 2.51 is taken, not the builds uploaded since" '[ "$(nf - "$NU")" = "Duo Fix 36738 1.0.1 2026-11-03T12-47Z HncQn2Ysm.zip" ]'
expect "a rule that names the 2.5 file, +(2.5), takes it although it came later, and never the 2.51 file" '[ "$(nf "+(2.5)" "$NU")" = "Duo Fix (2.5) 36738 1.0.2 2026-12-09T05-28Z NEnvE3d8K.zip" ]'
expect "a rule word that does not name the patch lets no later upload in" '[ "$(nf +duo "$NU")" = "Duo Fix 36738 1.0.1 2026-11-03T12-47Z HncQn2Ysm.zip" ]'
expect "without a cut-off (the newest patch), the newest upload is taken" '[ "$(nf - -)" = "Duo Fix (2.51) 36738 1.0.2 2026-12-09T05-35Z tvQTvsHw2.zip" ]'
NW="$T/nuw"; mkdir -p "$NW"   # a file list from Nexus Mods: the 2.5 build moved to the old files when the 2.51 build came
printf '%s' '{"files": [
 {"file_id": 1, "file_name": "Duo Fix 36738 1.0.0 2026-10-25T10-00Z aaaaaaaa1.zip", "version": "1.0.0", "category_name": "OLD_VERSION", "size_in_bytes": 5},
 {"file_id": 2, "file_name": "Duo Fix 36738 1.0.1 2026-11-03T12-47Z HncQn2Ysm.zip", "version": "1.0.1", "category_name": "OLD_VERSION", "size_in_bytes": 5},
 {"file_id": 3, "file_name": "Duo Fix 36738 2.0.0 2026-12-10T09-00Z bbbbbbbb2.zip", "version": "2.0.0", "category_name": "MAIN", "size_in_bytes": 5},
 {"file_id": 4, "file_name": "Duo Fix Extra 36738 0.9 2026-09-01T09-00Z cccccccc3.zip", "version": "0.9", "category_name": "ARCHIVED", "size_in_bytes": 5}]}' > "$NW/36738.files.json"
np() { hp nexus-pick "$NW" "$NW" 36738 - - "$1" "$2" | cut -d$'\x1f' -f1-2 | tr '\037' '|'; }   # np <minver> <cut-off>
expect "for 2.5, a build the author moved to the old files when the 2.51 build came is still taken" '[ "$(np 1.0.0 "$NU")" = "get|2" ]'
expect "with nothing from before 2.51 new enough, nothing is taken" '[ "$(np 1.1 "$NU" | cut -d"|" -f1)" = none ]'
expect "without a cut-off, the current file is taken and old files never are" '[ "$(np 1.0.0 -)" = "get|3" ] && [ "$(np 2.1 - | cut -d"|" -f1)" = none ]'
npl() { printf '%s' "$1" > "$ND/Duo Fix 36738 2.0.0 2026-12-10T09-00Z bbbbbbbb2.zip"; hp nexus-pick "$NW" "$NW" 36738 - - 1.0.0 - "$ND" | cut -d$'\x1f' -f1; }   # npl <what is in the Downloads folder's copy>
expect "a copy of it in the Downloads folder saves the download, but not half a copy" '[ "$(npl whole)" = have ] && [ "$(npl half)" = get ]'

if [ "$QUICK" = 1 ]; then   # --quick: the helpers alone; the installs into stand-in Steam folders take most of an hour
    printf '\n%d passed, %d failed (--quick: the installs are left out)\n' "$PASS" "$FAILED"
    [ "$FAILED" = 0 ]; exit
fi

# ------------------------------------------------- SteamOS, game on SD card ----
section "SteamOS: game 2.51 on an SD card library, NightCoop once copied in by hand"
newworld deck native manual; OSR="$T/os-steamos"
PRISTINE_GAME="$(snapshot "$G")"; PRISTINE_SYS32="$(snapshot "$PFX/drive_c/windows/system32")"; PRISTINE_LO="$(launch_opts)"
run check
expect "check finds game on SD card"  '[ $RC = 0 ] && [[ "$OUT" == *"game folder: $LIB/"* ]] && [[ "$OUT" == *"game version: 2.51 (Cyberpunk2077.exe 3.0.88.65183)"* ]]' "$OUT"
expect "check flags Steam's 2019 runtime" '[[ "$OUT" == *"14.29.30157.0 (too old"* ]]' "$OUT"
expect "check offers the SteamOS protontricks route" '[[ "$OUT" == *"Discover: install \"Protontricks\""* ]]' "$OUT"
expect "check reports no Proton choice" '[[ "$OUT" == *"Proton for the game:"*"not chosen"* ]]' "$OUT"
BEFORE="$(snapshot "$H")"
run install --dry-run
expect "dry run succeeds"             '[ $RC = 0 ] && [[ "$OUT" == *"dry run finished"* ]]' "$OUT"
expect "dry run changes nothing"      '[ "$BEFORE" = "$(snapshot "$H")" ]'

mkdir -p "$H/.cache/nightcoop-linux"; : > "$H/.cache/nightcoop-linux/vc_redist.x64.exe"   # an empty copy, as a power cut can leave it
run install --yes
expect "install succeeds"             '[ $RC = 0 ]' "$OUT"
expect "the 2.51 archive was chosen"  '[[ "$OUT" == *"NightCoop 0.2.0-beta (for game 2.51, protocol 164)"* ]]' "$OUT"
expect "NightCoop in existing Plugins folder (no case duplicate)" '[ -f "$G/red4ext/Plugins/NightCoop/NightCoop.dll" ] && [ ! -e "$G/red4ext/plugins" ]'
expect "another user's plugin is cleared, into the backup" '[ ! -e "$G/red4ext/Plugins/OtherMod/other.dll" ] && [ -f "$(newest_backup)game/red4ext/Plugins/OtherMod/other.dll" ]'
expect "RED4ext 1.32.3 replaces the build of 1.31.1 that NightCoop bundles, which the frameworks for 2.51 are too new for; the archive is kept for later runs" '[ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.32.3 ] && [ "$(hp pever "$G/bin/x64/winmm.dll" product)" = 1.32.3 ] && [[ "$OUT" == *"RED4ext 1.32.3 archive verified (SHA-256)"* ]] && [[ "$OUT" == *"RED4ext 1.32.3 will replace the bundled 1.31.1"* ]] && [ "$(ls "$H/.cache/nightcoop-linux/red4ext")" = red4ext-1.32.3.zip ]' "$OUT"
expect "NightCoop's port of Let There Be Flight 0.3 is left out, saying why" '[ ! -e "$G/r6/scripts/NightCoopFlight" ] && [[ "$OUT" == *"left out: NightCoop'"'"'s port of Let There Be Flight 0.3 (r6/scripts/NightCoopFlight), which beside 0.4, the first for game 2.51, would stop every script from compiling"* ]] && [[ "$OUT" != *"by signal"* ]]' "$OUT"
expect "old build's leftover removed, as NightCoop's guide says" '[ ! -e "$G/red4ext/Plugins/NightCoop/old-helper.dll" ]'
expect "servers.txt and logs kept"    '[ -f "$G/red4ext/Plugins/NightCoop/servers.txt" ] && [ -f "$G/red4ext/Plugins/NightCoop/logs/nightcoop-last-crash.log" ]'
expect "runtime upgraded to 14.52"    '[ "$(hp pever "$PFX/drive_c/windows/system32/msvcp140.dll")" = 14.52.37025.0 ]'
expect "installer run with runinprefix" 'grep -q "^runinprefix .*vc_redist.x64.exe /install /quiet /norestart" "$PFX/../fake-proton.log"'
expect "newest installer chosen over Steamworks 14.44, and downloaded in place of the empty copy in the cache" '[[ "$OUT" == *"installer: $H/.cache/nightcoop-linux/vc_redist.x64.exe (14.52.37025.0)"* ]]' "$OUT"
expect "registry override written"    '[ "$(hp reg-get "$PFX/user.reg" "$REG_KEY" winmm)" = native,builtin ]'
expect "launch options written whole, the earlier line kept in the backup" '[ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [ "$(cat "$H"/.local/share/nightcoop-linux/backups/*/launch-options.txt)" = "gamemoderun %command% --launcher-skip" ] && [[ "$OUT" == *"the launch options are replaced as a whole; the earlier ones are kept in"* ]]' "$(launch_opts)"
expect "Proton Experimental chosen for the game" '[ "$(tool)" = proton_experimental ] && [[ "$OUT" == *"Proton for the game:"*"proton_experimental (chosen in Steam)"* ]]' "$OUT"
expect "saves backed up"              '[ -f "$(newest_backup)Saved Games/ManualSave-0/sav.dat" ]'
expect "check reports NightCoop"      '[[ "$OUT" == *"NightCoop:"*"0.2.0.0"*"release 0.2.0-beta"* ]]' "$OUT"
NRUNS="$(wc -l < "$PFX/../fake-proton.log")"
B1="$(newest_backup)"; G1="$(snapshot "$G")"; touch "$T/mark-deck"

run install --yes
expect "second install succeeds"      '[ $RC = 0 ]' "$OUT"
expect "runtime not reinstalled"      '[ "$(wc -l < "$PFX/../fake-proton.log")" = "$NRUNS" ] && [[ "$OUT" == *"runtime 14.52.37025.0 is new enough"* ]]' "$OUT"
expect "settings recognised"          '[[ "$OUT" == *"registry already has winmm"* ]] && [[ "$OUT" == *"launch options already set"* ]] && [[ "$OUT" == *"already chosen for this game"* ]]' "$OUT"
expect "with everything current, nothing is changed or backed up" '[[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ "$(newest_backup)" = "$B1" ] && [ "$G1" = "$(snapshot "$G")" ] && [ -z "$(find "$G" -type f -cnewer "$T/mark-deck")" ]' "$OUT"
expect "NightCoop's archive and RED4ext's are not downloaded again" '[[ "$OUT" == *"NightCoop-0.2.0-beta-2.51.zip was downloaded before"* ]] && [[ "$OUT" != *"downloading NightCoop"* ]] && [[ "$OUT" != *"downloading red4ext"* ]]' "$OUT"

V1_GAME="$(snapshot "$G")"
run install --yes --nightcoop-zip "$FIX/NightCoop-0.2.1-test.zip"
expect "unlisted local archive installs with a warning" '[ $RC = 0 ] && [[ "$OUT" == *"not listed on"* ]]' "$OUT"
expect "bundled newer RED4ext 1.33 kept" '[ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.33.0 ] && [[ "$OUT" == *"using RED4ext 1.33.0 from the NightCoop archive"* ]]' "$OUT"
expect "a port of Let There Be Flight that has changed (a comment still names what it used) is left out too, with a hint at a newer script" '[ ! -e "$G/r6/scripts/NightCoopFlight" ] && [[ "$OUT" == *"left out: NightCoop'"'"'s port of Let There Be Flight (r6/scripts/NightCoopFlight), which has changed since this script was made; look for a newer nightcoop-linux"* ]]' "$OUT"
expect "files dropped by the new build removed" '[ ! -e "$G/red4ext/Plugins/NightCoop/legacy.dll" ] && [ ! -e "$G/archive/pc/mod/NightCoop.archive" ] && [[ "$OUT" == *"2 stale removed"* ]]' "$OUT"
expect "RED4ext licence files protected from stale removal" '[ -f "$G/red4ext/LICENSE.txt" ]'
expect "backslash paths unpacked"     '[ "$(hp pever "$G/red4ext/Plugins/NightCoop/NightCoop.dll")" = 0.2.1.0 ]'

run restore --yes
expect "restore succeeds, with nothing for an older patch to name" '[ $RC = 0 ] && [[ "$OUT" != *"older game patch"* ]]' "$OUT"
expect "restore returns the previous build" '[ "$V1_GAME" = "$(snapshot "$G")" ]' "$(diff <(echo "$V1_GAME") <(snapshot "$G"))"

run uninstall --yes
expect "uninstall succeeds"           '[ $RC = 0 ] && [[ "$OUT" == *"install(s) undone"* ]] && [[ "$OUT" != *"older game patch"* ]]' "$OUT"
expect "game folder byte-identical to before (hand-copied files back too)" '[ "$PRISTINE_GAME" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_GAME") <(snapshot "$G"))"
expect "prefix runtime restored"      '[ "$PRISTINE_SYS32" = "$(snapshot "$PFX/drive_c/windows/system32")" ]'
expect "registry override removed"    '! hp reg-get "$PFX/user.reg" "$REG_KEY" winmm >/dev/null'
expect "Steam settings left as they are" '[ "$(launch_opts)" != "$PRISTINE_LO" ] && [ "$(tool)" = proton_experimental ]'
run restore --yes
expect "nothing left to restore"      '[ $RC != 0 ] && [[ "$OUT" == *"no backup to restore"* ]]' "$OUT"

# --------------------------------------------------------- Steam running ----
section "Steam open (the usual case on SteamOS)"
newworld open native; OSR="$T/os-steamos"
# A stand-in Steam process. A shebang script's process name is its file name, so this
# works whether or not sleep is a multi-call (coreutils/uutils/busybox) binary.
mkdir -p "$T/bin"; printf '#!/bin/sh\nwhile :; do sleep 1; done\n' > "$T/bin/steam"; chmod +x "$T/bin/steam"
"$T/bin/steam" & STEAM_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x steam >/dev/null && break; sleep 0.2; done
expect "stand-in Steam process is visible" 'pgrep -u "$(id -u)" -x steam >/dev/null'
run install --yes
expect "install succeeds with Steam open" '[ $RC = 0 ]' "$OUT"
expect "Steam's files not touched"    '[ "$(launch_opts)" = "gamemoderun %command% --launcher-skip" ] && [ -z "$(tool)" ]'
expect "registry override still set"  '[ "$(hp reg-get "$PFX/user.reg" "$REG_KEY" winmm)" = native,builtin ]'
expect "launch options recommended"   '[[ "$OUT" == *"Recommended (the prefix override already lets the mod load)"*"WINEDLLOVERRIDES=\"winmm=n,b\" %command% --launcher-skip"* ]]' "$OUT"
expect "Proton choice explained"      '[[ "$OUT" == *"Properties > Compatibility"*"choose Proton Experimental"* ]]' "$OUT"
expect "no 'manual step' demanded"    '[[ "$OUT" != *"One manual step left"* ]]' "$OUT"
run install --yes
kill "$STEAM_PID" 2>/dev/null; wait "$STEAM_PID" 2>/dev/null
expect "rerun with Steam still open only repeats the recommendations" '[ $RC = 0 ] && [[ "$OUT" == *"nothing to replace"* ]] && [[ "$OUT" == *"Recommended (the prefix override already lets the mod load)"* ]] && [[ "$OUT" != *"Backing up"* ]]' "$OUT"
run install --yes
expect "rerun with Steam closed writes only Steam's settings" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [ "$(tool)" = proton_experimental ] && [[ "$OUT" != *"Backing up"* ]]' "$OUT"

section "Steam open: closed and reopened to write its settings, but not in Game Mode"
# the script reopens Steam detached (setsid), so where the first process reaps nothing (a CI container's) a
# closed stand-in stays listed as a zombie: it counts as gone, here and in the script
steam_up() { local p s; for p in $(pgrep -u "$(id -u)" -x steam); do s=""; read -r _ _ s _ 2>/dev/null < "/proc/$p/stat" || continue; [ "$s" != Z ] && return 0; done; return 1; }
newworld reopen native; OSR="$T/os-arch"
mkdir -p "$T/steambin"   # a steam command that closes the stand-in Steam on -shutdown and starts it otherwise
printf '#!/bin/sh\nif [ "$1" = -shutdown ]; then pkill -u "$(id -u)" -x steam; exit 0; fi\nexec "%s/bin/steam"\n' "$T" > "$T/steambin/steam"; chmod +x "$T/steambin/steam"
mkdir -p "$T/bin"; [ -x "$T/bin/steam" ] || { printf '#!/bin/sh\nwhile :; do sleep 1; done\n' > "$T/bin/steam"; chmod +x "$T/bin/steam"; }
"$T/bin/steam" & disown
for _ in 1 2 3 4 5 6 7 8 9 10; do steam_up && break; sleep 0.2; done
RUNENV=(XDG_CURRENT_DESKTOP=gamescope); PATH="$T/steambin:$PATH" run install --yes; RUNENV=()
expect "in Game Mode Steam stays open, and its settings wait, said so" '[ $RC = 0 ] && steam_up && [[ "$OUT" == *"Steam is running in Game Mode, so it will not be written now"* ]] && [[ "$(launch_opts)" != *"winmm=n,b"* ]]' "$OUT"
PATH="$T/steambin:$PATH" run update --yes --no-close-steam
expect "--no-close-steam leaves Steam open too" '[ $RC = 0 ] && steam_up && [[ "$OUT" == *"(--no-close-steam; the steps are shown at the end)"* ]] && [[ "$(launch_opts)" != *"winmm=n,b"* ]]' "$OUT"
PATH="$T/steambin:$PATH" run update --yes
for _ in 1 2 3 4 5 6 7 8 9 10; do steam_up && break; sleep 0.2; done
expect "by default Steam is closed, its settings written, and Steam reopened" '[ $RC = 0 ] && [[ "$OUT" == *"Closing Steam to write its settings"* ]] && [[ "$OUT" == *"reopening Steam"* ]] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [ "$(tool)" = proton_experimental ] && steam_up' "$OUT"
PATH="$T/steambin:$PATH" run update --yes
expect "and a rerun has nothing to do, so Steam is left alone" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [[ "$OUT" != *"Closing Steam"* ]]' "$OUT"
pkill -u "$(id -u)" -x steam 2>/dev/null || true

# ---------------------------------------------------------- Flatpak Steam ----
section "Flatpak Steam (sandbox paths in Steam's files)"
newworld flat flatpak; OSR="$T/os-arch"
run check
expect "Flatpak root detected"        '[ $RC = 0 ] && [[ "$OUT" == *"Steam (flatpak client): $STEAM"* ]]' "$OUT"
expect "sandbox config_info path mapped to the host" '[[ "$OUT" == *"Proton: Proton - Experimental"*"prefix'"'"'s last launch"* ]]' "$OUT"
run install --yes
expect "install succeeds"             '[ $RC = 0 ] && [ -f "$G/red4ext/Plugins/NightCoop/NightCoop.dll" ]' "$OUT"

# ------------------------------------------------- CachyOS, proton-cachyos ----
section "CachyOS: proton-cachyos installed, nothing chosen for the game yet"
newworld cachy cachyos; OSR="$T/os-cachyos"
run check
expect "Steam's default reported"     '[[ "$OUT" == *"Proton for the game:"*"not chosen; Steam uses proton_10"* ]]' "$OUT"
run install --yes --proton nonexistent
expect "unknown --proton refused with the installed list" '[ $RC != 0 ] && [[ "$OUT" == *"no compatibility tool named"*"proton-cachyos-native, proton-cachyos-slr, proton_experimental"* ]]' "$OUT"
run install --yes
expect "proton-cachyos (Steam Linux Runtime build) chosen" '[ $RC = 0 ] && [ "$(tool)" = proton-cachyos-slr ] && [[ "$OUT" == *"steam linux runtime"* ]]' "$OUT"
run check
expect "check resolves Proton from the new setting" '[[ "$OUT" == *"Proton: proton-cachyos-slr"*"Steam setting \"proton-cachyos-slr\""* ]]' "$OUT"
expect "pacman hint for vm.max_map_count" '[[ "$OUT" != *"vm.max_map_count is"* ]] || [[ "$OUT" == *"sudo tee /etc/sysctl.d"* ]]' "$OUT"
run install --yes --proton experimental
expect "--proton experimental honoured" '[ $RC = 0 ] && [ "$(tool)" = proton_experimental ]' "$OUT"
run install --yes --proton keep
expect "--proton keep leaves the choice" '[ $RC = 0 ] && [ "$(tool)" = proton_experimental ] && [[ "$OUT" == *"left as it is (--proton keep)"* ]]' "$OUT"
run install --yes
expect "an explicit choice is respected" '[ "$(tool)" = proton_experimental ] && [[ "$OUT" == *"already chosen for this game"* ]]' "$OUT"

# ------------------------------------------------ patches before 2.51 ----
section "Game patches 2.5 and 2.31: older than 2.51, no longer supported"
for OLD in 2.5 2.31; do
    newworld "game$OLD" native "$OLD"; OSR="$T/os-cachyos"
    BEFORE="$(snapshot "$H")"
    run install --yes
    expect "install refuses game $OLD, changing nothing" '[ $RC != 0 ] && [[ "$OUT" == *"Cyberpunk 2077 $OLD is older than patch 2.51, the oldest this installer supports"* ]] && [ "$BEFORE" = "$(snapshot "$H")" ]' "$OUT"
    run check
    expect "check says so too" '[ $RC = 0 ] && [[ "$OUT" == *"game $OLD is older than patch 2.51"* ]]' "$OUT"
done

newworld odd native; OSR="$T/os-arch"; cp "$FIX/pe/Cyberpunk2077-2.51-odd.exe" "$G/bin/x64/Cyberpunk2077.exe"; run check
expect "build 3.0.88.65183 is game 2.51, whatever its product version reads" '[ $RC = 0 ] && [[ "$OUT" == *"game version: 2.51 (Cyberpunk2077.exe 3.0.88.65183)"* ]]' "$OUT"

# --------------------------------------- old single archive, game 2.51 ----
section "Old single NightCoop archive (bundles RED4ext 1.30) on game 2.51"
newworld old native; OSR="$T/os-arch"
run install --yes --nightcoop-zip "$FIX/site/dl/0.1.1-beta.2/NightCoop-0.1.1-beta.2.zip"
expect "archive identified by checksum" '[ $RC = 0 ] && [[ "$OUT" == *"archive verified: NightCoop 0.1.1-beta.2"* ]]' "$OUT"
expect "RED4ext 1.32.3 replaces the bundled 1.30" '[ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.32.3 ] && [ "$(hp pever "$G/bin/x64/winmm.dll" product)" = 1.32.3 ] && [[ "$OUT" == *"RED4ext 1.32.3 will replace the bundled 1.30.0"* ]]' "$OUT"
expect "README in the archive's top folder not copied" '[ ! -e "$G/README.txt" ] && [ -f "$G/red4ext/Plugins/NightCoop/NightCoop.dll" ]'
run check
expect "check offers the newer build" '[[ "$OUT" == *"NightCoop update:"*"0.1.1-beta.2 -> 0.2.0-beta available"* ]]' "$OUT"
run update --yes
expect "update installs the site's newer build" '[ $RC = 0 ] && [ "$(hp pever "$G/red4ext/Plugins/NightCoop/NightCoop.dll")" = 0.2.0.0 ] && [[ "$OUT" == *"update          NightCoop 0.1.1-beta.2 -> 0.2.0-beta"* ]]' "$OUT"
expect "an update leaves the saves to the first copy" '[[ "$OUT" == *"not copied on an update"* ]] && [ ! -e "$(newest_backup)Saved Games" ]' "$OUT"
expect "check after the update: nothing newer" '[[ "$OUT" == *"NightCoop update:"*"none; 0.2.0-beta is the latest for game 2.51"* ]]' "$OUT"
run restore --yes
run check
expect "restore puts the record back to the earlier build" '[ "$(hp pever "$G/red4ext/Plugins/NightCoop/NightCoop.dll")" = 0.1.1.0 ] && [[ "$OUT" == *"release 0.1.1-beta.2"* ]] && [[ "$OUT" == *"0.1.1-beta.2 -> 0.2.0-beta available"* ]]' "$OUT"

# ------------------------------------------------------- updating in place ----
section "Updating in place"
newworld upd native; OSR="$T/os-arch"
REC="$H/.local/share/nightcoop-linux/installed.tsv"
run install --yes
expect "first install copies the saves" '[ $RC = 0 ] && [ -f "$(newest_backup)Saved Games/ManualSave-0/sav.dat" ]' "$OUT"
B1="$(newest_backup)"; G1="$(snapshot "$G")"
rm "$REC"
run check
expect "check without a record suggests an update run" '[[ "$OUT" == *"NightCoop update:"*"is 0.2.0-beta; run"*" update"*"to make sure it is the one installed"* ]]' "$OUT"
run install --yes
expect "files that already match are recorded, not replaced" '[ $RC = 0 ] && [[ "$OUT" == *"recorded as the installed build"* ]] && [ "$(newest_backup)" = "$B1" ] && grep -qx "version"$'"'"'\t'"'"'"0.2.0-beta" "$REC"' "$OUT"
cp "$FIX/pe/nc2/NightCoop.dll" "$G/red4ext/Plugins/NightCoop/NightCoop.dll"
cp "$(newest_backup)info.tsv" "$T/info-kept"; sed -i -e '/^dll_sha256/d' -e 's/^script.*/script\t2.1.0/' "$(newest_backup)info.tsv"
run check
expect "an install of this script's first releases, which did not note their end, is not taken for one that was cut off" '[[ "$OUT" == *"latest backup:"* ]] && [[ "$OUT" != *"cut off"* ]]' "$OUT"
cp "$T/info-kept" "$(newest_backup)info.tsv"
run check
expect "check notices a NightCoop.dll copied in by hand" '[[ "$OUT" == *"NightCoop:"*"0.2.1.0"*"changed since this script installed 0.2.0-beta"* ]]' "$OUT"
run update --yes
expect "the update replaces only the file that differs" '[ $RC = 0 ] && [[ "$OUT" == *"0 added, 1 replaced, 0 stale removed"* ]] && [ "$G1" = "$(snapshot "$G")" ]' "$OUT"
expect "the plan says the recorded build was changed" '[[ "$OUT" == *"update          NightCoop 0.2.0-beta, changed since it was installed -> 0.2.0-beta"* ]]' "$OUT"
expect "the saves are not copied again" '[[ "$OUT" == *"not copied on an update"* ]] && [ ! -e "$(newest_backup)Saved Games" ]' "$OUT"
run update --yes --force --backup-saves
expect "--force replaces every file, --backup-saves copies the saves" '[ $RC = 0 ] && [[ "$OUT" == *", 0 unchanged; backup"* ]] && [ -f "$(newest_backup)Saved Games/ManualSave-0/sav.dat" ]' "$OUT"
mkdir -p "$H/.local/share/nightcoop-linux/backups/2099-01-01-000000/game"   # an install stopped while copying the saves
run restore --yes
expect "an interrupted backup is passed over" '[ $RC = 0 ] && [[ "$OUT" != *"2099-01-01-000000"* ]] && [ -f "$G/red4ext/RED4ext.dll" ]' "$OUT"
run restore --yes
run check
expect "after undoing the repair, the hand-copied DLL is told apart again" '[[ "$OUT" == *"NightCoop:"*"0.2.1.0"*"changed since this script installed 0.2.0-beta"* ]]' "$OUT"

# ---------------------------------------------- installs that are cut off ----
section "An install that is cut off: a full disk, a power cut; too little room for it"
newworld cut native; OSR="$T/os-arch"; REC="$H/.local/share/nightcoop-linux/installed.tsv" BK="$H/.local/share/nightcoop-linux/backups"
LTBF="$G/red4ext/Plugins/let_there_be_flight/let_there_be_flight.dll"; PRISTINE_CUT="$(snapshot "$G")"
cut_run() {   # cut_run <sed edit> <args...>: run a copy of the script that fails at one step of the copying, as on a full disk
    local ni="$NI"; sed -e "$1" "$ni" > "$T/ni-cut.sh"
    if cmp -s "$ni" "$T/ni-cut.sh"; then echo "no such step to fail at: $1" >&2; fi
    NI="$T/ni-cut.sh"; run "${@:2}"; NI="$ni"
}
FULL='raise OSError(28, "No space left on device", rel)'
cut_run "s/^            os.makedirs(os.path.dirname(b), exist_ok=True)\$/&; $FULL/" install --yes --with-flight
expect "a disk that is full while the backup is made: the run says so, changes nothing and leaves no half a backup" '[ $RC != 0 ] && [[ "$OUT" == *"  No space left on device: "*"the backup of what this install replaces could not be made (see above); nothing was changed"* ]] && [[ "$OUT" != *Traceback* ]] && [ "$PRISTINE_CUT" = "$(snapshot "$G")" ] && [ -z "$(ls -A "$BK")" ] && [ ! -e "$REC" ]' "$OUT"
cut_run "s/^            os.replace(dst + HALF, dst)\$/            if rel.endswith('RED4ext.dll'): $FULL\n&/" install --yes --with-flight
expect "one that fills up while the files are copied: the run says what to do, and leaves no half a file" '[ $RC != 0 ] && [[ "$OUT" == *"  No space left on device: red4ext/RED4ext.dll"*"copying into the game folder failed (see above). Run this again once that is solved: it goes on from there. To undo it instead: "*" restore "* ]] && [[ "$OUT" != *Traceback* ]] && [ -f "$(newest_backup)manifest.tsv" ] && [ -z "$(find "$G" -name "*.nightcoop-tmp")" ]' "$OUT"
run check
expect "check says that the install was cut off" '[[ "$OUT" == *"the last install was cut off before its end: run "*" update"*", which finishes it"* ]]' "$OUT"
mkdir -p "$(dirname "$LTBF")"; printf 'half' > "$LTBF.nightcoop-tmp"; run update --yes --without-flight --dry-run
expect "an option given now goes before what that run was asked for; half a file of it is not taken for another mod's" '[ $RC = 0 ] && [[ "$OUT" == *"the last install was cut off before its end"* ]] && [[ "$OUT" != *"Let There Be Flight 0.4"* ]] && [[ "$OUT" != *nightcoop-tmp* ]]' "$OUT"
for f in red4ext/RED4ext.dll bin/x64/winmm.dll; do printf 'half' > "$G/$f.nightcoop-tmp"; done   # what power cuts leave, also beside a file in place since
run update --yes
expect "the next run goes on from there, with the set that one was asked for, also over the half a file that a power cut leaves" '[ $RC = 0 ] && [[ "$OUT" == *"the last install was cut off before its end; this run finishes it"* ]] && [ -f "$LTBF" ] && [ -f "$G/red4ext/RED4ext.dll" ] && [ -z "$(find "$G" -name "*.nightcoop-tmp")" ] && grep -q "^set.flight$" "$REC"' "$OUT"
cp "$NI" "$T/ni-grown.sh"; echo ')' >> "$T/ni-grown.sh"; ni="$NI"; NI="$T/ni-grown.sh"; run check; NI="$ni"
expect "after which check has nothing to say about it; what follows the script's last line is not read (\"git pull\" may replace the file during a run)" '[ $RC = 0 ] && [[ "$OUT" != *"cut off"* ]] && [[ "$OUT" != *"syntax error"* ]]' "$OUT"
printf 'broken' > "$LTBF"; cut_run 's/^        ok "$added added, /        fail "a power cut"\n&/' update --yes; RC0=$RC; run update --yes; RC1=$RC; run check
expect "nor about a repair cut off after its last file, once the next run finds nothing left to do" '[ $RC0 != 0 ] && [ $RC1 = 0 ] && [ "$(head -c 2 "$LTBF")" = MZ ] && [[ "$OUT" != *"cut off"* ]]' "$OUT"
cut_run "s/^    same = {rel for st, rel in ents if st == 'same'}\$/&; rel = game; $FULL/" update --yes --without-flight --keep-other-mods
expect "an update cut off before it removed anything" '[ $RC != 0 ] && [ -f "$LTBF" ] && [ -f "$(newest_backup)manifest.tsv" ]' "$OUT"
run update --yes --keep-other-mods
expect "the next one removes it, with --keep-other-mods too, and need not be told again" '[ $RC = 0 ] && [ ! -e "$(dirname "$LTBF")" ]' "$OUT"
run restore --yes
expect "undone, the record is that of the last install that came to its end, not of the one cut off" '[ $RC = 0 ] && [ -f "$LTBF" ] && grep -q "^set.flight$" "$REC" && grep -qx "patch.2.51" "$REC"' "$OUT"
expect "...whose half of the files is in place again: restore says so, and what to do" '[[ "$OUT" == *"the install before this one was cut off, and its part of the files is in place again: run "*" restore"*" once more to undo that too, or "*" update"*" to finish it"* ]]' "$OUT"
mkdir -p "$BK/2099-01-01-000000/game"; cp "$REC" "$T/rec-before"; run restore "$BK/2099-01-01-000000" --yes
expect "a backup that was cut off, given by name, is refused; the record stays" '[ $RC != 0 ] && [[ "$OUT" == *"2099-01-01-000000 is not complete: its install stopped before it changed anything, so there is nothing to undo"* ]] && cmp -s "$REC" "$T/rec-before"' "$OUT"
rmdir "$BK/2099-01-01-000000/game" "$BK/2099-01-01-000000"
printf 'half' > "$G/red4ext/RED4ext.dll.nightcoop-tmp"
run uninstall --yes
expect "uninstall undoes them all, the ones cut off included, and what they left half copied" '[ $RC = 0 ] && [ "$PRISTINE_CUT" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_CUT") <(snapshot "$G"))"
# killed while it copies a file, with nothing else to do for the next run
run install --yes --with-flight; KILLED='            os.kill(os.getpid(), 9)'
cut_run "s/^            os.replace(dst + HALF, dst)\$/$KILLED\n&/" update --yes --force; HALVES="$(find "$G" -name "*.nightcoop-tmp" | wc -l)"
run update --yes --dry-run; HALVES+=" $(find "$G" -name "*.nightcoop-tmp" | wc -l)"
run update --yes; HALVES+=" $(find "$G" -name "*.nightcoop-tmp" | wc -l)"
expect "half a file that a killed --force run left goes with the next run, also when that finds every file in place; not with a dry run" '[ $RC = 0 ] && [ "$HALVES" = "1 1 0" ] && [[ "$OUT" == *"are already in place; nothing to replace"* ]]' "$HALVES: $OUT"
run restore --yes; run restore --yes
expect "undoing an install that nothing was cut off before says nothing of one" '[ $RC = 0 ] && [[ "$OUT" != *"cut off"* ]] && [ "$PRISTINE_CUT" = "$(snapshot "$G")" ]' "$OUT"
# what the drives are sure to have: a stand-in sync that notes, each time it is called, what is there
sync_spy() {   # sync_spy <a file the install adds> <a file it replaces or removes, in the backup>
    mkdir -p "$T/sync-spy"; rm -f "$T/synced"
    { printf '#!/bin/sh\nb="$(ls -d "%s"/*/ | tail -n1)"; s="$1:"\n' "$BK"
      printf 'there() { [ ! -s "$2" ] || s="$s $1"; }\n'
      printf 'there copies "${b}game/%s"; there manifest "${b}manifest.tsv"; there files "%s"; there record.part "%s.part"; there record "%s"; there RESTORED "${b}RESTORED"\n' "$2" "$1" "$REC" "$REC"
      printf 'there registry "${b}registry.tsv"; ! grep -qs "winmm.*native,builtin" "%s" || s="$s override"\n' "$PFX/user.reg"
      printf 'there options "${b}launch-options.txt"; grep -qs -e --launcher-skip "%s" || s="$s launch"\n' "$LC"
      printf 'if [ -n "$(find "${b}settings" -name "*.part" 2>/dev/null)" ]; then s="$s settings.part"; elif [ -d "${b}settings" ]; then s="$s settings"; fi\n'
      printf 'echo "$s" >> "%s"\n' "$T/synced"
    } > "$T/sync-spy/sync"; chmod +x "$T/sync-spy/sync"
}
sync_spy "$LTBF" engine/tools/scc.exe
PATH="$T/sync-spy:$PATH" run install --yes --with-flight --no-launcher-skip; SYNCED="$(cat "$T/synced")"
expect "each step is on the drives before the next one begins: the backup, its manifest, what the registry and Steam had, the game folder, the record" '[ $RC = 0 ] && [ "$SYNCED" = "-f: copies
-f: copies manifest
-f: copies manifest files registry
-f: copies manifest files registry override options
-f: copies manifest files registry override options launch
-f: copies manifest files record.part registry override options launch
-f: copies manifest files record registry override options launch
-f: copies manifest files record registry override options launch" ]' "$SYNCED"
rm "$T/synced"; PATH="$T/sync-spy:$PATH" run restore --yes; SYNCED="$(cat "$T/synced")"
expect "...and with restore the game folder before the backup counts as used" '[ $RC = 0 ] && [ "$SYNCED" = "-f: copies manifest record registry options launch
-f: copies manifest record RESTORED registry options launch" ]' "$SYNCED"
mkdir -p "$T/sync-real"; printf '#!/bin/sh\n"%s" "$@"; r=$?; echo "$r $*" >> "%s"; exit $r\n' "$SYNC" "$T/synced-real" > "$T/sync-real/sync"; chmod +x "$T/sync-real/sync"
PATH="$T/sync-real:$PATH" run install --yes --with-flight
expect "the real sync takes these calls, one drive at a time and both at once" '[ $RC = 0 ] && [ -f "$LTBF" ] && [ "$(cut -d" " -f1,2 "$T/synced-real" | sort -u)" = "0 -f" ] && [ "$(wc -l < "$T/synced-real")" = 8 ]' "$(cat "$T/synced-real")"
run uninstall --yes; [ "$PRISTINE_CUT" = "$(snapshot "$G")" ] || flunk "uninstall after that"
# frameworks after a cut-off install: the player's own Codeware and Cyber Engine Tweaks, which it replaced, and a mod that needs them
newworld cutfw native; OSR="$T/os-arch"; REC="$H/.local/share/nightcoop-linux/installed.tsv" BK="$H/.local/share/nightcoop-linux/backups"
CW="$G/red4ext/Plugins/Codeware/Codeware.dll" CETA="$G/bin/x64/plugins/cyber_engine_tweaks.asi" AXLS="$G/red4ext/Plugins/ArchiveXL/Scripts/ArchiveXL.reds"
mkdir -p "$(dirname "$CW")" "$(dirname "$CETA")" "$G/r6/scripts/Mine"
printf 'MZ my Codeware' > "$CW"; printf 'MZ my CET' > "$CETA"; printf '// mine\n' > "$G/r6/scripts/Mine/mine.reds"; MY_FW="$(snapshot "$G")"
LAST="/^def cmd_tree_apply/,/^def cmd_tree_restore/s/^    for st, rel in ents:\$/    rel = game; $FULL\n&/"   # after the last file is copied, before anything is removed
cut_run "$LAST" install --yes --with-mods --keep-other-mods; RC0=$RC; run update --yes --without-mods --keep-other-mods
expect "a set that was cut off and is not wanted any more: the frameworks it had replaced stay, in this patch's release, and so do the mods that need them" '[ $RC0 != 0 ] && [ $RC = 0 ] && [[ "$OUT" != *"nothing to remove"* ]] && [[ "$OUT" == *"Codeware, Cyber Engine Tweaks, Mod Settings and Audioware, of a set that is off now, stay: put in place whole, as the install that was cut off may have left half"* ]] && [ "$(hp pever "$CW" | cut -d. -f1-3)" = 1.22.5 ] && [ "$(hp pever "$CETA" | cut -d. -f1-3)" = 1.39.2 ] && [ -f "$G/r6/scripts/Mine/mine.reds" ] && grep -q "^root.Codeware" "$REC" && ! grep -q "^set.mods" "$REC"' "$RC0 $OUT"
run uninstall --yes
expect "uninstall gives the player's own back" '[ $RC = 0 ] && [ "$MY_FW" = "$(snapshot "$G")" ]' "$(diff <(echo "$MY_FW") <(snapshot "$G"))"
cut_run "$LAST" install --yes --with-mods --keep-other-mods; sed -i '/^asked\t/d' "$(newest_backup)info.tsv"; run update --yes --keep-other-mods   # as releases before 4.0.0 left it
expect "one of a release that left no note of its sets: the next run finds in its list of files that the mods were among them, and finishes them" '[ $RC = 0 ] && [[ "$OUT" == *"was cut off before its end; this run finishes it"* ]] && [[ "$OUT" != *"left no note"* ]] && grep -q "^set.mods$" "$REC" && [ "$(hp pever "$CW" | cut -d. -f1-3)" = 1.22.5 ]' "$OUT"
printf '// half\n' > "$AXLS"; cut_run "s/^    same = {rel for st, rel in ents if st == 'same'}\$/&; rel = game; $FULL/" update --yes --keep-other-mods   # an update cut off with that file of the old release in place
RC0=$RC; run update --yes --without-mods --keep-other-mods
expect "an update that was cut off, then --without-mods: no framework stays half of one release and half of another" '[ $RC0 != 0 ] && [ $RC = 0 ] && [ -f "$AXLS" ] && ! grep -q half "$AXLS" && [ -f "$CETA" ] && [[ "$OUT" == *"redscript, ArchiveXL, "*", of a set that is off now, stay: put in place whole"* ]]' "$RC0 $OUT"
run update --yes --keep-other-mods
expect "the run after that has nothing to do" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
sync_spy "$CETA" red4ext/Plugins/ArchiveXL/Scripts/ArchiveXL.reds; PATH="$T/sync-spy:$PATH" run uninstall --yes; SYNCED="$(sed -n 1,2p "$T/synced")"
expect "the copy of the mods' settings is whole on the drive before it gets its name, and then before anything is undone" '[ $RC = 0 ] && [ -f "$(newest_backup)settings/bin/x64/plugins/cyber_engine_tweaks/bindings.json" ] && [ "$SYNCED" = "-f: copies manifest files record override settings.part
-f: copies manifest files record override settings" ]' "$(cat "$T/synced"; ls -R "$(newest_backup)settings"; echo "$OUT")"
mkdir -p "$G/red4ext/Plugins/ArchiveXL"; cp "$FIX/pe/2.51/axl/ArchiveXL.dll" "$G/red4ext/Plugins/ArchiveXL/"   # by hand, the same as the set's
cut_run "$LAST" install --yes --with-flight --keep-other-mods; sed -i '/^asked\t/d' "$(newest_backup)info.tsv"; run update --yes --keep-other-mods --dry-run; NAMED="$OUT"
run update --yes --keep-other-mods --with-flight --dry-run
expect "when that list does not tell which set it was, the run asks for its name; the frameworks stay either way" '[ $RC = 0 ] && [[ "$NAMED" == *"it was to add a set of add-ons, but left no note of which: name it (--with-flight or --with-equipment-ex), or what it put in place of it goes"*"redscript, ArchiveXL, TweakXL and Input Loader, of a set that is off now, stay"* ]] && [[ "$OUT" != *"left no note"* ]] && [[ "$OUT" == *"Input Loader 0.2.7, Let There Be Flight 0.4.19"* ]] && [[ "$OUT" != *"will be removed"* ]]' "$NAMED
$OUT"
run uninstall --yes
# a download copied into the cache: whole, or not there
NIV="No Intro Videos-533-0-5-1721546294.zip" CACHE="$H/.cache/nightcoop-linux/mods"; mkdir -p "$H/Downloads" "$T/cp-full"; cp "$FIX/nexus/$NIV" "$H/Downloads/"
printf '#!/bin/sh\ncase "$*" in *"/.cache/nightcoop-linux/mods/"*"No Intro"*) head -c 60 "$1" > "$2"; exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v cp)" > "$T/cp-full/cp"; chmod +x "$T/cp-full/cp"
PATH="$T/cp-full:$PATH" run install --yes --with-mods
expect "a full drive while a download is copied into the cache: the mod is installed, and no half a copy stays" '[ $RC = 0 ] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ -d "$CACHE" ] && [ -z "$(find "$CACHE" -name "No Intro*")" ]' "$(ls "$CACHE") $OUT"
head -c 60 "$FIX/nexus/$NIV" > "$CACHE/$NIV"; rm "$G/archive/pc/mod/NoIntroVideos.archive"; run update --yes   # cut off by an earlier release, and newer than the download
expect "half a copy in the cache does not hide the whole one in the Downloads folder" '[ $RC = 0 ] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && [[ "$OUT" == *"could not unpack $NIV"* ]] && cmp -s "$FIX/nexus/$NIV" "$CACHE/$NIV"' "$OUT"
# a stand-in df: the drive named in $T/df-full (the game's or the player's) has 1000 bytes left, the other has room
newworld room native; OSR="$T/os-arch"; BK="$H/.local/share/nightcoop-linux/backups" REC_ROOM="$H/.local/share/nightcoop-linux/installed.tsv"; PRISTINE_ROOM="$(snapshot "$G")"; mkdir -p "$T/df-drive"
{ printf '#!/bin/sh\nfor a; do last="$a"; done\ncase "$last" in "%s"*) drive=game ;; *) drive=home ;; esac\n' "$G"
  printf 'case "$*" in *source*) echo Filesystem; echo $drive ;; *) echo Avail; if [ $drive = "$(cat "%s")" ]; then echo 1000; else echo 999999999999; fi ;; esac\n' "$T/df-full"
} > "$T/df-drive/df"; chmod +x "$T/df-drive/df"
echo game > "$T/df-full"; PATH="$T/df-drive:$PATH" run install --yes
expect "too little room on the game's drive: the run stops before it changes anything, and says how much it needs" '[ $RC != 0 ] && [[ "$OUT" == *"not enough space for the new files: they need "*" on the drive of the game folder, which has 1000B free. Nothing was changed; free some space there and run this again"* ]] && [ "$PRISTINE_ROOM" = "$(snapshot "$G")" ] && [ ! -e "$BK" ]' "$OUT"
echo home > "$T/df-full"; PATH="$T/df-drive:$PATH" run install --yes
expect "...or on the drive of the backups" '[ $RC != 0 ] && [[ "$OUT" == *"not enough space for the backup of what this install replaces: it needs "*" in $BK, which has 1000B free. Nothing was changed"* ]] && [ "$PRISTINE_ROOM" = "$(snapshot "$G")" ] && [ ! -e "$BK" ]' "$OUT"
{ printf '#!/bin/sh\nfor a; do last="$a"; done\ncase "$last" in "%s"*) drive=game free=999999999999 ;; *) drive=home free=1107296256 ;; esac\n' "$G"
  printf 'case "$*" in *source*) echo Filesystem; echo $drive ;; *) echo Avail; echo $free ;; esac\n'
} > "$T/df-drive/df"   # 1 GiB and 32 MiB free on the drive of the backups
PATH="$T/df-drive:$PATH" run install --yes
expect "the saves are not copied where that would take the room the install needs, beside the GiB kept free" '[ $RC = 0 ] && [[ "$OUT" == *"not enough free space to copy the saves"* ]] && [ ! -e "$(newest_backup)Saved Games" ]' "$OUT"
run uninstall --yes; printf '#!/bin/sh\necho "df: cannot tell" >&2; exit 1\n' > "$T/df-drive/df"; printf '#!/bin/sh\nexit 1\n' > "$T/df-drive/sync"; chmod +x "$T/df-drive/sync"
PATH="$T/df-drive:$PATH" run install --yes --backup-saves
expect "a df that cannot tell the room, and a sync that fails, stop nothing: the saves are copied" '[ $RC = 0 ] && [ -d "$(newest_backup)Saved Games" ] && [ -f "$REC_ROOM" ]' "$OUT"
A="$T/amount"; mkdir -p "$A/stage/a" "$A/game/a"; printf 'added\ta/gone\n' > "$A/manifest"   # a plan: one new file, one that grows, one that shrinks, one that goes
head -c 5000 /dev/zero > "$A/stage/a/new"; head -c 700 /dev/zero > "$A/stage/a/grown"; head -c 100 /dev/zero > "$A/stage/a/smaller"
head -c 300 /dev/zero > "$A/game/a/grown"; head -c 900 /dev/zero > "$A/game/a/smaller"; head -c 40 /dev/zero > "$A/game/a/gone"
ROOM="$(hp tree-plan "$A/stage" "$A/game" "$A/manifest" "" 0 | sed -n 1p | tr '\037' ' ')"
expect "the room a plan needs: what the game folder grows by, with its largest new file twice, and what the backup takes" '[ "$ROOM" = "1 2 1 0 10400 1240" ]' "$ROOM"
# shellcheck disable=SC2317,SC2329   # fail and df are called by the functions that eval defines
room_for() {   # room_for <drive of the backups> <MiB free on it> <MiB free on the game's drive>: the check for 1000 MiB of new files and 500 of backups
    (eval "$(sed -n '/^human()/p; /^free_on()/,/^}/p; /^room_in_place()/,/^}/p' "$SCRIPT")"
     fail() { printf '%s\n' "$*"; exit 1; }
     df() { case "$*" in *source*"$A/game") echo game ;; *source*) echo "$DRIVE" ;; *"$A/game") echo $((GAME_FREE * 1048576)) ;; *) echo $((HOME_FREE * 1048576)) ;; esac; }
     DRIVE="$1" HOME_FREE="$2" GAME_FREE="$3" GAME_DIR="$A/game" BACKUP_ROOT="$A/none/backups" PLAN_GROW=1048576000 PLAN_KEEP=524288000
     room_in_place; echo "ok $((ROOM_HOME / 1048576))")
}
expect "on two drives each needs its own share, on one drive the sum, with 64 MiB to spare" '[ "$(room_for home 564 1064)" = "ok 564" ] && [[ "$(room_for home 563 1064)" == "not enough space for the backup "* ]] && [[ "$(room_for home 564 1063)" == "not enough space for the new files"* ]] && [ "$(room_for game 1564 1564)" = "ok 1564" ] && [[ "$(room_for game 1563 1563)" == "not enough space for the new files"* ]]' "$(room_for home 564 1064; room_for home 563 1064; room_for home 564 1063; room_for game 1564 1564; room_for game 1563 1563)"

# ------------------------------------------------- Let There Be Flight ----
section "Let There Be Flight (--with-flight)"
newworld fly native; OSR="$T/os-arch"
P="$G/red4ext/Plugins"; PRISTINE_FLY="$(snapshot "$G")"
fver() { hp pever "$1" | cut -d. -f1-3; }
run install --yes --without-flight
expect "without the option it is not installed, and check says what the option brings" '[ $RC = 0 ] && [[ "$OUT" == *"Let There Be Flight:"*"not installed (--with-flight adds its flying cars, which partners do not see well)"* ]] && [ ! -e "$P/let_there_be_flight" ]' "$OUT"
expect "--without-flight with nothing to remove says so" '[[ "$OUT" == *"has not installed Let There Be Flight; nothing to remove"* ]]' "$OUT"
BEFORE="$(snapshot "$H")"
run install --dry-run --with-flight
expect "a dry run with the set changes nothing, not even the cache" '[ $RC = 0 ] && [[ "$OUT" == *"dry run finished"* ]] && [ "$BEFORE" = "$(snapshot "$H")" ]' "$OUT"
run install --yes --with-flight
expect "--with-flight installs the set paired with game 2.51" '[ $RC = 0 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.4.19 ] && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.4 ] && [ "$(fver "$P/TweakXL/TweakXL.dll")" = 1.13.2 ] && [ "$(fver "$P/input_loader/input_loader.dll")" = 0.2.7 ] && grep -q "redscript lib 0.5.32" "$G/engine/tools/scc_lib.dll"' "$OUT"
expect "the plan lists the set" '[[ "$OUT" == *"add-ons         redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Input Loader 0.2.7, Let There Be Flight 0.4.19 (for game 2.51)"* ]]' "$OUT"
expect "without NightCoop's port of it, and saying what partners see then" '[ ! -e "$G/r6/scripts/NightCoopFlight" ] && [[ "$OUT" == *"Let There Be Flight in co-op: without NightCoop'"'"'s port of it (left out, see above), partners see your car glide on its"* ]]' "$OUT"
expect "game files the set replaces are backed up" '[ "$(cat "$(newest_backup)game/engine/tools/scc.exe")" = "the game'"'"'s own script compiler" ] && [ -f "$(newest_backup)game/r6/cache/inputContexts.xml" ]' "$OUT"
expect "check lists the set by release" '[[ "$OUT" == *"Let There Be Flight:"*"0.4.19, with redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Input Loader 0.2.7 (kept up to date by this script)"* ]]' "$OUT"
B1="$(newest_backup)"
run update --yes
expect "the choice is remembered; a rerun changes and downloads nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ "$(newest_backup)" = "$B1" ] && [[ "$OUT" != *"downloading"* ]]' "$OUT"
cp "$FIX/pe/axl-1.29.5/ArchiveXL.dll" "$P/ArchiveXL/ArchiveXL.dll"; cp "$FIX/pe/ltbf-0.4.20/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"
run update --yes
expect "a newer ArchiveXL and a newer Let There Be Flight for the same patch, installed by hand, are kept" '[ $RC = 0 ] && [[ "$OUT" == *"keeping the installed ArchiveXL 1.29.5"* ]] && [[ "$OUT" == *"keeping the installed Let There Be Flight 0.4.20"* ]] && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.5 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.4.20 ] && [ -f "$P/ArchiveXL/Scripts/ArchiveXL.reds" ]' "$OUT"
cp "$FIX/pe/ltbf-2.6/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"
run update --yes
expect "a newer Let There Be Flight for another game patch is not" '[ $RC = 0 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.4.19 ]' "$OUT"
cp "$FIX/pe/2.5/ltbf/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"   # 0.3.20, for 2.5, put back by hand
mkdir -p "$G/r6/scripts/NightCoopFlight"; printf '// the port\n' > "$G/r6/scripts/NightCoopFlight/NightCoopFlight.reds"
run check
expect "check warns of the release for 2.5, which ends game 2.51 while it starts" '[[ "$OUT" == *"Let There Be Flight 0.3.20 closes game 2.51 while it starts: run "*" update"* ]]' "$OUT"
cp "$FIX/pe/2.51/ltbf/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"; run check
expect "and of NightCoop's port beside 0.4, which stops every script mod" '[[ "$OUT" == *"NightCoop'"'"'s port of Let There Be Flight (r6/scripts/NightCoopFlight) does not compile beside 0.4.19, which stops every script mod: run "*" update"*", which leaves it out"* ]]' "$OUT"
cp "$FIX/pe/2.5/ltbf/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"
run update --yes --keep-other-mods
expect "the next run replaces the one and takes the other out, with --keep-other-mods too; the newer ArchiveXL stays" '[ $RC = 0 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.4.19 ] && [ ! -e "$G/r6/scripts/NightCoopFlight" ] && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.5 ]' "$OUT"
cp "$FIX/pe/Cyberpunk2077-2.6.exe" "$G/bin/x64/Cyberpunk2077.exe"   # a patch newer than the tables and every NightCoop build
FLY_ADDONS="$(cd "$G" && find red4ext/Plugins/let_there_be_flight red4ext/Plugins/ArchiveXL engine/tools -type f | sort | xargs sha256sum)"
NCDLL="$(sha256sum "$P/NightCoop/NightCoop.dll")"
run update --yes
expect "on a game version no NightCoop build lists, the run stops before anything changes, and says why" '[ $RC != 0 ] && [[ "$OUT" == *"NightCoop has no build for game 2.6 yet (the newest is 0.2.0-beta)"* ]] && [[ "$OUT" == *"Nothing was changed"* ]] && [ "$NCDLL" = "$(sha256sum "$P/NightCoop/NightCoop.dll")" ] && [ "$FLY_ADDONS" = "$(cd "$G" && find red4ext/Plugins/let_there_be_flight red4ext/Plugins/ArchiveXL engine/tools -type f | sort | xargs sha256sum)" ]' "$OUT"
cp "$P/let_there_be_flight/let_there_be_flight.dll" "$T/ltbf-now.dll"; cp "$FIX/pe/2.5/ltbf/let_there_be_flight.dll" "$P/let_there_be_flight/let_there_be_flight.dll"
run check
expect "check does not send to update for a Let There Be Flight made for 2.5, which stays as it is on a patch the script does not know" '[[ "$OUT" != *"closes game"* ]] && [[ "$OUT" == *"can end game 2.6 while it starts: if it does, run "*" uninstall"* ]]' "$OUT"
cp "$T/ltbf-now.dll" "$P/let_there_be_flight/let_there_be_flight.dll"; run check
expect "check says that no build runs on that version yet" '[[ "$OUT" == *"NightCoop update:"*"NO BUILD for game 2.6 yet (the newest is 0.2.0-beta, for other game versions)"* ]] && [[ "$OUT" == *"a framework made for an older game patch can end game 2.6 while it starts: if it does, run "*" uninstall'"'"' (it keeps a copy of your mods'"'"' settings) until a newer nightcoop-linux is out"* ]]' "$OUT"
run update --yes --nightcoop-zip "$FIX/site/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.51.zip"
expect "with an archive given, the run goes on, with the RED4ext that archive brings, made for the patch its build is for" '[ $RC = 0 ] && [[ "$OUT" == *"game 2.6 is newer than this script knows: it gets the RED4ext that NightCoop bundles for it"* ]] && [ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.31.1 ]' "$OUT"
expect "the add-on sets, which the tables do not know for that patch, are left as they are, the patch they are for still on record" '[ $RC = 0 ] && grep -qx "patch.2.51" "$H/.local/share/nightcoop-linux/installed.tsv" && [[ "$OUT" == *"does not list game version"* ]] && [[ "$OUT" == *"no add-on builds are known for game 2.6; what is installed is left as it is"*"a framework made for an older game patch can end game 2.6 while it starts"* ]] && [ "$FLY_ADDONS" = "$(cd "$G" && find red4ext/Plugins/let_there_be_flight red4ext/Plugins/ArchiveXL engine/tools -type f | sort | xargs sha256sum)" ]' "$OUT"
run update --yes --nightcoop-zip "$FIX/site/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.51.zip" --red4ext-zip "$FIX/red4ext-1.32.3.zip"
expect "...or with the one given with --red4ext-zip" '[ $RC = 0 ] && [ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.32.3 ]' "$OUT"
cp "$FIX/pe/Cyberpunk2077-2.51.exe" "$G/bin/x64/Cyberpunk2077.exe"
run update --yes --without-flight
expect "--without-flight removes Let There Be Flight, folder and all" '[ $RC = 0 ] && [ ! -e "$P/let_there_be_flight" ] && [ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.32.3 ]' "$OUT"
expect "the mods it needed stay" '[ -f "$P/ArchiveXL/ArchiveXL.dll" ] && [ -f "$P/TweakXL/TweakXL.dll" ] && [ -f "$P/input_loader/input_loader.dll" ] && [ -f "$G/engine/tools/scc_lib.dll" ]' "$OUT"
run update --yes
expect "and stay on the next run too, still this script's: clearing other mods leaves them" '[ $RC = 0 ] && [ -f "$P/ArchiveXL/ArchiveXL.dll" ] && [ -f "$P/input_loader/input_loader.dll" ] && [ -f "$G/engine/tools/scc_lib.dll" ] && [[ "$OUT" != *"mods this script did not install"* ]]' "$OUT"
run check
expect "check shows Let There Be Flight off again" '[[ "$OUT" == *"Let There Be Flight:"*"not installed (--with-flight adds its flying cars"* ]]' "$OUT"
mkdir -p "$P/let_there_be_flight"; cp "$FIX/pe/2.5/ltbf/let_there_be_flight.dll" "$P/let_there_be_flight/"; cp "$FIX/pe/Cyberpunk2077-2.6.exe" "$G/bin/x64/Cyberpunk2077.exe"; run check
expect "one for 2.5 put in by hand: check sends to update on a patch the script does not know too, as that clears it" '[[ "$OUT" == *"Let There Be Flight 0.3.20 closes game 2.6 while it starts: run "*" update"* ]]' "$OUT"
rm -r -- "$P/let_there_be_flight"; cp "$FIX/pe/Cyberpunk2077-2.51.exe" "$G/bin/x64/Cyberpunk2077.exe"
run uninstall --yes
rm -r -- "$G/r6/scripts/NightCoopFlight"; rmdir "$G/r6/scripts"   # the port that was put there by hand is back too
expect "uninstall puts the game folder back exactly, the game's own files included" '[ $RC = 0 ] && [ "$PRISTINE_FLY" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_FLY") <(snapshot "$G"))"
newworld flybad native; OSR="$T/os-arch"
Z="$FIX/gh/TweakXL-1.13.2.zip"; cp "$Z" "$T/good.zip"; printf 'x' >> "$Z"
BEFORE="$(snapshot "$G")"
run install --yes --with-flight
cp "$T/good.zip" "$Z"
expect "an archive that does not match its SHA-256 is refused before anything changes" '[ $RC != 0 ] && [[ "$OUT" == *"SHA-256 mismatch for TweakXL-1.13.2.zip"* ]] && [ "$BEFORE" = "$(snapshot "$G")" ]' "$OUT"

# ----------------------------------------------------------------- mods ----
section "Mods this script did not install: cleared on install, into the backup (--keep-other-mods leaves them)"
newworld others native; OSR="$T/os-arch"
others() {   # mods installed by hand, in each place of mods, and the game's own DLL beside their loaders
    mkdir -p "$G/archive/pc/mod" "$G/r6/scripts/Other" "$G/r6/tweaks/Other" "$G/red4ext/Plugins/OtherPlugin" "$G/mods/OtherRedmod" \
             "$G/bin/x64/plugins/cyber_engine_tweaks/mods/OtherCet" "$G/red4ext/logs"
    printf 'RDAR' > "$G/archive/pc/mod/other.archive"; printf '// other\n' > "$G/r6/scripts/Other/other.reds"
    printf 'x: 1\n' > "$G/r6/tweaks/Other/other.yaml"; printf 'MZ other' > "$G/red4ext/Plugins/OtherPlugin/other.dll"
    printf '{"name": "other"}\n' > "$G/mods/OtherRedmod/info.json"; printf -- '-- other\n' > "$G/bin/x64/plugins/cyber_engine_tweaks/mods/OtherCet/init.lua"
    printf 'MZ asi' > "$G/bin/x64/other.asi"; printf 'MZ loader' > "$G/bin/x64/version.dll"; printf 'log\n' > "$G/red4ext/logs/red4ext.log"
}
others; GAME_DLLS="$(ls "$G/bin/x64")"; WITH_OTHERS="$(snapshot "$G")"
run install --yes --keep-other-mods
expect "--keep-other-mods leaves the mods installed by hand where they are" '[ $RC = 0 ] && [ -f "$G/r6/scripts/Other/other.reds" ] && [ -f "$G/archive/pc/mod/other.archive" ] && [ -f "$G/bin/x64/version.dll" ] && [[ "$OUT" != *"mods this script did not install"* ]]' "$OUT"
run uninstall --yes
mkdir -p "$G/red4ext/Plugins/ArchiveXL" "$G/r6/scripts/GarageCore"; cp "$FIX/pe/2.5/axl/ArchiveXL.dll" "$G/red4ext/Plugins/ArchiveXL/"; printf '// garage 1\n' > "$G/r6/scripts/GarageCore/Garage.reds"
VC2="Vehicle Core 31684 2.0.0 2026-12-24T19-46Z KRvfRxzww.zip"; mkdir -p "$G/r6/scripts/VehicleCore"; printf '// vehicle core 1\n' > "$G/r6/scripts/VehicleCore/VehicleBase.reds"
run install --yes --keep-other-mods --dry-run --with-mods
expect "--keep-other-mods leaves a Vehicle Core 1 installed by hand while the set's Vehicle Core 2 is not downloaded" '[ $RC = 0 ] && [[ "$OUT" != *VehicleBase.reds* ]]' "$OUT"
mkdir -p "$H/Downloads"; cp "$FIX/round12/$VC2" "$H/Downloads/"; run install --yes --keep-other-mods --dry-run --with-mods
expect "...and removes its scripts beside the set's: both define the same classes, which would stop every script" '[ $RC = 0 ] && [[ "$OUT" == *"remove "*"1 file(s) of an earlier build: r6/scripts/VehicleCore/VehicleBase.reds"* ]]' "$OUT"
expect "--keep-other-mods warns of Garage 1 beside the mod set's Vehicle Core 2; the ArchiveXL of the set replaces the older one" '[ $RC = 0 ] && [[ "$OUT" == *"Garage 1 (r6/scripts/GarageCore), which this script did not install, stops every script from compiling beside the set'"'"'s Vehicle Core 2: update or delete it"* ]] && [[ "$OUT" != *"ArchiveXL 1.28.13, which"* ]]' "$OUT"
run install --yes --keep-other-mods --dry-run --with-mods --no-github-downloads
expect "...and of that older ArchiveXL when its release for this patch is not at hand" '[ $RC = 0 ] && [[ "$OUT" == *"ArchiveXL 1.28.13, which this script did not install, is for an older game patch and can end game 2.51 while it starts: update or delete it"* ]]' "$OUT"
run install --yes --keep-other-mods --dry-run
expect "and, without the set, of an ArchiveXL for an older game patch, which can end the game" '[ $RC = 0 ] && [[ "$OUT" == *"ArchiveXL 1.28.13, which this script did not install, is for an older game patch and can end game 2.51 while it starts: update or delete it"* ]] && [[ "$OUT" != *"Garage 1"* ]]' "$OUT"
rm -r -- "$G/r6/scripts/GarageCore" "$G/r6/scripts/VehicleCore" "$H/Downloads/$VC2"; WITH_OTHERS="$(snapshot "$G")"   # that ArchiveXL among them
run install --yes
expect "by default an install clears every mod it did not install, in every place of mods, and says so" '[ $RC = 0 ] && [ ! -e "$G/archive/pc/mod/other.archive" ] && [ ! -e "$G/r6/scripts/Other/other.reds" ] && [ ! -e "$G/r6/tweaks/Other/other.yaml" ] && [ ! -e "$G/red4ext/Plugins/OtherPlugin/other.dll" ] && [ ! -e "$G/mods/OtherRedmod/info.json" ] && [ ! -e "$G/bin/x64/plugins/cyber_engine_tweaks/mods/OtherCet/init.lua" ] && [ ! -e "$G/bin/x64/other.asi" ] && [ ! -e "$G/bin/x64/version.dll" ] && [[ "$OUT" == *"file(s) of mods this script did not install, into the backup"* ]]' "$OUT"
expect "NightCoop, RED4ext, its log and the game's own DLLs stay" '[ -f "$G/red4ext/Plugins/NightCoop/NightCoop.dll" ] && [ -f "$G/red4ext/RED4ext.dll" ] && [ -f "$G/bin/x64/winmm.dll" ] && [ -f "$G/red4ext/logs/red4ext.log" ] && [ -f "$G/bin/x64/Cyberpunk2077.exe" ]' "$(ls -R "$G/red4ext" "$G/bin/x64")"
expect "what was cleared is in the backup" '[ -f "$(newest_backup)game/r6/scripts/Other/other.reds" ] && [ -f "$(newest_backup)game/bin/x64/version.dll" ]' "$(newest_backup)"
run update --yes
expect "the next run has nothing to clear" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall brings the mods installed by hand back, exactly" '[ $RC = 0 ] && [ "$WITH_OTHERS" = "$(snapshot "$G")" ]' "$(diff <(echo "$WITH_OTHERS") <(snapshot "$G"))"
expect "...and names the ArchiveXL among them that is for an older game patch" '[[ "$OUT" == *"back in place, but made for an older game patch: ArchiveXL"*"Game 2.51 can end while it starts with them: update or delete them before you play."* ]]' "$OUT"
rm -r -- "$G/red4ext/Plugins/ArchiveXL"
run install --yes --with-flight
mkdir -p "$G/red4ext/Plugins/let_there_be_flight"; printf '{"mine": 1}\n' > "$G/red4ext/Plugins/let_there_be_flight/settings.json"
run update --yes
expect "the script's own mods keep what they write while playing" '[ $RC = 0 ] && grep -q mine "$G/red4ext/Plugins/let_there_be_flight/settings.json" && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"

section "A GitHub download that fails (GitHub answers 504 for redscript's releases at times)"
newworld ghdown native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
RS="redscript-v0.5.32-windows.zip"
sed "s#file://$FIX/gh/$RS#file://$FIX/gh-unreachable/$RS#" "$NI" > "$T/ni-ghdown.sh"   # its download fails, as GitHub's 504 does
NI_NOW="$NI"; NI="$T/ni-ghdown.sh"
run install --yes --with-flight
expect "the run goes on: NightCoop installs, redscript is listed to download in a browser, and what needs it waits" '[ $RC = 0 ] && [ -f "$G/red4ext/Plugins/NightCoop/NightCoop.dll" ] && [ ! -e "$G/engine/tools/scc_lib.dll" ] && [ ! -e "$G/red4ext/Plugins/let_there_be_flight" ] && [[ "$OUT" == *"could not be downloaded (see above): download each in a browser into $H/Downloads"*"redscript: file://$FIX/gh-unreachable/$RS"* ]] && [[ "$OUT" == *"Let There Be Flight needs redscript, which is not here"* ]]' "$OUT"
printf 'not redscript' > "$D/$RS"
run update --yes
expect "a file of that name with another SHA-256 is not taken" '[ $RC = 0 ] && [ ! -e "$G/engine/tools/scc_lib.dll" ] && [[ "$OUT" == *"redscript: file://$FIX/gh-unreachable/$RS"* ]]' "$OUT"
cp "$FIX/gh/$RS" "$D/$RS"
run update --yes
expect "the copy downloaded in a browser is taken from the Downloads folder (its SHA-256 matching), and what needs it follows" '[ $RC = 0 ] && grep -q "redscript lib 0.5.32" "$G/engine/tools/scc_lib.dll" && [ -f "$G/red4ext/Plugins/let_there_be_flight/let_there_be_flight.dll" ] && [[ "$OUT" != *"could not be downloaded"* ]] && [ -f "$H/.cache/nightcoop-linux/mods/$RS" ]' "$OUT"
rm "$D/$RS"
run update --yes
expect "later runs use the script's own copy, and an installed redscript stays when its download fails" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
rm "$H/.cache/nightcoop-linux/mods/$RS"; run update --yes
expect "with no copy at all, the installed redscript stays, said so" '[ $RC = 0 ] && grep -q "redscript lib 0.5.32" "$G/engine/tools/scc_lib.dll" && [[ "$OUT" == *"keeping the installed redscript: its download failed"* ]]' "$OUT"
NI="$NI_NOW"
newworld r4down native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
sed "s#file://$FIX/red4ext-1.32.3.zip#file://$FIX/gh-unreachable/red4ext-1.32.3.zip#" "$NI" > "$T/ni-r4down.sh"; NI="$T/ni-r4down.sh"   # RED4ext's download fails
r4is() { [ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = "$1" ] && [ "$(hp pever "$G/bin/x64/winmm.dll" product)" = "${2:-$1}" ]; }   # r4is <version> [<of its loader>]
run install --yes
expect "RED4ext's own download failing: without add-ons, NightCoop's build of it is used, which only NightCoop needs" '[ $RC = 0 ] && r4is 1.31.1 1.31.0 && [[ "$OUT" == *"RED4ext 1.32.3 could not be downloaded from GitHub"* ]] && [[ "$OUT" == *"using RED4ext 1.31.1 from the NightCoop archive instead, its own build for game 2.51"* ]]' "$OUT"
run check
expect "check names it, and calls nothing too old" '[[ "$OUT" == *"RED4ext:"*"1.31.1, NightCoop'"'"'s own build of it for game 2.51"* ]] && [[ "${OUT,,}" != *"does not support"* ]]' "$OUT"
run update --yes --no-github-downloads
expect "nor does the next run, which leaves it, with --no-github-downloads too" '[ $RC = 0 ] && r4is 1.31.1 1.31.0 && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [[ "${OUT,,}" != *"does not support"* ]]' "$OUT"
printf 'not RED4ext' > "$D/red4ext-1.32.3.zip"   # a broken download of that name is not taken
BEFORE="$(snapshot "$H")"
run update --yes --with-flight
expect "with add-ons, whose frameworks need RED4ext 1.32, the run stops before anything changes, saying where to put a copy" '[ $RC != 0 ] && [[ "$OUT" == *"run this again later, or download file://$FIX/gh-unreachable/red4ext-1.32.3.zip in a browser into $H/Downloads first"* ]] && [ "$BEFORE" = "$(snapshot "$H")" ]' "$OUT"
run update --yes --with-flight --no-github-downloads
expect "and with --no-github-downloads" '[ $RC != 0 ] && [[ "$OUT" == *"--no-github-downloads: download file://$FIX/gh-unreachable/red4ext-1.32.3.zip in a browser into $H/Downloads and run this again"* ]] && [ "$BEFORE" = "$(snapshot "$H")" ]' "$OUT"
mkdir -p "$H/.cache/nightcoop-linux/red4ext"; printf 'old' > "$H/.cache/nightcoop-linux/red4ext/red4ext-1.31.0.zip"
cp "$FIX/red4ext-1.32.3.zip" "$D/"; run update --yes --with-flight; rm "$D/red4ext-1.32.3.zip"
expect "a copy downloaded in a browser is taken from the Downloads folder, and kept in place of an older one" '[ $RC = 0 ] && r4is 1.32.3 && [ -f "$G/red4ext/Plugins/let_there_be_flight/let_there_be_flight.dll" ] && [ "$(ls "$H/.cache/nightcoop-linux/red4ext")" = red4ext-1.32.3.zip ]' "$OUT"
rm -r -- "$H/.cache/nightcoop-linux/red4ext"; run update --yes
expect "with no copy at all, the installed one stays, said so" '[ $RC = 0 ] && r4is 1.32.3 && [[ "$OUT" == *"keeping the installed RED4ext 1.32.3, which supports this game"* ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
cp "$FIX/pe/r4compat/RED4ext.dll" "$G/red4ext/RED4ext.dll"; BEFORE="$(snapshot "$G")"; run update --yes   # NightCoop's build put back by hand
expect "but NightCoop's build of it will not do beside the frameworks of a set" '[ $RC != 0 ] && [[ "$OUT" == *"run this again later, or download file://$FIX/gh-unreachable/red4ext-1.32.3.zip in a browser"* ]] && [ "$BEFORE" = "$(snapshot "$G")" ]' "$OUT"
newworld r4old native; OSR="$T/os-arch"; BEFORE="$(snapshot "$G")"
run install --yes --nightcoop-zip "$FIX/site/dl/0.1.1-beta.2/NightCoop-0.1.1-beta.2.zip"
expect "nor will the RED4ext 1.30 that an old NightCoop archive bundles" '[ $RC != 0 ] && [[ "$OUT" == *"run this again later, or download file://$FIX/gh-unreachable/red4ext-1.32.3.zip in a browser"* ]] && [ "$BEFORE" = "$(snapshot "$G")" ]' "$OUT"
NI="$NI_NOW"

section "Mods (--with-mods): Virtual Atelier and its stores, Virtual Car Dealer, Drive an Aerial Vehicle, Cyber Drift and more"
newworld mods native; OSR="$T/os-arch"
D="$H/Downloads"; mkdir -p "$D"; NX="$FIX/nexus"
P="$G/red4ext/Plugins"; CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"; DAV="$CETM/DriveAerialVehicle"; PRISTINE_MODS="$(snapshot "$G")"
# The first downloads: Virtual Atelier as Nexus names files since 2026 (a second copy, as the browser names it)
# and its last Basic file (2024); both files of No Intro Videos; Cyber Drift's Light file, a newer one that is not
# Light, and its 2.3 file
cp "$NX/Virtual Atelier - Basic-2987-1-2-4-1706771312.zip" \
   "$NX/No Intro Videos-533-0-5-1721546294.zip" "$NX/No Intro Videos - redscript-533-0-8-1760416944.zip" \
   "$NX/CyberDrift 2.0 Light for game ver. 2.31 8306 2.31 2026-08-03T18-29Z 4rpqrKU17.zip" \
   "$NX/Cyber Drift 2.0 for game ver. 2.5 8306 2.5 2026-11-03T10-00Z Rq4tLm9Wx.zip" \
   "$NX/Cyber Drift for game 2.3 TweakXL-8306-2-3-1754137206.zip" "$D/"
cp "$NX/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$D/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7 (1).zip"
cp "$NX/Virtual Atelier - Basic-2987-1-2-4-1706771312.zip" "$D/Virtual Atelier - Translation sources 2987 1.6.5 2026-12-24T09-00Z Co8doe62p.zip"   # newer, and not the mod
# xdg-user-dir names the home folder when no Downloads folder is set; ~/Downloads is used then
mkdir -p "$T/xdg-unset" "$T/xdg-fr"
printf '#!/bin/sh\necho "$HOME"\n' > "$T/xdg-unset/xdg-user-dir"; printf '#!/bin/sh\necho "$HOME/T\303\251l\303\251chargements"\n' > "$T/xdg-fr/xdg-user-dir"
chmod +x "$T/xdg-unset/xdg-user-dir" "$T/xdg-fr/xdg-user-dir"
# a stand-in df that notes the folder it is asked about, so a test sees where the mods are unpacked
mkdir -p "$T/systmp" "$T/df-spy"
printf '#!/bin/sh\nfor a; do last="$a"; done\nprintf "%%s\\n" "$last" >> "%s"\necho Avail; echo 999999999999\n' "$T/df-asked" > "$T/df-spy/df"
chmod +x "$T/df-spy/df"
RUNENV=(TMPDIR="$T/systmp"); PATH="$T/df-spy:$T/xdg-unset:$PATH" run install --yes --with-mods; RUNENV=()
expect "the mods are unpacked in ~/.cache/nightcoop-linux/tmp, not in /tmp (TMPDIR), and that folder is removed at the end" 'grep -qF "$H/.cache/nightcoop-linux/tmp/nightcoop." "$T/df-asked" && ! grep -qF "$T/systmp" "$T/df-asked" && [ ! -e "$H/.cache/nightcoop-linux/tmp" ] && [ -z "$(ls -A "$T/systmp")" ]' "$(cat "$T/df-asked")"
expect "the frameworks come from GitHub, Mod Settings and Audioware among them" '[ $RC = 0 ] && [ "$(fver "$G/bin/x64/plugins/cyber_engine_tweaks.asi")" = 1.39.2 ] && [ -f "$G/bin/x64/version.dll" ] && [ "$(fver "$P/Codeware/Codeware.dll")" = 1.22.5 ] && [ -f "$P/TweakXL/TweakXL.dll" ] && [ -f "$P/ArchiveXL/ArchiveXL.dll" ] && grep -q "redscript lib 0.5.32" "$G/engine/tools/scc_lib.dll" && [ "$(fver "$P/mod_settings/mod_settings.dll")" = 0.2.39 ] && [ -f "$P/audioware/audioware.dll" ]' "$OUT"
expect "Cyber Engine Tweaks loads from the first run: its override is set" '[ "$(hp reg-get "$PFX/user.reg" "$REG_KEY" version)" = native,builtin ] && [[ "$(launch_opts)" == *"winmm,version=n,b"* ]]' "$(launch_opts)"
expect "Virtual Atelier as Nexus names files since 2026 (a browser's second copy), not its 2024 Basic file or its newer translation sources" '[ -f "$G/r6/scripts/virtual-atelier-full/Config.reds" ] && [ ! -e "$G/r6/scripts/VirtualAtelier" ]' "$OUT"
expect "No Intro Videos: the archive file, never the redscript one" '[ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ ! -e "$G/r6/scripts/NoIntroVideos" ]' "$OUT"
expect "the mod set brings Input Loader, but not Let There Be Flight, which comes with --with-flight only" '[ "$(fver "$P/input_loader/input_loader.dll")" = 0.2.7 ] && [ ! -e "$P/let_there_be_flight" ] && [[ "$OUT" != *"Let There Be Flight is no longer"* ]]' "$OUT"
expect "Cyber Drift: the Light file, over a newer full one and the one for 2.3" '[ -f "$CETM/CyberDrift Light/init.lua" ] && [ ! -e "$CETM/CyberDrift" ] && [ ! -e "$G/r6/tweaks/CyberDrift" ] && [[ "$OUT" != *"does not look like the light file"* ]]' "$OUT"
expect "what is not downloaded yet is listed with its Nexus page" '[[ "$OUT" == *"A.G.I.S. (the main file, A.G.I.S. - All Game Items Store): https://www.nexusmods.com/cyberpunk2077/mods/10909?tab=files"* ]] && [[ "$OUT" == *"Night City Marketplace: https://www.nexusmods.com/cyberpunk2077/mods/4433?tab=files"* ]] && [[ "$OUT" == *"Quick Stash: https://www.nexusmods.com/cyberpunk2077/mods/30016?tab=files"* ]] && [[ "$OUT" == *"Native Settings UI: https://www.nexusmods.com/cyberpunk2077/mods/3518?tab=files"* ]] && [[ "$OUT" == *"Virtual Car Dealer (the main file Virtual Car Dealer, not its ClaimVehicles or Browser Extension files): https://www.nexusmods.com/cyberpunk2077/mods/4454?tab=files"* ]] && [[ "$OUT" == *"Drive an Aerial Vehicle (the main file Drive an Aerial Vehicle, not the translation or sample files): https://www.nexusmods.com/cyberpunk2077/mods/13842?tab=files"* ]]' "$OUT"
run check
expect "check lists the mods and what is missing" '[[ "$OUT" == *"Mods:"*"Virtual Atelier 1.6.4, No Intro Videos 0.5, Cyber Drift 2.31, with redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Input Loader 0.2.7, Codeware 1.22.5, Cyber Engine Tweaks 1.39.2, Mod Settings 0.2.39, Audioware 1.12.3 (kept up to date by this script)"* ]] && [[ "$OUT" == *"Let There Be Flight:"*"not installed (--with-flight adds its flying cars"* ]] && [[ "$OUT" == *"missing: Native Settings UI, A.G.I.S., Night City Marketplace, Virtual Car Dealer, Quick Stash, Drive an Aerial Vehicle"* ]]' "$OUT"
find "$D" -maxdepth 1 -type f -delete   # the Downloads folder cleaned up: the installer kept its own copies
AGIS="$G/r6/scripts/A.G.I.S. - All Game Items Store"   # with the newer add-on files of A.G.I.S. and Virtual Car Dealer, which their rules pass over
cp "$NX/A.G.I.S. - All Game Items Store 10909 2.0.0 2026-12-17T12-11Z ebPkbzBZD.zip" "$NX/A.G.I.S - Extension Example 10909 2.0.0 2026-12-17T12-12Z sHlUHDYVl.zip" \
   "$NX/Darks Night City Marketplace-4433-2-3-0-1757877636.zip" "$NX/Quick Stash-30016-v1-1-1779816414.zip" \
   "$NX/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$NX/Virtual Car Dealer - ClaimVehicles 4454 3.0.2 2026-12-04T06-06Z OCk3C5RMv.zip" \
   "$NX/Native Settings UI 1.97 3518 1.97 2026-10-22T15-26Z cB3xB00Va.zip" "$NX/Drive an Aerial Vehicle 13842 3.6.0 2026-12-17T13-38Z aI50IAHv0.zip" "$D/"
run update --yes
expect "the rest install once downloaded: the main files of A.G.I.S. and Virtual Car Dealer, not their add-ons, though newer" '[ $RC = 0 ] && [ -f "$AGIS/core/agis_store_api.reds" ] && [ ! -e "$G/r6/scripts/AgisExtensionExample" ] && [ ! -e "$G/r6/scripts/ClaimVehicles" ] && [ -f "$G/r6/scripts/NCMarketplace/stores.reds" ] && [ -f "$CETM/QuickStash/init.lua" ] && [ -f "$G/r6/scripts/VirtualCarDealer/core/CarDealer-System.reds" ] && [ -f "$CETM/nativeSettings/init.lua" ] && [ -f "$DAV/init.lua" ] && [ -f "$P/DriveAerialVehicle/DriveAerialVehicle.dll" ]' "$OUT"
expect "the mods downloaded first stay, from the installer's own copies" '[ -f "$G/r6/scripts/virtual-atelier-full/Config.reds" ] && [ -f "$CETM/CyberDrift Light/init.lua" ] && [[ "$OUT" != *"cyberpunk2077/mods/2987?tab=files"* ]]' "$OUT"
expect "co-op notes: Quick Stash, and cars and AVs of mods" '[[ "$OUT" == *"Quick Stash in co-op: NightCoop brings a guest'"'"'s own stash into the host'"'"'s world and home again"* ]] && [[ "$OUT" == *"otherwise NightCoop shows a game car with as many seats"* ]]' "$OUT"
B1="$(newest_backup)"
run update --yes
expect "with everything downloaded and in place, a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ "$(newest_backup)" = "$B1" ]' "$OUT"
# Playing: Drive an Aerial Vehicle saves its settings and learns the map; Cyber Drift's car list is edited
printf '{"language": "jp-jp"}\n' > "$DAV/Data/user_setting_v3.json"; printf 'learned 0 0' > "$DAV/Data/map_bin/chunk_0_0.bin"
printf 'learned 0 1' > "$DAV/Data/map_bin/chunk_0_1.bin"; printf '{"cars": ["mine"]}\n' > "$CETM/CyberDrift Light/custom/car_list.json"
printf 'SQLite format 3' > "$CETM/CyberDrift Light/db.sqlite3"
run update --yes
expect "files the mods write to while the game runs stay as the player has them" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && grep -q jp-jp "$DAV/Data/user_setting_v3.json" && grep -q "learned 0 0" "$DAV/Data/map_bin/chunk_0_0.bin" && grep -q mine "$CETM/CyberDrift Light/custom/car_list.json" && grep -q SQLite "$CETM/CyberDrift Light/db.sqlite3"' "$OUT"
cp "$FIX/nexus-later/Drive an Aerial Vehicle 13842 3.6.1 2026-12-24T09-30Z Zx81kQp0a.zip" "$D/"
run update --yes
expect "a new release replaces only what it changed: the settings stay, its new map file comes in (backed up)" '[ $RC = 0 ] && grep -q jp-jp "$DAV/Data/user_setting_v3.json" && grep -q "map 0 0 v2" "$DAV/Data/map_bin/chunk_0_0.bin" && grep -q "learned 0 1" "$DAV/Data/map_bin/chunk_0_1.bin" && [ "$(cat "$(newest_backup)game/bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/map_bin/chunk_0_0.bin")" = "learned 0 0" ]' "$OUT"
cp "$FIX/nexus-bad/No Intro Videos-533-0-6-1730000000.zip" "$D/"
run update --yes
expect "a newer download without game folders is passed over for the copy that works" '[ $RC = 0 ] && [[ "$OUT" == *"No Intro Videos-533-0-6-1730000000.zip has no game folders"* ]] && [[ "$OUT" != *"none of its downloads can be used"* ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ]' "$OUT"
rm "$H/.cache/nightcoop-linux/mods/No Intro Videos-533-0-5-1721546294.zip"   # no good copy left
printf 'not a zip' > "$D/No Intro Videos-533-0-7-1740000000.zip"
run update --yes
expect "with no usable download at all, the installed copy stays" '[ $RC = 0 ] && [[ "$OUT" == *"could not unpack No Intro Videos-533-0-7-1740000000.zip: not a usable zip archive"* ]] && [[ "$OUT" == *"keeping the installed No Intro Videos: none of its downloads can be used"* ]] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ]' "$OUT"
rm "$D/No Intro Videos-533-0-6-1730000000.zip" "$D/No Intro Videos-533-0-7-1740000000.zip"
run update --yes --without-flight
expect "--without-flight with the mod set on, which does not bring it: nothing to remove" '[ $RC = 0 ] && [[ "$OUT" == *"--without-flight: this script has not installed Let There Be Flight; nothing to remove"* ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run update --yes --with-flight
expect "both sets: Let There Be Flight and the shared frameworks once" '[ $RC = 0 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.4.19 ] && [[ "$OUT" == *"Add-ons: flight, mods"* ]]' "$OUT"
run update --yes --without-mods
expect "--without-mods removes the mods, those inside Cyber Engine Tweaks' folder too" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/virtual-atelier-full" ] && [ ! -e "$AGIS" ] && [ ! -e "$G/r6/scripts/VirtualCarDealer" ] && [ ! -e "$CETM/QuickStash" ] && [ ! -e "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ ! -e "$CETM/CyberDrift Light" ] && [ ! -e "$DAV" ] && [ ! -e "$P/DriveAerialVehicle" ]' "$OUT"
expect "the frameworks stay, and the flight set keeps its own" '[ -f "$G/bin/x64/plugins/cyber_engine_tweaks.asi" ] && [ -f "$G/bin/x64/plugins/cyber_engine_tweaks/scripts/autoexec.lua" ] && [ -f "$P/Codeware/Codeware.dll" ] && [ -f "$P/TweakXL/TweakXL.dll" ] && [ -f "$P/mod_settings/mod_settings.dll" ] && [ -f "$P/audioware/audioware.dll" ] && [ -f "$CETM/nativeSettings/init.lua" ] && [ -f "$P/let_there_be_flight/let_there_be_flight.dll" ]' "$OUT"
run check
expect "check: the flight set still kept up to date, the mods no longer" '[[ "$OUT" == *"Let There Be Flight:"*"0.4.19, with redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Input Loader 0.2.7 (kept up to date"* ]] && [[ "$OUT" == *"Mods:"*"not installed by this script (add --with-mods)"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_MODS" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_MODS") <(snapshot "$G"))"
newworld modsneeds native; OSR="$T/os-arch"; D="$H/Téléchargements"; mkdir -p "$D"   # a French desktop's Downloads folder
cp "$NX/A.G.I.S. - All Game Items Store 10909 2.0.0 2026-12-17T12-11Z ebPkbzBZD.zip" "$NX/Virtual Atelier - Basic-2987-1-2-4-1706771312.zip" "$NX/No Intro Videos - redscript-533-0-8-1760416944.zip" \
   "$NX/Drive an Aerial Vehicle 13842 3.6.0 2026-12-17T13-38Z aI50IAHv0.zip" "$NX/Cyber Drift 2.0 for game ver. 2.31 8306 2.31 2026-07-03T23-03Z ymA1m8KJ2.zip" "$D/"
PATH="$T/xdg-fr:$PATH" run install --yes --with-mods
expect "a download too old for the game patch is passed over, saying why" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/VirtualAtelier" ] && [[ "$OUT" == *"Virtual Atelier - Basic-2987-1-2-4-1706771312.zip is Virtual Atelier 1.2.4; game 2.51 needs 1.6.4 or newer"* ]]' "$OUT"
expect "the redscript file of No Intro Videos is not installed, saying why and what to take" '[ ! -e "$G/r6/scripts/NoIntroVideos" ] && [[ "$OUT" == *"is not installed: it is the redscript file of No Intro Videos"* ]] && [[ "$OUT" == *"No Intro Videos (the archive file): https://www.nexusmods.com/cyberpunk2077/mods/533?tab=files"* ]]' "$OUT"
expect "a store without Virtual Atelier is left out (it would stop every script compiling)" '[ ! -e "$G/r6/scripts/A.G.I.S. - All Game Items Store" ] && [[ "$OUT" == *"A.G.I.S. needs Virtual Atelier, which is not here"* ]] && [[ "$OUT" == *"Virtual Atelier (the main file Virtual Atelier, not its Translation sources): https://www.nexusmods.com/cyberpunk2077/mods/2987?tab=files"* ]]' "$OUT"
expect "Drive an Aerial Vehicle without Native Settings UI is left out" '[ ! -e "$G/bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle" ] && [[ "$OUT" == *"Drive an Aerial Vehicle needs Native Settings UI, which is not here"* ]]' "$OUT"
expect "Cyber Drift's other file is used when the Light one is not there, with a warning" '[ -f "$G/bin/x64/plugins/cyber_engine_tweaks/mods/CyberDrift/init.lua" ] && [[ "$OUT" == *"does not look like the light file of Cyber Drift; using it anyway"* ]]' "$OUT"
cp "$NX/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$D/Virtual_Atelier_2987_1.6.4_2026-10-25T17-42Z_HncQn22j7.zip"   # saved with underscores
PATH="$T/xdg-fr:$PATH" run update --yes
expect "a download saved with underscores for spaces is recognised, and the store follows" '[ $RC = 0 ] && [ -f "$G/r6/scripts/virtual-atelier-full/Config.reds" ] && [ -f "$G/r6/scripts/A.G.I.S. - All Game Items Store/core/agis_store_api.reds" ]' "$OUT"
# Too little room in the working folder (a stand-in df says 1000 bytes are free): the run stops before it
# unpacks a mod, saying where and how much, and the game folder is as it was; NIGHTCOOP_TMPDIR picks another
newworld lowspace native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$T/df-low"
cp "$FIX/nexus/No Intro Videos-533-0-5-1721546294.zip" "$D/"
printf '#!/bin/sh\necho Avail; echo 1000\n' > "$T/df-low/df"; chmod +x "$T/df-low/df"; BEFORE_LOW="$(snapshot "$G")"
PATH="$T/df-low:$PATH" run install --yes --with-mods
expect "a working folder without room for a mod stops the run before it unpacks, saying where and what to do; the game folder is as it was" '[ $RC != 0 ] && [[ "$OUT" == *"not enough space to unpack"* ]] && [[ "$OUT" == *"in $H/.cache/nightcoop-linux/tmp, which has 1000B free"* ]] && [[ "$OUT" == *"NIGHTCOOP_TMPDIR"* ]] && [ "$BEFORE_LOW" = "$(snapshot "$G")" ] && [ ! -e "$H/.cache/nightcoop-linux/tmp" ]' "$OUT"
mkdir -p "$T/work-elsewhere"; rm -f "$T/df-asked"
RUNENV=(NIGHTCOOP_TMPDIR="$T/work-elsewhere"); PATH="$T/df-spy:$PATH" run install --yes --with-mods; RUNENV=()
expect "NIGHTCOOP_TMPDIR picks the working folder; a folder of the player's stays, emptied" '[ $RC = 0 ] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && grep -qF "$T/work-elsewhere/nightcoop." "$T/df-asked" && [ -d "$T/work-elsewhere" ] && [ -z "$(ls -A "$T/work-elsewhere")" ] && [ ! -e "$H/.cache/nightcoop-linux/tmp" ]' "$OUT"
newworld mods7z native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$T/niv7z"
python3 -I -m zipfile -e "$FIX/nexus/No Intro Videos-533-0-5-1721546294.zip" "$T/niv7z"
if command -v bsdtar >/dev/null 2>&1; then   # Arch, CachyOS and SteamOS have it (pacman needs libarchive)
    ln -s /etc/hostname "$T/niv7z/archive/pc/mod/elsewhere"
    bsdtar --format 7zip -cf "$D/No Intro Videos-533-0-5-1721546294.7z" -C "$T/niv7z" archive
    run install --yes --with-mods
    expect "a 7z download is unpacked with bsdtar, without the links in it (nor what they point to)" '[ $RC = 0 ] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ ! -e "$G/archive/pc/mod/elsewhere" ] && [ ! -L "$G/archive/pc/mod/elsewhere" ]' "$OUT"
    # The Nissan Silvia S14's 7z marks its Dedka Auto Shop folders read-only (Windows' attribute), which bsdtar
    # keeps. Run as a normal user is (root here gives up its override of file permissions), the file the script
    # leaves out, and a link put beside it, must still go, and the run must leave no temporary folder behind.
    DK="$T/s14/bin/x64/plugins/cyber_engine_tweaks/mods/Dedka Auto Shop"
    python3 -I -m zipfile -e "$FIX/round3/S14 Nomad Main files and Livery 1 25997 1.1 2026-10-31T10-30Z UQrhQSION.zip" "$T/s14"
    ln -s /etc/hostname "$DK/cars/elsewhere"; chmod 555 "$DK/cars" "$DK"
    bsdtar --format 7zip -cf "$D/S14 Nomad Main files and Livery 1 25997 1.1 2026-10-31T10-30Z UQrhQSION.7z" -C "$T/s14" archive bin r6
    chmod 755 "$DK" "$DK/cars"
    cp "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX/round3/manufacturers 7855 1.1 2026-10-31T22-56Z rxs7xRes9.zip" "$D/"
    if [ "$(id -u)" = 0 ] && command -v setpriv >/dev/null 2>&1; then
        RUNAS=(setpriv "--inh-caps=-dac_override,-dac_read_search" "--bounding-set=-dac_override,-dac_read_search" --)
    fi
    run update --yes --with-mods; RUNAS=()
    expect "a 7z whose folders are read-only (the Silvia's): what the script leaves out, and a link, stay out; no temporary folder is left behind" '[ $RC = 0 ] && [ -f "$G/r6/tweaks/ctrlsec/ctrlsec_UnboundS14_Nomad.yaml" ] && [ -f "$G/archive/pc/mod/ctrlsec_s14unbound_nomad.archive" ] && [ ! -e "$G/bin/x64/plugins/cyber_engine_tweaks/mods/Dedka Auto Shop" ] && [ ! -e "$H/.cache/nightcoop-linux/tmp" ] && [[ "$OUT" != *"Permission denied"* ]]' "$OUT"
else
    printf '7z\274\257\047\034' > "$D/No Intro Videos-533-0-5-1721546294.7z"
    run install --yes --with-mods
    expect "without bsdtar, a 7z download is left out, saying why, and the rest installs" '[ $RC = 0 ] && [[ "$OUT" == *"a .7z archive needs bsdtar (from libarchive) to unpack"* ]] && [[ "$OUT" == *"No Intro Videos is left out"* ]] && [ ! -e "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ -f "$G/bin/x64/plugins/cyber_engine_tweaks.asi" ]' "$OUT"
fi

section "Mods (--with-mods): clothing stores and outfits, car and bike packs, Vehicle Customizer"
newworld style native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"   # Iconic Shops needs Phantom Liberty
P="$G/red4ext/Plugins"; VC="$G/bin/x64/plugins/cyber_engine_tweaks/mods/VehicleCustomizerSVE"; PRISTINE_STYLE="$(snapshot "$G")"
ZCORE="$FIX/round5/Zenitex Core Dependency 16356 5.1.8 2026-08-21T11-39Z JSKWSQkA8.zip"   # every Zenitex outfit needs it
cp "$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX"/style/* "$ZCORE" "$D/"
run install --yes --with-mods
expect "the clothing stores, and the Zenitex outfits by their main files only (no Alt. Colors, GS or Gymfiend file)" '[ $RC = 0 ] && [ -f "$G/r6/scripts/AllVanillaClothes/store.reds" ] && [ -f "$G/r6/scripts/iconicshop/shops/top.reds" ] && [ -f "$G/r6/scripts/ScorpionTank/scorpion_zenitex_virtual_atelier.reds" ] && ( for i in mask harness jacket pads pants gloves; do [ -f "$G/r6/tweaks/scorpiontank/zenitex_$i.yaml" ] && [ ! -e "$G/r6/tweaks/scorpiontank/zenitex_${i}_gs.yaml" ] || exit 1; done ) && [ ! -e "$G/r6/tweaks/scorpiontank/zenitex_mask_alt.yaml" ] && [ -f "$G/r6/tweaks/scorpiontank/comfy_boots.yaml" ] && [ ! -e "$G/r6/tweaks/scorpiontank/comfy_boots_gymfiend.yaml" ] && [ ! -e "$G/codes.txt" ]' "$OUT"
expect "both car packs of one Nexus mod, the bikes' main file only, the Supra and the Porsche with what they need" '[ -f "$G/r6/tweaks/VirtualCarDealer/car_pack_1.yaml" ] && [ -f "$G/r6/tweaks/VirtualCarDealer/car_pack_2.yaml" ] && [ -f "$G/r6/tweaks/Methodd/Methodd_Edge/mthdd_Methodd_Edge.yaml" ] && [ -f "$G/archive/pc/mod/BDF_DRe_ArchV4.archive" ] && [ ! -e "$G/archive/pc/mod/BDF_DRe_ArchV4_Mirrors.archive" ] && [ ! -e "$G/archive/pc/mod/dre_cyberhelmets.archive" ] && [ -f "$G/r6/tweaks/VehicleExitFix/exit.yaml" ] && [ -f "$G/r6/tweaks/krnlnik/supra.yaml" ] && [ ! -e "$G/r6/tweaks/krnlnik/supra_colors.yaml" ] && [ -f "$G/r6/scripts/VMF/vmf.reds" ] && [ -f "$G/archive/pc/mod/porsche_gt3rs.archive" ] && [ ! -e "$G/archive/pc/mod/porsche_gt3rs_grey_red.archive" ] && [ -f "$G/archive/pc/mod/MaterialTextureOverride.archive" ] && [ ! -e "$G/mods/MaterialTextureOverride" ]' "$OUT"
expect "Vehicle Customizer: its one file, out of the folder it is packed in" '[ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && [ -f "$VC/external/Cron.lua" ] && [ ! -e "$G/Vehicle Customizer SVE 4dot1" ]' "$OUT"
expect "co-op notes: outfits of mods, and Vehicle Customizer's language" '[[ "$OUT" == *"a partner without the same outfit mod sees a plain game piece"* ]] && [[ "$OUT" == *"Vehicle Customizer works only with the game'"'"'s language set to English"* ]]' "$OUT"
expect "no garage note for the cars defined in .tweak files: NightCoop 0.2.1 opens a guest's cars of any mod" '[[ "$OUT" != *"these mods use .tweak files"* ]]' "$OUT"
printf '{"Quadra": "Mizutani"}\n' > "$VC/replacements.json"   # customisations saved while playing, in a file no release ships
run update --yes
expect "Vehicle Customizer's saved customisations stay; a rerun changes nothing" '[ $RC = 0 ] && grep -q Mizutani "$VC/replacements.json" && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run update --yes --without-mods
expect "--without-mods removes the clothing and vehicles; Material and Texture Override, Zenitex Core Dependency and Input Loader stay as frameworks" '[ $RC = 0 ] && [ -f "$P/input_loader/input_loader.dll" ] && [ ! -e "$G/r6/scripts/iconicshop" ] && [ ! -e "$G/r6/tweaks/scorpiontank/zenitex_mask.yaml" ] && [ -f "$G/r6/tweaks/scorpiontank/#_scorpion_zenitex_core_dependency.yaml" ] && [ ! -e "$G/r6/tweaks/VirtualCarDealer" ] && [ ! -e "$G/archive/pc/mod/porsche_gt3rs.archive" ] && [ ! -e "$VC" ] && [ -f "$G/archive/pc/mod/MaterialTextureOverride.archive" ]' "$OUT"
run uninstall --yes
expect "uninstall leaves the file Vehicle Customizer saved while playing, which no install put there, and names the folder it stays in" '[ $RC = 0 ] && grep -q Mizutani "$VC/replacements.json" && [[ "$OUT" == *"left in place because they now hold other files"*"bin/x64/plugins"* ]]' "$OUT"
rm -f -- "$VC/replacements.json"; rmdir -- "$VC" "$G/bin/x64/plugins/cyber_engine_tweaks/mods" "$G/bin/x64/plugins/cyber_engine_tweaks" "$G/bin/x64/plugins" 2>/dev/null
expect "uninstall puts the rest of the game folder back exactly" '[ "$PRISTINE_STYLE" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_STYLE") <(snapshot "$G"))"
newworld stylepack native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
cp "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX/style/Virtual Car Dealer - Car Pack 2-4625-1-9-0-1675361670.zip" \
   "$FIX/style/Vehicle Customizer SVE 4dot1 9034 4.1 2026-12-19T13-29Z q7jg7fkxa.zip" "$D/"
VC="$G/bin/x64/plugins/cyber_engine_tweaks/mods/VehicleCustomizerSVE"; mkdir -p "$VC"   # an older one, installed by hand
printf -- '-- vehicle customizer 3.1\n' > "$VC/init.lua"; printf '{"Quadra": ["basic"]}\n' > "$VC/options.json"; printf '{"Quadra": "Mizutani"}\n' > "$VC/replacements.json"
run install --yes --with-mods
expect "a release gets its own code and data over an older copy installed by hand; the customisations saved in that one stay" '[ $RC = 0 ] && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && grep -q new "$VC/options.json" && grep -q Mizutani "$VC/replacements.json"' "$OUT"
expect "one file of a mod with two: Car Pack 2 installs, Car Pack 1 is listed, without a word about the other's file" '[ $RC = 0 ] && [ -f "$G/r6/tweaks/VirtualCarDealer/car_pack_2.yaml" ] && [[ "$OUT" == *"Vehicle Pack Basic 1 (Car Pack 1): https://www.nexusmods.com/cyberpunk2077/mods/4625?tab=files"* ]] && [[ "$OUT" != *"Car Pack 2-4625-1-9-0-1675361670.zip is not installed"* ]]' "$OUT"
cp "$FIX/round12/Turbo Z update 2.5 hotfix 29122 2.11.1 2026-10-31T10-24Z cB3xB0Tbt.zip" "$D/"
run update --yes
expect "an update file alone is not taken for its main file: the update waits for it" '[ $RC = 0 ] && [ ! -e "$G/archive/pc/mod/ctrlsec_quadra_turbo_z.archive" ] && [[ "$OUT" == *"Quadra Turbo Z Hotfix needs Quadra Turbo Z, which is not here"* ]] && [[ "$OUT" == *"Quadra Turbo Z (the main file Quadra Turbo-Z, not the rim, neon, grip or colour options): https://www.nexusmods.com/cyberpunk2077/mods/29122?tab=files"* ]]' "$OUT"

# ------------------------------------- the third round, and Equipment-EX ----
section "Mods (--with-mods): three cars, the clothes of three stores, Impact FX, Immersive Audio Distance; Equipment-EX"
newworld round3 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
PRISTINE_R3="$(snapshot "$G")"
cp "$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX"/round3/* "$D/"
# the GR Yaris's drift tune as a later release, newer than the main file: the rule still takes the main file
cp "$FIX/round3/Toyota Yaris GR Drift Handling Spec (Tune Only) 34357 1 2026-10-29T18-57Z Co8doe62d.zip" "$D/Toyota Yaris GR Drift Handling Spec (Tune Only) 34357 3.4 2026-11-20T09-00Z Co8doe62e.zip"
cp "$FIX/round3/Immersive Audio Distance (2.5) 36809 1.2.2 2026-12-09T01-15Z bWY8WhFmE.zip" "$D/Immersive Audio Distance (2.5) 36809 1.2.3 2026-12-24T09-00Z Co8doe62k.zip"   # and its file for 2.5
came() { grep -q -F -- "$2" "$G/$1" 2>/dev/null; }   # came <file> <part of a download's name>: the file is that download's
run install --yes --with-mods
expect "the three cars: the GR Yaris's main file and kit, not its drift tune (a newer release of it too); the Silvia with what it needs, not its second livery; not xa1res's Apollo and Countachs, silent without AudioXL, though their downloads are there" '[ $RC = 0 ] && [ ! -e "$G/r6/tweaks/xaires" ] && [ ! -e "$G/r6/scripts/xaires_countach" ] && [ -f "$G/r6/tweaks/FIGI6_Oka/vaz1111_oka.yaml" ] && came r6/tweaks/toyota_gr_yaris/toyota_gr_yaris.yaml "All Purpose" && [ -f "$G/archive/pc/mod/00_Toyota_Yaris_GR_RocketBunny.archive" ] && [ -f "$G/r6/tweaks/ctrlsec/ctrlsec_UnboundS14_Nomad.yaml" ] && [ ! -e "$G/archive/pc/mod/Livery_2.archive" ] && [ -f "$G/archive/pc/mod/car_manuf.archive" ]' "$OUT"
expect "Impact FX, and Immersive Audio Distance's file for 2.51, not those for 2.31 and 2.5 (a newer one too)" '[ -f "$G/r6/scripts/CinematicImpactFX/CinematicImpactFX.reds" ] && came "r6/scripts/Immersive Audio Distance/ImmersiveAudioDistance.reds" "Immersive Audio Distance (2.51)"' "$OUT"
expect "The RVC00N Dumpster 3 with VendorsXL and Deceptious Quest Core; its garments, the Fifth Element's all-in-one file and Dexter's three" '[ -f "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_TheRVC00NDumpster3.yaml" ] && [ -f "$G/r6/scripts/VendorsXL/VendorsXL.reds" ] && [ -f "$G/archive/pc/mod/zDeceptiousQuestCore.archive" ] && [ -f "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_Clothes_GoliathCoat.yaml" ] && [ -f "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_Clothes_KnifeBandolier.yaml" ] && came archive/pc/mod/PinkyDude_Clothes_TFEC_LeelooPants.archive "ALL IN ONE" && ( for p in pants vest shoes; do [ -f "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_Clothes_DexterFit_$p.yaml" ] || exit 1; done )' "$OUT"
expect "Street Ninja's store and clothes, Nola Dreamer's store and accessories; not the photo-mode clothes of Veegee and Dolly Go-Go, though downloaded; no read-me, code list or PDF in the game folder" '[ ! -e "$G/r6/scripts/veegee_shop_3.reds" ] && [ ! -e "$G/Veegee Shop 3" ] && [ ! -e "$G/r6/tweaks/Veegee" ] && [ ! -e "$G/r6/tweaks/fairyexe" ] && [[ "$OUT" != *"Veegee"* ]] && [[ "$OUT" != *"Dolly"* ]] && [ -f "$G/r6/tweaks/StreetNinja20_Collection.yaml" ] && [ -f "$G/bin/x64/plugins/cyber_engine_tweaks/mods/StreetNinjaShopOrder/init.lua" ] && [ -f "$G/r6/scripts/ND_Accessories_store.reds" ] && [ -f "$G/r6/tweaks/nola_dreamer/ND_AirPods_Max_FemV.yaml" ] && [ -f "$G/r6/tweaks/nola_dreamer/ND_Spiked_Collar_BothV.yaml" ] && [ ! -e "$G/veegee_urban_techwear_outfit_code.txt" ] && [ ! -e "$G/StreetNinja20_Collection_README.txt" ] && [ ! -e "$G/StreetNinjaStreetwearShop_README.txt" ] && [ ! -e "$G/Street_Ninja_Remake_1.14.0_Item_Catalog.pdf" ]' "$OUT"
expect "Equipment-EX only when asked; co-op notes on outfits, layers and VendorsXL; the clothes no store sells" '[ ! -e "$G/r6/scripts/EquipmentEx" ] && [[ "$OUT" == *"a partner without the same outfit mod sees a plain game piece"* ]] && [[ "$OUT" == *"worn together with Equipment-EX"* ]] && [[ "$OUT" == *"VendorsXL changes how every vendor restocks"* ]] && [[ "$OUT" == *"No store of the set sells Nola Dreamer'"'"'s mini dress"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing, and names nothing as gone from the set" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [[ "$OUT" != *"no longer part of the set"* ]]' "$OUT"
run update --yes --with-equipment-ex
expect "--with-equipment-ex adds its main file, not the Hide Hub Buttons patch, and says what partners see of its outfits" '[ $RC = 0 ] && [ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [ ! -e "$G/r6/scripts/EquipmentEx/EquipmentEx.HideHubButtons.reds" ] && [[ "$OUT" == *"Equipment-EX in co-op: NightCoop shows partners one piece per game slot of your outfit"* ]] && [[ "$OUT" != *"worn together with Equipment-EX"* ]]' "$OUT"
run check
expect "check: Equipment-EX is kept up to date, with its frameworks" '[[ "$OUT" == *"Equipment-EX:"*"Equipment EX 1.2.10, with redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Codeware 1.22.5 (kept up to date by this script)"* ]]' "$OUT"
run update --yes --without-equipment-ex
expect "--without-equipment-ex takes it out again; the mods stay" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/EquipmentEx" ] && [ -f "$G/r6/tweaks/StreetNinja20_Collection.yaml" ]' "$OUT"
run update --yes --without-mods
expect "--without-mods removes the cars and clothes; VendorsXL, Deceptious Quest Core and Vehicle Manufacturers Resource stay" '[ $RC = 0 ] && [ ! -e "$G/r6/tweaks/xaires" ] && [ ! -e "$G/r6/tweaks/nola_dreamer" ] && [ ! -e "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_Clothes_GoliathCoat.yaml" ] && [ -f "$G/r6/scripts/VendorsXL/VendorsXL.reds" ] && [ -f "$G/archive/pc/mod/zDeceptiousQuestCore.archive" ] && [ -f "$G/archive/pc/mod/car_manuf.archive" ]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R3" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R3") <(snapshot "$G"))"
newworld round3needs native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
cp "$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/round3/Goliath Coat "* "$FIX/round3/The RVC00N Dumpster 3 "* "$FIX/round3/Deceptious Quest Core "* "$D/"
run install --yes --with-mods
expect "without VendorsXL the RVC00N store waits and says why; its garment installs" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/PinkyDude_TheRVC00NDumpster3.reds" ] && [ -f "$G/r6/tweaks/PinkyDude_TheRVC00NDumpster3/PinkyDude_Clothes_GoliathCoat.yaml" ] && [[ "$OUT" == *"RVC00N Dumpster 3 needs VendorsXL, which is not here"* ]] && [[ "$OUT" != *"No store of the set sells"* ]]' "$OUT"
newworld retired native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
PRISTINE_RT="$(snapshot "$G")"
cp "$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX"/round3/* "$D/"
# an earlier table, with Veegee's photo-mode outfit and store, which the set no longer has
awk '{ print } /^ADDON_SETS="$/ { print "Urban_Techwear_Outfit 2.51 mods mod - - 1.0 nexus:25512"; print "Veegee_Shop_3 2.51 mods mod - - 1.5.2 nexus:18890" }' "$NI" > "$T/ni-earlier.sh"
NI_NOW="$NI"; NI="$T/ni-earlier.sh"; run install --yes --with-mods; NI="$NI_NOW"
expect "the earlier table installs Veegee's outfit and store" '[ $RC = 0 ] && [ -f "$G/r6/scripts/veegee_shop_3.reds" ] && [ -f "$G/r6/tweaks/Veegee/veegee_urban_techwear_outfit.yaml" ]' "$OUT"
run update --yes
expect "the next run takes out what left the set, says so, and keeps the rest" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/veegee_shop_3.reds" ] && [ ! -e "$G/r6/tweaks/Veegee" ] && [ -f "$G/r6/tweaks/StreetNinja20_Collection.yaml" ] && [[ "$OUT" == *"Urban Techwear Outfit, Veegee Shop 3 will be removed: no longer part of the set"* ]]' "$OUT"
run update --yes
expect "and the run after it changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_RT" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_RT") <(snapshot "$G"))"
newworld eqexonly native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
cp "$FIX/round3/Equipment-EX "* "$FIX/round3/EquipmentEx-HideHubButtons-"* "$FIX/round4/V's Bullet Necklace"* "$FIX/round4/Accessories - Main Store"* "$D/"
run install --yes --with-equipment-ex
expect "--with-equipment-ex alone brings the frameworks it needs, and nothing of the mod set" '[ $RC = 0 ] && [ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [ -f "$G/red4ext/Plugins/ArchiveXL/ArchiveXL.dll" ] && [ -f "$G/red4ext/Plugins/TweakXL/TweakXL.dll" ] && [ -f "$G/red4ext/Plugins/Codeware/Codeware.dll" ] && [ -f "$G/engine/tools/scc_lib.dll" ] && [ ! -e "$G/bin/x64/plugins/cyber_engine_tweaks.asi" ]' "$OUT"
expect "raem's jewellery waits for the mod set too, and is not missing without it" '[ ! -e "$G/r6/tweaks/raem" ] && [ ! -e "$G/r6/scripts/raem" ] && [[ "$OUT" != *"Bullet Necklace"* ]]' "$OUT"
run check
expect "check: the Equipment-EX row without the jewellery, and no jewellery missing" '[[ "$OUT" == *"Equipment-EX:"*"Equipment EX 1.2.10, with redscript 0.5.32, ArchiveXL 1.29.4, TweakXL 1.13.2, Codeware 1.22.5 (kept up to date"* ]] && [[ "$OUT" != *"Bullet Necklace"* ]] && [[ "$OUT" != *"Palette"* ]] && [[ "$OUT" != *"raem"* ]]' "$OUT"

# ------------------------------- the fourth round: Zenitex gear, hair and jewellery ----
section "Mods (--with-mods): Zenitex gear, hairstyles and Nola Dreamer's boutique; raem's jewellery only with Equipment-EX too"
newworld round4 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"   # a game with Phantom Liberty
PRISTINE_R4="$(snapshot "$G")"
R4_DL=("$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/style/Zenitex Virtual Atelier 10090 4.13 2026-08-28T15-44Z gMz5MuNQO.zip"
       "$FIX/round3/ND_Mini_dress_with_glasses_FemV-15704-1-1-1747683086.zip" "$FIX/round3/Equipment-EX 6945 1.2.10 2026-10-25T21-07Z k8Iw8mmPd.zip" "$FIX"/round4/*
       "$FIX/round5/Zenitex Core Dependency 16356 5.1.8 2026-08-21T11-39Z JSKWSQkA8.zip" "$FIX/round5/The Community Palette Project-10437-1-1-1710101546.zip")
cp "${R4_DL[@]}" "$D/"
# later releases of the files two rules pass over: Preem Hair's 4K file, and one of Hyst's single hairs
cp "$FIX/round4/Preem Hair (4K) 8223 3.0.0 2026-10-21T01-20Z G5yE5CC3f.zip" "$D/Preem Hair (4K) 8223 3.0.1 2026-11-20T09-00Z G5yE5CC3g.zip"
cp "$FIX/round4/Kim Hair-21766-1-0-1762627938.zip" "$D/Kim Hair 21766 1.3 2026-11-20T09-00Z Co8doe62f.zip"
run install --yes --with-mods
expect "the seven Zenitex outfits, its goggles and balaclavas (with Phantom Liberty, the three that need it too), not their GS or Alt. Colors files" '[ $RC = 0 ] && ( for f in military_combat_armor military_opscore_helmet military_armored_ballistic_vest military_combat_boots military_dual_pistol_holsters military_zenitex_backpack military_zenitex_underwear military_accessories_zenitex_goggles zenitex_balaclava_pack; do [ -f "$G/r6/tweaks/scorpiontank/scorpion_$f.yaml" ] || exit 1; done ) && [ -z "$(ls "$G/archive/pc/mod" | grep -i _addon_)" ] && [[ "$OUT" != *"Phantom Liberty is not installed"* ]]' "$OUT"
expect "hair: Preem Hair's 2K file (a newer 4K file too), the five Wolfcut files for the character creator (not the old replacers), Subleader's and Hyst's all-in-one files, the Megapak out of its folder, the four undercuts" 'came "archive/pc/mod/###-PreemHair.archive" "(2K)" && ( for f in NUT_wolfcut_messy_ccxl NUT_wolfcut_emo_ccxl NUT_hime_short NUT_hime_medium NUT_hime_jelly_ccxl HALK_Hair_SlickBackUndercut HALK_CCXL_Hair_SideWaveUndercut HALK_CCXL_Hair_ManBunUndercut HALK_CCXL_Hair_SlickBackBraidsUndercut; do [ -f "$G/archive/pc/mod/$f.xl" ] || exit 1; done ) && [ -z "$(ls "$G/archive/pc/mod" | grep wolfemo)" ] && came archive/pc/mod/CCXL_Sub_HairPack_Wolf.xl AllInOne && came archive/pc/mod/hyst_kim_hair_ccxl.xl "ALL IN ONE" && [ -f "$G/archive/pc/mod/MELUMINARY - CCXL - CAROLINE INVERTED BOB.xl" ] && [ ! -e "$G/CCXL - MEGAPAK" ] && [ ! -e "$G/CCXL - WINONA" ]' "$OUT"
expect "Nola Dreamer's boutique (its file for Fem V), which sells the mini dress, so no note on it; no jewellery without Equipment-EX; the co-op note on hair" '[ -f "$G/r6/scripts/ND_female_virtual_boutique.reds" ] && [ ! -e "$G/r6/scripts/ND_male_virtual_boutique.reds" ] && [[ "$OUT" != *"No store of the set sells"* ]] && [ ! -e "$G/r6/tweaks/raem" ] && [ ! -e "$G/r6/scripts/raem" ] && [[ "$OUT" == *"Hairstyles of mods in co-op"* ]] && [[ "$OUT" == *"sees your V without that hairstyle"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run update --yes --with-equipment-ex
expect "--with-equipment-ex brings raem's jewellery and the store that sells it, not raem's other stores" '[ $RC = 0 ] && [ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [ -f "$G/r6/tweaks/raem/rm_acc_neck_bulletv.yaml" ] && [ -f "$G/r6/tweaks/raem/rm_acc_set_doll.yaml" ] && [ -f "$G/archive/pc/mod/rm_acc_rings_reyes.xl" ] && [ -f "$G/r6/scripts/raem/rm_atelier_accessories_main.reds" ] && [ ! -e "$G/r6/scripts/raem/rm_atelier_clothes_main.reds" ] && [ ! -e "$G/r6/scripts/raem/rm_atelier_accessories_pearls.reds" ] && [ ! -e "$G/archive/pc/mod/rm_00_acc_set_doll_MESH_masc_neck 6 higher fit.archive" ]' "$OUT"
run check
expect "check: the jewellery in the Equipment-EX row, the hair in the mod set's" '[[ "$OUT" == *"Equipment-EX:"*"Bullet Necklace 1.1"*"(kept up to date by this script)"* ]] && [[ "$OUT" == *"Mods:"*"Preem Hair 3.0.0"*"Undercut Slickback Braids 1.1"* ]]' "$OUT"
run update --yes --without-equipment-ex
expect "--without-equipment-ex takes the jewellery out with it; the hair and the Zenitex gear stay" '[ $RC = 0 ] && [ ! -e "$G/r6/tweaks/raem" ] && [ ! -e "$G/r6/scripts/raem" ] && [ -f "$G/archive/pc/mod/NUT_hime_short.xl" ] && [ -f "$G/r6/tweaks/scorpiontank/scorpion_zenitex_balaclava_pack.yaml" ]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R4" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R4") <(snapshot "$G"))"
newworld round4nopl native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # a game without Phantom Liberty
cp "${R4_DL[@]}" "$D/"
run install --yes --with-mods
expect "without Phantom Liberty, the helmet, holsters and backpack that need it are left out, and said so; the rest is installed" '[ $RC = 0 ] && [ ! -e "$G/r6/tweaks/scorpiontank/scorpion_military_opscore_helmet.yaml" ] && [ ! -e "$G/r6/tweaks/scorpiontank/scorpion_military_dual_pistol_holsters.yaml" ] && [ ! -e "$G/r6/tweaks/scorpiontank/scorpion_military_zenitex_backpack.yaml" ] && [ -f "$G/r6/tweaks/scorpiontank/scorpion_military_combat_boots.yaml" ] && [[ "$OUT" == *"Phantom Liberty is not installed: Iconic Shops, Zenitex FAST Helmet, Zenitex Pistol Holsters, Zenitex Military Backpack, "*"which need it, are left out"* ]]' "$OUT"
run check
expect "check does not count them as missing" '[ $RC = 0 ] && [[ "$OUT" != *"FAST Helmet"* ]] && [[ "$OUT" != *"Pistol Holsters"* ]]' "$OUT"

# ------------------------ the fifth round: what the mods need, and four more mods ----
section "Mods (--with-mods): Zenitex Core Dependency and The Community Palette Project; Immersive First Person, Katana Pack 2, Browser Extension, Curbside"
R5_DL=("$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/style/IconicShops 7215 3.6.2 2026-11-04T06-43Z FKtYKrCFm.zip"
       "$FIX/round4/Zenitex Balaclava Pack-17411-2-1-1780145222.zip" "$FIX/round3/Equipment-EX 6945 1.2.10 2026-10-25T21-07Z k8Iw8mmPd.zip"
       "$FIX/round4/Chain Jewelry - Main-15861-1-2-1728769757.zip" "$FIX/round4/Reyes Accessories - Main File-17069-1-1-1741904576.zip")
newworld round5 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R5="$(snapshot "$G")"
cp "${R5_DL[@]}" "$FIX"/round5/* "$D/"
# newer files that the rules pass over: a colour set of Zenitex Core, one blade of Katana Pack 2, Browser Extension's example, Immersive First Person's compatibility file
cp "$FIX/round5/Zenitex Core Dependency - Verdant Set-16356-4-1-3-1766449434.zip" "$D/Zenitex Core Dependency - Verdant Set 16356 5.2 2026-11-20T09-00Z Co8doe62g.zip"
cp "$FIX/round5/Nagakiba 36164 1.1 2026-11-07T04-36Z JSKWSQsh2.zip" "$D/Nagakiba 36164 1.2 2026-11-20T09-00Z Co8doe62h.zip"
cp "$FIX/round5/BrowserExtensionExample-10038-0-9-1697377093.zip" "$D/BrowserExtensionExample 10038 0.9.8 2026-11-20T09-00Z Co8doe62i.zip"
cp "$FIX/round5/Immersive First Person - ITP Compatibility 2675 2.2.0 2026-10-27T10-12Z 3dwHd99VF.zip" "$D/Immersive First Person - ITP Compatibility 2675 2.3.0 2026-12-24T09-00Z Co8doe62l.zip"
run install --yes --with-mods --with-equipment-ex
expect "Zenitex Core Dependency by its main file (not a newer colour set), so the balaclavas install" '[ $RC = 0 ] && [ -f "$G/r6/tweaks/scorpiontank/#_scorpion_zenitex_core_dependency.yaml" ] && [ -f "$G/archive/pc/mod/#_scorpion_zenitex_core_dependency.xl" ] && [ -z "$(ls "$G/archive/pc/mod" | grep -i verdant)" ] && [ -f "$G/r6/tweaks/scorpiontank/scorpion_zenitex_balaclava_pack.yaml" ]' "$OUT"
expect "The Community Palette Project, a bare .archive, goes into archive/pc/mod; Chain Jewelry and Reyes Accessories follow" '[ -f "$G/archive/pc/mod/TheCommunityPaletteProject_MLTemplateResource.archive" ] && [ ! -e "$G/TheCommunityPaletteProject_MLTemplateResource.archive" ] && [ ! -e "$G/.bare-files" ] && [ -f "$G/r6/tweaks/raem/rm_acc_set_doll.yaml" ] && [ -f "$G/archive/pc/mod/rm_acc_rings_reyes.xl" ]' "$OUT"
expect "Immersive First Person (CET mod, scripts) and its Height file (the plugin and an archive), not its file for Immersive Third Person, which it passes over quietly" '[ -f "$G/bin/x64/plugins/cyber_engine_tweaks/mods/ImmersiveFirstPerson/init.lua" ] && camei red4ext/plugins/ImmersiveFirstPerson/ImmersiveFirstPerson.dll YfTif7yOp && [ -f "$G/archive/pc/mod/ImmersiveFirstPersonHeight.archive" ] && [ -f "$G/r6/scripts/ImmersiveFirstPerson/LookAt.reds" ] && [ ! -e "$G/archive/pc/mod/0_ImmersiveFirstPerson_ITP_Compat.archive" ] && [[ "$OUT" != *"ITP Compatibility"* ]]' "$OUT"
expect "Katana Pack 2 by its file with every blade (not a newer single blade), Browser Extension's framework (not its newer example), Curbside" '[ -f "$G/archive/pc/mod/Katana_Pack_2.archive" ] && [ -f "$G/r6/scripts/KatanaPack2_Scripts/KatanaCyberfang.reds" ] && [ -f "$G/r6/audioware/KatanaPack2Sounds/SwordOfNight.yml" ] && [ ! -e "$G/archive/pc/mod/Katana_Nagakiba.archive" ] && [ -f "$G/r6/scripts/BrowserExtension/BrowserExtension.System.reds" ] && [ ! -e "$G/r6/scripts/CustomSiteExample" ] && [ ! -e "$G/archive/pc/mod/CustomSiteExample.archive" ] && [ -f "$G/r6/scripts/Curbside/CBS_Run.reds" ]' "$OUT"
expect "Iconic Shops with Phantom Liberty there; the co-op note on Katana Pack 2" '[ -f "$G/r6/scripts/iconicshop/shops/top.reds" ] && [[ "$OUT" != *"Phantom Liberty is not installed"* ]] && [[ "$OUT" == *"Katana Pack 2 in co-op: a partner without it sees a game blade of the same kind in your hands"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run check
expect "check: Zenitex Core Dependency and the four mods in the mod set's row, The Community Palette Project in Equipment-EX's" '[[ "$OUT" == *"Mods:"*"Immersive First Person 2.3.0, Immersive First Person Height 2.3.0, Katana Pack 2 1.1, Curbside 1.0.1"*"Zenitex Core Dependency 5.1.8"*"Browser Extension 0.9.7"* ]] && [[ "$OUT" == *"Equipment-EX:"*"The Community Palette Project 1.1"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R5" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R5") <(snapshot "$G"))"
newworld round5needs native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # no Phantom Liberty, no Zenitex Core, no palette
cp "${R5_DL[@]}" "$D/"
cp "$FIX/round5/Zenitex Core Dependency - Verdant Set-16356-4-1-3-1766449434.zip" "$D/Zenitex Core Dependency - Verdant Set 16356 5.2 2026-11-20T09-00Z Co8doe62g.zip"
cp "$FIX/round5/Immersive First Person - Height 2675 2.3.0 2026-12-22T13-14Z YfTif7yOp.zip" "$D/"
run install --yes --with-mods --with-equipment-ex
expect "without Immersive First Person its Height file is left out" '[ ! -e "$G/red4ext/plugins/ImmersiveFirstPerson" ] && [ ! -e "$G/archive/pc/mod/ImmersiveFirstPersonHeight.archive" ] && [[ "$OUT" == *"Immersive First Person Height needs Immersive First Person, which is not here"* ]]' "$OUT"
expect "without Zenitex Core Dependency the balaclavas are left out; its colour set is not taken for it, and its page is named" '[ $RC = 0 ] && [ ! -e "$G/r6/tweaks/scorpiontank/scorpion_zenitex_balaclava_pack.yaml" ] && [ -z "$(ls "$G/archive/pc/mod" | grep -i verdant)" ] && [[ "$OUT" == *"Zenitex Balaclava Pack needs Zenitex Core Dependency, which is not here"* ]] && [[ "$OUT" == *"Verdant Set 16356 5.2 2026-11-20T09-00Z Co8doe62g.zip is not installed: it is another file of Zenitex Core Dependency than the one this script takes (the main file, not No Camo, Black Decals or a colour set)"* ]] && [[ "$OUT" == *"Zenitex Core Dependency (the main file, not No Camo, Black Decals or a colour set): https://www.nexusmods.com/cyberpunk2077/mods/16356?tab=files"* ]]' "$OUT"
expect "without The Community Palette Project, Chain Jewelry and Reyes Accessories are left out" '[ ! -e "$G/r6/tweaks/raem/rm_acc_set_doll.yaml" ] && [ ! -e "$G/archive/pc/mod/rm_acc_rings_reyes.xl" ] && [[ "$OUT" == *"Reyes Accessories needs The Community Palette Project, which is not here"* ]] && [[ "$OUT" == *"The Community Palette Project: https://www.nexusmods.com/cyberpunk2077/mods/10437?tab=files"* ]]' "$OUT"
expect "without Phantom Liberty, Iconic Shops is left out, and said so" '[ ! -e "$G/r6/scripts/iconicshop" ] && [[ "$OUT" == *"Phantom Liberty is not installed: Iconic Shops, "* ]]' "$OUT"
mkdir -p "$T/bare-two/One" "$T/bare-two/Two"; printf 'RDAR one' > "$T/bare-two/One/palette.archive"; printf 'RDAR two' > "$T/bare-two/Two/palette.archive"
(cd "$T/bare-two" && python3 -I -m zipfile -c "$D/The Community Palette Project 10437 1.2 2026-11-20T09-00Z Co8doe62j.zip" One Two)
run update --yes
expect "a download of bare .archive files in two folders (versions to choose from) is not installed" '[ $RC = 0 ] && [[ "$OUT" == *"Co8doe62j.zip has no game folders (r6, archive, bin, red4ext) or .archive files in it"* ]] && [ ! -e "$G/archive/pc/mod/palette.archive" ] && [[ "$OUT" == *"The Community Palette Project is left out: none of its downloads can be used"* ]]' "$OUT"

section "Mods (--with-mods): round 7: the clubs and the Afterlife opened, Here's Brendan, traffic, cars, menus, clothes and eyes"
R7_DL=("$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip"
       "$FIX/nexus/Native Settings UI 1.97 3518 1.97 2026-10-22T15-26Z cB3xB00Va.zip" "$FIX/style/VMF-28744-1-0-1775609654.zip")
newworld round7 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R7="$(snapshot "$G")"; AM="$G/archive/pc/mod"; CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"
cp "${R7_DL[@]}" "$FIX/round3/Deceptious Quest Core "* "$FIX"/round7/* "$D/"
cp "$FIX/round7/NightCityTrafficOverhaul (2.31 and 2.5) 25552 3.08 2026-12-15T21-42Z sHlUHD25y.zip" "$D/NightCityTrafficOverhaul (2.31 and 2.5) 25552 3.11 2026-12-24T09-00Z Co8doe62m.zip"   # newer, for older patches
run install --yes --with-mods
expect "the clubs and the Afterlife by their files for 2.5, the newest there are (not the 2.31 builds, Remastered, No Bouncers or Doors), and Here's Brendan" '[ $RC = 0 ] && [ -f "$AM/The_Empathy_Club_Unlocked.xl" ] && [ ! -e "$AM/The_Empathy_Club_Remastered.xl" ] && [ ! -e "$AM/The_Empathy_Club_No_Bouncers_2.5.xl" ] && [ ! -e "$AM/The_Empathy_Club_Unlocked_1.1.xl" ] && [ -f "$AM/Dicky_Twister_Club_Unlocked.xl" ] && [ ! -e "$AM/Dicky_Twister_Club_Unlocked_1.0.xl" ] && [ -f "$AM/Heavy_Hearts_Club_Unlocked.xl" ] && [ ! -e "$AM/Heavy_Hearts_Club_Unlocked_1.0.xl" ] && [ -f "$AM/Afterlife_Unlocked_&_Remastered.xl" ] && [ ! -e "$AM/Afterlife_Unlocked_&_Remastered_Doors_1.1.xl" ] && [ -f "$G/r6/tweaks/HeresBrendan/heresbrendan.yaml" ]' "$OUT"
expect "Night City Traffic Overhaul's file for game 2.51 (not those for 2.31 and 2.5, a newer one too, nor its version 2.51, made for them), Bike Overhaul (not its ArchV4 patch), the three cars, the Polestar without its spoiler patch" 'camei r6/scripts/NightCityTrafficOverhaul/NCTO.reds ebPkbzB3c && camei r6/scripts/NightCityTrafficOverhaul/NCTOexternal.reds ebPkbzB3c && [ -f "$G/r6/tweaks/BikeOverhaul/apollo.yaml" ] && [ ! -e "$G/r6/tweaks/ArchV4_Fyrn.tweak" ] && [ -f "$AM/oranje3_edgerunner_emperor.xl" ] && [ -f "$G/r6/scripts/cornmilf_cars/supra_a70_pop_up.reds" ] && [ -f "$AM/aabdii_polestar_1_hero.xl" ] && [ ! -e "$AM/!_polestar_1_no_spoiler_patch.archive" ]' "$OUT"
expect "the menus and loot icons: Loot Icons Extension's one file of 1.67 (no DLL; not the Light or full files of 1.60), Fluff Vendor Fixes' main file, Unified Mod Settings with its keybindings overview key unset (Always First Equip has F11)" '[ -f "$G/r6/scripts/clear_skill_checks.reds" ] && [ -f "$G/r6/scripts/filter_saves.reds" ] && grep -q YfTif7twO "$AM/LootIconsExtension.archive" && [ ! -e "$AM/LootIconsExtensionLight.archive" ] && [ ! -e "$G/red4ext/Plugins/loot_icons_extension_fix" ] && [ "$(js "$CETM/UnifiedModSettings/ums_config.json" openKeybindingsKey)" = "\"IK_None\"" ] && grep -q "6ZNKZczf8" "$G/r6/scripts/FluffVendorFixes/FluffVendorFixes.reds" && [ -f "$CETM/UnifiedModSettings/init.lua" ]' "$OUT"
expect "FPP Speedometer without its toggle (O is the flight key of Let There Be Flight), the clothes (Prestige Glasses 2.0.1, not 1.11), the shoes with their store, the eyes (not the no-highlights file)" '[ -f "$G/r6/scripts/FPPSpeedometer/FPPSpeedometer.reds" ] && [ ! -e "$G/r6/input/fpp_speedometer.xml" ] && [ -f "$AM/Dusty_MaxTacSuit.archive" ] && [ -f "$AM/Sanchez - Prestige Glasses.archive" ] && [ ! -e "$AM/prestigeglasses.archive" ] && [ -f "$AM/DrCatherwood_Nike_AirJordan_Euro.archive" ] && [ -f "$G/r6/scripts/drcatherwood/drcatherwoodatelier-atelier-store.reds" ] && [ -f "$AM/BeautifulExoticsCCXL.archive" ] && [ ! -e "$AM/BeautifulExoticsNoHighlightsCCXL.archive" ]' "$OUT"
expect "the co-op notes: places, eyes, traffic, vendors, the speedometer, the console codes and the layers of MaxTac Suit and Prestige Glasses" '[[ "$OUT" == *"a partner without them sees locked doors and walls where you walk"* ]] && [[ "$OUT" == *"sees your V with one of the game'"'"'s eye colours"* ]] && [[ "$OUT" == *"the host'"'"'s traffic is everyone'"'"'s"* ]] && [[ "$OUT" == *"Fluff Vendor Fixes changes the street vendors'"'"' records"* ]] && [[ "$OUT" == *"its toggle key is left out"* ]] && [[ "$OUT" == *"No store of the set sells MaxTac Suit or Prestige Glasses"* ]] && [[ "$OUT" == *"The pieces of MaxTac Suit and Prestige Glasses are worn together with Equipment-EX"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R7" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R7") <(snapshot "$G"))"
newworld round7nopl native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # no Phantom Liberty
cp "${R7_DL[@]}" "$FIX"/round7/* "$D/"
run install --yes --with-mods
expect "without Phantom Liberty the clubs, the Afterlife, the traffic overhaul and the MaxTac Suit wait, said so" '[ $RC = 0 ] && [ ! -e "$G/archive/pc/mod/The_Empathy_Club_Unlocked.xl" ] && [ ! -e "$G/r6/scripts/NightCityTrafficOverhaul" ] && [ ! -e "$G/archive/pc/mod/Dusty_MaxTacSuit.archive" ] && [[ "$OUT" == *"Phantom Liberty is not installed:"*"The Empathy Club Unlocked"*"Night City Traffic Overhaul"*"MaxTac Suit"* ]] && [ -f "$G/archive/pc/mod/Sanchez - Prestige Glasses.archive" ]' "$OUT"

section "Settings the script writes for co-op, on every install (the player's other settings stay)"
newworld cfg native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
MS="$G/red4ext/Plugins/mod_settings/user.ini" CB="$G/bin/x64/plugins/cyber_engine_tweaks/bindings.json"
DAVS="$G/bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/user_setting_v3.json"
mkdir -p "$(dirname "$MS")" "$(dirname "$CB")"
printf '[Other.Mod]\nmine = 7\n\n[NightCityTrafficOverhaul.Settings.NCTOSettings]\ntrafficHijackDifficulty = HARD\n' > "$MS"   # the player's settings
printf '{"cet": {"overlay_key": 0}, "SomeMod": {"go": 12666373951979520}}\n' > "$CB"
PRISTINE_CFG="$(snapshot "$G")"
cp "$FIX/nexus/Native Settings UI 1.97 3518 1.97 2026-10-22T15-26Z cB3xB00Va.zip" "$FIX/nexus/Drive an Aerial Vehicle 13842 3.6.0 2026-12-17T13-38Z aI50IAHv0.zip" \
   "$FIX/round3/Immersive Audio Distance (2.51) 36809 1.2.2 2026-12-09T01-15Z UQrhQSlWr.zip" "$FIX/round7/Loot Icons Extension 16386 1.67 2026-12-06T05-14Z YfTif7twO.zip" \
   "$FIX/round7/NightCityTrafficOverhaul (2.51) 25552 3.10 2026-12-18T03-16Z ebPkbzB3c.zip" "$D/"
run install --yes --with-mods
expect "Mod Settings' file gets the co-op values: loot icons kept while aiming and scanning, story lines carrying further; the player's settings of other mods, and of a traffic overhaul that no longer keeps them here, stay" '[ $RC = 0 ] && [ "$(ini "$MS" LootIconsExtension.LootIconsExtensionSSX fMS_ADSOpacity)" = 100.0 ] && [ "$(ini "$MS" LootIconsExtension.LootIconsExtensionSSX fMS_ScannerOpacity)" = 100.0 ] && [ "$(ini "$MS" ImmersiveAudioDistance.IAD_Settings quest)" = 200.0 ] && [ "$(ini "$MS" NightCityTrafficOverhaul.Settings.NCTOSettings trafficHijackDifficulty)" = HARD ] && [ "$(grep -c -i "^autoDistributeModdedVehicles" "$MS")" = 0 ] && [ "$(ini "$MS" Other.Mod mine)" = 7 ] && [[ "$OUT" == *"settings for co-op:"* ]]' "$(cat "$MS"; echo; echo "$OUT" | grep -i setting)"
expect "Cyber Engine Tweaks gets an overlay key that clashes with nothing, the player's other bindings kept; Drive an Aerial Vehicle's 5 moves to 9" '[ "$(python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); print(d[\"cet\"][\"overlay_key\"], d[\"SomeMod\"][\"go\"])" "$CB")" = "54043195528445952 12666373951979520" ] && [ "$(python3 -I -c "import json,sys; print([e[\"key\"] for e in json.load(open(sys.argv[1]))[\"common_keybind_table\"] if e[\"name\"] == \"toggle_appearance\"][0])" "$DAVS")" = IK_9 ]' "$(cat "$CB" "$DAVS")"
run update --yes
expect "a rerun has nothing to do" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
NCTS="$G/r6/scripts/NightCityTrafficOverhaul" NCTT="$G/r6/tweaks/NightCityTrafficOverhaul"
printf '// left over\n' > "$NCTS/Leftover.reds"; printf 'left: over\n' > "$NCTT/Leftover.yaml"   # from another copy of the mod
printf '// my cars\n' > "$NCTS/NCTOmoddedVehicles.reds"; printf 'my: cars\n' > "$NCTT/YourCustomVehicles.yaml"
sed -i -e 's/^fMS_ScannerOpacity = 100.0/fMS_ScannerOpacity = 0.0/' -e 's/^quest = 200.0/quest = 50.0/' "$MS"   # the player changes them in game
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); d["cet"]["overlay_key"] = 12666373951979520; json.dump(d, open(sys.argv[1], "w"))' "$CB"
run update --yes
expect "a file left in the folder of an installed mod's scripts or tweaks goes, into the backup: it could stop every script; the player's two files of the traffic overhaul stay" '[ $RC = 0 ] && [ ! -e "$NCTS/Leftover.reds" ] && [ ! -e "$NCTT/Leftover.yaml" ] && [ -f "$(newest_backup)game/r6/scripts/NightCityTrafficOverhaul/Leftover.reds" ] && [ -f "$(newest_backup)game/r6/tweaks/NightCityTrafficOverhaul/Leftover.yaml" ] && grep -q "my cars" "$NCTS/NCTOmoddedVehicles.reds" && grep -q "my: cars" "$NCTT/YourCustomVehicles.yaml"' "$(ls -l "$NCTS" "$NCTT"; echo "$OUT")"
expect "the next run puts the co-op values back, but keeps an overlay key the player chose" '[ $RC = 0 ] && [ "$(ini "$MS" LootIconsExtension.LootIconsExtensionSSX fMS_ScannerOpacity)" = 100.0 ] && [ "$(ini "$MS" ImmersiveAudioDistance.IAD_Settings quest)" = 200.0 ] && [ "$(python3 -I -c "import json,sys; print(json.load(open(sys.argv[1]))[\"cet\"][\"overlay_key\"])" "$CB")" = 12666373951979520 ]' "$(cat "$MS" "$CB")"
run uninstall --yes; COPY="$(newest_backup)settings"
rm -r -- "$NCTS" "$NCTT"; rmdir "$G/r6/scripts" "$G/r6/tweaks"   # the files left over are back as well
expect "uninstall puts the player's own files back exactly" '[ $RC = 0 ] && [ "$PRISTINE_CFG" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_CFG") <(snapshot "$G"))"
expect "a copy of the settings as they were until then is in the newest backup, which the run names; files as the mods shipped them are not in it" '[[ "$OUT" == *"Your mods'"'"' settings, as they were (5 files), are kept in $COPY:"* ]] && [ "$(find "$COPY" -type f | wc -l)" = 5 ] && grep -q "my cars" "$COPY/r6/scripts/NightCityTrafficOverhaul/NCTOmoddedVehicles.reds" && grep -q "my: cars" "$COPY/r6/tweaks/NightCityTrafficOverhaul/YourCustomVehicles.yaml" && [ "$(ini "$COPY/red4ext/Plugins/mod_settings/user.ini" ImmersiveAudioDistance.IAD_Settings quest)" = 200.0 ] && grep -q 12666373951979520 "$COPY/bin/x64/plugins/cyber_engine_tweaks/bindings.json" && grep -q IK_9 "$COPY/bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/user_setting_v3.json"' "$(find "$COPY" -type f 2>&1); $OUT"
run install --yes --keep-other-mods; run uninstall --yes
expect "settings that an uninstall leaves as they are get no copy" '[ $RC = 0 ] && [ -f "$MS" ] && [ ! -e "$(newest_backup)settings" ] && [[ "$OUT" != *"mods'"'"' settings"* ]]' "$OUT"

section "Mods (--with-mods): round 9: hair, makeup and eyes, menus, combat, crowds, places and a car"
R9_DL=("${R7_DL[@]}" "$FIX/round3/Deceptious Quest Core 7831 3.3.3 2026-10-27T04-49Z E91D9ddiK.zip"
       "$FIX/round3/Immersive Audio Distance (2.51) 36809 1.2.2 2026-12-09T01-15Z UQrhQSlWr.zip" "$FIX/style/Material and Texture Override-5266-1-2-1695907754.zip")
newworld round9 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R9="$(snapshot "$G")"; AM="$G/archive/pc/mod"; CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"; R6S="$G/r6/scripts"
MS="$G/red4ext/Plugins/mod_settings/user.ini" SSJ="$CETM/SilentSilencersAndKnives/settings.json" SAJ="$CETM/sitAnywhere/config/config.json"
cp "${R9_DL[@]}" "$FIX"/round9/* "$D/"
# newer files that the rules pass over: Crowd Voice Unlocked for older patches, Himiko's patch for Immersive Third Person
cp "$FIX/round9/Crowd Voice Unlocked (2.31) 36527 1.3.0 2026-12-11T18-03Z SlR4l6ZR8.zip" "$D/Crowd Voice Unlocked (2.31 and 2.5) 36527 1.3.1 2026-12-24T09-00Z Co8doe62n.zip"
cp "$FIX/round9/Immersive Third Person Patch 34688 1 2026-12-12T19-15Z Q6xF6lcPt.zip" "$D/Immersive Third Person Patch 34688 4 2026-12-24T09-00Z Co8doe62o.zip"
run install --yes --with-mods
expect "the seven hairs, Updo's all-in-one file (its bare files into archive/pc/mod, not the single Chevelle), the Mecha eyes" '[ $RC = 0 ] && [ -f "$AM/Atomiic_Violet_Hair_CCXL.archive" ] && grep -q G5yE5CJPT "$AM/RVLL_CCXL_Chevelle_Updo.xl" && [ -f "$AM/RVLL_CCXL_Bel_Air_Updo.archive" ] && [ ! -e "$G/RVLL_CCXL_Bel_Air_Updo.archive" ] && grep -q bWY8WhGhK "$AM/ZXR - CCXL Hair - Himiko Buns.xl" && [ -f "$AM/atomiic_yumeko_hair_ccxl.xl" ] && [ -f "$AM/MELUMINARY - CCXL - XYLA SHAG MULLET.xl" ] && [ -f "$AM/_0_Vesna_HoV_HAIR_MV_Geralt_CCXL.archive.xl" ] && [ -f "$AM/atomiic_softbluntbob_ccxl.xl" ] && [ -f "$G/r6/tweaks/protoss/protoss_MechaRoboticEyesCCXL.yaml" ] && [ -f "$G/r6/tweaks/protoss/protoss_MechaRoboticEyesPart2CCXL.yaml" ]' "$OUT"
expect "the makeup by the files for the basegame head: Beautiful Makeup by its pinned upload (not the newer file of the same name), Makeup II (not EKT), the 256x256 enhancer" 'grep -q 1777732105 "$AM/Arkhe_Beautiful_Makeup_Base_CCXL.xl" && grep -q "Basegame Head" "$AM/Arkhe_Beautiful_Makeup_02_Base_CCXL.xl" && grep -q 256x256 "$AM/!_Arkhe_MAKEUP_Enhancer.archive"' "$OUT"
expect "the menus: the loading-screen fix (not No Load Popups), Always First Equip (not its translation sources), the attribute reset, Mark To Sell, Purify The UI (not its vanilla-aberration file)" '[ -f "$R6S/Modded Save Loading Screen Fix/Modded Save Loading Screen Fix.reds" ] && [ ! -e "$R6S/Modded Save Loading Screen Fix/Modded Save Loading Screen Fix - No Load Popups.reds" ] && grep -q Q6xF6lcwD "$R6S/alwaysFirstEquip.reds" && [ -f "$R6S/ResetAttributesAlwaysAvailable.reds" ] && [ -f "$G/r6/input/MarkToSell.xml" ] && [ -f "$AM/_Disable ONLY 2D Effect For UI And Disable Chrom Ab.archive" ] && [ ! -e "$AM/_Disable ONLY 2D Effect For UI And Keep Vanilla Chrom Ab.archive" ]' "$OUT"
expect "Always First Equip moved off F2 and F3 (NightCoop's F-key quickhacks) to F11 and Insert, in Mod Settings' file and its input file" '[ "$(ini "$MS" AlwaysFirstEquip.FirstEquipConfig afeMainHotkey) $(ini "$MS" AlwaysFirstEquip.FirstEquipConfig afeAdditionalHotkey)" = "IK_F11 IK_Insert" ] && grep -q "<button id=\"IK_F11\" overridableUI=\"afeMainHotkey\"" "$G/r6/input/AlwaysFirstEquip.xml" && grep -q "<button id=\"IK_Insert\" overridableUI=\"afeAdditionalHotkey\"" "$G/r6/input/AlwaysFirstEquip.xml" && ! grep -q -e IK_F2 -e IK_F3 "$G/r6/input/AlwaysFirstEquip.xml"' "$(cat "$MS" "$G/r6/input/AlwaysFirstEquip.xml")"
expect "combat: Apex Grapple 1.1.9 (not 1.0.7 or its file for 2.31) with pulling people, grabbing people and pulling motorcycles off in its five profiles, the stealth fixes, Dual Wielding Fix by its newest file for 2.51 (not the one for 2.5), Stealth Finishers, the crowd patch by its redscript file" 'grep -q YfTif7JaA "$R6S/ApexGrapple/Hook.reds" && [ -f "$G/r6/audioware/ApexGrapple/voices.yml" ] && ! grep -r -q -e LACBAIvh4 -e mPgaPVbUD "$R6S/ApexGrapple" && [ "$(for k in pullPeople grabPeople pullBikes; do for p in Settings Profile2 Profile3 Profile4 Profile5; do ini "$MS" "ApexGrapple$p" "$k"; done; done | sort | uniq -c | tr -s " ")" = " 15 false" ] && [ -z "$(grep -i "^implant" "$MS")" ] && [ -f "$R6S/StealthFixes/StealthFixesCrouch.reds" ] && grep -q UQrhQSiZ4 "$G/r6/tweaks/DualWieldingFix.yaml" && [ -f "$R6S/ZKVTakedowns2/ZKV_StealthFinishers.reds" ] && [ -f "$CETM/ZKVTakedowns2/init.lua" ] && [ -f "$R6S/No Crowd panic from devices/no_crowd_panic_from_devices.reds" ] && [ ! -e "$CETM/No Crowd panic from devices" ]' "$(cat "$MS")"
expect "Silent Silencers: its settings file written with the same values for everyone, its cover debuff off" '[ -f "$CETM/SilentSilencersAndKnives/init.lua" ] && [ "$(js "$SSJ" afterStealthHitNoKillDebuff afterStealthHitKillDebuff shouldSilencedGunshotsBeStealthy silencedGunshotMinDistance baseDetectionChance secondsToDetect)" = "false false true 2.0 0 0" ]' "$(cat "$SSJ")"
expect "crowds, places and a car: Crowd Voice Unlocked 1.3.0 with lip sync, for 2.51 (not a No Lip Sync file, nor one for older patches, though newer), the ripperdocs and bars, Sit Anywhere with its HUD kept (its other settings as shipped), the vehicle reactions, the parking spots (not the alt file), the 240SX 1.32" 'grep -q k8Iw8mPIr "$AM/CrowdVoiceUnlocked.archive" && grep -q k8Iw8mPIr "$R6S/Crowd Voice Unlocked/CrowdLinesTalk.reds" && [ -f "$R6S/ImmersiveRippers/ImmersiveRippers.reds" ] && [ -f "$AM/ImmersiveBartenders.archive" ] && [ "$(js "$SAJ" hideUI sitAnimation hideExitPopup)" = "false 1 false" ] && [ -f "$G/r6/tweaks/NPCVehicleReactionsFixed/NPCVehicleReactionsFixed.yaml" ] && [ -f "$AM/#MotelParkingFix.archive" ] && [ -f "$AM/ParkingSpotsEnhanced.archive" ] && [ ! -e "$AM/ParkingSpotsEnhancedAlt.archive" ] && grep -q 1702907275 "$G/r6/tweaks/nissan_240sx.yaml"' "$(cat "$SAJ")"
expect "the co-op notes: makeup, Himiko's bangs without Equipment-EX, the moved keys, the reset, places and scenes, parking, NPCs, Silent Silencers, Apex Grapple, Sit Anywhere, crowd voices, the console codes" '[[ "$OUT" == *"Eye makeup of mods in co-op: choose it in the character creator"* ]] && [[ "$OUT" == *"bangs are items for the face slot without Equipment-EX"* ]] && [[ "$OUT" == *"Always First Equip: its keys are F11"* ]] && [[ "$OUT" == *"Reset Attributes always available: a reset changes only your own character"* ]] && [[ "$OUT" == *"Places, scenes and quests of mods in co-op"* ]] && [[ "$OUT" == *"Immersive Rippers and Immersive Bartenders in co-op: a visit is your own"* ]] && [[ "$OUT" == *"Parking Spots Enhanced starts once V has been in the H10 apartment"* ]] && [[ "$OUT" == *"Mods that change how NPCs act (Stealth Fixes, Silent Silencers, Stealth Finishers, No Crowd Panic From Devices and Fixed NPC Vehicle Reactions)"* ]] && [[ "$OUT" == *"Silent Silencers in co-op: its settings are written the same for everyone"* ]] && [[ "$OUT" == *"Apex Grapple in co-op: partners see your V fly"* ]] && [[ "$OUT" == *"Pulling people, grabbing people"*"and pulling motorcycles to V stay off"* ]] && [[ "$OUT" == *"Sit Anywhere in co-op: a partner sees you sit only with Sit Anywhere too"* ]] && [[ "$OUT" == *"Crowd Voice Unlocked in co-op: each game voices the people near its own V"* ]] && [[ "$OUT" == *"No store of the set sells Himiko Buns Hair: add them"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
sed -i -e 's/^pullPeople = false/pullPeople = true/' -e 's/^pullBikes = false/pullBikes = true/' -e '/^\[ApexGrappleProfile4\]$/a implant = None' "$MS"   # the player changes them in game (implant: as runs before 3.9.0 set it)
printf '{"sitAnimation":3,"hideExitPopup":true,"hideUI":true}' > "$SAJ"
printf '{"debuffDuration": 9.0, "afterStealthHitNoKillDebuff": true, "baseDetectionChance": 50}' > "$SSJ"
run update --yes
expect "the next run puts the co-op values back and keeps the player's other choices (Sit Anywhere's own file is the player's)" '[ $RC = 0 ] && [ "$(ini "$MS" ApexGrappleProfile3 pullPeople) $(ini "$MS" ApexGrappleProfile5 pullBikes) $(ini "$MS" ApexGrappleProfile4 implant)" = "false false None" ] && [ "$(js "$SAJ" hideUI sitAnimation hideExitPopup)" = "false 3 true" ] && [ "$(js "$SSJ" afterStealthHitNoKillDebuff baseDetectionChance debuffDuration)" = "false 0 9.0" ]' "$(cat "$MS" "$SAJ" "$SSJ")"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R9" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R9") <(snapshot "$G"))"
newworld round9needs native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # no Immersive Audio Distance, Deceptious Quest Core or Material and Texture Override
cp "${R7_DL[@]}" "$FIX"/round9/* "$D/"
run install --yes --with-mods
expect "a mod whose requirement is missing waits, and says which: crowd voices, the parking spots and the 240SX" '[ $RC = 0 ] && [ ! -e "$G/archive/pc/mod/CrowdVoiceUnlocked.archive" ] && [ ! -e "$G/archive/pc/mod/ParkingSpotsEnhanced.archive" ] && [ ! -e "$G/r6/tweaks/nissan_240sx.yaml" ] && [[ "$OUT" == *"Crowd Voice Unlocked needs Immersive Audio Distance, which is not here"* ]] && [[ "$OUT" == *"Parking Spots Enhanced needs Deceptious Quest Core, which is not here"* ]] && [[ "$OUT" == *"Nissan 240SX needs Material and Texture Override, which is not here"* ]] && [ -f "$G/archive/pc/mod/ImmersiveBartenders.archive" ]' "$OUT"

section "Mods (--with-mods): round 10: fixes, tooltips, the wanted HUD, scopes and apartment cats"
newworld round10 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R10="$(snapshot "$G")"; AM="$G/archive/pc/mod"; R6S="$G/r6/scripts"
cp "${R9_DL[@]}" "$FIX"/round10/* "$D/"
run install --yes --with-mods
expect "the fixes: fast travel, the aerial takedowns' Lethal files (not Non Lethal or Bare Hands Bloodless), the cutscene guns, Deceptious Bug Fixes" '[ $RC = 0 ] && [ -f "$R6S/AccidentalFastTravelBugFix.reds" ] && grep -q MTheTjhQw "$R6S/Mantis Blades Aerial Takedown Fix/Mantis Blades Aerial Takedown Fix.reds" && [ -f "$R6S/Gorilla Arms Aerial Takedown Fix/Gorilla Arms Aerial Takedown Fix.reds" ] && [ ! -e "$R6S/Bare Hand Aerial Takedown Bloodless" ] && [ -f "$R6S/CutsceneWeaponSwapper.reds" ] && [ -f "$AM/#DeceptiousBugFixes.archive.xl" ] && [ -f "$G/r6/tweaks/#DeceptiousBugFixes/DeceptiousBugFixes.yaml" ]' "$OUT"
expect "the tooltips, the wanted stars, and Preem Scopes by its main file with Smart Weapons and Binoculars (not with Frame, the FOMOD, compatibility or No Scope Crosshairs files)" '[ -f "$R6S/BetterArmorTooltip.reds" ] && [ -f "$AM/BetterArmorTooltip.archive.xl" ] && [ -f "$R6S/CyberwareScreenTooltipFix.reds" ] && [ -f "$R6S/dynamic_wanted_stars/DynamicWantedStars.reds" ] && grep -q 1744383914 "$AM/PreemScopes.archive" && [ -f "$AM/PreemScopes-Smart.archive" ] && grep -q 1701895039 "$AM/PreemScopes-Binoculars.archive" && [ ! -e "$AM/PreemScopes-MHCompat.archive" ] && [ ! -e "$AM/##PreemScopes-NoScopeCrosshairs.archive" ] && [ ! -e "$AM/#PreemScopes.archive" ]' "$OUT"
expect "the apartment cats: Corpo Plaza by its main file (not the Colour Variants of 2022), Japantown, the motel, the Glen, Dogtown, and Custom Cats' Base files (not the 4k replacer or the variants)" '[ -f "$AM/#CorpoCat.archive" ] && [ -f "$G/r6/tweaks/CorpoCat_Red.yaml" ] && [ ! -e "$G/CorpoCat_Blue.yaml" ] && [ -z "$(find "$G" -name "CorpoCat_Blue.yaml")" ] && [ -f "$AM/JapanCat.archive.xl" ] && [ -f "$AM/MotelCat.archive.xl" ] && [ -f "$AM/LoftCat.archive.xl" ] && [ -f "$G/r6/tweaks/DogtownCat.yaml" ] && grep -q 1740786536 "$AM/#ApartmentCatsCustoms_Base.archive" && grep -q 1740786536 "$AM/#ApartmentCatsCustoms_Motel_OrangeWhite.archive" && [ ! -e "$AM/#ApartmentCatsCustoms_Motel_GreyTiger.archive" ]' "$OUT"
expect "the co-op notes: aerial takedowns, cutscene guns, the places with Deceptious Bug Fixes and the cats, the cats, the wanted stars" '[[ "$OUT" == *"Aerial Takedowns Fix in co-op: an aerial takedown with Mantis Blades or Gorilla Arms kills"* ]] && [[ "$OUT" == *"Cutscene Weapon Swapper in co-op: each game puts its own V"* ]] && [[ "$OUT" == *"the parking spots, Deceptious Bug Fixes, the apartment cats, the Immersion Patch quest fixes, the"* ]] && [[ "$OUT" == *"Deceptious Bug Fixes in co-op: its quest fixes act in the host"* ]] && [[ "$OUT" == *"Apartment cats in co-op: the apartments and what V bought are the host"* ]] && [[ "$OUT" == *"try each apartment"* ]] && [[ "$OUT" == *"Dynamic Wanted Stars in co-op: your stars show your own wanted level"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R10" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R10") <(snapshot "$G"))"
newworld round10alone native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # Non Lethal only; no Deceptious Quest Core or Phantom Liberty
cp "${R7_DL[@]}" "$FIX/round10/Mantis Blades Aerial Takedown Fix - Non Lethal 34044 1.0.0 2026-09-18T04-08Z gMz5MuzG3.zip" "$FIX/round10/Deceptious Bug Fixes "* \
   "$FIX/round10/Apartment Cats - Dogtown 10325 2.0.0 2026-09-10T19-17Z lcXrcZX8T.zip" "$FIX/round10/Apartment Cats - The Glen "* "$D/"
run install --yes --with-mods
expect "the Non Lethal file alone is not taken for the Lethal fix, saying why; Deceptious Bug Fixes waits for Deceptious Quest Core" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/Mantis Blades Aerial Takedown Fix" ] && [[ "$OUT" == *"gMz5MuzG3.zip is not installed: it is Mantis Blades Aerial Takedown Fix - Non Lethal, which replaces the Lethal file"* ]] && [ ! -e "$G/archive/pc/mod/#DeceptiousBugFixes.archive" ] && [[ "$OUT" == *"Deceptious Bug Fixes needs Deceptious Quest Core, which is not here"* ]]' "$OUT"
expect "without Phantom Liberty the Dogtown cat waits, said so; the Glen's cat comes" '[ ! -e "$G/archive/pc/mod/DogtownCat.archive" ] && [[ "$OUT" == *"Phantom Liberty is not installed:"*"Apartment Cats Dogtown"* ]] && [ -f "$G/archive/pc/mod/LoftCat.archive.xl" ]' "$OUT"

section "Mods (--with-mods): round 11: gameplay and quest fixes"
newworld round11 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R11="$(snapshot "$G")"; AM="$G/archive/pc/mod"; R6S="$G/r6/scripts"; CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"
cp "${R9_DL[@]}" "$FIX"/round11/* "$FIX/round9/Immersive Bartenders-7203-2-0-3-1752967023.zip" "$D/"
run install --yes --with-mods
expect "the gameplay fixes, Dash Fix and Easier Controller Sprint by their current releases (not 1.0.0 and 1.1.0)" '[ $RC = 0 ] && grep -q Q6xF6llzo "$R6S/DashFix/DashFix.reds" && [ -f "$AM/DashFix.archive.xl" ] && grep -q 5em9eooDJ "$R6S/EasierControllerSprint.reds" && [ -f "$R6S/HolsterStaminaBarBugFix.reds" ] && [ -f "$R6S/Eye In The Sky Highlight Fix.reds" ] && [ -f "$R6S/Melee Finisher Camera Fix/MeleeFinisherCameraFix.reds" ]' "$OUT"
expect "the quest fixes with their CET parts (Story Quest Fixes' sq031 bar fix off), the Kerry scene, vehicle motion, the voiceline, the adverts and the air traffic fix" '[ -f "$AM/! anygoodname_cp77_story_quest_fixes.xl" ] && [ -f "$CETM/anygoodname_cp77_story_quest_fixes/init.lua" ] && [ "$(js "$CETM/anygoodname_cp77_story_quest_fixes/mod_user_settings.json" enable_sq031_01c_smack_striptease)" = false ] && [ -f "$AM/! minor_activities_quest_fixes.xl" ] && [ -f "$CETM/minor_activities_quest_fixes/init.lua" ] && [ -f "$AM/! holding_on_kerry_mansion_scene_fixes.archive" ] && [ -f "$AM/! quest_vehicle_motion_fixes.xl" ] && [ -f "$AM/Delete Few Weeks Tops.archive" ] && [ -f "$AM/!Fix_Advert_Animations.archive" ] && [ -f "$AM/AirTrafficDupeFix.archive" ]' "$OUT"
expect "the co-op notes: no NPC mods, the quest fixes among the places and their own note, Pepe with Immersive Bartenders" '[[ "$OUT" != *"Mods that change how NPCs act"* ]] && [[ "$OUT" == *"the Immersion Patch quest fixes, the"* ]] && [[ "$OUT" == *"or other scenes and vote choices"* ]] && [[ "$OUT" == *"Immersion Patch quest fixes in co-op: in a session they follow the host"* ]] && [[ "$OUT" == *"bar fix in side quest sq031 is off"* ]] && [[ "$OUT" == *"Pepe at El Coyote Cojo plays Story Quest Fixes"* ]]' "$OUT"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
SQJ="$CETM/anygoodname_cp77_story_quest_fixes/mod_user_settings.json"
printf '{"enable_sq031_01c_smack_striptease": true, "enable_q104_02a_breaking_antenna": false}' > "$SQJ"   # the player's choices in the file the mod rewrites
run update --yes
expect "the next run turns the sq031 bar fix off again and keeps the player's other choices" '[ $RC = 0 ] && [ "$(js "$SQJ" enable_sq031_01c_smack_striptease enable_q104_02a_breaking_antenna)" = "false false" ]' "$(cat "$SQJ")"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R11" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R11") <(snapshot "$G"))"
newworld round11old native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"   # only the releases from before 2.5
cp "${R7_DL[@]}" "$FIX/round11/Easier Controller Sprint-26610-1-1-0-1767608356.zip" "$FIX/round11/Dash Fix-16272-1-0-0-1723844109.zip" "$D/"
run install --yes --with-mods
expect "Easier Controller Sprint 1.1.0 and Dash Fix 1.0.0 alone are not installed: they are older than patch 2.5, and 2.51 needs 1.1.1 and 1.0.1 too" '[ $RC = 0 ] && [ ! -e "$G/r6/scripts/EasierControllerSprint.reds" ] && [ ! -e "$G/r6/scripts/DashFix" ] && [[ "$OUT" == *"Easier Controller Sprint-26610-1-1-0-1767608356.zip is Easier Controller Sprint 1.1.0; game 2.51 needs 1.1.1 or newer"* ]] && [[ "$OUT" == *"Dash Fix-16272-1-0-0-1723844109.zip is Dash Fix 1.0.0; game 2.51 needs 1.0.1 or newer"* ]]' "$OUT"

section "Mods (--with-mods): round 12: cars, character-creator options, an outfit, gameplay fixes and a roulette"
newworld round12 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R12="$(snapshot "$G")"; CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"
R12_DL=("$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip"
        "$FIX/style/VMF-28744-1-0-1775609654.zip" "$FIX/style/Material and Texture Override-5266-1-2-1695907754.zip"
        "$FIX/round3/manufacturers 7855 1.1 2026-10-31T22-56Z rxs7xRes9.zip")   # the frameworks they need, from Nexus Mods
cp "${R12_DL[@]}" "$FIX"/round12/* "$D/"
R12_PICKS="$(cat <<'EOF'
Traffic_Lights_Resolved|engine/config/platform/pc/TrafficLightsResolved.ini|1773620044
Perks_And_Skills_Fixes|r6/scripts/PerksAndSkillsFixes/PerksAndSkillsFixes.reds|YfTif74jt
Gambling_Props|archive/pc/mod/Gambling Props.archive|1719189892
Playable_Roulette|archive/pc/mod/Gambling System - Roulette.archive|tvQTvsRxv
Preem_Mirrors|archive/pc/mod/###-PreemMirrors.archive|1763951538
Vehicle_Core|r6/scripts/VehicleCore/VehicleCoreApi.reds|KRvfRxzww
SDH0_Vehicle_Resources|archive/pc/mod/colorpack.archive|FKtYKryyX
Ferrari_458_Spider_WBK|archive/pc/mod/sdh0_ferrari458spwbk.archive|LACBAID9d
VW_Super_Beetle|archive/pc/mod/sdh0_vwsuperbeetle.archive|n1B61wpXS
Nissan_GTR_Lone_Wanderer|archive/pc/mod/ctrlsec_R35unb_nomad.archive|Z0ER0Bjz2
Nissan_GTR_Lone_Wanderer_Sound|r6/tweaks/ctrlsec/ctrlsec_UnboundR35_Nomad.yaml|KRvfRxoym
Quadra_Turbo_Z|archive/pc/mod/ctrlsec_quadra_turbo_z.xl|UQrhQSCyE
Quadra_Turbo_Z_Hotfix|archive/pc/mod/ctrlsec_0_quadra_turbo_z_liveries.archive|cB3xB0Tbt
Quadra_Turbo_Z_Tuning|bin/x64/plugins/cyber_engine_tweaks/mods/ctrlsec_quadra_turbo_z/data/pointCloud.json|ymA1m8sQ3
Bugatti_Tourbillon|archive/pc/mod/MAXSA5 --- Bugatti_Tourbillon.archive|1749928023
Lamborghini_Diablo_VT|archive/pc/mod/diablo.archive|1737313361
Lexus_LC500_Liberty_Walk|archive/pc/mod/grldy_Lexus_LC500_LBWK.archive.xl|1733366472
Nissan_Skyline_R34_HYCADE|archive/pc/mod/ctrlsec_Hycade_R34.archive|1734939448
Countach_KS_Edition|archive/pc/mod/ctrlsec_CountachUnbound.archive|1700485296
Countach_KS_Edition_update|r6/tweaks/ctrlsec_CountachUnbound.yaml|1701907009
Ford_Mustang_RTR_Spec_5|archive/pc/mod/KRNLNIK_RTR_Spec_5.archive|1775612450
Audi_R8_Liberty_Walk|archive/pc/mod/KRNLNIK_Audi_R8_LBW.archive|1775612458
Harley-Davidson_Thundergod|archive/pc/mod/PinkyDude_MitchsGarage_HarleyDavidsonThundergod.archive|1760701549
The_Division_Hunter_Outfit|archive/pc/mod/hunter_outfit.archive|1760199724
Hair_Color_Profiles|archive/pc/mod/id_hair_profiles_ccxl.archive|1737536097
Beautiful_Eyebrows|archive/pc/mod/Arkhe_Beautiful_Eyebrows_01_DEFAULT_CCXL.archive|1765149346
Beautiful_Eyebrows_II|archive/pc/mod/Arkhe_Beautiful_Eyebrows_02_DEFAULT_CCXL.archive|1765398330
Eyelashes_CCXL|archive/pc/mod/!!!!!!_SEDTH_ccxl eyelashes(FEM).archive|1760658021
Eyelashes_CCXL_Male|archive/pc/mod/!!!_SEDTH_ccxl eyelashes(MALE).archive|1760658169
EOF
)"   # component|a file of its own|the part of its download's name that file came from
r12own() { local c p t; while IFS='|' read -r c p t; do camei "$p" "$t" || echo "$c: $p is not from its download ($t)"; done <<<"$R12_PICKS"; }
r12decoy() { local s; while IFS= read -r s; do [ -e "$FIX/round12/$s" ] || continue; grep -q -F -f <(cut -d'|' -f3 <<<"$R12_PICKS") <<<"$s" || echo "$s"; done < <(fromzips); }
run install --yes --with-mods
expect "each of the 29 components by its own file: the cars, frameworks, character-creator options, the outfit, the fixes and the roulette" '[ $RC = 0 ] && [ -z "$(r12own)" ]' "$(r12own; echo "$OUT" | grep -i -E "left out|not installed|needs ")"
expect "no other file of these mods (the Full mirrors, the Fuller eyebrows, liveries, rims, props, tuning parts, the AudioXL sound files)" '[ -z "$(r12decoy)" ]' "$(r12decoy)"
expect "the overlays win: the GT-R's game engine sounds, the Quadra's 2.5 hotfix, the Countach's 2.1 tweaks" 'camei r6/tweaks/ctrlsec/ctrlsec_UnboundR35_Nomad.yaml KRvfRxoym && camei archive/pc/mod/ctrlsec_quadra_turbo_z.archive cB3xB0Tbt && camei r6/tweaks/ctrlsec_CountachUnbound.yaml 1701907009' "$OUT"
expect "left out: the entries for Dedka Car Dealership and Nova Traffic, and the Appearance Menu Mod prop lists" '[ ! -e "$CETM/Dedka Auto Shop" ] && [ ! -e "$CETM/NovaTraffic" ] && [ ! -e "$CETM/AppearanceMenuMod" ] && [ -f "$CETM/Gambling System - Roulette/init.lua" ] && [ -f "$CETM/ctrlsec_quadra_turbo_z/init.lua" ]' "$(ls "$CETM")"
MS12="$(hp findci "$G" red4ext/plugins/mod_settings/user.ini 2>/dev/null)"
expect "the Ferrari's roof key moves off O, the flight key of Let There Be Flight (--with-flight), to Home" '[ "$(ini "$MS12" VehicleCore.Features.VehicleControlsSettings roofKey)" = IK_Home ]' "$(cat "$MS12" 2>/dev/null)"
expect "the co-op notes: the traffic lights among the NPC mods, the roulette among the places, the new notes, the eyebrows and hair colours, the outfit's layers" '[[ "$OUT" == *"Mods that change how NPCs act (Traffic Lights Resolved)"* ]] && [[ "$OUT" == *"air traffic fix, the roulette tables, the canyon'"'"'s fixes and the Epistrophy cab fix): every partner needs the same files"* ]] && [[ "$OUT" == *"Traffic Lights Resolved shows lights, lamps and signs from further away"* ]] && [[ "$OUT" == *"Perks And Skills Fixes in co-op"* ]] && [[ "$OUT" == *"Playable Roulette in co-op: its tables"* ]] && [[ "$OUT" == *"Ferrari 458 Spider WBK: its roof opens with Home"* ]] && [[ "$OUT" == *"The Quadra Turbo-Z'"'"'s tuneable versions are made for Vehicle Core 1"* ]] && [[ "$OUT" == *"Eyebrows and eyelashes of mods in co-op"* ]] && [[ "$OUT" == *"Hair Color Profiles in co-op"* ]] && [[ "$OUT" == *"The pieces of The Division Hunter Outfit are worn together with Equipment-EX"* ]] && [[ "$OUT" != *"these mods use .tweak files"* ]]' "$(echo "$OUT" | grep -E 'in co-op|NPCs act|roulette tables|lights, lamps|roof opens|base parts|pieces of')"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R12" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R12") <(snapshot "$G"))"
newworld ferrari native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
cp "$FIX/round12/458spiderWBK MainFile 24910 2.0.1 2026-12-25T11-57Z LACBAID9d.zip" "$D/458spiderWBK MainFile 24910 2.0.0 2026-10-06T00-52Z sHlUHDiiZ.zip"
run install --yes --with-mods --dry-run
expect "the Ferrari's release for Vehicle Core 1 is not taken" '[ $RC = 0 ] && [[ "$OUT" == *"is Ferrari 458 Spider WBK 2.0.0; game 2.51 needs 2.0.1 or newer (download the newest)"* ]]' "$OUT"

section "Mods (--with-mods): round 13: GEAR, two hairstyles, the Comfy Boots texture fix and three cars"
newworld round13 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R13="$(snapshot "$G")"
COMFY="$FIX/style/Comfy Boots - Female V and Male V-11212-1-1-1701090170.zip"
R13_DL=("$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX/style/VMF-28744-1-0-1775609654.zip"
        "$FIX/style/Material and Texture Override-5266-1-2-1695907754.zip" "$COMFY")   # what they need, from Nexus Mods
cp "${R13_DL[@]}" "$FIX"/round13/* "$D/"
R13_PICKS="$(cat <<'EOF'
GEAR|r6/scripts/GEAR/GEAR.reds|AgoGgiPhk
Selkie_Hair|archive/pc/mod/Atomiic_Selkie_Hair_CCXL.archive|PYMIYqWbh
Kaisa_Hair|archive/pc/mod/_0_Vesna_HoV_HAIR_FV_Kaisa_CCXL.archive|3dwHd9Gd8
Comfy_Boots_Texture_Fix|archive/pc/mod/comfy-fix.archive|Q6xF6lDcm
Lamborghini_Huracan_EVO|r6/scripts/maxsa5/lamborghini_huracan_evo_weapons.reds|k8Iw8moEh
Ford_Hennessey_VelociRaptor|archive/pc/mod/Ford Hennessey V3.archive|YfTif7daR
Ford_Bronco_First_Edition|r6/tweaks/cornmilf/ford_bronco_raptor_fronco.tweak|gMz5Mu25T
EOF
)"   # component|a file of its own|the part of its download's name that file came from
gearx() {   # gearx <text>: what gear_props makes of a file with it
    mkdir -p "$T/gearx/archive/pc/mod"; printf '%b' "$1" > "$T/gearx/archive/pc/mod/GEAR.archive.xl"
    bash -c "findci() { echo \"\$1/\$2\"; }; $(sed -n '/^gear_props()/,/^}/p' "$SCRIPT"); gear_props \"\$1\"" _ "$T/gearx"; cat "$T/gearx/archive/pc/mod/GEAR.archive.xl"
}
zipcat() { python3 -I -c 'import sys, zipfile; sys.stdout.buffer.write(zipfile.ZipFile(sys.argv[1]).read(sys.argv[2]))' "$@"; }   # zipcat <zip> <file in it>
r13own() { local c p t; while IFS='|' read -r c p t; do camei "$p" "$t" || echo "$c: $p is not from its download ($t)"; done <<<"$R13_PICKS"; }
r13decoy() { local s; while IFS= read -r s; do [ -e "$FIX/round13/$s" ] || continue; grep -q -F -f <(cut -d'|' -f3 <<<"$R13_PICKS") <<<"$s" || echo "$s"; done < <(fromzips); }
run install --yes --with-mods
expect "each of the 7 components by its own file: GEAR, the hairstyles, the Comfy Boots texture fix and the cars, a name with a quote included" '[ $RC = 0 ] && [ -z "$(r13own)" ]' "$(r13own; echo "$OUT" | grep -i -E "left out|not installed|needs ")"
expect "no other file of these mods (the Huracan's Disable Mirrors and Custom Audio files, the Zenitex patch's stats file)" '[ -z "$(r13decoy)" ] && [ -z "$(find "$G/r6" -iname 'zz_zenitex_core5_addon_*' 2>/dev/null)" ] && ! camei r6/scripts/maxsa5/lamborghini_huracan_evo_audio.reds LACBAIm2B' "$(r13decoy)"
expect "...and so in a file with Windows line ends; one that names them already stays as it is" '[ "$(gearx "      targets:\\r\\n        - a\\r\\n" | sed -n 1p)" = "      props: [ appearances, entity, components, resolvedDependencies, visualTags ]"$'"'"'\r'"'"' ] && [ "$(gearx "      props: [ entity ]\\n      targets:\\n" | grep -c props:)" = 1 ]' "$(gearx "      targets:\\r\\n" | cat -A)"
expect "GEAR's file for ArchiveXL names the parts its patches change, which ArchiveXL 1.29 needs, once for each; the rest of it is as shipped" '[ "$(grep -c "^      props: \[ appearances, entity, components, resolvedDependencies, visualTags \]$" "$G/archive/pc/mod/GEAR.archive.xl")" = 2 ] && [ "$(grep -A1 "^      props:" "$G/archive/pc/mod/GEAR.archive.xl" | grep -c "^      targets:$")" = 2 ] && [ "$(grep -v "^      props:" "$G/archive/pc/mod/GEAR.archive.xl")" = "$(zipcat "$FIX"/round13/GEAR*AgoGgiPhk.zip archive/pc/mod/GEAR.archive.xl)" ]' "$(cat "$G/archive/pc/mod/GEAR.archive.xl")"
expect "the co-op notes: GEAR's weapons on your own screen, and the hairstyles" '[[ "$OUT" == *"GEAR shows the weapons you carry on your V on your own screen"* ]] && [[ "$OUT" == *"Hairstyles of mods in co-op"* ]]' "$(echo "$OUT" | grep -E 'GEAR|Hairstyles')"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R13" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R13") <(snapshot "$G"))"
rm -f -- "$D/$(basename "$COMFY")" "$H/.cache/nightcoop-linux/mods/$(basename "$COMFY")"   # gone from Downloads and the cache
run install --yes --with-mods
expect "without Comfy Boots, its texture fix is left out too" '[ $RC = 0 ] && [ ! -e "$G/archive/pc/mod/comfy-fix.archive" ] && [ -z "$(r13own | grep -v ^Comfy_Boots_Texture_Fix)" ]' "$(echo "$OUT" | grep -i comfy)"

section "Mods (--with-mods): round 14: combat, quest, world, interface and loot fixes, and five cars"
newworld round14 native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
PRISTINE_R14="$(snapshot "$G")"
R14_DL=("$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" "$FIX/style/VMF-28744-1-0-1775609654.zip"
        "$FIX/nexus/Native Settings UI 1.97 3518 1.97 2026-10-22T15-26Z cB3xB00Va.zip")   # what they need, from Nexus Mods
cp "${R14_DL[@]}" "$FIX"/round14/* "$D/"
R14_PICKS="$(cat <<'EOF'
Enemies_Melee_Attacks_Fixes|archive/pc/mod/EnemiesMeleeAttacksFixes.archive|LACBAIryl
Enemy_Melee_Moves_Unlocked|r6/tweaks/Enemy Melee Moves Unlocked/Enemy Melee Moves Unlocked.yaml|AgoGgioUd
Enemy_Quickhack_Fixes|r6/tweaks/Enemy Quickhack Fixes/EnemyQuickhackFixes.yaml|gMz5Mucyj
Finisher_Grace_Fix|r6/scripts/Finisher Grace Fix/Finisher Grace Fix.reds|zhqmhW3LZ
Machete_Finisher_Kill_Fix|r6/scripts/Machete Finisher Kill Fix/Machete Finisher Kill Fix.reds|X32s3EYJy
Melee_Attacks_Fixes_And_Enhancements|archive/pc/mod/MeleeAttacksFixesAndImprovements.archive|1761400779
Disappearing_Enemy_Health_Bar_Fix|r6/scripts/Z_BetterEnemyHealthBar.reds|1739766543
Impact_Kill_Looting_Fix|archive/pc/mod/ImpactKillLootingFix.archive|1772990692
Canyon_Fixes|archive/pc/mod/CanyonFixesAIO.archive|1769489512
Epistrophy_Delamain_Despawn_Fix|archive/pc/mod/EpistrophyDelamainDespawnFix.archive|tvQTvss44
Leaky_Interiors_Fixed|archive/pc/mod/##LeakyInteriorsFixed.archive|1778789179
Leaky_Interiors_Voodoo_Crypt|archive/pc/mod/##LeakyVoodoo.archive|1776549583
Basilisk_Shadows_Fix|archive/pc/mod/! basilisk_shadows_fix_game_2.x.archive|9ka2kyaOG
Better_Quality_Sort|archive/pc/mod/SortPlus.archive|aI50IAscm
Looting_QoL|archive/pc/mod/LootingQoL.archive|RXDpXNDZw
Stash_Search|r6/scripts/stashSearch.reds|1715929772
Backpack_Search|r6/scripts/backpackSearch.reds|1752387587
Vehicle_Destruction_Mesh_Fix|archive/pc/mod/VehicleDestructionMeshFix.archive|Z0ER0BwsR
Ringbrothers_Camaro_Valkyrja|archive/pc/mod/MAXSA5_RB_Camaro_Valkyrja.archive|1762985465
Ford_GT|archive/pc/mod/CORNMILF_Ford_GT_2017.archive|1775610065
Aston_Martin_Valkyrie_AMR_Pro|archive/pc/mod/Okrasha_Aston_Martin_Valkyrie_AMR _Pro.archive|1777991589
Porsche_911_Dakar|archive/pc/mod/CORNMILF_Porsche_911_992_Dakar.archive|1775053338
Stamina_Regen_Fixes|r6/scripts/Stamina Regen Fixes.reds|zhqmhWqGb
Stamina_Consumption_Fix|r6/scripts/Stamina Consumption Fix/Stamina Consumption Fix.Global.reds|1754429738
Sandevistan_Preemptive_End_Fix|r6/scripts/SandevistanPreemptiveEndFix/SandevistanPreemptiveEndFix.reds|bWY8WhuFq
Sandevistan_Activation_Fix|r6/scripts/Sandevistan Activation Bug Fix.reds|G5yE5CSmg
Status_Bar_Bug_Fixes|r6/scripts/StatusBarBugFixes.reds|1765496111
Female_Standing_Peeing_Fix|r6/scripts/Female Standing Peeing Fix/FemaleStandingPeeingFix.reds|3dwHd9fg9
EOF
)"   # component|a file of its own|the part of its download's name that file came from
r14own() { local c p t; while IFS='|' read -r c p t; do camei "$p" "$t" || echo "$c: $p is not from its download ($t)"; done <<<"$R14_PICKS"; }
r14decoy() { local s; while IFS= read -r s; do [ -e "$FIX/round14/$s" ] || continue; grep -q -F -f <(cut -d'|' -f3 <<<"$R14_PICKS") <<<"$s" || echo "$s"; done < <(fromzips); }
run install --yes --with-mods
expect "each of the 28 components by its own file: the combat, stamina, Sandevistan, quest, world, interface and loot fixes, and the cars" '[ $RC = 0 ] && [ -z "$(r14own)" ]' "$(r14own; echo "$OUT" | grep -i -E "left out|not installed|needs ")"
expect "no other file of these mods (the Removed grace, the Limited HUD bars, the driver-loot file, the Camaro's Extras, the CET stamina file, the two Sandevistan files that do not compile)" '[ -z "$(r14decoy)" ]' "$(r14decoy)"
expect "the Dakar's copy of Vehicle Manufacturer Fix's script is left out; the set's own file stays" '[ ! -e "$G/r6/scripts/VehicleManufacturerFix.reds" ] && [ -f "$G/r6/scripts/VMF/vmf.reds" ]' "$(ls "$G/r6/scripts")"
expect "not Crowd Seat Overlap Fix, though downloaded: in a partner's game it removes NightCoop's copies of the host's people" '[ ! -e "$G/r6/scripts/Crowd Seat Overlap Fix" ] && [ -f "$D/Crowd Seat Overlap Fix 34735 1.1.3 2026-10-15T02-51Z cB3xB00Es.zip" ]' "$(ls "$G/r6/scripts")"
NPCL="$(echo "$OUT" | grep 'Mods that change how NPCs act')"
expect "the co-op notes: the four NPC mods (not the crowd-seat fix), the canyon and the Epistrophy fix among the places, the finisher, melee, looting and Sandevistan notes" '[[ "$NPCL" == *"Female Standing Peeing Fix"* ]] && [[ "$OUT" == *"Sandevistan Activation Fix in co-op"* ]] && [[ "$NPCL" == *"Enemies Melee Attacks Fixes"* ]] && [[ "$NPCL" == *"Enemy Melee Moves Unlocked"* ]] && [[ "$NPCL" == *"Enemy Quickhack Fixes"* ]] && [[ "$NPCL" != *"Crowd Seat"* ]] && [[ "$OUT" == *"the canyon'"'"'s fixes and the Epistrophy cab fix): every partner needs the same files"* ]] && [[ "$OUT" == *"Machete Finisher Kill Fix in co-op"* ]] && [[ "$OUT" == *"Melee Attacks Fixes And Enhancements in co-op"* ]] && [[ "$OUT" == *"Impact Kill Looting Fix in co-op"* ]]' "$(echo "$OUT" | grep -E 'in co-op|NPCs act|cab fix')"
run update --yes
expect "a rerun changes nothing" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_R14" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_R14") <(snapshot "$G"))"

# ---------------------------------------------- from the set for game 2.5 ----
section "From the mod set for game 2.5 to 2.51: its frameworks, mods made for the older patch, the player's settings in them"
run25() {   # run25 <args...>: run the script as it was for game 2.5, in what matters here: its patch, RED4ext, frameworks and mod table,
    # NightCoop's port of Let There Be Flight in place, and a record that does not say for which patch the mods were chosen
    local ni="$NI"
    [ -f "$T/ni-25.sh" ] || awk -v table="$FIX/addon-sets-2.5.txt" '
        /^# >>> add-on sets/ { print; print "ADDON_SETS=\""; while ((getline line < table) > 0) print line; print "\""; skip = 1; next }
        /^# <<< add-on sets/ { skip = 0 }
        !skip' "$ni" | sed -e 's/^MIN_GAME_FILEVER=.*/MIN_GAME_FILEVER="3.0.88.46235" MIN_GAME_PATCH="2.5"/' -e 's/^RED4EXT_COMPAT=.*/RED4EXT_COMPAT="1.31.0:3.0.88.46235"/' \
        -e 's/^RED4EXT_VER=.*/RED4EXT_VER="1.31.0"/' -e 's/^FRAMEWORK_MIN="/FRAMEWORK_MIN=""; UNUSED="/' -e '/mv -- "$port" "$TMP\/port"/d' -e "/printf 'patch/d" -e 's/^gear_props() {/& return 0;/' > "$T/ni-25.sh"
    NI="$T/ni-25.sh"; run "$@"; NI="$ni"
}
world25() {   # world25 <name>: a game on 2.5, with the downloads of its mod set
    GEAR25="GEAR 37913 2.5-1 2026-11-09T23-34Z AgoGgiPhk.zip" IAD_NEW="Immersive Audio Distance (2.51) 36809 1.2.2 2026-12-09T01-15Z UQrhQSlWr.zip"
    VC2="Vehicle Core 31684 2.0.0 2026-12-24T19-46Z KRvfRxzww.zip"
    newworld "$1" native 2.5; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
    P="$G/red4ext/Plugins" R6S="$G/r6/scripts" CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"
    DAV="$CETM/DriveAerialVehicle" VC="$CETM/VehicleCustomizerSVE" SQF="$CETM/anygoodname_cp77_story_quest_fixes"
    MSI="$P/mod_settings/user.ini" IAD="$R6S/Immersive Audio Distance/ImmersiveAudioDistance.reds"; PRISTINE_25="$(snapshot "$G")"
    # as good for 2.51
    cp "$FIX/nexus/Virtual Atelier 2987 1.6.4 2026-10-25T17-42Z HncQn22j7.zip" "$FIX/nexus/Virtual Car Dealer 4454 2.3.0 2026-10-25T11-18Z lcXrcZZMt.zip" \
       "$FIX/nexus/Native Settings UI 1.97 3518 1.97 2026-10-22T15-26Z cB3xB00Va.zip" "$FIX/nexus/Quick Stash-30016-v1-1-1779816414.zip" \
       "$FIX/style/VMF-28744-1-0-1775609654.zip" "$FIX/round3/Deceptious Quest Core 7831 3.3.3 2026-10-27T04-49Z E91D9ddiK.zip" \
       "$FIX/round12/SDH0 Vehicle Resources 20956 2.0.1 2026-10-06T02-03Z FKtYKryyX.zip" "$FIX/round13/$GEAR25" "$D/"
    # replaced by a release, or by a file, for 2.51
    cp "$FIX"/old25/* "$FIX/round9/Dual Wielding Fix (2.5) 36738 1.0.2 2026-12-09T05-28Z NEnvE3d8K.zip" "$FIX/round3/Immersive Audio Distance (2.5) 36809 1.2.2 2026-12-09T01-15Z bWY8WhFmE.zip" "$D/"
}
files251() {   # those mods' files for 2.51, downloaded
    cp "$FIX/nexus/A.G.I.S. - All Game Items Store 10909 2.0.0 2026-12-17T12-11Z ebPkbzBZD.zip" "$FIX/nexus/Drive an Aerial Vehicle 13842 3.6.0 2026-12-17T13-38Z aI50IAHv0.zip" \
       "$FIX/style/Vehicle Customizer SVE 4dot1 9034 4.1 2026-12-19T13-29Z q7jg7fkxa.zip" "$FIX/round5/Immersive First Person 2675 2.3.0 2026-12-22T13-14Z Co8doeZHN.zip" \
       "$FIX/round5/Immersive First Person - Height 2675 2.3.0 2026-12-22T13-14Z YfTif7yOp.zip" "$FIX/round9/Dual Wielding Fix (2.51) 36738 1.0.3 2026-12-19T06-42Z UQrhQSiZ4.zip" \
       "$FIX/round11/Cyberpunk Story Quest Fixes 29152 1.24.0 2026-12-22T16-52Z SlR4l6MXH.zip" "$FIX/round12/$VC2" "$FIX/round3/$IAD_NEW" \
       "$FIX/round12/VW Super Beetle 20785 2.0.3 2026-12-25T11-51Z n1B61wpXS.zip" \
       "$FIX/round3/CinematicImpactFX Settings 0.8.6 36631 0.8.6 2026-12-17T19-48Z AgoGgi2Xr.zip" "$FIX/round7/Heres Brendan 25629 1.2.0 2026-11-09T03-20Z LACBAImoX.zip" \
       "$FIX/round9/Always First Equip 2557 2.2.3 2026-12-14T13-39Z Q6xF6lcwD.zip" "$D/"
}
play25() {   # playing: settings and customisations, one in a file the next release no longer ships, one in a file no release ships, and those of
    # all mods with Mod Settings in its file; then Steam updates the game
    printf '{"language": "jp-jp"}\n' > "$DAV/Data/user_setting_v3.json"; printf '{"route": "mine"}\n' > "$DAV/Data/last_route.json"; printf '{"Quadra": "Mizutani"}\n' > "$VC/replacements.json"; printf '{"STATUS": "mine"}\n' > "$VC/modstatus.json"
    printf '{"enable_q104_02a_breaking_antenna": false}' > "$SQF/mod_user_settings.json"; printf '\n[VirtualAtelier.Config]\nminPrice = 777\n' >> "$MSI"
    cp "$FIX/pe/Cyberpunk2077-2.51.exe" "$G/bin/x64/Cyberpunk2077.exe"
}
mine() {   # the player's settings are as play25 left them
    grep -q "minPrice = 777" "$MSI" && grep -q jp-jp "$DAV/Data/user_setting_v3.json" && grep -q mine "$DAV/Data/last_route.json" && grep -q mine "$VC/modstatus.json" && grep -q Mizutani "$VC/replacements.json" && [ "$(js "$SQF/mod_user_settings.json" enable_q104_02a_breaking_antenna)" = false ]
}
world25 from25; run25 install --yes --with-mods
expect "the set for game 2.5, as installed then: its frameworks, Let There Be Flight 0.3 with NightCoop's port, its mods" '[ $RC = 0 ] && r4is 1.31.0 && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.28.13 ] && [ "$(fver "$P/let_there_be_flight/let_there_be_flight.dll")" = 0.3.20 ] && [ -f "$R6S/NightCoopFlight/NightCoopFlight.reds" ] && [ -f "$R6S/AGIS/agis.reds" ] && [ ! -e "$G/AGIS" ] && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 3.1" ] && [ -f "$P/BlackLaceLoadFix/BlackLaceLoadFix.dll" ] && camei "bin/x64/plugins/cyber_engine_tweaks/mods/VehicleCore/init.lua" Q6xF6lxoS && grep -q bWY8WhFmE "$IAD" && [ -f "$G/archive/pc/mod/sdh0_vwsuperbeetle.xl" ] && ! grep -q "props:" "$G/archive/pc/mod/GEAR.archive.xl" && ! grep -q "^patch" "$H/.local/share/nightcoop-linux/installed.tsv"' "$OUT"
run check
expect "before Steam updates the game, check asks for that, and has nothing against that set, which goes with game 2.5" '[ $RC = 0 ] && [[ "$OUT" == *"game 2.5 is older than patch 2.51"* ]] && [[ "$OUT" != *"does not compile"* ]] && [[ "$OUT" != *"closes game"* ]] && [[ "$OUT" != *"older game patch"* ]]' "$OUT"
printf '// left over\n' > "$R6S/VehicleCore/Leftover.reds"; play25   # and a script left from another copy of a mod
rm -- "$D/$GEAR25" "$H/.cache/nightcoop-linux/mods/$GEAR25"   # the download is gone: GEAR stays as installed
run check
expect "check names what is made for the older patch, every framework among it, and what each does to the game" '[ $RC = 0 ] && [[ "$OUT" == *"made for an older game patch: ArchiveXL, TweakXL, Input Loader, Codeware, Cyber Engine Tweaks, Mod Settings, Audioware, "*"A.G.I.S."*"Immersive Audio Distance"*"; run "*" update"*" before you start the game, which some of them would end"* ]] && [[ "$OUT" == *"Let There Be Flight 0.3.20 closes game 2.51 while it starts: run "*" update"* ]] && [[ "$OUT" == *"Let There Be Flight:"*"0.3.20, of an earlier mod set"* ]]' "$OUT"
BEFORE="$(snapshot "$G")"
sed "s#file://$FIX/gh/ArchiveXL-1.29.4.zip#file://$FIX/gh-unreachable/ArchiveXL-1.29.4.zip#" "$NI" > "$T/ni-axldown.sh"
NI_NOW="$NI"; NI="$T/ni-axldown.sh"; run update --yes; NI="$NI_NOW"
expect "a framework whose release for 2.51 cannot be had stops the run: the old one would end the game" '[ $RC != 0 ] && [[ "$OUT" == *"these frameworks are installed in releases for an older game patch, which end game 2.51 while it starts."* ]] && [[ "$OUT" == *"Their releases for 2.51 could not be downloaded (see above): download each in a browser into $H/Downloads,"*"    ArchiveXL: file://$FIX/gh-unreachable/ArchiveXL-1.29.4.zip"*"nothing was changed"* ]] && [[ "$OUT" != *"    TweakXL: "* ]] && [ "$BEFORE" = "$(snapshot "$G")" ]' "$OUT"
cp "$FIX/red4ext-1.32.3.zip" "$D/"; run update --yes --no-github-downloads
expect "so does --no-github-downloads without that file; the others are at hand from the run before" '[ $RC != 0 ] && [[ "$OUT" == *"Their releases for 2.51 are not in $H/Downloads"*"(--no-github-downloads): download each in a browser there,"*"    ArchiveXL: "*"nothing was changed"* ]] && [[ "$OUT" != *"    TweakXL: "* ]] && [ "$BEFORE" = "$(snapshot "$G")" ]' "$OUT"
run update --yes
expect "the next run brings the frameworks for 2.51, and takes Let There Be Flight out, saying why, with NightCoop's port of it" '[ $RC = 0 ] && r4is 1.32.3 && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.4 ] && [ "$(fver "$P/TweakXL/TweakXL.dll")" = 1.13.2 ] && [ "$(fver "$P/Codeware/Codeware.dll")" = 1.22.5 ] && [ "$(fver "$P/input_loader/input_loader.dll")" = 0.2.7 ] && [ ! -e "$P/let_there_be_flight" ] && [ ! -e "$R6S/NightCoopFlight" ] && [[ "$OUT" == *"Let There Be Flight is no longer in the mod set: its release 0.3 closes game 2.51 while it starts"* ]]' "$OUT"
expect "mods made for 2.5 go until their new files are there, each listed with its page" '[[ "$OUT" == *"A.G.I.S. 1.2.1"*" will be taken out: made for an older game patch, or in need of a mod that is"* ]] && [[ "$OUT" == *"VW Super Beetle (the main file VW Super Beetle, not the Livery Template): https"* ]] && [[ "$OUT" == *"A.G.I.S. (the main file, A.G.I.S. - All Game Items Store): https"* ]] && [ ! -e "$R6S/AGIS" ] && [ ! -e "$R6S/VehicleCore" ] && [ ! -e "$DAV/init.lua" ] && [ ! -e "$VC/init.lua" ] && [ ! -e "$SQF/init.lua" ] && [ ! -e "$G/archive/pc/mod/sdh0_vwsuperbeetle.xl" ] && [ ! -e "$G/r6/tweaks/DualWieldingFix.yaml" ]' "$OUT"
expect "...also one whose files for 2.5 and 2.51 have the same version, and the mod that needs it" '[[ "$OUT" == *"Immersive Audio Distance 1.2.2"*" will be taken out: made for an older game patch"* ]] && [[ "$OUT" == *"Crowd Voice Unlocked needs Immersive Audio Distance, which is not here"* ]] && [[ "$OUT" == *"Immersive Audio Distance (the main file for 2.51, Immersive Audio Distance (2.51)): https"* ]] && [ ! -e "$IAD" ] && [ ! -e "$R6S/Crowd Voice Unlocked" ]' "$OUT"
expect "what is as good for 2.51 stays, GEAR with the line ArchiveXL 1.29 needs; what the set no longer has goes" '[ -f "$R6S/GEAR/GEAR.reds" ] && [ "$(grep -c "^      props: \[ appearances," "$G/archive/pc/mod/GEAR.archive.xl")" = 2 ] && [ -f "$R6S/virtual-atelier-full/Config.reds" ] && [ -f "$CETM/QuickStash/init.lua" ] && [ -f "$R6S/VMF/vmf.reds" ] && [ ! -e "$P/BlackLaceLoadFix" ] && [ ! -e "$R6S/CyberwareSlotSelectionFix" ] && [[ "$OUT" == *"Black Lace Load Fix"*" will be removed: no longer part of the set"* ]]' "$OUT"
expect "the player's settings in them stay" 'mine' "$(ls -lR "$DAV" "$VC" "$SQF")"
run update --yes
expect "a second run without the new files changes nothing, and still lists them" '[ $RC = 0 ] && mine && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [[ "$OUT" == *"mods/10909?tab=files"* ]] && [[ "$OUT" != *"will be taken out"* ]]' "$OUT"
printf 'PK, and then the browser stopped' > "$D/Drive an Aerial Vehicle 13842 3.6.0 2026-12-17T13-38Z aI50IAHv0.zip"; run update --yes
expect "a new file that was cut off is named, and its page stays in the list" '[ $RC = 0 ] && mine && [[ "$OUT" == *"Drive an Aerial Vehicle is left out: none of its downloads can be used"* ]] && [[ "$OUT" == *"    Drive an Aerial Vehicle"*"mods/13842?tab=files"* ]]' "$OUT"
run check
expect "check has nothing for an older patch left to name" '[[ "$OUT" != *"older game patch"* ]] && [[ "$OUT" != *"closes game"* ]] && [[ "$OUT" == *"missing: "*"A.G.I.S."* ]]' "$OUT"
cp "$FIX/pe/Cyberpunk2077-2.6.exe" "$G/bin/x64/Cyberpunk2077.exe"; run update --yes --nightcoop-zip "$FIX/site/dl/0.2.0-beta/NightCoop-0.2.0-beta-2.51.zip"
expect "a run on a game patch newer than the script knows leaves the settings of the mods that are out" '[ $RC = 0 ] && mine' "$OUT"
cp "$FIX/pe/Cyberpunk2077-2.51.exe" "$G/bin/x64/Cyberpunk2077.exe"; files251
run update --yes
expect "with their new files the mods return, with the player's settings, those in a file the new release no longer ships too, and its own data; what needed one of them returns with it" '[ $RC = 0 ] && mine && grep -q new "$VC/options.json" && [ "$(cat "$DAV/Data/map_bin/chunk_0_0.bin")" = "map 0 0 v1" ] && [ -f "$R6S/A.G.I.S. - All Game Items Store/core/agis_store_api.reds" ] && [ -f "$DAV/init.lua" ] && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && [ "$(js "$SQF/mod_user_settings.json" enable_sq031_01c_smack_striptease)" = false ] && camei red4ext/plugins/ImmersiveFirstPerson/ImmersiveFirstPerson.dll YfTif7yOp && [ -f "$R6S/VehicleCore/VehicleCoreApi.reds" ] && [ ! -e "$R6S/VehicleCore/Leftover.reds" ] && [ ! -e "$CETM/VehicleCore" ] && [ -f "$G/archive/pc/mod/sdh0_vwsuperbeetle.xl" ] && grep -q UQrhQSlWr "$IAD" && [ -e "$R6S/Crowd Voice Unlocked" ] && [[ "$OUT" != *"will be taken out"* ]]' "$OUT"
rm -- "$D/$IAD_NEW" "$H/.cache/nightcoop-linux/mods/$IAD_NEW"; run update --yes
expect "the record says for which patch the mods were chosen: without its download, the file for 2.51 stays" '[ $RC = 0 ] && grep -qx "patch.2.51" "$H/.local/share/nightcoop-linux/installed.tsv" && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && grep -q UQrhQSlWr "$IAD"' "$OUT"
for _ in 1 2 3; do run restore --yes; done
expect "restoring the backup of the game 2.5 set warns that it does not go with game 2.51" '[ $RC = 0 ] && r4is 1.31.0 && [ -f "$R6S/NightCoopFlight/NightCoopFlight.reds" ] && [ -f "$R6S/VehicleCore/Leftover.reds" ] && [[ "$OUT" == *"back in place, but made for an older game patch: RED4ext 1.31.0, "*"ArchiveXL"* ]] && [[ "$OUT" == *"Game 2.51 can end while it starts with them: run "*" before you play."* ]]' "$OUT"
rm -- "$D/$VC2" "$H/.cache/nightcoop-linux/mods/$VC2"; run update --yes --keep-other-mods; KEPT="$OUT"; run check
expect "with --keep-other-mods, Vehicle Core 1 stays until its new file is there, as a car installed by hand may import it; it is listed to download, and check names it" '[ $RC = 0 ] && [ -f "$R6S/VehicleCore/VehicleBase.reds" ] && [ -f "$CETM/VehicleCore/init.lua" ] && [ -f "$R6S/A.G.I.S. - All Game Items Store/core/agis_store_api.reds" ] && [[ "$KEPT" == *"    Vehicle Core: https://www.nexusmods.com/cyberpunk2077/mods/31684?tab=files"* ]] && ! grep -q "Vehicle Core.*will be taken out" <<<"$KEPT" && [[ "$OUT" == *"made for an older game patch: Vehicle Core; "* ]]' "$KEPT$OUT"
run update --yes --without-mods --keep-other-mods; KEPT="$OUT"; run check
expect "so it does without the mod set, whose other frameworks go to their releases for 2.51; none is called a mod installed by hand, and check names nothing old" '[ $RC = 0 ] && [[ "$KEPT" != *"which this script did not install"* ]] && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.4 ] && [ -f "$CETM/nativeSettings/init.lua" ] && [ -f "$R6S/VehicleCore/VehicleBase.reds" ] && [ ! -e "$R6S/A.G.I.S. - All Game Items Store" ] && [[ "$OUT" != *"older game patch"* ]] && [[ "$OUT" != *"closes game"* ]]' "$KEPT$OUT"
run update --yes; KEPT="$OUT"; run check
expect "a run that clears other mods takes it out as well, saying why" '[ $RC = 0 ] && [ ! -e "$R6S/VehicleCore" ] && [ ! -e "$CETM/VehicleCore/init.lua" ] && [ -f "$CETM/nativeSettings/init.lua" ] && [[ "$KEPT" == *"Vehicle Core 1.0.0, left by an earlier mod set, goes too: made for an older game patch"* ]] && [[ "$OUT" != *"older game patch"* ]]' "$KEPT$OUT"
for _ in 1 2 3; do run restore --yes; done; AXL25="$(fver "$P/ArchiveXL/ArchiveXL.dll")"; run update --yes --without-mods
expect "straight from the 2.5 set, without the mod set: its frameworks go to their releases for 2.51, saying so" '[ $RC = 0 ] && [ "$AXL25" != 1.29.4 ] && [ "$(fver "$P/ArchiveXL/ArchiveXL.dll")" = 1.29.4 ] && [[ "$OUT" == *"ArchiveXL, "*", left by an earlier mod set, go to the release for game 2.51"* ]] && [[ "$OUT" != *"which this script did not install"* ]]' "$AXL25 $OUT"
run uninstall --yes
rm -r -- "$DAV" "$VC" "$SQF" 2>/dev/null; rm -f -- "$R6S/VehicleCore/Leftover.reds"; find "$G" -mindepth 1 -type d -empty -delete; mkdir -p "$G/mods"
cp "$FIX/pe/Cyberpunk2077-2.5.exe" "$G/bin/x64/Cyberpunk2077.exe"
expect "uninstall puts the game folder back, but for the files the mods wrote while playing" '[ $RC = 0 ] && [ "$(grep -v "^\." <<<"$PRISTINE_25")" = "$(snapshot "$G" | grep -v "^\.")" ]' "$(diff <(echo "$PRISTINE_25") <(snapshot "$G"))"

# ---------------------- from the set for game 2.5, the new files at hand ----
section "From the mod set for game 2.5 to 2.51, the mods' new files downloaded before the update"
world25 direct; cp "$FIX/round7/Unified Mod Settings 28308 2.8 2026-11-05T22-11Z D2ZS2n3fm.zip" "$FIX/round7/Filter Saves 3400 1.7.1 2026-10-28T20-58Z rxs7xRela.zip" \
    "$FIX/round11/Minor Activities Quest Fixes 27162 1.15.1 2026-11-07T12-54Z Q6xF6lDa0.zip" "$FIX/round14/Canyon Fixes-25918-1-2-1-1769489512.zip" "$D/"
run25 install --yes --with-mods; play25
OWN="CanyonFixes/config.json minor_activities_quest_fixes/mod_user_settings.json FilterSaves/settings.json UnifiedModSettings/favorites.json UnifiedModSettings/userProfiles/Mine.json DriveAerialVehicle/Import/MyAV.json"
for f in $OWN; do mkdir -p "$(dirname "$CETM/$f")"; printf '{"own": 1}\n' > "$CETM/$f"; done   # files these mods write, or read from the player, and do not ship
own() { local f; for f in $OWN; do grep -qs own "$CETM/$f" || { echo "gone: $f"; return 1; }; done; }
run25 update --yes   # on the new patch, which that script does not know: it leaves the mods as they are
files251; run update --yes
expect "the files in which other mods keep settings, and the player's own AV models, stay, also after the script for 2.5 was run once more on 2.51" '[ $RC = 0 ] && own && [ -f "$CETM/FilterSaves/init.lua" ] && [ -f "$CETM/UnifiedModSettings/init.lua" ] && [ -f "$CETM/CanyonFixes/init.lua" ] && [ -f "$CETM/minor_activities_quest_fixes/init.lua" ]' "$(own; echo "$OUT")"
expect "the mods go over in one run, with the player's settings, those in a file the new release no longer ships too, and their own data; the notes name the cars that are there" '[ $RC = 0 ] && mine && [[ "$OUT" == *"the set has no tuning garage"* ]] && [[ "$OUT" != *"tuneable versions"* ]] && grep -q new "$VC/options.json" && [ "$(cat "$DAV/Data/map_bin/chunk_0_0.bin")" = "map 0 0 v1" ] && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && [ -f "$R6S/VehicleCore/VehicleCoreApi.reds" ] && [ ! -e "$CETM/VehicleCore" ] && [ -f "$G/archive/pc/mod/sdh0_vwsuperbeetle.xl" ] && grep -q UQrhQSlWr "$IAD" && [[ "$OUT" != *"will be taken out"* ]] && [[ "$OUT" != *"which is not here"* ]]' "$OUT"
run update --yes
expect "a rerun has nothing to do" '[ $RC = 0 ] && mine && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"

# ------------------------------------------------------ Nexus Mods API ----
section "Nexus Mods API: with a Premium account's key, the script downloads the Nexus mods itself"
# the fake API (mkfixtures.py nexus_api) lists the fixtures' Nexus downloads, decoys and all, and links them
API="$FIX/nexusapi/v1/games/cyberpunk2077/mods" NKEY='Tst0KEY+abc/def==--ghiJKL012--mno345PQR=='
EQL="$API/6945/files/$(cat "$FIX/nexusapi/eqex-fid")"   # Equipment-EX's file, whose download the tests spoil
EQ10="Equipment-EX 6945 1.2.10 2026-10-25T21-07Z k8Iw8mmPd.zip" EQ11="Equipment-EX 6945 1.2.11 2026-11-06T10-00Z Lt7Qw2zXa.zip"
keyfile() {   # keyfile [mode] [key]: the key in the default key file
    mkdir -p "$H/.config/nightcoop-linux"; (umask 077; printf '%s\n' "${2:-$NKEY}" > "$H/.config/nightcoop-linux/nexus-api-key")
    chmod "${1:-600}" "$H/.config/nightcoop-linux/nexus-api-key"
}
fetched() { grep -c "^  downloading .* from Nexus Mods$" <<<"$OUT"; }   # how many files the run downloaded from Nexus Mods
NEXUS_N="$(awk 'NF == 8 && $8 ~ /^nexus:/' "$FIX/addon-sets.txt" | wc -l)" GITHUB_N="$(awk 'NF == 9 && $3 ~ /mods|eqex/' "$FIX/addon-sets.txt" | wc -l)"   # not Let There Be Flight
NEXUS_IDS="$(awk 'NF == 8 && $8 ~ /^nexus:/ { split($8, a, ":"); print a[2] }' "$FIX/addon-sets.txt" | sort -u | wc -l)"
newworld napi native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D" "$G/archive/pc/ep1"
CETM="$G/bin/x64/plugins/cyber_engine_tweaks/mods"; C="$H/.cache/nightcoop-linux"; PRISTINE_NAPI="$(snapshot "$G")"
keyfile; BEFORE="$(snapshot "$H")"
run install --yes --dry-run --with-mods --with-equipment-ex
expect "a dry run lists what a real run would download from Nexus Mods, downloads none of it, and changes nothing, not even the cache" '[ $RC = 0 ] && [[ "$OUT" == *"A real run downloads these from Nexus Mods ("*"Virtual Atelier 1.6.4, A.G.I.S. 2.0.0"*"Equipment EX 1.2.10"*"Curbside 1.0.1"* ]] && [ "$(fetched)" = 0 ] && [[ "$OUT" != *"found in"* ]] && [[ "$OUT" != *"which is not here"* ]] && [ "$BEFORE" = "$(snapshot "$H")" ]' "$OUT"
run install --yes --with-mods --with-equipment-ex
expect "every Nexus mod of the sets is downloaded, checked and installed; none is left to download by hand" '[ $RC = 0 ] && [[ "$OUT" == *"Nexus Mods: the file lists of $NEXUS_IDS mods fetched"* ]] && [[ "$OUT" == *"Nexus Mods: a Premium account'"'"'s key ($H/.config/nightcoop-linux/nexus-api-key)"* ]] && [ "$(fetched)" = "$NEXUS_N" ] && [[ "$OUT" != *"not found in"* ]] && [[ "$OUT" != *"is not installed"* ]] && [[ "$OUT" != *"which is not here"* ]]' "$OUT"
expect "the files the rules take, from among all the files Nexus Mods lists" '[ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [ ! -e "$G/r6/scripts/EquipmentEx/EquipmentEx.HideHubButtons.reds" ] && [ -f "$G/r6/scripts/virtual-atelier-full/Config.reds" ] && [ ! -e "$G/r6/scripts/VirtualAtelier" ] && [ -f "$G/archive/pc/mod/NoIntroVideos.archive" ] && [ ! -e "$G/r6/scripts/NoIntroVideos" ] && [ -f "$G/r6/scripts/A.G.I.S. - All Game Items Store/core/agis_store_api.reds" ] && [ ! -e "$G/r6/scripts/AgisExtensionExample" ] && [ ! -e "$G/r6/scripts/ClaimVehicles" ] && [ -f "$CETM/CyberDrift Light/init.lua" ] && [ -f "$G/archive/pc/mod/Katana_Pack_2.archive" ] && [ ! -e "$G/archive/pc/mod/Katana_Nagakiba.archive" ] && [ -f "$G/archive/pc/mod/TheCommunityPaletteProject_MLTemplateResource.archive" ] && [ -f "$G/r6/tweaks/scorpiontank/#_scorpion_zenitex_core_dependency.yaml" ] && grep -q "4.1" "$CETM/VehicleCustomizerSVE/init.lua" && camei r6/scripts/NightCityTrafficOverhaul/NCTO.reds ebPkbzB3c && camei "r6/scripts/Immersive Audio Distance/ImmersiveAudioDistance.reds" "Immersive Audio Distance (2.51)" && camei archive/pc/mod/CrowdVoiceUnlocked.archive k8Iw8mPIr && camei r6/tweaks/DualWieldingFix.yaml UQrhQSiZ4 && camei red4ext/plugins/ImmersiveFirstPerson/ImmersiveFirstPerson.dll YfTif7yOp' "$OUT"
expect "the cache keeps the downloads used, and no others: not an archived release (No Intro Videos 0.6, without game folders), an old one, or a file the rules pass over" '[ "$(ls "$C/mods" | wc -l)" = "$((NEXUS_N + GITHUB_N))" ] && [ -z "$(ls "$C/mods" | grep -e "0-6-1730000000" -e "Extension Example" -e ClaimVehicles -e "(2.31" -e "(2.5)" -e "No Lip Sync" -e "Intro Videos - redscript" -e "Atelier - Basic" -e Verdant -e Nagakiba -e BrowserExtensionExample -e "ITP Compatibility" -e HideHubButtons)" ] && [ ! -e "$C/incoming" ] && [ "$(ls "$C/nexus-api" | wc -l)" = "$NEXUS_IDS" ]' "$(ls "$C/mods" "$C")"
expect "the key is nowhere but in its file: not in the output, the cache, the records or the game folder" '[[ "$OUT" != *"$NKEY"* ]] && [ "$(grep -r -l -F -- "$NKEY" "$H" "$LIB" 2>/dev/null)" = "$H/.config/nightcoop-linux/nexus-api-key" ]' "$(grep -r -l -F -- "$NKEY" "$H" "$LIB" 2>/dev/null)"
run check
expect "check: the key is a Premium account's" '[[ "$OUT" == *"Nexus Mods API:"*"a Premium account'"'"'s key ($H/.config/nightcoop-linux/nexus-api-key): this script downloads the Nexus mods"* ]]' "$OUT"
python3 -I - "$H/.cache/nightcoop-linux/nexus-api/16570.files.json" <<'EOF'   # a list as a version before 3.8.0 cached it: no upload SHA-256
import json, sys
p = sys.argv[1]; d = json.load(open(p))
for f in d['files']: f.pop('external_virus_scan_url', None)
json.dump(d, open(p, 'w'))
EOF
run update --yes
expect "a file list cached without a field this script keeps now (the upload's SHA-256) is fetched again, that list alone" '[ $RC = 0 ] && [[ "$OUT" == *"Nexus Mods: the file lists of 1 mod fetched"* ]] && grep -q external_virus_scan_url "$H/.cache/nightcoop-linux/nexus-api/16570.files.json"' "$OUT"
run uninstall --yes
expect "uninstall puts the game folder back exactly" '[ $RC = 0 ] && [ "$PRISTINE_NAPI" = "$(snapshot "$G")" ]' "$(diff <(echo "$PRISTINE_NAPI") <(snapshot "$G"))"
# Equipment-EX alone, handed over changed in one byte, cut short, linked elsewhere than Nexus Mods, then as it is
newworld napieq native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"; C="$H/.cache/nightcoop-linux"; keyfile
cp "$EQL/download_link-bad.json" "$EQL/download_link.json"
run install --yes --with-equipment-ex
expect "a download that is not the file Nexus Mods lists (its MD5) is not installed or kept, and the file is linked to download by hand" '[ $RC = 0 ] && [[ "$OUT" == *"$EQ10 from Nexus Mods is not installed: no file on Nexus Mods has its MD5"* ]] && [ ! -e "$G/r6/scripts/EquipmentEx" ] && [ -z "$(ls "$C/mods" | grep Equipment)" ] && [ ! -e "$C/incoming" ] && [[ "$OUT" == *"not downloaded from Nexus Mods (see above)"*"mods/6945?tab=files&file_id="[0-9]* ]]' "$OUT"
cp "$EQL/download_link-short.json" "$EQL/download_link.json"
run update --yes
expect "nor one cut short (its size)" '[ $RC = 0 ] && [[ "$OUT" == *"$EQ10 from Nexus Mods is not installed: it is "*" bytes, and Nexus Mods lists "* ]] && [ ! -e "$G/r6/scripts/EquipmentEx" ]' "$OUT"
cp "$EQL/download_link-elsewhere.json" "$EQL/download_link.json"
run update --yes
expect "a download link to a server other than those of Nexus Mods is not followed" '[ $RC = 0 ] && [[ "$OUT" == *"Equipment EX was not downloaded from Nexus Mods: Nexus Mods gave no download link on its own servers"* ]] && [ "$(fetched)" = 0 ]' "$OUT"
cp "$EQL/download_link-good.json" "$EQL/download_link.json"
run update --yes
expect "the good file is downloaded, checked, installed and kept" '[ $RC = 0 ] && [[ "$OUT" == *"downloading $EQ10 ("*"B) from Nexus Mods"* ]] && [ "$(fetched)" = 1 ] && [ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [ -f "$C/mods/$EQ10" ] && [ ! -e "$C/incoming" ]' "$OUT"
stamps() { stat -c '%n %Y' "$C/nexus-api"/*; }
LISTS="$(stamps)"
run update --yes
expect "a rerun downloads nothing, and asks Nexus Mods only what changed lately, not for every file list" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ "$(fetched)" = 0 ] && [[ "$OUT" != *"file lists of"* ]] && [ "$LISTS" = "$(stamps)" ]' "$OUT"
# Equipment-EX 1.2.11 comes out, and updated.json names the mod
cp "$API/6945/files.json" "$T/eqex-files.json"; cp "$FIX/nexusapi/later/6945.files.json" "$API/6945/files.json"
updated() { printf '%s' "$1" > "$API/updated.json?period=1d"; printf '%s' "$1" > "$API/updated.json"; }   # Python 3.14 drops a file:// URL's query
updated "$(printf '[{"mod_id": 6945, "latest_file_update": %s, "latest_mod_activity": %s}]' "$(date +%s)" "$(date +%s)")"
run update --yes
expect "a new release on Nexus Mods is downloaded and installed by the next run, its file list alone fetched again" '[ $RC = 0 ] && [[ "$OUT" == *"Nexus Mods: the file lists of 1 mod fetched"* ]] && [[ "$OUT" == *"downloading $EQ11 ("* ]] && [ "$(fetched)" = 1 ] && grep -q "Lt7Qw2zXa" "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" && [ -f "$C/mods/$EQ11" ] && [ ! -e "$C/mods/$EQ10" ]' "$OUT"
cp "$T/eqex-files.json" "$API/6945/files.json"; updated '[]'

section "Nexus Mods API: a key without Premium, and how the key is given"
newworld napifree native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
cp "$FIX/nexusapi/v1/users/validate-free.json" "$FIX/nexusapi/v1/users/validate.json"
mkdir -p "$T/xdg-spy"; printf '#!/bin/sh\nenv > "%s/spied-env"\necho "$HOME/Downloads"\n' "$T" > "$T/xdg-spy/xdg-user-dir"; chmod +x "$T/xdg-spy/xdg-user-dir"
RUNENV=(NEXUS_API_KEY="$NKEY"); PATH="$T/xdg-spy:$PATH" run install --yes --with-equipment-ex; RUNENV=()
expect "the key in NEXUS_API_KEY is not passed on to what the script starts" '[ -s "$T/spied-env" ] && ! grep -q -F -e NEXUS_API_KEY -e NIGHTCOOP_NEXUS_KEY -e "$NKEY" "$T/spied-env"' "$(cat "$T/spied-env")"
expect "NEXUS_API_KEY of an account without Premium: nothing is downloaded from Nexus Mods, and each file to download is linked" '[ $RC = 0 ] && [[ "$OUT" == *"The Nexus Mods account of the API key (NEXUS_API_KEY) is not Premium"* ]] && [ "$(fetched)" = 0 ] && [[ "$OUT" == *"Equipment EX (the main file, not the Hide Hub Buttons patch): https://www.nexusmods.com/cyberpunk2077/mods/6945?tab=files&file_id="[0-9]* ]] && [ ! -e "$G/r6/scripts/EquipmentEx" ] && [[ "$OUT" != *"$NKEY"* ]]' "$OUT"
RUNENV=(NEXUS_API_KEY="$NKEY"); run check; RUNENV=()
expect "check: the key's account is not Premium" '[[ "$OUT" == *"Nexus Mods API:"*"the key of an account without Premium (NEXUS_API_KEY): the Nexus mods are downloaded by hand"* ]]' "$OUT"
cp "$FIX/nexusapi/v1/users/validate-premium.json" "$FIX/nexusapi/v1/users/validate.json"
newworld napikeys native; OSR="$T/os-arch"; D="$H/Downloads"; mkdir -p "$D"
run install --yes --with-equipment-ex
expect "without a key, the list of what to download says how a Premium member lets the script do it" '[ $RC = 0 ] && [[ "$OUT" == *"which lets scripts"*"download only for Premium members (--save-nexus-key)"* ]] && [[ "$OUT" == *"mods/6945?tab=files"* ]] && [[ "$OUT" != *"file_id="* ]]' "$OUT"
run check
expect "check: no key" '[[ "$OUT" == *"Nexus Mods API:"*"no key: the Nexus mods are downloaded by hand (with a Premium account, --save-nexus-key lets this script do it)"* ]]' "$OUT"
run update --yes --save-nexus-key < /dev/null
expect "--save-nexus-key asks on a terminal only" '[ $RC != 0 ] && [[ "$OUT" == *"--save-nexus-key asks for the key on a terminal"* ]] && [ ! -e "$H/.config/nightcoop-linux/nexus-api-key" ]' "$OUT"
run update --yes --nexus-key-file "$H/no-such-key"
expect "a --nexus-key-file that is not there stops the run" '[ $RC != 0 ] && [[ "$OUT" == *"--nexus-key-file: there is no readable file $H/no-such-key"* ]]' "$OUT"
keyfile 600 'not a key!'
run update --yes
expect "a key file that holds no key is not used" '[ $RC = 0 ] && [[ "$OUT" == *"the Nexus Mods API key in $H/.config/nightcoop-linux/nexus-api-key does not look like one"* ]] && [[ "$OUT" != *"file_id="* ]]' "$OUT"
keyfile 644
run update --yes --no-nexus-api
expect "--no-nexus-api: the key is not used, nor even read" '[ $RC = 0 ] && [[ "$OUT" != *"Premium account"* ]] && [[ "$OUT" != *"can be read by other users"* ]] && [ ! -e "$G/r6/scripts/EquipmentEx" ] && [[ "$OUT" == *"(--save-nexus-key)"* ]]' "$OUT"
mv "$FIX/nexusapi/v1/users/validate.json" "$T/validate.json"
run update --yes
expect "a key file others can read is used with a warning; an API that does not answer leaves the downloads to you" '[ $RC = 0 ] && [[ "$OUT" == *"$H/.config/nightcoop-linux/nexus-api-key can be read by other users: make it yours alone (chmod 600"* ]] && [[ "$OUT" == *"Nexus Mods API: Nexus Mods did not answer as its API does (404); the Nexus mods are taken from your downloads only"* ]] && [ ! -e "$G/r6/scripts/EquipmentEx" ]' "$OUT"
mv "$T/validate.json" "$FIX/nexusapi/v1/users/validate.json"
cp "$H/.config/nightcoop-linux/nexus-api-key" "$H/my-key"; rm "$H/.config/nightcoop-linux/nexus-api-key"
mkdir -p "$T/spy"; printf '#!/bin/sh\nenv > "%s/spied-numfmt"\nexec "%s" "$@"\n' "$T" "$(command -v numfmt)" > "$T/spy/numfmt"; chmod +x "$T/spy/numfmt"
PATH="$T/spy:$PATH" run update --yes --nexus-key-file "$H/my-key"   # numfmt sizes a download, after the API's answers
expect "the key is not passed on to what the script starts while it uses the API either" '[ -s "$T/spied-numfmt" ] && ! grep -q -F -e NIGHTCOOP_NEXUS_KEY -e "$NKEY" "$T/spied-numfmt"' "$(cat "$T/spied-numfmt" 2>/dev/null)"
expect "--nexus-key-file: Equipment-EX comes from Nexus Mods" '[ $RC = 0 ] && [[ "$OUT" == *"a Premium account'"'"'s key ($H/my-key)"* ]] && [[ "$OUT" == *"downloading $EQ10 ("*"B) from Nexus Mods"* ]] && [ -f "$G/r6/scripts/EquipmentEx/EquipmentEx.reds" ] && [[ "$OUT" != *"not found in"* ]]' "$OUT"

# ----------------- from the set for game 2.5, with a Premium account's key ----
section "From the mod set for game 2.5 to 2.51 with a Premium account's key"
# Immersive Audio Distance's file for 2.51 is not there yet
world25 key25; run25 install --yes --with-mods; play25; rm -r -- "${D:?}"; keyfile; C="$H/.cache/nightcoop-linux"
cp "$API/36809/files.json" "$T/iad-files.json"
python3 -I - "$API/36809/files.json" <<'EOF'
import json, sys
p = sys.argv[1]; d = json.load(open(p)); d['files'] = [f for f in d['files'] if '(2.51)' not in f['file_name']]; json.dump(d, open(p, 'w'))
EOF
run update --yes --dry-run
expect "from the mod set for 2.5, a dry run with the key does not count a mod out whose file for 2.51 a real run downloads" '[ $RC = 0 ] && [[ "$OUT" == *"A real run downloads these from Nexus Mods ("*"A.G.I.S. 2.0.0"* ]] && [[ "$OUT" == *"Immersive Audio Distance 1.2.2"*" will be taken out: made for an older game patch"* ]] && [[ "$OUT" != *"A.G.I.S. 1.2.1"* ]] && [[ "$OUT" != *"r6/scripts/AGIS"* ]]' "$OUT"
run update --yes
expect "the run itself brings those files, the player's settings kept; only a mod with no file for 2.51 yet goes, and the one that needs it, whose download stays for later" '[ $RC = 0 ] && mine && [ -f "$R6S/A.G.I.S. - All Game Items Store/core/agis_store_api.reds" ] && [ "$(cat "$VC/init.lua")" = "-- vehicle customizer 4.1" ] && [ ! -e "$IAD" ] && [ ! -e "$R6S/Crowd Voice Unlocked" ] && [[ "$OUT" == *"Crowd Voice Unlocked needs Immersive Audio Distance, which is not here"* ]] && compgen -G "$C/mods/Crowd Voice Unlocked*" > /dev/null' "$OUT"
cp "$T/iad-files.json" "$API/36809/files.json"

# ------------------------------------------------- Cyber Engine Tweaks ----
section "Cyber Engine Tweaks installed alongside"
newworld cet native cet; OSR="$T/os-arch"
run install --yes --keep-other-mods
expect "version.dll override added too" '[ $RC = 0 ] && [ "$(hp reg-get "$PFX/user.reg" "$REG_KEY" version)" = native,builtin ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm,version=n,b\\\" %command% --launcher-skip" ]' "$OUT"

# ------------------------------------------------ newer RED4ext installed ----
section "A newer RED4ext is already installed"
newworld newer native; OSR="$T/os-arch"
cp "$FIX/pe/r4next/RED4ext.dll" "$G/red4ext/RED4ext.dll"; mkdir -p "$G/bin/x64"; cp "$FIX/pe/r4next/winmm.dll" "$G/bin/x64/winmm.dll"
run install --yes
expect "installed 1.33 is kept, not downgraded" '[ $RC = 0 ] && [ "$(hp pever "$G/red4ext/RED4ext.dll" product)" = 1.33.0 ] && [[ "$OUT" == *"keeping the installed RED4ext 1.33.0, which is newer and supports this game"* ]]' "$OUT"

# ------------------------------------------------- backup from the 1.x script ----
section "Backup made by the earlier Bazzite script"
newworld legacy native; OSR="$T/os-arch"
mkdir -p "$H/nightcoop-backup-2026-10-27-000000/game/red4ext" "$H/nightcoop-backup-2026-10-27-000000/prefix-runtime"
echo before > "$H/nightcoop-backup-2026-10-27-000000/game/red4ext/marker.txt"
run restore --yes
expect "legacy backup restored"       '[ $RC = 0 ] && [ -f "$G/red4ext/marker.txt" ] && [ -e "$H/nightcoop-backup-2026-10-27-000000/RESTORED" ]' "$OUT"

# -------------------------------------------------------- launch wrappers ----
section "Launch wrappers: game-performance when it can run, MangoHud when asked"
newworld wrap native; OSR="$T/os-cachyos"; TOOLS="$T/tools-cachy"
set_lo "%command% -skipStartScreen"
run check
expect "check: game-performance and MangoHud are installed, neither in use yet" '[[ "$OUT" == *"game-performance:"*"installed; run"*"to start the game with it"* ]] && [[ "$OUT" == *"MangoHud:"*"installed;"*"--mangohud"* ]]' "$OUT"
run install --yes
expect "CachyOS: game-performance goes in right before %command%; MangoHud only when asked; the line is replaced whole" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" game-performance %command% --launcher-skip" ] && [[ "$OUT" == *"game-performance found: the game will run in the performance power profile"* ]] && [[ "$OUT" == *"MangoHud is installed: --mangohud shows its overlay in the game"* ]]' "$OUT"
run install --yes --mangohud
expect "--mangohud adds MANGOHUD=1 after the DLL overrides" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" MANGOHUD=1 game-performance %command% --launcher-skip" ] && [[ "$OUT" == *"MANGOHUD=1 shows its overlay"* ]]' "$OUT"
run install --yes
expect "a later run keeps both (MangoHud without --mangohud too) and has nothing to do" '[ $RC = 0 ] && [[ "$(launch_opts)" == *"MANGOHUD=1 game-performance %command%"* ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run check
expect "check: both in use" '[[ "$OUT" == *"game-performance:"*"in the launch options"* ]] && [[ "$OUT" == *"MangoHud:"*"in the launch options"* ]] && [[ "$OUT" != *"will not start"* ]]' "$OUT"
run install --yes --no-mangohud --no-game-performance
expect "--no-mangohud and --no-game-performance take both out" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"game-performance: taken out of the launch options"* ]] && [[ "$OUT" == *"MangoHud: taken out of the launch options"* ]]' "$OUT"
run install --yes
expect "--no-game-performance is remembered" '[ $RC = 0 ] && [[ "$(launch_opts)" != *game-performance* ]] && [[ "$OUT" == *"game-performance: left out of the launch options"* ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run install --yes --dry-run --game-performance
run install --yes
expect "a dry run does not change what is remembered" '[[ "$(launch_opts)" != *game-performance* ]]' "$(launch_opts)"
run install --yes --game-performance
expect "--game-performance puts it back" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" game-performance %command% --launcher-skip" ]' "$(launch_opts)"
set_lo "gamescope -W 1920 -H 1080 -- %command%"
run install --yes --mangohud
expect "a gamescope wrapper is replaced too, so MangoHud and game-performance go in" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" MANGOHUD=1 game-performance %command% --launcher-skip" ] && [[ "$OUT" != *"gamescope"* ]]' "$OUT"

newworld wrapgp native; OSR="$T/os-cachyos"; TOOLS="$T/tools-gp"
set_lo "game-performance %command%"
run check
expect "check: game-performance without powerprofilesctl would stop the game" '[[ "$OUT" == *"game-performance:"*"in the launch options, but it needs powerprofilesctl (power-profiles-daemon), which is not installed"* ]] && [[ "$OUT" == *"the game will not start this way"* ]]' "$OUT"
run install --yes
expect "the install takes it out, saying why" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"the launch options run game-performance, but it needs powerprofilesctl (power-profiles-daemon), which is not installed: the game would not start, so it is taken out"* ]]' "$OUT"
run install --yes --dry-run --no-game-performance
expect "a dry run with nothing to change remembers nothing either" '[ $RC = 0 ] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]] && [ ! -e "$H/.local/share/nightcoop-linux/settings.tsv" ]' "$OUT"
TOOLS="$T/tools-tlp-old"
run install --yes
expect "TLP's tlpctl is no help to a game-performance that knows only powerprofilesctl" '[ $RC = 0 ] && [[ "$(launch_opts)" != *game-performance* ]]' "$(launch_opts)"
TOOLS="$T/tools-gp-new"; set_lo "game-performance %command%"
run check
expect "a game-performance that knows tlpctl too names both" '[[ "$OUT" == *"game-performance:"*"in the launch options, but it needs powerprofilesctl (power-profiles-daemon) or tlpctl (TLP), and neither is installed"* ]]' "$OUT"
TOOLS="$T/tools-tlp"
run install --yes
expect "...and with tlpctl it can run, so it stays" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" game-performance %command% --launcher-skip" ]' "$(launch_opts)"

newworld wrapdeck native; OSR="$T/os-steamos"; TOOLS="$T/tools-deck"
set_lo "game-performance %command%"
run install --yes --mangohud
expect "SteamOS: game-performance (not on SteamOS) taken out; MangoHud not added, SteamOS has its own overlay" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"the launch options run game-performance, but it is not installed"* ]] && [[ "$OUT" == *"MangoHud is not added: SteamOS has its own performance overlay (Quick Access menu > Performance)"* ]]' "$OUT"
run install --yes
expect "SteamOS: no MangoHud suggestion" '[ $RC = 0 ] && [[ "$OUT" != *"--mangohud shows"* ]] && [[ "$OUT" != *"MangoHud:"* ]]' "$OUT"

newworld wrapflat flatpak; OSR="$T/os-arch"; TOOLS="$T/tools-fp"
set_lo "game-performance %command%"
run install --yes --mangohud
expect "Flatpak Steam: the host's game-performance taken out; MangoHud's extension found, so MANGOHUD=1 goes in" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" MANGOHUD=1 %command% --launcher-skip" ] && [[ "$OUT" == *"the launch options run game-performance, but Flatpak Steam cannot run it"* ]]' "$OUT"
newworld wrapflat2 flatpak; OSR="$T/os-arch"; TOOLS="$T/tools-fp-nomh"
run install --yes --mangohud
expect "with the extension only for an older runtime, --mangohud names the one to install" '[ $RC = 0 ] && [[ "$(launch_opts)" != *MANGOHUD* ]] && [[ "$OUT" == *"MangoHud is not added: its Flatpak extension is not installed (flatpak install flathub org.freedesktop.Platform.VulkanLayer.MangoHud//26.08)"* ]]' "$OUT"

newworld wraparch native; OSR="$T/os-arch"
run install --yes --mangohud
expect "Arch without MangoHud: --mangohud says how to install it; other wrappers go" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"MangoHud is not added: it is not installed (sudo pacman -S mangohud)"* ]]' "$OUT"
set_lo "mangohud %command%"
run check
expect "check: the mangohud wrapper without MangoHud stops the game" '[[ "$OUT" == *"MangoHud:"*"in the launch options, but it is not installed (sudo pacman -S mangohud)"* ]] && [[ "$OUT" == *"install MangoHud, or run"*"with Steam closed to take it out"* ]]' "$OUT"
run install --yes --mangohud
expect "--mangohud with the wrapper but no MangoHud: taken out, saying why" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"MangoHud: taken out of the launch options: it is not installed (sudo pacman -S mangohud)"* ]] && [[ "$OUT" != *"already in the launch options"* ]]' "$OUT"
set_lo "mangohud %command%"
run install --yes
expect "a plain run takes it out too" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"MangoHud: taken out of the launch options: it is not installed"* ]]' "$OUT"
set_lo "mangohud %command%"
run install --yes --no-mangohud
expect "--no-mangohud takes the wrapper out" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ]' "$(launch_opts)"

# ---------------------------------------------------------------- REDmod ----
section "REDmod: -modded only with --redmod, which is remembered"
newworld redmod native; OSR="$T/os-arch"
set_lo "gamemoderun %command% -modded"
run install --yes
expect "an earlier -modded goes with the rest of the line, and the run says how to keep it" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"the launch options had -modded, which REDmod mods need"* ]] && [[ "$OUT" == *"Run this again with --redmod to keep it"* ]]' "$OUT"
mkdir -p "$G/mods/Some REDmod"; printf '{"name": "Some REDmod", "version": "1.0"}\n' > "$G/mods/Some REDmod/info.json"
mkdir -p "$G/mods/not a REDmod"; printf 'notes\n' > "$G/mods/not a REDmod/readme.txt"
run check
expect "check: a REDmod mod in mods/ (a folder with info.json) without -modded is named, with the option" '[[ "$OUT" == *"REDmod:"*"1 mod(s) in mods/, which load only with -modded"*"--redmod"* ]]' "$OUT"
run install --yes --keep-other-mods   # by default an install clears mods/ with the other mods, unless --redmod
expect "install says so too, and leaves the line as it is" '[ $RC = 0 ] && [[ "$OUT" == *"REDmod: 1 mod(s) in the game'"'"'s mods folder load only with -modded; --redmod adds it"* ]] && [[ "$(launch_opts)" != *-modded* ]]' "$OUT"
run install --yes --redmod
expect "--redmod puts -modded after --launcher-skip; without the REDmod DLC, it says to install it" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip -modded" ] && [[ "$OUT" == *"REDmod: -modded goes in the launch options"* ]] && [[ "$OUT" == *"install the free REDmod DLC in Steam"* ]]' "$OUT"
run install --yes
expect "--redmod is remembered: a later run keeps -modded and has nothing to do" '[ $RC = 0 ] && [[ "$(launch_opts)" == *"%command% --launcher-skip -modded" ]] && [[ "$OUT" == *"everything is up to date; nothing to do"* ]]' "$OUT"
run check
expect "check: -modded in the launch options, the mod counted, the REDmod DLC missing" '[[ "$OUT" == *"REDmod:"*"-modded in the launch options; 1 mod(s) in mods/; the REDmod DLC is not installed"* ]]' "$OUT"
mkdir -p "$G/tools/redmod/bin"; printf 'MZ redmod' > "$G/tools/redmod/bin/redMod.exe"
run install --yes --no-launcher-skip
expect "with --no-launcher-skip, -modded alone follows %command%" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% -modded" ]' "$(launch_opts)"
set_lo "gamemoderun %command%"
run install --yes
expect "with the DLC there and the launcher skipped, the run says how REDmod mods get deployed" '[ $RC = 0 ] && [[ "$(launch_opts)" == *"--launcher-skip -modded" ]] && [[ "$OUT" == *"REDmod mods need a deploy after each change"* ]] && [[ "$OUT" == *"tools/redmod/bin/redMod.exe deploy"* ]] && [[ "$OUT" != *"install the free REDmod DLC"* ]]' "$OUT"
run check
expect "check: the REDmod DLC is installed" '[[ "$OUT" == *"REDmod:"*"-modded in the launch options; 1 mod(s) in mods/; the REDmod DLC is installed"* ]]' "$OUT"
run install --yes --no-redmod
expect "--no-redmod takes it out again" '[ $RC = 0 ] && [ "$(launch_opts)" = "WINEDLLOVERRIDES=\\\"winmm=n,b\\\" %command% --launcher-skip" ] && [[ "$OUT" == *"REDmod: -modded taken out of the launch options (--no-redmod)"* ]] && [ ! -e "$H/.local/share/nightcoop-linux/settings.tsv" ]' "$OUT"
run install --yes --dry-run --redmod
run install --yes
expect "a dry run does not remember --redmod" '[ $RC = 0 ] && [[ "$(launch_opts)" != *-modded* ]]' "$(launch_opts)"
run install --yes --redmod --no-game-performance
run install --yes --game-performance
expect "--redmod and --no-game-performance are remembered side by side; one choice does not drop the other" '[ $RC = 0 ] && [[ "$(launch_opts)" == *"-modded" ]] && grep -q "^redmod" "$H/.local/share/nightcoop-linux/settings.tsv" && ! grep -q "^game-performance" "$H/.local/share/nightcoop-linux/settings.tsv"' "$(cat "$H/.local/share/nightcoop-linux/settings.tsv" 2>/dev/null)"

# ----------------------------------------------------------- refusals ----
section "Refusals"
newworld nopfx native; rm -rf "$LIB/steamapps/compatdata"; OSR="$T/os-steamos"
run install --yes
expect "missing prefix explained (SteamOS wording)" '[ $RC != 0 ] && [[ "$OUT" == *"Launch Cyberpunk 2077 once"* ]]' "$OUT"
H="$T/empty"; mkdir -p "$H"
run check
expect "no Steam found"               '[ $RC != 0 ] && [[ "$OUT" == *"no Steam installation found"* ]]' "$OUT"

printf '\n%d passed, %d failed\n' "$PASS" "$FAILED"
[ "$FAILED" = 0 ]
