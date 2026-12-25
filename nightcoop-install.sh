#!/usr/bin/env bash
# nightcoop-install.sh - NightCoop co-op mod for Cyberpunk 2077 on Arch Linux and SteamOS
#
# Installs NightCoop (https://nightcoop.net) into the Steam version of Cyberpunk 2077
# running under Proton. Written for:
#   - SteamOS 3 (Steam Deck and other SteamOS devices), run from Desktop Mode
#   - CachyOS, including its proton-cachyos builds
#   - Arch Linux and Arch-based systems (EndeavourOS, Manjaro, Garuda, ...)
# Other distributions with the native or Flatpak Steam client take the same path.
#
# Under Proton three things stop NightCoop, a RED4ext plugin, from loading:
#   1. Wine prefers its built-in winmm.dll to RED4ext's loader. The script adds a
#      per-game DLL override to the Proton prefix (this works while Steam is open)
#      and, when Steam is closed, merges it into the game's launch options as well.
#   2. Steam's first launch installs the 2019 Microsoft C++ runtime into the prefix.
#      RED4ext is built with a newer MSVC toolset and fails in it with
#      "RED4ext (error 998) No access to memory location". The script installs the
#      current Visual C++ runtime into the prefix.
#   3. Each RED4ext release supports one game patch; 2.51 needs 1.32. The script installs
#      the newest RED4ext that the installed game supports. Patches before 2.51 are refused.
# It also picks the Proton build for the game (proton-cachyos on CachyOS, otherwise
# Proton Experimental), unless one is already chosen in Steam.
#
# Usage:
#   nightcoop-install.sh [install] [options]   install NightCoop, or update it in place (default)
#   nightcoop-install.sh update [options]      the same as install
#   nightcoop-install.sh check                 report the current state and whether an update exists
#   nightcoop-install.sh restore [BACKUP_DIR]  undo the latest install (or the given one)
#   nightcoop-install.sh uninstall             undo every install, newest first
#
# Run again, it compares the game folder with the latest build for the game's patch and
# replaces only the files that differ. When everything is current, it changes nothing.
#
# Options:
#   --proton TOOL         Proton build for the game: auto (default), keep, experimental,
#                         cachyos, ge, or a tool name such as GE-Proton11-19
#   --no-launcher-skip    keep CDPR's launcher: do not add --launcher-skip to the launch options
#   --no-game-performance do not start the game with CachyOS's game-performance (added to the
#                         launch options when it can run); remembered, --game-performance undoes it
#   --mangohud            show MangoHud's overlay in the game (MANGOHUD=1 in the launch options;
#                         not on SteamOS, which has its own); --no-mangohud takes it out again
#   --redmod              start the game with -modded, which loads REDmod mods (mods/, after a
#                         REDmod deploy); remembered, --no-redmod takes it out again
#   --close-steam         close Steam to write its settings, then reopen it: done by default when
#                         its settings must change, except in Game Mode, where closing Steam would
#                         end the session; this insists, and stops in Game Mode
#   --no-close-steam      never close Steam: its settings wait for a run with Steam closed
#   --nightcoop-zip FILE  use a downloaded NightCoop archive instead of the latest
#   --red4ext-zip FILE    use a downloaded RED4ext release archive
#   --vcredist FILE       use a downloaded VC_redist.x64.exe
#   --steam-root DIR      use this Steam installation instead of detecting one
#   --with-flight         also install Let There Be Flight (flying cars), with what it needs;
#                         kept up to date afterwards. NightCoop's co-op port of it does not work
#                         with its releases for game 2.51 and is left out: partners see your car
#                         glide, without thrusters or sound, and it may drop when touched
#   --without-flight      remove Let There Be Flight again (the mods it needed stay)
#   --with-mods           also install Virtual Atelier with clothing and item stores and their
#                         outfits (Zenitex, The RVC00N Dumpster, Nola Dreamer, Street Ninja),
#                         hairstyles (Preem Hair and packs for the character creator), Virtual
#                         Car Dealer with car and bike packs, Drive an Aerial Vehicle, Vehicle
#                         Customizer, Curbside, Cyber Drift, Impact FX,
#                         Immersive Audio Distance, Immersive First Person, Katana Pack 2,
#                         Quick Stash, No Intro Videos, three clubs and the Afterlife opened,
#                         Here's Brendan, Night City Traffic Overhaul, Loot Icons Extension, Filter
#                         Saves, Unified Mod Settings and more (from Nexus Mods: you download them,
#                         as the installer lists, or it does with a Premium account's API key,
#                         see --save-nexus-key), with the frameworks they need (Cyber Engine
#                         Tweaks, Codeware, TweakXL, ArchiveXL, redscript, Input Loader, Mod
#                         Settings, Audioware, VendorsXL, Zenitex Core Dependency, Browser
#                         Extension and more); kept up to date
#   --without-mods        remove those mods again (the frameworks stay)
#   --with-equipment-ex   also install Equipment-EX (from Nexus Mods), to wear layered outfits,
#                         and with --with-mods jewellery made for its slots. In a session, partners
#                         see one piece per game slot of an outfit, with Equipment-EX or without
#   --without-equipment-ex remove Equipment-EX again
#   --mods-from DIR       where the Nexus downloads are (default: your Downloads folder)
#   --save-nexus-key      ask for your Nexus Mods API key (not shown) and keep it, readable by
#                         you alone, in ~/.config/nightcoop-linux/nexus-api-key for this run and
#                         later ones. With a Premium account's key the script downloads the Nexus
#                         mods itself, checks each file with Nexus Mods, and keeps them up to
#                         date; with another account's key it links each file to download
#   --nexus-key-file FILE read the key from FILE this time (otherwise from NEXUS_API_KEY, or
#                         from the file above)
#   --no-nexus-api        do not use a Nexus Mods API key this time
#   --keep-other-mods     leave mods this script did not install in the game folder. By default
#                         an install removes them all (archive/pc/mod, mods, r6/scripts, r6/tweaks,
#                         red4ext/plugins, bin/x64/plugins and the loaders there), so that only
#                         NightCoop and the script's sets remain, the same for every partner;
#                         they go into that install's backup, and restore brings them back
#   --no-github-downloads download nothing from GitHub: take RED4ext and the frameworks'
#                         release archives from your Downloads folder (or --mods-from), checked
#                         against their pinned SHA-256; the run lists the links of those missing
#   --force               reinstall every mod file, even those that already match
#   --backup-saves        copy the save games first (the default on a first install)
#   --no-save-backup      do not copy them (the default when updating an earlier install)
#   --dry-run             detect, download and verify everything; change nothing (the files
#                         an API key would download from Nexus Mods are only listed)
#   -y, --yes             do not ask for confirmation
#   -h, --help            show this help
#
# Needs bash, python3, curl, coreutils, findutils and procps-ng. SteamOS and CachyOS
# ship all of them; on a minimal Arch install: sudo pacman -S --needed python curl
#
# The mods are unpacked in ~/.cache/nightcoop-linux/tmp (about 6 GB with both sets, removed when
# the script ends), not in /tmp, which SteamOS, CachyOS and Arch keep in memory. To use another
# folder, set NIGHTCOOP_TMPDIR=<folder>.

# SPDX-License-Identifier: MIT
set -euo pipefail

SCRIPT_VERSION="4.0.0"
APPID=1091500
GAME_EXE_REL="bin/x64/Cyberpunk2077.exe"
RED4EXT_VER="1.32.3"
RED4EXT_URL="https://github.com/wopss/RED4ext/releases/download/v${RED4EXT_VER}/red4ext-${RED4EXT_VER}.zip"
RED4EXT_SHA="44cd672f640401f8b8af09266f87f30ccf22a4983bac1a4651aa3b88dbb29165"
NIGHTCOOP_SITE="https://nightcoop.net"
NEXUS_API="https://api.nexusmods.com"   # the Nexus Mods API, for the downloads of a Premium account
# The v14 link serves the newest runtime (VS 2017-2026); the VS 2022 link is a fallback.
VCREDIST_URLS=("https://aka.ms/vc14/vc_redist.x64.exe" "https://aka.ms/vs/17/release/vc_redist.x64.exe")
# MSVC 14.40 changed std::mutex: anything built with it or later fails with error 998
# on an older msvcp140.dll. Newer builds should get a runtime at least as new as
# their toolset, which is read from the DLLs themselves.
RUNTIME_FLOOR="14.40"
# Each RED4ext release and the game build (Cyberpunk2077.exe file version) it requires;
# from RED4ext's own start-up check (RED4EXT_V1_RUNTIME_VERSION_* in RED4ext.SDK).
RED4EXT_COMPAT="1.32.0:3.0.88.65183"
REG_KEY='Software\Wine\AppDefaults\Cyberpunk2077.exe\DllOverrides'
RED4EXT_CORE=("red4ext/RED4ext.dll" "bin/x64/winmm.dll" "red4ext/LICENSE.txt" "red4ext/THIRD_PARTY_LICENSES.txt")
# The oldest game patch this installer supports: 2.51 (Cyberpunk2077.exe file version).
MIN_GAME_FILEVER="3.0.88.65183" MIN_GAME_PATCH="2.51"
# Each framework's first release for patch 2.51. The releases for 2.5 look up functions that 2.51 no longer has,
# and RED4ext ends the game over the first it cannot find; Cyber Engine Tweaks and the mods on it do not start.
# So an older copy an earlier install put in place never stays, even when the new one cannot be downloaded.
# (A Nexus mod's version in the table below is its oldest release for the patch, and serves the same way.)
FRAMEWORK_MIN="ArchiveXL:1.29.0 TweakXL:1.13.0 Input_Loader:0.2.7 Let_There_Be_Flight:0.4.18 Codeware:1.22.0
Cyber_Engine_Tweaks:1.39.0 Mod_Settings:0.2.39 Audioware:1.12.0"
# Once a newer patch is out, mods on Nexus Mods upload builds for it, often as their main file. While NightCoop has
# no build for it, "<the patch it replaced>=<when it came out>" here ("2.51=2027-03-01T11:00Z", UTC) keeps a game on
# the older patch from those: it takes no file uploaded later, unless its row's rule names the file ("+(2.51)"), and
# takes its file from the old files when the author moved it there. Empty: no newer patch is out.
NEXUS_UNTIL=""
# Add-on sets, matched to the game patch:
#   flight (--with-flight)  Let There Be Flight. NightCoop's archive ships a co-op port of it
#                           (r6/scripts/NightCoopFlight), made for its 0.3 and left out (see
#                           step_stage), so the mod set does without it since game 2.51.
#   mods (--with-mods)      Virtual Atelier with stores of the game's own items and the stores of
#                           Zenitex, The RVC00N Dumpster 3, Nola Dreamer and Street Ninja with
#                           their outfits, hairstyles, Virtual Car Dealer with car and bike packs,
#                           Drive an Aerial Vehicle, Vehicle Customizer,
#                           Curbside, Cyber Drift (Light), Impact FX, Immersive Audio Distance,
#                           Immersive First Person, Katana Pack 2, Quick Stash and No Intro Videos,
#                           and the frameworks they need.
#   eqex (--with-equipment-ex)  Equipment-EX, which wears clothes in layers. NightCoop sends partners
#                           one piece per game slot of its outfits, whether they have it or not.
#   mods+eqex               Only with both: raem's jewellery, made for Equipment-EX's slots, the
#                           store that sells it, and The Community Palette Project, which it needs.
# A component in both sets is installed once. When its sets are dropped (--without-...), a
# "mod" is removed and a "lib" stays, since other mods use it too.
# Source: a GitHub release (archive and pinned SHA-256), or nexus:<mod id>[:<prefer>[:<avoid>,...]]
# for a mod published only on Nexus Mods, which lets scripts download only with a Premium
# account's API key: you download it, and the installer takes it from your Downloads folder
# (--mods-from DIR), or the installer downloads it with that key. For those, version is
# the oldest release known to work with the patch. Of several files of such a mod, one with
# <prefer> in its name wins ("+word": only such files, for a mod whose files go together, each
# its own component); one with an <avoid> word in its name is never installed (see
# nexus_avoided below; "~word": silently, as another component takes it). "_" in a word stands
# for a space. "+@<upload time>" takes only that upload, for a mod whose files share one name.
# The pairings come from each project's README and release notes at the tag, and from the
# "Built for" game version in the plugins' DLLs.
# rule: a copy installed by hand stays when it is newer and "game": its DLL names the same
# patch (ProductVersion); "minor": the same major.minor release line; "-": never. The version
# file also identifies, by SHA-256, the release this script installed. redscript stays on 0.5.32,
# which the READMEs of Codeware, ArchiveXL and TweakXL name for 2.51 ("0.5.32+"): 1.0 is a stricter
# compiler, and one script it rejects leaves the game without any. Compiled against the declarations
# of 2.51's scripts, 0.5.32 takes every script of the sets; 1.0.6 rejects Codeware 1.22.5's own, Mod
# Settings', Let There Be Flight's and those of 15 mods.
#   component                   patch sets        kind rule  version file  version  source  SHA-256
# >>> add-on sets
ADDON_SETS="
redscript                     2.51 flight,mods,eqex lib  -     engine/tools/scc_lib.dll                                    0.5.32 https://github.com/jac3km4/redscript/releases/download/v0.5.32/redscript-v0.5.32-windows.zip 882c57a80b07e453bc8a34cd8430f460aceed789581de8743638e19dcfb7936f
ArchiveXL                     2.51 flight,mods,eqex lib  minor red4ext/plugins/ArchiveXL/ArchiveXL.dll                     1.29.4 https://github.com/psiberx/cp2077-archive-xl/releases/download/v1.29.4/ArchiveXL-1.29.4.zip d71e7321ff98aa824121294be724a31fd54a0b6f9e57abf6aef0669d27787fa6
TweakXL                       2.51 flight,mods,eqex lib  minor red4ext/plugins/TweakXL/TweakXL.dll                         1.13.2 https://github.com/psiberx/cp2077-tweak-xl/releases/download/v1.13.2/TweakXL-1.13.2.zip 91c6ca3d1b1394380c20fcd80c36cee046f7a782ef4a10da8da7f5df85beba3d
Input_Loader                  2.51 flight,mods lib  game  red4ext/plugins/input_loader/input_loader.dll               0.2.7  https://github.com/jackhumbert/cyberpunk2077-input-loader/releases/download/v0.2.7/input_loader_v0.2.7.zip 7a0b1a6288c19ccd01d6bf7cb5c3928964f70e9bc4eae5b978c70011f549ff63
Let_There_Be_Flight           2.51 flight      mod  game  red4ext/plugins/let_there_be_flight/let_there_be_flight.dll 0.4.19 https://github.com/jackhumbert/let_there_be_flight/releases/download/v0.4.19/let_there_be_flight_v0.4.19.zip 23738ce8578333260ec15971faa41e1106a4977aff5b0a04da9f65acc7952425
Codeware                      2.51 mods,eqex   lib  minor red4ext/plugins/Codeware/Codeware.dll                       1.22.5 https://github.com/psiberx/cp2077-codeware/releases/download/v1.22.5/Codeware-1.22.5.zip ef77f161ad42ee655d2c6524a142cfbbf30fcec17c6b8cf20bade3420ee44a1e
Cyber_Engine_Tweaks           2.51 mods        lib  minor bin/x64/plugins/cyber_engine_tweaks.asi                     1.39.2 https://github.com/maximegmd/CyberEngineTweaks/releases/download/v1.39.2/cet_1_39_2.zip 0c2de43a02221e77c5ba80b07cd016ec42d9c59f5e4fdb21b391b03a777fb471
Mod_Settings                  2.51 mods        lib  game  red4ext/plugins/mod_settings/mod_settings.dll               0.2.39 https://github.com/jackhumbert/mod_settings/releases/download/v0.2.39/mod_settings_v0.2.39.zip 8fe87b525a0997622d6168b837031e7b48e181d27ea7f96c98b830754c4167cd
Audioware                     2.51 mods        lib  -     red4ext/plugins/audioware/audioware.dll                     1.12.3 https://github.com/cyb3rpsych0s1s/audioware/releases/download/v1.12.3/Audioware-windows-v1.12.3.zip abbbe03039ef0721419222286b48485e1640a054643f68bbf6d40f2c277abf61
Native_Settings_UI            2.51 mods        lib  -     -                                                           1.97   nexus:3518
Virtual_Atelier               2.51 mods        mod  -     -                                                           1.6.4  nexus:2987:-:translation
A.G.I.S.                      2.51 mods        mod  -     -                                                           2.0.0  nexus:10909:+all_game_items:extension,example,template
Night_City_Marketplace        2.51 mods        mod  -     -                                                           2.3.0  nexus:4433
Virtual_Car_Dealer            2.51 mods        mod  -     -                                                           2.3.0  nexus:4454:-:~dealer_-_
Quick_Stash                   2.51 mods        mod  -     -                                                           1.1    nexus:30016
No_Intro_Videos               2.51 mods        mod  -     -                                                           0.5    nexus:533:-:redscript,autoload
Cyber_Drift                   2.51 mods        mod  -     -                                                           2.31   nexus:8306:light
Drive_an_Aerial_Vehicle       2.51 mods        mod  -     -                                                           3.6.0  nexus:13842:-:translation,sample
All_Vanilla_Clothes           2.51 mods        mod  -     -                                                           1.0    nexus:5544
Iconic_Shops                  2.51 mods        mod  -     -                                                           3.6.1  nexus:7215
Zenitex_Virtual_Atelier       2.51 mods        mod  -     -                                                           4.13   nexus:10090
Zenitex_Core_Dependency       2.51 mods        lib  -     -                                                           5.1.8  nexus:16356:-:_-_
Zenitex_Ballistic_Mask        2.51 mods        mod  -     -                                                           4.1    nexus:12422:-:alt._colo,_-_gs
Zenitex_Tactical_Harness      2.51 mods        mod  -     -                                                           4.0    nexus:9774:-:alt._colo,_-_gs
Zenitex_Combat_Jacket         2.51 mods        mod  -     -                                                           2.0.1  nexus:19119:-:alt._colo,_-_gs
Zenitex_Armor_Pads            2.51 mods        mod  -     -                                                           4.1    nexus:12044:-:alt._colo,_-_gs
Zenitex_Panam_Pants           2.51 mods        mod  -     -                                                           4.0    nexus:10842:-:alt._colo,_-_gs
Zenitex_Combat_Gloves         2.51 mods        mod  -     -                                                           2.0.1  nexus:19432:-:alt._colo,garment_support
Comfy_Boots                   2.51 mods        mod  -     -                                                           1.1    nexus:11212:-:gymfiend
Comfy_Boots_Texture_Fix       2.51 mods        mod  -     -                                                           0.1    nexus:37842:+comfy
Vehicle_Pack_Basic_1          2.51 mods        mod  -     -                                                           1.8.2  nexus:4625:-:~car_pack_2
Vehicle_Pack_Basic_2          2.51 mods        mod  -     -                                                           1.9.0  nexus:4625:+car_pack_2
Cyberpunk_Bikes_Edge          2.51 mods        mod  -     -                                                           1.03   nexus:14719
Vehicle_Exit_Fix              2.51 mods        mod  -     -                                                           1.0    nexus:22786
Bikes_of_the_Dark_Future      2.51 mods        mod  -     -                                                           1.3    nexus:18736:+bdf_dre_archv4:mirrors,hypervelocity
Vehicle_Manufacturer_Fix      2.51 mods        mod  -     -                                                           1.0    nexus:28744
Toyota_Supra_HKS              2.51 mods        mod  -     -                                                           1.0.5  nexus:12652:+hks_widebody
Material_and_Texture_Override 2.51 mods        lib  -     -                                                           1.2    nexus:5266:-:redmod
Porsche_911_GT3_RS            2.51 mods        mod  -     -                                                           1.2    nexus:11180:+main_file
Vehicle_Customizer            2.51 mods        mod  -     -                                                           4.1    nexus:9034:4dot1
Deceptious_Quest_Core         2.51 mods        lib  -     -                                                           3.3.3  nexus:7831
VendorsXL                     2.51 mods        lib  -     -                                                           2.2.0  nexus:19679:+vendorsxl
Vehicle_Manufacturers_Resource 2.51 mods        lib  -     -                                                           1.1    nexus:7855
Equipment_EX                  2.51 eqex        mod  -     -                                                           1.2.10 nexus:6945:+equipment-ex
Impact_FX                     2.51 mods        mod  -     -                                                           0.8.6  nexus:36631:settings
Immersive_Audio_Distance      2.51 mods        mod  -     -                                                           1.2.2  nexus:36809:+(2.51)
VAZ_Oka_Yozakura              2.51 mods        mod  -     -                                                           4      nexus:36381
Toyota_GR_Yaris               2.51 mods        mod  -     -                                                           3.3    nexus:34357:+all_purpose
Toyota_GR_Yaris_Rocket_Bunny  2.51 mods        mod  -     -                                                           3.2    nexus:34357:+rocket_bunny
Nissan_Silvia_S14             2.51 mods        mod  -     -                                                           1.1    nexus:25997:+main_files
Goliath_Coat                  2.51 mods        mod  -     -                                                           1.0.0  nexus:36516
Cityfolk_Hoodie               2.51 mods        mod  -     -                                                           1.0.2  nexus:37493
Knife_Bandolier               2.51 mods        mod  -     -                                                           1.0.2  nexus:26000
Bunny_Slippers                2.51 mods        mod  -     -                                                           1.0.1  nexus:26996
Saul_Pants                    2.51 mods        mod  -     -                                                           1.0.3  nexus:27128
CrystalJock_Bomber            2.51 mods        mod  -     -                                                           1.1.2  nexus:27304
Master_Chief_Suit             2.51 mods        mod  -     -                                                           1.1.0  nexus:33439
Indiana_Jones_Outfit          2.51 mods        mod  -     -                                                           1.0.0  nexus:34748
Fifth_Element_Collection      2.51 mods        mod  -     -                                                           1.1.0  nexus:27709:+all_in_one
Cityfolk_Short_Jacket         2.51 mods        mod  -     -                                                           1.2.0  nexus:27736
Jackies_Jacket                2.51 mods        mod  -     -                                                           1.0.0  nexus:31662
Stinky_Burnt_Top              2.51 mods        mod  -     -                                                           2.1.0  nexus:20042
Stinky_Slashed_Top            2.51 mods        mod  -     -                                                           2.1.0  nexus:12757
Stinky_Croptop                2.51 mods        mod  -     -                                                           1.1.0  nexus:26048
Yeehaw_Collar_Shirt           2.51 mods        mod  -     -                                                           1.3.0  nexus:26873
Chuckwalla_T-Shirt            2.51 mods        mod  -     -                                                           1.0.1  nexus:31111
Stinky_Mechanic_Pants         2.51 mods        mod  -     -                                                           2.0.2  nexus:16402
Stinky_Quilted_Pants          2.51 mods        mod  -     -                                                           1.0.1  nexus:26049
Stinky_Bootcut_Jeans          2.51 mods        mod  -     -                                                           1.0.1  nexus:26050
Stinky_Leather_Jeans          2.51 mods        mod  -     -                                                           1.0.1  nexus:26818
David_Martinez_Pants          2.51 mods        mod  -     -                                                           1.0.1  nexus:35536
Yeehaw_Spur_Boots             2.51 mods        mod  -     -                                                           1.0.1  nexus:26982
Latex_Succubus_Tail           2.51 mods        mod  -     -                                                           1.0.0  nexus:32638
Trauma_Team_Jumpsuit          2.51 mods        mod  -     -                                                           1.0.0  nexus:32329
Dexter_Pants                  2.51 mods        mod  -     -                                                           1.2.0  nexus:28660:+pants
Dexter_Vest                   2.51 mods        mod  -     -                                                           1.2.0  nexus:28660:+vest
Dexter_Shoes                  2.51 mods        mod  -     -                                                           1      nexus:28660:+shoes
PinkyBlume_Croptop            2.51 mods        mod  -     -                                                           1      nexus:27455
RVC00N_Dumpster_3             2.51 mods        mod  -     -                                                           21.0.0 nexus:25981
Street_Ninja_Remake           2.51 mods        mod  -     -                                                           1.14.0 nexus:36978:+main
Street_Ninja_Shop             2.51 mods        mod  -     -                                                           1.12.0 nexus:36978:+shop
AirPods_Max                   2.51 mods        mod  -     -                                                           1.1    nexus:28288
Nola_Barbed_Accessories       2.51 mods        mod  -     -                                                           1.0    nexus:14371
Nola_Bracelets                2.51 mods        mod  -     -                                                           1.0    nexus:16722
Nola_Heart_Choker             2.51 mods        mod  -     -                                                           1.1    nexus:11685
Nola_Mini_Dress               2.51 mods        mod  -     -                                                           1.1    nexus:15704
Nola_Moon_Accessories         2.51 mods        mod  -     -                                                           1.0    nexus:14324
Nola_Spiked_Collar            2.51 mods        mod  -     -                                                           1.1    nexus:14269
Nola_Accessories_Store        2.51 mods        mod  -     -                                                           1.8    nexus:14299
Zenitex_Combat_Armor          2.51 mods        mod  -     -                                                           3.3    nexus:13212:-:alt._colo,garment_support
Zenitex_FAST_Helmet           2.51 mods        mod  -     -                                                           3.4    nexus:13557:-:alt._colo,garment_support
Zenitex_Ballistic_Vest        2.51 mods        mod  -     -                                                           3.6    nexus:14348:-:alt._colo,alt._vest,alt._pouches,garment_support
Zenitex_Combat_Boots          2.51 mods        mod  -     -                                                           3.4    nexus:14781:-:alt._colo,garment_support
Zenitex_Pistol_Holsters       2.51 mods        mod  -     -                                                           1.5    nexus:18002:-:alt._colo,garment_support
Zenitex_Military_Backpack     2.51 mods        mod  -     -                                                           1.5    nexus:18152:-:alt._colo,garment_support
Zenitex_Military_Underwear    2.51 mods        mod  -     -                                                           1.5    nexus:20394:-:alt._colo,garment_support
Zenitex_Combat_Goggles        2.51 mods        mod  -     -                                                           1.4    nexus:17049:-:alt._colo,garment_support
Zenitex_Balaclava_Pack        2.51 mods        mod  -     -                                                           2.1    nexus:17411:-:alt._colo,_-_gs
Nola_Virtual_Boutique         2.51 mods        mod  -     -                                                           7.6    nexus:5114:+female
Preem_Hair                    2.51 mods        mod  -     -                                                           3.0.0  nexus:8223:+(2k)
Wolfcut_Messy                 2.51 mods        mod  -     -                                                           2.0    nexus:16697:+messy_wolfcut
Wolfcut_Emo                   2.51 mods        mod  -     -                                                           2.0    nexus:16697:+emo_wolfcut
Wolfcut_Hime_Short            2.51 mods        mod  -     -                                                           2.0    nexus:16697:+hime_short
Wolfcut_Hime_Medium           2.51 mods        mod  -     -                                                           2.0    nexus:16697:+hime_medium
Wolfcut_Hime_Long             2.51 mods        mod  -     -                                                           2.0    nexus:16697:+hime_long
Subleader_Hair_Pack           2.51 mods        mod  -     -                                                           1.09   nexus:19268:+allinone
Hyst_Hair_Collection          2.51 mods        mod  -     -                                                           1.2    nexus:21766:+all_in_one
Meluminary_Hair_Megapak       2.51 mods        mod  -     -                                                           5.0.0  nexus:19197:+megapak
Undercut_Slickback            2.51 mods        mod  -     -                                                           1.0    nexus:19907:+hair_01
Undercut_Sidewave             2.51 mods        mod  -     -                                                           1.0    nexus:19907:+hair_02
Undercut_ManBun               2.51 mods        mod  -     -                                                           1.0    nexus:19907:+hair_03
Undercut_Slickback_Braids     2.51 mods        mod  -     -                                                           1.1    nexus:19907:+hair_04
The_Community_Palette_Project 2.51 mods+eqex   lib  -     -                                                           1.1    nexus:10437
Bullet_Necklace               2.51 mods+eqex   mod  -     -                                                           1.1    nexus:15076
Chain_Jewelry                 2.51 mods+eqex   mod  -     -                                                           1.2    nexus:15861:+jewelry_-_main
Reyes_Accessories             2.51 mods+eqex   mod  -     -                                                           1.1    nexus:17069
raem_Accessory_Store          2.51 mods+eqex   mod  -     -                                                           2.0    nexus:14210:+accessories_-_main
Browser_Extension             2.51 mods        lib  -     -                                                           0.9.7  nexus:10038:+browserextensionframework
Immersive_First_Person        2.51 mods        mod  -     -                                                           2.3.0  nexus:2675:-:~height,~itp_compatibility
Immersive_First_Person_Height 2.51 mods        mod  -     -                                                           2.3.0  nexus:2675:+height
Katana_Pack_2                 2.51 mods        mod  -     -                                                           1.1    nexus:36164:+katana_pack_2
Curbside                      2.51 mods        mod  -     -                                                           1.0.1  nexus:35922
Apex_Grapple                  2.51 mods        mod  -     -                                                           1.1.9  nexus:36443:-:v2.31,kobat
Stealth_Fixes                 2.51 mods        mod  -     -                                                           1.0.1  nexus:35951
Dual_Wielding_Fix             2.51 mods        mod  -     -                                                           1.0.3  nexus:36738:+(2.51)
Silent_Silencers              2.51 mods        mod  -     -                                                           1.6.3  nexus:4070
Stealth_Finishers             2.51 mods        mod  -     -                                                           2.1.0  nexus:9360
Aerial_Takedowns_Fix_Mantis_Blades 2.51 mods        mod  -     -                                                      1.0.1  nexus:34044:+mantis:non_lethal
Aerial_Takedowns_Fix_Gorilla_Arms 2.51 mods        mod  -     -                                                       1.0.1  nexus:34044:+gorilla
Dash_Fix                      2.51 mods        mod  -     -                                                           1.0.1  nexus:16272
Dont_Hide_Stamina_Bar_on_Holster 2.51 mods        mod  -     -                                                        1.0    nexus:9448
Easier_Controller_Sprint      2.51 mods        mod  -     -                                                           1.1.1  nexus:26610
Eye_In_The_Sky_Highlight_Fix  2.51 mods        mod  -     -                                                           1      nexus:30246
Melee_Finisher_Camera_Fix     2.51 mods        mod  -     -                                                           1      nexus:32173
Traffic_Lights_Resolved       2.51 mods        mod  -     -                                                           1.8.4  nexus:27956
Perks_And_Skills_Fixes        2.51 mods        mod  -     -                                                           1.0.0  nexus:37252
Enemies_Melee_Attacks_Fixes   2.51 mods        mod  -     -                                                           0.1    nexus:32747
Enemy_Melee_Moves_Unlocked    2.51 mods        mod  -     -                                                           1.0.0  nexus:34153
Enemy_Quickhack_Fixes         2.51 mods        mod  -     -                                                           1.0.0  nexus:34525
Finisher_Grace_Fix            2.51 mods        mod  -     -                                                           1.0.0  nexus:34456:fixed_version:removed_version
Machete_Finisher_Kill_Fix     2.51 mods        mod  -     -                                                           1      nexus:34454
Melee_Attacks_Fixes_And_Enhancements 2.51 mods        mod  -     -                                                    0.41   nexus:16921
Disappearing_Enemy_Health_Bar_Fix 2.51 mods        mod  -     -                                                       1.0    nexus:19815:-:lhud,scanning
Impact_Kill_Looting_Fix       2.51 mods        mod  -     -                                                           1.0.0  nexus:28099:-:experimental
Stamina_Regen_Fixes           2.51 mods        mod  -     -                                                           1      nexus:29547:+no_cet
Stamina_Consumption_Fix       2.51 mods        mod  -     -                                                           1.0.0  nexus:23230
Sandevistan_Preemptive_End_Fix 2.51 mods        mod  -     -                                                          1      nexus:29636:+preemptive
Sandevistan_Activation_Fix    2.51 mods        mod  -     -                                                           1.1    nexus:30571
Status_Bar_Bug_Fixes          2.51 mods        mod  -     -                                                           1.8    nexus:4316
Female_Standing_Peeing_Fix    2.51 mods        mod  -     -                                                           1.0.0  nexus:35082
No_Crowd_Panic_From_Devices   2.51 mods        mod  -     -                                                           1.2.0  nexus:7353:+redscript
Crowd_Voice_Unlocked          2.51 mods        mod  -     -                                                           1.1.0  nexus:36527:-:no_lip_sync,(2.31,(2.5)
Sit_Anywhere                  2.51 mods        mod  -     -                                                           1.4    nexus:7299
The_Empathy_Club_Unlocked     2.51 mods        mod  -     -                                                           1.2    nexus:27380:+_2.5:bouncers,remastered
Dicky_Twister_Club_Unlocked   2.51 mods        mod  -     -                                                           1.1    nexus:27101
Heavy_Hearts_Club_Unlocked    2.51 mods        mod  -     -                                                           1.3    nexus:27108:+_2.5
Afterlife_Unlocked_and_Remastered 2.51 mods        mod  -     -                                                           1.3    nexus:27242:-:doors
Heres_Brendan                 2.51 mods        mod  -     -                                                           1.2.0  nexus:25629
Immersive_Rippers             2.51 mods        mod  -     -                                                           2.6.2  nexus:7064
Immersive_Bartenders          2.51 mods        mod  -     -                                                           2.0.3  nexus:7203
Parking_Spots_Enhanced        2.51 mods        mod  -     -                                                           1.2.5  nexus:15708:-:alt
Deceptious_Bug_Fixes          2.51 mods        mod  -     -                                                           1.4.3  nexus:18318
Story_Quest_Fixes             2.51 mods        mod  -     -                                                           1.24.0 nexus:29152
Minor_Activities_Quest_Fixes  2.51 mods        mod  -     -                                                           1.15.1 nexus:27162
Kerry_Mansion_Scene_Fixes     2.51 mods        mod  -     -                                                           1.0.0  nexus:25792
Quest_Vehicle_Motion_Fixes    2.51 mods        mod  -     -                                                           1.10.1 nexus:24772
Air_Traffic_Dupe_Fix          2.51 mods        mod  -     -                                                           1.0.0  nexus:31304
Fix_Advert_Animations         2.51 mods        mod  -     -                                                           1.1    nexus:17726
Vik_Voiceline_Cut             2.51 mods        mod  -     -                                                           1.0    nexus:16932
Gambling_Props                2.51 mods        lib  -     -                                                           1.0.1  nexus:15229:-:roulette
Playable_Roulette             2.51 mods        mod  -     -                                                           1.1.4  nexus:15450:-:props,exampleaddon
Preem_Mirrors                 2.51 mods        mod  -     -                                                           1.3.1  nexus:25633:(lite):(full),reflection
GEAR                          2.51 mods        mod  -     -                                                           2.5-1  nexus:37913
Canyon_Fixes                  2.51 mods        mod  -     -                                                           1.2.1  nexus:25918
Epistrophy_Delamain_Despawn_Fix 2.51 mods        mod  -     -                                                         1.21   nexus:29851
Leaky_Interiors_Fixed         2.51 mods        mod  -     -                                                           1.1    nexus:29002:+aio
Leaky_Interiors_Voodoo_Crypt  2.51 mods        mod  -     -                                                           1.0    nexus:29002:+voodoo
Basilisk_Shadows_Fix          2.51 mods        mod  -     -                                                           1.0.0  nexus:33808
Apartment_Cats_Corpo_Plaza    2.51 mods        mod  -     -                                                           3.0.0  nexus:6329:-:colour
Apartment_Cats_Japantown      2.51 mods        mod  -     -                                                           3.0.1  nexus:6493
Apartment_Cats_Northside_Motel 2.51 mods        mod  -     -                                                          3.0.0  nexus:6379
Apartment_Cats_The_Glen       2.51 mods        mod  -     -                                                           3.0.1  nexus:6276
Apartment_Cats_Dogtown        2.51 mods        mod  -     -                                                           2.0.0  nexus:10325
Apartment_Cats_Custom_Cats    2.51 mods        mod  -     -                                                           1.3.0  nexus:6837:+base_files:4k
Night_City_Traffic_Overhaul   2.51 mods        mod  -     -                                                           3.10   nexus:25552:+(2.51)
Fixed_NPC_Vehicle_Reactions   2.51 mods        mod  -     -                                                           1.0.0  nexus:19530
Bike_Overhaul                 2.51 mods        mod  -     -                                                           1.0    nexus:27989:-:archv4
Edgerunner_Emperor            2.51 mods        mod  -     -                                                           1.0.2  nexus:28185
Toyota_Supra_Mk3              2.51 mods        mod  -     -                                                           1.1    nexus:27955
Polestar_1_Hero               2.51 mods        mod  -     -                                                           1.1    nexus:26891:-:spoiler
Nissan_240SX                  2.51 mods        mod  -     -                                                           1.32   nexus:8730:+nissan_240sx
Vehicle_Core                  2.51 mods        lib  -     -                                                           2.0.0  nexus:31684
SDH0_Vehicle_Resources        2.51 mods        lib  -     -                                                           2.0.1  nexus:20956
Ferrari_458_Spider_WBK        2.51 mods        mod  -     -                                                           2.0.1  nexus:24910:+mainfile
VW_Super_Beetle               2.51 mods        mod  -     -                                                           2.0.3  nexus:20785:+super_beetle
Nissan_GTR_Lone_Wanderer      2.51 mods        mod  -     -                                                           1.1    nexus:20237:+nomad_main
Nissan_GTR_Lone_Wanderer_Sound 2.51 mods        mod  -     -                                                          1.1    nexus:20237:+shion_nomad_engine
Quadra_Turbo_Z                2.51 mods        mod  -     -                                                           2.11   nexus:29122:+quadra_turbo-z:~tuning
Quadra_Turbo_Z_Hotfix         2.51 mods        mod  -     -                                                           2.11.1 nexus:29122:+hotfix
Quadra_Turbo_Z_Tuning         2.51 mods        mod  -     -                                                           2.11   nexus:29122:+tuning_scripts
Bugatti_Tourbillon            2.51 mods        mod  -     -                                                           1.0.0  nexus:22107:+main
Lamborghini_Diablo_VT         2.51 mods        mod  -     -                                                           0.9.4.5 nexus:17998:+mainfile
Lexus_LC500_Liberty_Walk      2.51 mods        mod  -     -                                                           1.4    nexus:16979:+all_in_one
Nissan_Skyline_R34_HYCADE     2.51 mods        mod  -     -                                                           1.12   nexus:16570:+hycade_r34
Countach_KS_Edition           2.51 mods        mod  -     -                                                           1.0    nexus:11110:+without_neon:no_spoiler
Countach_KS_Edition_update    2.51 mods        mod  -     -                                                           1.11   nexus:11110:+tweaks_2.1
Ford_Mustang_RTR_Spec_5       2.51 mods        mod  -     -                                                           1.4    nexus:8912
Audi_R8_Liberty_Walk          2.51 mods        mod  -     -                                                           1.3    nexus:8827:-:spoilers
Harley-Davidson_Thundergod    2.51 mods        mod  -     -                                                           1.1.0  nexus:21522:-:prop,template
Lamborghini_Huracan_EVO       2.51 mods        mod  -     -                                                           1.0.0  nexus:37520:-:mirrors,audio
Ford_Hennessey_VelociRaptor   2.51 mods        mod  -     -                                                           3      nexus:36409
Ford_Bronco_First_Edition     2.51 mods        mod  -     -                                                           1      nexus:29942
Vehicle_Destruction_Mesh_Fix  2.51 mods        mod  -     -                                                           1.2    nexus:35121
Ringbrothers_Camaro_Valkyrja  2.51 mods        mod  -     -                                                           1.0.1  nexus:25602:+main
Ford_GT                       2.51 mods        mod  -     -                                                           1.0.5  nexus:27722
Aston_Martin_Valkyrie_AMR_Pro 2.51 mods        mod  -     -                                                           1.2    nexus:29039
Porsche_911_Dakar             2.51 mods        mod  -     -                                                           1.1    nexus:28557
FPP_Speedometer               2.51 mods        mod  -     -                                                           1.3.0  nexus:26156
Clear_Skill_Checks            2.51 mods        mod  -     -                                                           1.1.1  nexus:2805
Filter_Saves                  2.51 mods        mod  -     -                                                           1.7.0  nexus:3400
Modded_Save_Loading_Screen_Fix 2.51 mods        mod  -     -                                                           1.0.0  nexus:35867:-:popups
Always_First_Equip            2.51 mods        mod  -     -                                                           2.2.3  nexus:2557:-:translation
Accidental_Fast_Travel_Fix    2.51 mods        mod  -     -                                                           1.0.0.0 nexus:36600
Cutscene_Weapon_Swapper       2.51 mods        mod  -     -                                                           1.4.2  nexus:20743
Reset_Attributes_Always_Available 2.51 mods        mod  -     -                                                           1.0.0.6 nexus:9240
Mark_To_Sell                  2.51 mods        mod  -     -                                                           2.5.5  nexus:4725
Purify_The_UI                 2.51 mods        mod  -     -                                                           2.00   nexus:2648:+only_2d:keep
Loot_Icons_Extension          2.51 mods        mod  -     -                                                           1.67   nexus:16386
Better_Armor_Tooltip          2.51 mods        mod  -     -                                                           1.0.1  nexus:9706
Cyberware_Screen_Tooltip_Fix  2.51 mods        mod  -     -                                                           1.0    nexus:23615
Dynamic_Wanted_Stars          2.51 mods        mod  -     -                                                           1.0    nexus:15449
Preem_Scopes                  2.51 mods        mod  -     -                                                           0.17.2 nexus:10021:-:~_-_
Preem_Scopes_Smart_Weapons    2.51 mods        mod  -     -                                                           1.0.0  nexus:10021:+smart_weapons
Preem_Scopes_Binoculars       2.51 mods        mod  -     -                                                           1.0.1  nexus:10021:+binoculars:frame
Unified_Mod_Settings          2.51 mods        mod  -     -                                                           2.8    nexus:28308
Better_Quality_Sort           2.51 mods        mod  -     -                                                           2.3.2  nexus:20267
Looting_QoL                   2.51 mods        mod  -     -                                                           2.0    nexus:14730
Stash_Search                  2.51 mods        mod  -     -                                                           1.1.0  nexus:14264:+stash
Backpack_Search               2.51 mods        mod  -     -                                                           1.2.1  nexus:14264:+backpack
Fluff_Vendor_Fixes            2.51 mods        mod  -     -                                                           1.1.2  nexus:27795:-:only_drinks
MaxTac_Suit                   2.51 mods        mod  -     -                                                           1.0    nexus:26517
The_Division_Hunter_Outfit    2.51 mods        mod  -     -                                                           1.1    nexus:24902
Prestige_Glasses              2.51 mods        mod  -     -                                                           2.0.1  nexus:27118
Nike_Jordan_1_Off-White       2.51 mods        mod  -     -                                                           1.12.0 nexus:27597
Catherwood_Atelier_Shop       2.51 mods        mod  -     -                                                           1.0.2  nexus:27599
Beautiful_Exotics_Eyes        2.51 mods        mod  -     -                                                           1.0    nexus:25718:-:no_eye_highlights
Violet_Hair                   2.51 mods        mod  -     -                                                           1      nexus:35739
Updo_Hair_Collection          2.51 mods        mod  -     -                                                           1.4    nexus:26834:+all-in-one
Himiko_Buns_Hair              2.51 mods        mod  -     -                                                           1      nexus:34688:himiko:~third_person
Yumeko_Hair                   2.51 mods        mod  -     -                                                           1      nexus:36291
Xyla_Shag_Mullet              2.51 mods        mod  -     -                                                           1      nexus:36246
Geralt_of_Rivia_Hair          2.51 mods        mod  -     -                                                           1      nexus:36769
Soft_Blunt_Bob                2.51 mods        mod  -     -                                                           1      nexus:35463
Selkie_Hair                   2.51 mods        mod  -     -                                                           1      nexus:37381
Kaisa_Hair                    2.51 mods        mod  -     -                                                           1      nexus:37302
Makeup_Enhancer               2.51 mods        mod  -     -                                                           1      nexus:28869:+256x256
Beautiful_Makeup              2.51 mods        mod  -     -                                                           1      nexus:29336:+@1777732105
Beautiful_Makeup_II           2.51 mods        mod  -     -                                                           1      nexus:29513:+basegame_head
Mecha_Robotic_Eyes            2.51 mods        mod  -     -                                                           1      nexus:35373
Mecha_Robotic_Eyes_2          2.51 mods        mod  -     -                                                           1      nexus:35807
Hair_Color_Profiles           2.51 mods        mod  -     -                                                           1.02   nexus:19115
Beautiful_Eyebrows            2.51 mods        mod  -     -                                                           1.0    nexus:18783:default:fuller
Beautiful_Eyebrows_II         2.51 mods        mod  -     -                                                           1.0    nexus:26168:default:fuller
Eyelashes_CCXL                2.51 mods        mod  -     -                                                           2      nexus:25068:+fem_v1:ekt
Eyelashes_CCXL_Male           2.51 mods        mod  -     -                                                           1      nexus:25068:+(male)
"
# <<< add-on sets
# What a component needs besides RED4ext: without it, it is not installed (a store without
# Virtual Atelier would stop redscript from compiling every script, NightCoop's included).
# A component comes after what it needs in the table above.
# Phantom_Liberty is the game's expansion (archive/pc/ep1), not a component: without it, what needs
# it is left out.
ADDON_NEEDS="Let_There_Be_Flight:redscript,ArchiveXL,TweakXL,Input_Loader Mod_Settings:redscript,ArchiveXL
Audioware:redscript,Codeware,TweakXL Native_Settings_UI:Cyber_Engine_Tweaks
Virtual_Atelier:redscript,Codeware,ArchiveXL,Mod_Settings A.G.I.S.:Virtual_Atelier
Night_City_Marketplace:Virtual_Atelier Virtual_Car_Dealer:redscript,Codeware,ArchiveXL,TweakXL
Quick_Stash:Cyber_Engine_Tweaks Cyber_Drift:Cyber_Engine_Tweaks
Drive_an_Aerial_Vehicle:redscript,Codeware,TweakXL,Cyber_Engine_Tweaks,Native_Settings_UI
All_Vanilla_Clothes:Virtual_Atelier Iconic_Shops:Virtual_Atelier,TweakXL,Phantom_Liberty
Zenitex_Virtual_Atelier:Virtual_Atelier Zenitex_Core_Dependency:ArchiveXL,TweakXL
Zenitex_Ballistic_Mask:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Tactical_Harness:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Combat_Jacket:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Armor_Pads:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Panam_Pants:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Combat_Gloves:ArchiveXL,TweakXL,Zenitex_Core_Dependency Comfy_Boots:ArchiveXL,TweakXL Vehicle_Exit_Fix:redscript
Vehicle_Pack_Basic_1:Virtual_Car_Dealer Vehicle_Pack_Basic_2:Virtual_Car_Dealer Cyberpunk_Bikes_Edge:ArchiveXL,TweakXL
Bikes_of_the_Dark_Future:ArchiveXL,TweakXL,Cyber_Engine_Tweaks,redscript,Vehicle_Exit_Fix
Toyota_Supra_HKS:ArchiveXL,TweakXL,Cyber_Engine_Tweaks,redscript,Vehicle_Manufacturer_Fix
Porsche_911_GT3_RS:ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Material_and_Texture_Override,Virtual_Car_Dealer
Vehicle_Customizer:Cyber_Engine_Tweaks Deceptious_Quest_Core:ArchiveXL
VendorsXL:redscript,Codeware,ArchiveXL,TweakXL,Deceptious_Quest_Core Equipment_EX:redscript,Codeware,ArchiveXL,TweakXL
Impact_FX:redscript,Codeware,TweakXL Immersive_Audio_Distance:redscript,Codeware,Mod_Settings Vehicle_Manufacturer_Fix:redscript
VAZ_Oka_Yozakura:redscript,Codeware,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Virtual_Car_Dealer
Toyota_GR_Yaris:ArchiveXL,TweakXL,Virtual_Car_Dealer Toyota_GR_Yaris_Rocket_Bunny:Toyota_GR_Yaris
Nissan_Silvia_S14:redscript,ArchiveXL,TweakXL,Vehicle_Manufacturers_Resource,Virtual_Car_Dealer
Goliath_Coat:ArchiveXL,TweakXL Cityfolk_Hoodie:ArchiveXL,TweakXL
Knife_Bandolier:ArchiveXL,TweakXL
Bunny_Slippers:ArchiveXL,TweakXL Saul_Pants:ArchiveXL,TweakXL CrystalJock_Bomber:ArchiveXL,TweakXL
Master_Chief_Suit:ArchiveXL,TweakXL Indiana_Jones_Outfit:ArchiveXL,TweakXL Fifth_Element_Collection:ArchiveXL,TweakXL
Cityfolk_Short_Jacket:ArchiveXL,TweakXL Jackies_Jacket:ArchiveXL,TweakXL Stinky_Burnt_Top:ArchiveXL,TweakXL
Stinky_Slashed_Top:ArchiveXL,TweakXL Stinky_Croptop:ArchiveXL,TweakXL Yeehaw_Collar_Shirt:ArchiveXL,TweakXL
Chuckwalla_T-Shirt:ArchiveXL,TweakXL Stinky_Mechanic_Pants:ArchiveXL,TweakXL Stinky_Quilted_Pants:ArchiveXL,TweakXL
Stinky_Bootcut_Jeans:ArchiveXL,TweakXL Stinky_Leather_Jeans:ArchiveXL,TweakXL David_Martinez_Pants:ArchiveXL,TweakXL
Yeehaw_Spur_Boots:ArchiveXL,TweakXL Latex_Succubus_Tail:ArchiveXL,TweakXL Trauma_Team_Jumpsuit:ArchiveXL,TweakXL
Dexter_Pants:ArchiveXL,TweakXL Dexter_Vest:ArchiveXL,TweakXL Dexter_Shoes:ArchiveXL,TweakXL
PinkyBlume_Croptop:ArchiveXL,TweakXL RVC00N_Dumpster_3:Virtual_Atelier,ArchiveXL,TweakXL,VendorsXL
Street_Ninja_Remake:redscript,Codeware,ArchiveXL,TweakXL
Street_Ninja_Shop:Virtual_Atelier,Cyber_Engine_Tweaks,Street_Ninja_Remake AirPods_Max:ArchiveXL,TweakXL
Nola_Barbed_Accessories:ArchiveXL,TweakXL Nola_Bracelets:ArchiveXL,TweakXL Nola_Heart_Choker:ArchiveXL,TweakXL
Nola_Mini_Dress:ArchiveXL,TweakXL Nola_Moon_Accessories:ArchiveXL,TweakXL Nola_Spiked_Collar:ArchiveXL,TweakXL
Nola_Accessories_Store:Virtual_Atelier Zenitex_Combat_Armor:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_FAST_Helmet:ArchiveXL,TweakXL,Zenitex_Core_Dependency,Phantom_Liberty
Zenitex_Ballistic_Vest:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Combat_Boots:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Pistol_Holsters:ArchiveXL,TweakXL,Zenitex_Core_Dependency,Phantom_Liberty
Zenitex_Military_Backpack:ArchiveXL,TweakXL,Zenitex_Core_Dependency,Phantom_Liberty
Zenitex_Military_Underwear:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Combat_Goggles:ArchiveXL,TweakXL,Zenitex_Core_Dependency
Zenitex_Balaclava_Pack:ArchiveXL,TweakXL,Zenitex_Core_Dependency Nola_Virtual_Boutique:Virtual_Atelier
Wolfcut_Messy:ArchiveXL Wolfcut_Emo:ArchiveXL Wolfcut_Hime_Short:ArchiveXL Wolfcut_Hime_Medium:ArchiveXL
Wolfcut_Hime_Long:ArchiveXL Subleader_Hair_Pack:ArchiveXL Hyst_Hair_Collection:ArchiveXL
Meluminary_Hair_Megapak:ArchiveXL Undercut_Slickback:ArchiveXL Undercut_Sidewave:ArchiveXL Undercut_ManBun:ArchiveXL
Undercut_Slickback_Braids:ArchiveXL Bullet_Necklace:ArchiveXL,TweakXL,Equipment_EX
Chain_Jewelry:ArchiveXL,TweakXL,Equipment_EX,The_Community_Palette_Project
Reyes_Accessories:ArchiveXL,TweakXL,Equipment_EX,The_Community_Palette_Project raem_Accessory_Store:Virtual_Atelier
Browser_Extension:redscript,Codeware Immersive_First_Person:Cyber_Engine_Tweaks,redscript
Immersive_First_Person_Height:Immersive_First_Person
Katana_Pack_2:redscript,Codeware,ArchiveXL,TweakXL,Audioware Curbside:redscript
The_Empathy_Club_Unlocked:ArchiveXL,Phantom_Liberty Dicky_Twister_Club_Unlocked:ArchiveXL,Phantom_Liberty
Heavy_Hearts_Club_Unlocked:ArchiveXL,Phantom_Liberty Afterlife_Unlocked_and_Remastered:ArchiveXL,Phantom_Liberty
Heres_Brendan:ArchiveXL,TweakXL,Deceptious_Quest_Core
Night_City_Traffic_Overhaul:redscript,Codeware,TweakXL,Phantom_Liberty Bike_Overhaul:TweakXL
Edgerunner_Emperor:ArchiveXL,TweakXL,Virtual_Car_Dealer
Toyota_Supra_Mk3:redscript,ArchiveXL,TweakXL,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Polestar_1_Hero:ArchiveXL,TweakXL,Virtual_Car_Dealer FPP_Speedometer:redscript Clear_Skill_Checks:redscript
Filter_Saves:redscript,Codeware,ArchiveXL Loot_Icons_Extension:redscript,Codeware,ArchiveXL,TweakXL,Mod_Settings
Unified_Mod_Settings:redscript,Codeware,Cyber_Engine_Tweaks,Native_Settings_UI,Mod_Settings Fluff_Vendor_Fixes:redscript,TweakXL
MaxTac_Suit:ArchiveXL,TweakXL,Phantom_Liberty Prestige_Glasses:ArchiveXL,TweakXL Nike_Jordan_1_Off-White:ArchiveXL,TweakXL
Catherwood_Atelier_Shop:Virtual_Atelier Beautiful_Exotics_Eyes:ArchiveXL,TweakXL
Violet_Hair:ArchiveXL Updo_Hair_Collection:ArchiveXL Himiko_Buns_Hair:ArchiveXL,TweakXL Yumeko_Hair:ArchiveXL
Xyla_Shag_Mullet:ArchiveXL Geralt_of_Rivia_Hair:ArchiveXL Soft_Blunt_Bob:ArchiveXL Beautiful_Makeup:ArchiveXL
Beautiful_Makeup_II:ArchiveXL Mecha_Robotic_Eyes:ArchiveXL,TweakXL Mecha_Robotic_Eyes_2:ArchiveXL,TweakXL
Modded_Save_Loading_Screen_Fix:redscript,TweakXL Always_First_Equip:redscript,ArchiveXL,Input_Loader,Mod_Settings
Reset_Attributes_Always_Available:redscript Mark_To_Sell:redscript,Input_Loader
Apex_Grapple:redscript,Codeware,TweakXL,Mod_Settings Stealth_Fixes:redscript Dual_Wielding_Fix:redscript,TweakXL
Silent_Silencers:redscript,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Native_Settings_UI Stealth_Finishers:redscript,Cyber_Engine_Tweaks
No_Crowd_Panic_From_Devices:redscript Crowd_Voice_Unlocked:redscript,Codeware,ArchiveXL,Immersive_Audio_Distance Sit_Anywhere:Cyber_Engine_Tweaks
Immersive_Rippers:redscript,Codeware,ArchiveXL Parking_Spots_Enhanced:ArchiveXL,Deceptious_Quest_Core
Fixed_NPC_Vehicle_Reactions:TweakXL Nissan_240SX:ArchiveXL,TweakXL,Material_and_Texture_Override,Virtual_Car_Dealer
Aerial_Takedowns_Fix_Mantis_Blades:redscript Aerial_Takedowns_Fix_Gorilla_Arms:redscript Accidental_Fast_Travel_Fix:redscript
Cutscene_Weapon_Swapper:redscript,Codeware,TweakXL Deceptious_Bug_Fixes:redscript,Codeware,ArchiveXL,TweakXL,Deceptious_Quest_Core
Better_Armor_Tooltip:redscript,ArchiveXL Cyberware_Screen_Tooltip_Fix:redscript Dynamic_Wanted_Stars:redscript,ArchiveXL
Apartment_Cats_Corpo_Plaza:ArchiveXL,TweakXL Apartment_Cats_Japantown:ArchiveXL,TweakXL Apartment_Cats_Northside_Motel:ArchiveXL,TweakXL
Apartment_Cats_The_Glen:ArchiveXL,TweakXL Apartment_Cats_Dogtown:ArchiveXL,TweakXL,Phantom_Liberty
Dash_Fix:redscript,ArchiveXL Dont_Hide_Stamina_Bar_on_Holster:redscript Easier_Controller_Sprint:redscript
Eye_In_The_Sky_Highlight_Fix:redscript Melee_Finisher_Camera_Fix:redscript
Story_Quest_Fixes:ArchiveXL,Codeware,Cyber_Engine_Tweaks Minor_Activities_Quest_Fixes:ArchiveXL,Codeware,Cyber_Engine_Tweaks
Quest_Vehicle_Motion_Fixes:ArchiveXL
Traffic_Lights_Resolved:redscript,Codeware Perks_And_Skills_Fixes:redscript,Codeware,TweakXL
Playable_Roulette:ArchiveXL,TweakXL,Codeware,Cyber_Engine_Tweaks,Gambling_Props
Vehicle_Core:redscript,Codeware,TweakXL SDH0_Vehicle_Resources:ArchiveXL,TweakXL
Ferrari_458_Spider_WBK:redscript,ArchiveXL,TweakXL,Vehicle_Core,SDH0_Vehicle_Resources,Virtual_Car_Dealer
VW_Super_Beetle:redscript,ArchiveXL,TweakXL,Vehicle_Core,SDH0_Vehicle_Resources,Virtual_Car_Dealer
Nissan_GTR_Lone_Wanderer:ArchiveXL,TweakXL,Vehicle_Manufacturers_Resource,Virtual_Car_Dealer Nissan_GTR_Lone_Wanderer_Sound:Nissan_GTR_Lone_Wanderer
Quadra_Turbo_Z:ArchiveXL,TweakXL,Virtual_Car_Dealer Quadra_Turbo_Z_Hotfix:Quadra_Turbo_Z
Quadra_Turbo_Z_Tuning:redscript,Cyber_Engine_Tweaks,Vehicle_Core,Quadra_Turbo_Z
Bugatti_Tourbillon:redscript,ArchiveXL,TweakXL,Virtual_Car_Dealer Lamborghini_Diablo_VT:redscript,ArchiveXL,TweakXL,Virtual_Car_Dealer
Lexus_LC500_Liberty_Walk:ArchiveXL,TweakXL,Virtual_Car_Dealer
Nissan_Skyline_R34_HYCADE:ArchiveXL,TweakXL,Material_and_Texture_Override,Vehicle_Manufacturers_Resource,Virtual_Car_Dealer,Phantom_Liberty
Countach_KS_Edition:ArchiveXL,TweakXL,Material_and_Texture_Override,Vehicle_Manufacturers_Resource,Virtual_Car_Dealer
Countach_KS_Edition_update:Countach_KS_Edition
Ford_Mustang_RTR_Spec_5:ArchiveXL,TweakXL,Material_and_Texture_Override,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Audi_R8_Liberty_Walk:ArchiveXL,TweakXL,Material_and_Texture_Override,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Harley-Davidson_Thundergod:ArchiveXL,TweakXL,Virtual_Car_Dealer
The_Division_Hunter_Outfit:ArchiveXL,TweakXL,Virtual_Atelier
Hair_Color_Profiles:ArchiveXL,TweakXL Beautiful_Eyebrows:ArchiveXL Beautiful_Eyebrows_II:ArchiveXL
Eyelashes_CCXL:ArchiveXL Eyelashes_CCXL_Male:ArchiveXL
Comfy_Boots_Texture_Fix:Comfy_Boots GEAR:redscript,Codeware,ArchiveXL,TweakXL
Lamborghini_Huracan_EVO:redscript,Codeware,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Virtual_Car_Dealer
Ford_Hennessey_VelociRaptor:ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Material_and_Texture_Override,Virtual_Car_Dealer
Ford_Bronco_First_Edition:redscript,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Selkie_Hair:ArchiveXL Kaisa_Hair:ArchiveXL
Enemies_Melee_Attacks_Fixes:TweakXL Enemy_Melee_Moves_Unlocked:TweakXL Enemy_Quickhack_Fixes:redscript,TweakXL
Finisher_Grace_Fix:redscript Machete_Finisher_Kill_Fix:redscript Melee_Attacks_Fixes_And_Enhancements:redscript,TweakXL,Cyber_Engine_Tweaks
Disappearing_Enemy_Health_Bar_Fix:redscript
Canyon_Fixes:ArchiveXL,Codeware,Cyber_Engine_Tweaks,Native_Settings_UI
Epistrophy_Delamain_Despawn_Fix:ArchiveXL Leaky_Interiors_Fixed:ArchiveXL Leaky_Interiors_Voodoo_Crypt:ArchiveXL
Better_Quality_Sort:redscript,ArchiveXL Looting_QoL:redscript,ArchiveXL,Codeware Stash_Search:redscript,Codeware
Backpack_Search:redscript,Codeware Vehicle_Destruction_Mesh_Fix:ArchiveXL,TweakXL
Ringbrothers_Camaro_Valkyrja:ArchiveXL,TweakXL,Virtual_Car_Dealer
Stamina_Regen_Fixes:redscript,TweakXL Stamina_Consumption_Fix:redscript Sandevistan_Preemptive_End_Fix:redscript
Sandevistan_Activation_Fix:redscript Status_Bar_Bug_Fixes:redscript,TweakXL Female_Standing_Peeing_Fix:redscript,Codeware
Ford_GT:redscript,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Aston_Martin_Valkyrie_AMR_Pro:redscript,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer
Porsche_911_Dakar:redscript,ArchiveXL,TweakXL,Cyber_Engine_Tweaks,Vehicle_Manufacturer_Fix,Virtual_Car_Dealer"
# Outfit mods: in co-op, a partner without the same mod sees a plain game piece in their place.
OUTFITS="Zenitex_Ballistic_Mask Zenitex_Tactical_Harness Zenitex_Combat_Jacket Zenitex_Armor_Pads Zenitex_Panam_Pants
Zenitex_Combat_Gloves Comfy_Boots Goliath_Coat Cityfolk_Hoodie Knife_Bandolier Bunny_Slippers Saul_Pants CrystalJock_Bomber
Master_Chief_Suit Indiana_Jones_Outfit Fifth_Element_Collection Cityfolk_Short_Jacket Jackies_Jacket Stinky_Burnt_Top
Stinky_Slashed_Top Stinky_Croptop Yeehaw_Collar_Shirt Chuckwalla_T-Shirt Stinky_Mechanic_Pants Stinky_Quilted_Pants
Stinky_Bootcut_Jeans Stinky_Leather_Jeans David_Martinez_Pants Yeehaw_Spur_Boots Latex_Succubus_Tail Trauma_Team_Jumpsuit
Dexter_Pants Dexter_Vest Dexter_Shoes PinkyBlume_Croptop Street_Ninja_Remake AirPods_Max
Nola_Barbed_Accessories Nola_Bracelets Nola_Heart_Choker Nola_Mini_Dress Nola_Moon_Accessories
Nola_Spiked_Collar Zenitex_Combat_Armor Zenitex_FAST_Helmet Zenitex_Ballistic_Vest Zenitex_Combat_Boots
Zenitex_Pistol_Holsters Zenitex_Military_Backpack Zenitex_Military_Underwear Zenitex_Combat_Goggles Zenitex_Balaclava_Pack
Bullet_Necklace Chain_Jewelry Reyes_Accessories MaxTac_Suit Prestige_Glasses Nike_Jordan_1_Off-White Himiko_Buns_Hair
The_Division_Hunter_Outfit"
# Hairstyles added to the character creator: in co-op, a partner without the same mod sees no hair there.
HAIRS="Wolfcut_Messy Wolfcut_Emo Wolfcut_Hime_Short Wolfcut_Hime_Medium Wolfcut_Hime_Long Subleader_Hair_Pack
Hyst_Hair_Collection Meluminary_Hair_Megapak Undercut_Slickback Undercut_Sidewave Undercut_ManBun Undercut_Slickback_Braids
Violet_Hair Updo_Hair_Collection Himiko_Buns_Hair Yumeko_Hair Xyla_Shag_Mullet Geralt_of_Rivia_Hair Soft_Blunt_Bob
Selkie_Hair Kaisa_Hair"
# Eye colours added to the character creator: in co-op, a partner without the same mod sees one of the game's.
EYES="Beautiful_Exotics_Eyes Mecha_Robotic_Eyes Mecha_Robotic_Eyes_2"
# Eye makeup added to the character creator: in co-op, a partner without the same mod sees none there.
MAKEUP="Beautiful_Makeup Beautiful_Makeup_II"
# Eyebrows and eyelashes added to the character creator: in co-op, a partner without the same mod sees your V without them.
BROWS="Beautiful_Eyebrows Beautiful_Eyebrows_II Eyelashes_CCXL Eyelashes_CCXL_Male"
# Hair colours added to the character creator: in co-op, a partner without the same mod sees one of the game's.
HAIR_COLOURS="Hair_Color_Profiles"
# Places the mods open or change, and their quests: every partner needs the same files.
WORLD="The_Empathy_Club_Unlocked Dicky_Twister_Club_Unlocked Heavy_Hearts_Club_Unlocked Afterlife_Unlocked_and_Remastered Heres_Brendan
Immersive_Rippers Immersive_Bartenders Parking_Spots_Enhanced Deceptious_Bug_Fixes Apartment_Cats_Corpo_Plaza
Apartment_Cats_Japantown Apartment_Cats_Northside_Motel Apartment_Cats_The_Glen Apartment_Cats_Dogtown Story_Quest_Fixes
Minor_Activities_Quest_Fixes Kerry_Mansion_Scene_Fixes Quest_Vehicle_Motion_Fixes Air_Traffic_Dupe_Fix Playable_Roulette
Canyon_Fixes Epistrophy_Delamain_Despawn_Fix"
# Mods that change how NPCs act: the game that leads an NPC applies them, so every partner needs the same.
NPC_MODS="Silent_Silencers Stealth_Fixes Stealth_Finishers No_Crowd_Panic_From_Devices Fixed_NPC_Vehicle_Reactions
Traffic_Lights_Resolved Enemies_Melee_Attacks_Fixes Enemy_Melee_Moves_Unlocked Enemy_Quickhack_Fixes
Female_Standing_Peeing_Fix"
# Files a mod writes to while the game runs (its settings, its database, what it has learned):
# the player's copy stays, and is replaced only when a new release changes the file it ships.
# "*" is every component; a "*" in a pattern also matches across folders. A pattern ending in "/*"
# also keeps the files the mod creates right in that folder, which no archive ships. Those of a
# component named here stay, too, while it is out (made for an older patch) until its new file is here. Only files
# a mod writes: of a copy installed by hand, an older one, the named files stay over the new release's.
#   component              file (relative to the game folder)
ADDON_STATE="
*                       bin/x64/plugins/cyber_engine_tweaks/mods/*/db.sqlite3
Cyber_Drift             bin/x64/plugins/cyber_engine_tweaks/mods/CyberDrift*/custom/*
Drive_an_Aerial_Vehicle bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/user_setting*.json
Drive_an_Aerial_Vehicle bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/last_route.json
Drive_an_Aerial_Vehicle bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/map*
Drive_an_Aerial_Vehicle bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Import/*
Vehicle_Customizer      bin/x64/plugins/cyber_engine_tweaks/mods/VehicleCustomizerSVE/replacements.json
Vehicle_Customizer      bin/x64/plugins/cyber_engine_tweaks/mods/VehicleCustomizerSVE/modstatus.json
Immersive_First_Person  bin/x64/plugins/cyber_engine_tweaks/mods/ImmersiveFirstPerson/config.json
Story_Quest_Fixes       bin/x64/plugins/cyber_engine_tweaks/mods/anygoodname_cp77_story_quest_fixes/mod_user_settings.json
Night_City_Traffic_Overhaul r6/scripts/NightCityTrafficOverhaul/NCTOmoddedVehicles.reds
Night_City_Traffic_Overhaul r6/tweaks/NightCityTrafficOverhaul/YourCustomVehicles.yaml
Sit_Anywhere            bin/x64/plugins/cyber_engine_tweaks/mods/sitAnywhere/config/config.json
Mark_To_Sell            r6/input/MarkToSell.xml
Canyon_Fixes            bin/x64/plugins/cyber_engine_tweaks/mods/CanyonFixes/config.json
Minor_Activities_Quest_Fixes bin/x64/plugins/cyber_engine_tweaks/mods/minor_activities_quest_fixes/mod_user_settings.json
Filter_Saves            bin/x64/plugins/cyber_engine_tweaks/mods/FilterSaves/settings.json
Silent_Silencers        bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json
Unified_Mod_Settings    bin/x64/plugins/cyber_engine_tweaks/mods/UnifiedModSettings/*.json
Cyber_Engine_Tweaks     bin/x64/plugins/cyber_engine_tweaks/bindings.json
Mod_Settings            red4ext/plugins/mod_settings/user.ini
"
# Settings the script writes for co-op on every install and update (the player's other settings
# stay): files a mod or its framework keeps, with values every partner should share, or keys moved
# off NightCoop's and other mods' keys. A space in a path is written %20.
#   component        kind (ini/json/json-if-unset/xml)  path  section, object path or element name  key  value
#   Loot Icons Extension: icons stay at full opacity while aiming or scanning (its default for scanning), as its
#     aiming and scanning checks also run for partners' bodies (a partner aiming hid your icons). Immersive Audio Distance: story lines carry about as far as in
#     the game, for partners further from the speaker.
#   Cyber Engine Tweaks: its overlay key, when none is set yet (the first-launch popup): ` (tilde), which
#     neither NightCoop nor any mod of the sets uses. Drive an Aerial Vehicle: its appearance key 5 moved to 9,
#     as NightCoop's quickhack wheel uses 1-8. Always First Equip: its keys moved off F2 and F3, which NightCoop's
#     F-key quickhack set uses, to F11 and Insert (Mod Settings sets them from its file over the input file).
#     Unified Mod Settings: its keybindings overlay key (F11 from its 2.91) unset, as Always First Equip has F11;
#     the overlay still opens from its menu.
#   Apex Grapple: pulling people, grabbing people and pulling motorcycles to V off in its five profiles, as each
#     would act only on your copy of an NPC a partner leads. (Its arm implant is no longer set to none: 1.1.9 keeps
#     the character creator's nails on the hand the launcher replaces, which before floated where the hand was.)
#     Silent Silencers: the game that leads an NPC applies these, so they are the same for everyone;
#     its cover debuff is off, as it goes to that game's own V (a partner's silenced hit put it on the host's V).
#   Sit Anywhere: the HUD stays on while V sits, as hiding it sets V's scene tier to 3, which NightCoop reads as a
#     scene holding V (a talk, for the story NPCs around).
#   Story Quest Fixes: its bar fix in side quest sq031 off. On the quest fact NightCoop shares from the host, each
#     game removes the first person its bar area lists, so a partner's game can remove someone the host still sees;
#     the person standing in another at that bar stays, for everyone.
#   Vehicle Core: the key for the roof of its cars (the Ferrari 458 Spider WBK) moved off O, Let There Be Flight's flight
#     key while driving, to Home.
ADDON_CONFIG="
Loot_Icons_Extension        ini  red4ext/plugins/mod_settings/user.ini LootIconsExtension.LootIconsExtensionSSX fMS_ADSOpacity 100.0
Loot_Icons_Extension        ini  red4ext/plugins/mod_settings/user.ini LootIconsExtension.LootIconsExtensionSSX fMS_ScannerOpacity 100.0
Immersive_Audio_Distance    ini  red4ext/plugins/mod_settings/user.ini ImmersiveAudioDistance.IAD_Settings quest 200.0
Cyber_Engine_Tweaks         json-if-unset bin/x64/plugins/cyber_engine_tweaks/bindings.json /cet overlay_key 54043195528445952
Drive_an_Aerial_Vehicle     json bin/x64/plugins/cyber_engine_tweaks/mods/DriveAerialVehicle/Data/user_setting_v3.json /common_keybind_table[name=toggle_appearance] key \"IK_9\"
Always_First_Equip          ini  red4ext/plugins/mod_settings/user.ini AlwaysFirstEquip.FirstEquipConfig afeMainHotkey IK_F11
Always_First_Equip          ini  red4ext/plugins/mod_settings/user.ini AlwaysFirstEquip.FirstEquipConfig afeAdditionalHotkey IK_Insert
Always_First_Equip          xml  r6/input/AlwaysFirstEquip.xml AlwaysFirstEquip_Button IK_F2 IK_F11
Always_First_Equip          xml  r6/input/AlwaysFirstEquip.xml SafeWeapon_Button IK_F3 IK_Insert
Unified_Mod_Settings        json bin/x64/plugins/cyber_engine_tweaks/mods/UnifiedModSettings/ums_config.json / openKeybindingsKey \"IK_None\"
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleSettings pullPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile2 pullPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile3 pullPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile4 pullPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile5 pullPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleSettings grabPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile2 grabPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile3 grabPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile4 grabPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile5 grabPeople false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleSettings pullBikes false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile2 pullBikes false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile3 pullBikes false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile4 pullBikes false
Apex_Grapple                ini  red4ext/plugins/mod_settings/user.ini ApexGrappleProfile5 pullBikes false
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / afterStealthHitNoKillDebuff false
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / afterStealthHitKillDebuff false
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / shouldSilencedGunshotsBeStealthy true
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / shouldThrownKnivesBeStealthy true
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / silencedGunshotMinDistance 2.0
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / thrownKnifeMinDistance 2.0
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / autoDetectionHitCount 0
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / baseDetectionChance 0
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / perHitDetectionChance 0
Silent_Silencers            json bin/x64/plugins/cyber_engine_tweaks/mods/SilentSilencersAndKnives/settings.json / secondsToDetect 0
Sit_Anywhere                json bin/x64/plugins/cyber_engine_tweaks/mods/sitAnywhere/config/config.json / hideUI false
Story_Quest_Fixes           json bin/x64/plugins/cyber_engine_tweaks/mods/anygoodname_cp77_story_quest_fixes/mod_user_settings.json / enable_sq031_01c_smack_striptease false
Vehicle_Core                ini  red4ext/plugins/mod_settings/user.ini VehicleCore.Features.VehicleControlsSettings roofKey IK_Home
"
# Files of a mod that are not installed, for its default configuration in co-op (or data for a mod the set does
# not have, which would leave a Cyber Engine Tweaks folder without a mod: entries for Dedka Car Dealership and Nova
# Traffic, and Appearance Menu Mod prop lists, whose AppearanceMenuMod folder NightCoop would report as AMM):
#   component              file (relative to the game folder)
ADDON_SKIP="
FPP_Speedometer         r6/input/fpp_speedometer.xml
Nissan_Silvia_S14       bin/x64/plugins/cyber_engine_tweaks/mods/Dedka Auto Shop/cars/ra5392.json
Harley-Davidson_Thundergod bin/x64/plugins/cyber_engine_tweaks/mods/Dedka Auto Shop/cars/ra1605.json
Quadra_Turbo_Z          bin/x64/plugins/cyber_engine_tweaks/mods/Dedka Auto Shop/cars/ra5393.json
Quadra_Turbo_Z          bin/x64/plugins/cyber_engine_tweaks/mods/NovaTraffic/community/quadra_turbo_z.json
Nissan_Skyline_R34_HYCADE bin/x64/plugins/cyber_engine_tweaks/mods/NovaTraffic/community/Hycade_r34.json
Gambling_Props          bin/x64/plugins/cyber_engine_tweaks/mods/AppearanceMenuMod/Collabs/Custom Props/boe6_poker_chip.lua
The_Division_Hunter_Outfit bin/x64/plugins/cyber_engine_tweaks/mods/AppearanceMenuMod/Collabs/Custom Props/hunter_outfit/hunter_props.lua
Porsche_911_Dakar       r6/scripts/VehicleManufacturerFix.reds
"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/nightcoop-linux"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nightcoop-linux"   # the Nexus Mods API key (nexus-api-key)
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nightcoop-linux"
# The working folder: the mods unpacked and staged, about 6 GB with both sets while the script runs. On
# disk beside the downloads: /tmp is a RAM disk on SteamOS, CachyOS and Arch, often smaller than that.
WORK_ROOT="${NIGHTCOOP_TMPDIR:-$CACHE_DIR/tmp}"
WORK_NEW=()   # the folders made for it (outermost first): removed again at the end when empty
BACKUP_ROOT="$DATA_DIR/backups"

MODE="install"
NIGHTCOOP_ZIP=""
RED4EXT_ZIP=""
VCREDIST=""
OPT_STEAM_ROOT=""
CLOSE_STEAM=auto  # auto: close and reopen Steam when its settings must change and it can be (not in Game Mode); 1: --close-steam; 0: --no-close-steam
PROTON_WANT="auto"
GAME_ARGS="--launcher-skip"
GP_OPT=""        # on or off: --game-performance, --no-game-performance (remembered in settings.tsv)
MH_OPT=""        # on or off: --mangohud, --no-mangohud
RM_OPT=""        # on or off: --redmod, --no-redmod (remembered in settings.tsv)
SAVE_BACKUP=""   # 1 or 0; empty: copy the saves on the first install only
SET_WANT=()      # +flight, -flight, +mods, -mods from the options; a set not named stays as it was
NEXUS_DIRS=()    # where to look for the Nexus downloads (--mods-from); default: the Downloads folder
NEXUS_KEY_FILE="" # --nexus-key-file; else NEXUS_API_KEY, else $CONFIG_DIR/nexus-api-key
NEXUS_API_USE=1  # 0: --no-nexus-api
SAVE_NEXUS_KEY=0 # --save-nexus-key: ask for the key and keep it in $CONFIG_DIR/nexus-api-key
NO_GITHUB=0      # 1: --no-github-downloads, the GitHub release archives come from the Downloads folder only
KEEP_OTHERS=0    # 1: --keep-other-mods, mods this script did not install stay in the game folder
FORCE=0
DRY_RUN=0
ASSUME_YES=0
RESTORE_DIR=""

# ----------------------------------------------------------- python helper ----
# Binary and structured-file work (PE version resources, Valve KeyValues files,
# Wine registry, zip archives, file manifests) lives here; bash drives the flow.
IFS= read -r -d '' PYHELPER <<'PY' || true
import calendar, filecmp, fnmatch, glob, hashlib, json, os, re, shutil, struct, sys, time, zipfile

SEP = '\x1f'
CRT_PREFIXES = ('msvcp140', 'vcruntime140', 'concrt140', 'vccorlib140')


def out(*fields):
    print(SEP.join('' if f is None else str(f) for f in fields))


def die(msg, code=2):
    sys.stderr.write(msg + '\n')
    sys.exit(code)


# ------------------------------------------------------------------ versions
def vtuple(v):
    m = re.search(r'\d+(?:\.\d+)*', re.sub(r'\s*,\s*', '.', str(v or '')))
    return [int(x) for x in m.group(0).split('.')] if m else []


def vcmp(a, b):
    x, y = vtuple(a), vtuple(b)
    n = max(len(x), len(y))
    x, y = x + [0] * (n - len(x)), y + [0] * (n - len(y))
    return (x > y) - (x < y)


def norm_game(v):
    """'2.5', '2.50', '2.5.0' and '2.5.0.0' all become '2.5'."""
    m = re.search(r'\d+(?:\.\d+)*', str(v or ''))
    if not m:
        return str(v or '').strip().lower()
    parts = m.group(0).split('.')
    while len(parts) > 1 and not parts[-1].strip('0'):
        parts.pop()
    if len(parts) > 1:
        parts[-1] = parts[-1].rstrip('0')
    return '.'.join(parts)


# ----------------------------------------------------------------- PE files
class PE:
    def __init__(self, path):
        self.f = f = open(path, 'rb')
        try:
            mz = f.read(64)
            if len(mz) < 64 or mz[:2] != b'MZ':
                raise ValueError('not a PE file')
            f.seek(struct.unpack_from('<I', mz, 0x3c)[0])
            h = f.read(24)
            if len(h) < 24 or h[:4] != b'PE\0\0':
                raise ValueError('not a PE file')
            nsec, = struct.unpack_from('<H', h, 6)
            optsz, = struct.unpack_from('<H', h, 20)
            opt = f.read(optsz)
            base = {0x20b: 112, 0x10b: 96}.get(struct.unpack_from('<H', opt, 0)[0])
            if base is None:
                raise ValueError('unknown optional header')
            self.linker = '%d.%d' % (opt[2], opt[3])
            self.dirs = [struct.unpack_from('<II', opt, base + 8 * i)
                         for i in range(16) if base + 8 * i + 8 <= len(opt)]
            st = f.read(40 * nsec)
            self.secs = [struct.unpack_from('<IIII', st, 40 * i + 8) for i in range(nsec)]
        except Exception:
            f.close()
            raise

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.f.close()

    def dir(self, i):
        return self.dirs[i] if i < len(self.dirs) else (0, 0)

    def read(self, rva, n):
        for vsz, va, rsz, rptr in self.secs:
            if va <= rva < va + max(vsz, rsz):
                self.f.seek(rptr + rva - va)
                return self.f.read(n)
        return b''

    def imports(self):
        rva, names = self.dir(1)[0], []
        while rva and len(names) < 1024:
            e = self.read(rva, 20)
            if len(e) < 20 or not any(e):
                break
            names.append(self.read(struct.unpack_from('<I', e, 12)[0], 256).split(b'\0', 1)[0].decode('latin-1'))
            rva += 20
        return names

    def version_data(self):
        base = self.dir(2)[0]
        if not base:
            return b''

        def entries(off):
            h = self.read(base + off, 16)
            if len(h) < 16:
                return []
            nn, ni = struct.unpack_from('<HH', h, 12)
            raw = self.read(base + off + 16, 8 * (nn + ni))
            return [struct.unpack_from('<II', raw, 8 * k) for k in range(len(raw) // 8)]

        node = next((off for name, off in entries(0) if name == 16), None)   # RT_VERSION
        for _ in range(2):                                                     # name, language
            if node is None or not node & 0x80000000:
                return b''
            sub = entries(node & 0x7fffffff)
            node = sub[0][1] if sub else None
        if node is None or node & 0x80000000:
            return b''
        rva, size = struct.unpack_from('<II', self.read(base + node, 8))
        return self.read(rva, size)

    def version_info(self):
        data, fixed, strings = self.version_data(), None, {}

        def walk(off, end, depth):
            nonlocal fixed
            while off + 6 <= end:
                wlen, vlen, _ = struct.unpack_from('<HHH', data, off)
                if wlen < 6:
                    break
                bend = min(off + wlen, end)
                k = off + 6
                while k + 1 < bend and data[k:k + 2] != b'\0\0':
                    k += 2
                key = data[off + 6:k].decode('utf-16le', 'replace')
                v = (k + 2 + 3) & ~3
                if depth == 0:
                    if vlen >= 52 and data[v:v + 4] == b'\xbd\x04\xef\xfe':
                        fixed = data[v:v + 52]
                    walk((v + vlen + 3) & ~3, bend, 1)
                elif depth == 1:
                    if key == 'StringFileInfo':
                        walk(v, bend, 2)
                elif depth == 2:
                    walk(v, bend, 3)
                else:
                    strings.setdefault(key, data[v:bend].decode('utf-16le', 'replace').split('\0', 1)[0].strip())
                off = (off + wlen + 3) & ~3

        if data:
            walk(0, len(data), 0)
        return fixed, strings


def fixed_version(fixed, kind):
    ms, ls = struct.unpack_from('<II', fixed, 16 if kind == 'product' else 8)
    return '%d.%d.%d.%d' % (ms >> 16, ms & 0xffff, ls >> 16, ls & 0xffff)


def scan_version(path, kind):
    """Last resort for an unusual resource layout: find the string anywhere."""
    with open(path, 'rb') as fh:
        data = fh.read()
    key = ('ProductVersion' if kind == 'product' else 'FileVersion').encode('utf-16le') + b'\0\0'
    i = data.find(key)
    if i < 0:
        return ''
    i += len(key)
    while data[i:i + 2] == b'\0\0':
        i += 2
    j = i
    while j + 1 < len(data) and data[j:j + 2] != b'\0\0':
        j += 2
    return data[i:j].decode('utf-16le', 'ignore').strip()


def pe_info(path):
    try:
        with PE(path) as pe:
            return pe.version_info()
    except (OSError, ValueError, struct.error):
        return None, {}


def pe_version(path, kind):
    fixed, strings = pe_info(path)
    s = strings.get('ProductVersion' if kind == 'product' else 'FileVersion', '')
    m = re.match(r'\s*(\d+(?:\s*[.,]\s*\d+)*)', s)   # "14.29.30157.0 built by: cloudtest" -> 14.29.30157.0
    if m:
        return re.sub(r'\s*[.,]\s*', '.', m.group(1))
    if fixed:
        return fixed_version(fixed, kind)
    try:
        return scan_version(path, kind)
    except OSError:
        return ''


def cmd_pever(path, kind='file'):
    out(pe_version(path, kind))


def game_label(fixed):
    """CDPR's patch name from the fixed product version, as RED4ext reads it:
    2.3.1 is patch 2.31, 2.5.0 is 2.5, 2.1.2 is 2.12."""
    ms, ls = struct.unpack_from('<II', fixed, 16)
    major, minor, patch = (ms >> 16) & 0xff, ms & 0xffff, ls >> 16
    return '%d.%d%s' % (major, minor, patch or '') if major else ''


def cmd_gamever(path, known=''):
    """patch name (2.31), product version string, file version (3.0.80.51928).
    known: "<file version>=<patch name>" of a build whose name is certain, whatever its product version reads."""
    fixed, _ = pe_info(path)
    build = fixed_version(fixed, 'file') if fixed else ''
    of, _, name = known.partition('=')
    label = name if build and build == of else game_label(fixed) if fixed else ''
    out(label or norm_game(pe_version(path, 'product')), pe_version(path, 'product'), build)


def cmd_r4ok(r4ver, gamefile, table):
    """Exit 0 if RED4ext r4ver runs on the game with file version gamefile.
    table: 'R4VER:GAMEFILEVER ...', each RED4ext release and the game build it requires.
    Every release refuses older games and targets one patch, so a game needs the newest
    release whose game build it has reached, or a later one."""
    rows = sorted(((r, g) for r, _, g in (x.partition(':') for x in table.split())), key=lambda x: vtuple(x[0]))
    if not gamefile:
        sys.exit(0)
    needs = [g for r, g in rows if vcmp(r, r4ver) <= 0]            # builds r4ver's line requires
    if needs and vcmp(gamefile, needs[-1]) < 0:
        sys.exit(1)                                                 # game too old for this RED4ext
    floor = [r for r, g in rows if vcmp(gamefile, g) >= 0]          # releases this game has reached
    sys.exit(1 if floor and vcmp(r4ver, floor[-1]) < 0 else 0)      # too old for this game


def cmd_pestr(path, key):
    out(pe_info(path)[1].get(key, ''))


def cmd_vge(a, b):
    sys.exit(0 if vcmp(a, b) >= 0 else 1)


def cmd_older(*entries):
    """Of entries "name=version=oldest", the names whose version is older than the oldest, one per line."""
    for e in entries:
        name, ver, oldest = e.split('=', 2)
        if vcmp(ver, oldest) < 0:
            out(name)


def cmd_builtin(path):
    """Exit 0 if a prefix DLL is one of Wine's own (a link into Proton or the builtin marker)."""
    if os.path.islink(path) and '/lib/wine/' in os.readlink(path):
        sys.exit(0)
    try:
        with open(path, 'rb') as fh:
            sys.exit(0 if b'Wine builtin DLL' in fh.read(4096) else 1)
    except OSError:
        sys.exit(1)


def cmd_pecrt(top, *extra):
    """Newest MSVC toolset among the DLLs that link the C++ runtime dynamically."""
    files = [p for p in extra if os.path.isfile(p)]
    for dp, _, fns in os.walk(top):
        files += [os.path.join(dp, f) for f in fns if f.lower().endswith(('.dll', '.asi'))]
    best = who = ''
    for p in files:
        try:
            with PE(p) as pe:
                if any(n.lower().startswith(CRT_PREFIXES) for n in pe.imports()) and \
                        (not best or vcmp(pe.linker, best) > 0):
                    best, who = pe.linker, os.path.basename(p)
        except (OSError, ValueError, struct.error):
            pass
    out(best, who)


# ------------------------------------------------- Valve KeyValues (VDF) text
TOK = re.compile(r'"((?:[^"\\]|\\.)*)"|([{}])|(//[^\n]*)|([^\s{}"]+)')


def unesc(s):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), s)


def esc(s):
    return s.replace('\\', '\\\\').replace('"', '\\"')


def vdf_parse(text):
    root = []
    stack, key = [root], None
    for m in TOK.finditer(text):
        q, br, com, bare = m.groups()
        if com is not None:
            continue
        if br == '{':
            node = []
            stack[-1].append((key or '', node))
            stack.append(node)
            key = None
        elif br == '}':
            if len(stack) > 1:
                stack.pop()
            key = None
        else:
            s = unesc(q) if q is not None else bare
            if key is None:
                key = s
            else:
                stack[-1].append((key, s))
                key = None
    return root


def vdf_load(path):
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            return vdf_parse(fh.read())
    except OSError:
        return []


def vget(node, *path):
    for p in path:
        if not isinstance(node, list):
            return None
        node = next((v for k, v in node if k.lower() == str(p).lower()), None)
        if node is None:
            return None
    return node


# ------------------------------------------------------- Steam and Proton
def translate(p, root, kind):
    """Host paths for a path Steam wrote: Flatpak sandbox and pressure-vessel views."""
    home, cands = os.path.expanduser('~'), []
    if kind == 'flatpak':
        for pre in (home + '/.local/share/Steam', home + '/.steam/steam', home + '/.steam/root'):
            if p == pre or p.startswith(pre + '/'):
                cands.append(root + p[len(pre):])
                break
    cands.append(p)
    if p.startswith('/run/host/'):
        cands.append(p[len('/run/host'):])
    return cands


def cmd_libs(root, kind, appid):
    libs, seen = [], set()

    def add(p):
        rp = os.path.realpath(p)
        if rp not in seen and os.path.isdir(os.path.join(rp, 'steamapps')):
            seen.add(rp)
            libs.append(rp)

    add(root)
    for rel in ('steamapps/libraryfolders.vdf', 'config/libraryfolders.vdf'):
        lf = vget(vdf_load(os.path.join(root, rel)), 'libraryfolders')
        for _, v in lf if isinstance(lf, list) else []:
            path = vget(v, 'path') if isinstance(v, list) else v
            if isinstance(path, str) and path.startswith('/'):
                for c in translate(path, root, kind):
                    if os.path.isdir(os.path.join(c, 'steamapps')):
                        add(c)
                        break
    for lib in libs:
        inst = vget(vdf_load(os.path.join(lib, 'steamapps', 'appmanifest_%s.acf' % appid)), 'AppState', 'installdir')
        out(lib, inst if isinstance(inst, str) else '')


def proton_ok(d):
    return bool(d) and os.path.isfile(os.path.join(d, 'proton'))


MAPPING_PATH = ('installconfigstore', 'software', 'valve', 'steam', 'compattoolmapping')
VALVE_LABELS = {'proton_experimental': 'Proton Experimental', 'proton_hotfix': 'Proton Hotfix'}


def compat_names(root, appid):
    """(tool chosen for this game, Steam's default tool) from config.vdf; '' when unset."""
    m = vget(vdf_load(os.path.join(root, 'config', 'config.vdf')), *MAPPING_PATH)
    names = [vget(m, key, 'name') for key in (appid, '0')]
    return [n if isinstance(n, str) else '' for n in names]


def compat_setting(root, appid):
    app, default = compat_names(root, appid)
    return app or default


def official_name(dirname):
    """Steam's internal name for one of Valve's Proton folders: 'Proton 10.0' is proton_10."""
    if dirname == 'Proton - Experimental':
        return 'proton_experimental'
    if dirname == 'Proton Hotfix':
        return 'proton_hotfix'
    m = re.fullmatch(r'Proton (\d+)\.(\d+)', dirname)
    if not m:
        return ''
    major, minor = m.groups()
    return 'proton_%s' % major if minor == '0' and int(major) >= 7 else 'proton_%s%s' % (major, minor)


def discover_tools(root, libs):
    """Every installed Proton build: {internal name (lower case): (internal name, folder, label)}."""
    home, found = os.path.expanduser('~'), {}
    for td in (os.path.join(root, 'compatibilitytools.d'), os.path.join(home, '.steam', 'root', 'compatibilitytools.d'),
               '/usr/share/steam/compatibilitytools.d', '/usr/local/share/steam/compatibilitytools.d'):
        for d in sorted(glob.glob(os.path.join(td, '*'))):
            ct = vget(vdf_load(os.path.join(d, 'compatibilitytool.vdf')), 'compatibilitytools', 'compat_tools')
            for name, spec in ct if isinstance(ct, list) else []:
                ip, label = vget(spec, 'install_path'), vget(spec, 'display_name')
                p = os.path.normpath(os.path.join(d, ip if isinstance(ip, str) and ip else '.'))
                if proton_ok(p):
                    found.setdefault(name.lower(), (name, p, label if isinstance(label, str) and label else name))
            if proton_ok(d):
                found.setdefault(os.path.basename(d).lower(), (os.path.basename(d), d, os.path.basename(d)))
    for lib in libs:
        for d in sorted(glob.glob(os.path.join(lib, 'steamapps', 'common', '*'))):
            name = official_name(os.path.basename(d))
            if name and proton_ok(d):
                found.setdefault(name, (name, d, os.path.basename(d).replace(' - ', ' ')))
    return found


def cmd_ct_get(root, appid):
    out(*compat_names(root, appid))


def cmd_ct_list(root, *libs):
    for _, (name, d, label) in sorted(discover_tools(root, libs).items()):
        out(name, d, label)


def cmd_ct_pick(root, want, os_family, *libs):
    """The compatibility tool to set: want is auto, keep, experimental, cachyos, ge or a tool name.
    Prints: name, folder (empty when Steam still has to download it), reason."""
    tools = discover_tools(root, libs)
    current = compat_names(root, '1091500')[0]

    def newest(pattern):
        hits = [v for k, v in tools.items() if re.match(pattern, k)]
        return max(hits, key=lambda v: (vtuple(v[0]) or [0], v[0])) if hits else None

    def cachyos():   # the Steam Linux Runtime build mirrors Valve's environment most closely
        return newest(r'proton-cachyos.*slr') or newest(r'proton-cachyos')

    if want == 'keep':
        return
    def emit(hit, name, reason):
        out(hit[0] if hit else name, hit[1] if hit else '', reason, hit[2] if hit else VALVE_LABELS.get(name, name))

    if want == 'auto':
        if current and (current.lower() in tools or re.fullmatch(r'proton_(experimental|hotfix|\d+)', current)):
            emit(tools.get(current.lower()), current, 'already chosen for this game in Steam')
            return
        hit = cachyos() if os_family == 'cachyos' else None
        if hit:
            emit(hit, '', 'CachyOS\'s own Proton build')
            return
        want = 'experimental'
    if want == 'experimental':
        emit(tools.get('proton_experimental'), 'proton_experimental', 'Valve\'s Proton with the newest fixes')
    elif want == 'cachyos':
        hit = cachyos()
        if not hit:
            die('no proton-cachyos build is installed (sudo pacman -S proton-cachyos-slr)', 3)
        emit(hit, '', 'requested')
    elif want == 'ge':
        hit = newest(r'ge-proton')
        if not hit:
            die('no GE-Proton build is installed (it goes in ~/.local/share/Steam/compatibilitytools.d)', 3)
        emit(hit, '', 'requested')
    else:
        hit = tools.get(want.lower())
        if not hit and not re.fullmatch(r'proton_(experimental|hotfix|\d+)', want):
            die('no compatibility tool named %r is installed; installed: %s' %
                (want, ', '.join(sorted(v[0] for v in tools.values())) or 'none'), 3)
        emit(hit, want, 'requested')


def vdf_index(text):
    """Positions in a KeyValues text: {block path: [after '{', at '}']}, {value path: (start, end, value)}."""
    blocks, values, stack, key = {}, {}, [], None
    for m in TOK.finditer(text):
        q, br, com, bare = m.groups()
        if com is not None:
            continue
        if br == '{':
            stack.append((key or '').lower())
            key = None
            blocks.setdefault(tuple(stack), [m.end(), None])
        elif br == '}':
            if stack:
                b = blocks.get(tuple(stack))
                if b and b[1] is None:
                    b[1] = m.start()
                stack.pop()
            key = None
        else:
            s = q if q is not None else bare
            if key is None:
                key = s
            else:
                values.setdefault(tuple(stack) + (key.lower(),), (m.start(), m.end(), unesc(s)))
                key = None
    return blocks, values


def vdf_insert(text, at, depth, lines):
    """Insert KeyValues lines on the line after position at, indented with tabs like Steam."""
    nl = text.find('\n', at)
    nl = len(text) if nl < 0 else nl
    body = ''.join('\t' * (depth + d) + s + '\n' for d, s in lines)
    return text[:nl + 1] + body + text[nl + 1:]


def cmd_ct_set(root, appid, name):
    """Choose the compatibility tool for one game, as Steam's Properties > Compatibility does."""
    path = os.path.join(root, 'config', 'config.vdf')
    text = read_text(path)
    blocks, values = vdf_index(text)
    entry = MAPPING_PATH + (appid,)
    q = '"%s"' % esc(name)
    if entry in blocks:
        old = values.get(entry + ('name',))
        if old and old[2] == name:
            out('unchanged')
            return
        if old:
            text = text[:old[0]] + q + text[old[1]:]
        else:
            text = vdf_insert(text, blocks[entry][0], len(entry), [(0, '"name"\t\t' + q)])
    else:
        rows = [(0, '"%s"' % appid), (0, '{'), (1, '"name"\t\t' + q), (1, '"config"\t\t""'),
                (1, '"priority"\t\t"250"'), (0, '}')]
        if MAPPING_PATH in blocks:
            text = vdf_insert(text, blocks[MAPPING_PATH][0], len(MAPPING_PATH), rows)
        elif MAPPING_PATH[:-1] in blocks:
            rows = [(0, '"CompatToolMapping"'), (0, '{')] + [(d + 1, s) for d, s in rows] + [(0, '}')]
            text = vdf_insert(text, blocks[MAPPING_PATH[:-1]][0], len(MAPPING_PATH) - 1, rows)
        else:
            die('Steam\'s config.vdf has no InstallConfigStore > Software > Valve > Steam section', 3)
    shutil.copy2(path, path + '.nightcoop-backup-' + time.strftime('%Y%m%d-%H%M%S'))
    write_text(path, text)
    out('written')


def cmd_proton(root, kind, compat, appid, *libs):
    # 1. the Proton that last ran this prefix
    ci = os.path.join(compat, 'config_info') if compat else ''
    if ci and os.path.isfile(ci):
        with open(ci, encoding='utf-8', errors='replace') as fh:
            for line in fh:
                m = re.match(r'\s*(/.+?)/(?:files|dist)/', line)
                for c in translate(m.group(1), root, kind) if m else []:
                    if proton_ok(c):
                        out(c, 'the prefix\'s last launch')
                        return
    # 2. the compatibility tool chosen in Steam
    tools = discover_tools(root, libs)
    name = compat_setting(root, appid)
    if name and name.lower() in tools:
        out(tools[name.lower()][1], 'Steam setting "%s"' % name)
        return
    # 3. best guess: Proton Experimental, then the newest of Valve's releases, then anything else
    valve = sorted((v for k, v in tools.items() if k.startswith('proton_')),
                   key=lambda v: (v[0] == 'proton_experimental', vtuple(v[0]) or [0]), reverse=True)
    order = valve + [v for k, v in sorted(tools.items()) if not k.startswith('proton_')]
    if order:
        out(order[0][1], 'best guess')


def cmd_slr(proton_dir, *libs):
    """_v2-entry-point of the Steam Linux Runtime the Proton build asks for, if any."""
    req = vget(vdf_load(os.path.join(proton_dir, 'toolmanifest.vdf')), 'manifest', 'require_tool_appid')
    if not isinstance(req, str) or not req:
        return
    known = {'1628350': 'SteamLinuxRuntime_sniper', '1391110': 'SteamLinuxRuntime_soldier'}
    for lib in libs:
        inst = vget(vdf_load(os.path.join(lib, 'steamapps', 'appmanifest_%s.acf' % req)), 'AppState', 'installdir')
        for n in [x for x in (inst if isinstance(inst, str) else '', known.get(req, '')) if x]:
            ep = os.path.join(lib, 'steamapps', 'common', n, '_v2-entry-point')
            if os.access(ep, os.X_OK):
                out(ep)
                return


# ---------------------------------------------------- Steam launch options
WDO = re.compile(r'''(?<![\w$])WINEDLLOVERRIDES=("[^"]*"|'[^']*'|[^\s"']*)''')
APPS_PATH = ['userlocalconfigstore', 'software', 'valve', 'steam', 'apps']


def dll_names(spec):
    return [n.strip().lower()[:-4] if n.strip().lower().endswith('.dll') else n.strip().lower() for n in spec.split(',')]


def wdo_modes(s):
    """The WINEDLLOVERRIDES match in a launch option line and {dll: load order} from it."""
    m, modes = WDO.search(s or ''), {}
    for e in m.group(1).strip('"\'').split(';') if m else []:
        names, _, md = e.partition('=')
        for n in dll_names(names):
            if n:
                modes.setdefault(n, md.strip().lower())
    return m, modes


# The words before %command%: VARIABLE=value settings, then wrappers. A quoted value is one word.
LO_WORD = re.compile(r'''(?:[^\s"']+|"[^"]*"|'[^']*')+''')


def lo_prefix(s):
    i = (s or '').find('%command%')
    return [m.group(0) for m in LO_WORD.finditer(s[:i])] if i >= 0 else []


def lo_name(w):
    """A wrapper's program name; nothing for a VARIABLE=value setting."""
    return '' if re.match(r'[A-Za-z_][A-Za-z0-9_]*=', w) else os.path.basename(w.replace('"', '').replace("'", ''))


def lo_uses(s):
    """The wrappers the script manages that a launch option line runs: game-performance,
    mangohud (the wrapper) and MANGOHUD=1 (the variable that turns on MangoHud's layer); and
    gamescope, in which MangoHud's own overlay is not supported."""
    used = []
    for w in lo_prefix(s):
        n = 'MANGOHUD=1' if re.fullmatch(r'''MANGOHUD=(1|"1"|'1')''', w) else lo_name(w)
        if n in ('game-performance', 'mangohud', 'MANGOHUD=1', 'gamescope') and n not in used:
            used.append(n)
    return used


def lo_build(dlls='winmm', args='', wrap=''):
    """The whole launch option line the script writes: the DLL overrides native-first, MANGOHUD=1 and
    game-performance when wished (game-performance right before %command%, CachyOS's order), %command%
    and the game arguments. It replaces what was there."""
    wishes = [w for w in wrap.split(',') if w]
    words = ['WINEDLLOVERRIDES="%s=n,b"' % ','.join(d for d in dlls.split(',') if d)]
    if '+mangohud' in wishes:
        words.append('MANGOHUD=1')
    if '+game-performance' in wishes:
        words.append('game-performance')
    return ' '.join(words + ['%command%'] + args.split())


def lo_state(s, dlls='winmm', args='', wrap=''):
    """ok: the line is the one the script writes (lo_build); broken: the DLL override sits after
    %command% (Steam passes it to the game as an argument); missing: anything else."""
    s = (s or '').strip()
    if ' '.join(s.split()) == lo_build(dlls, args, wrap):
        return 'ok'
    m, _ = wdo_modes(s)
    if m and '%command%' in s and m.start() > s.index('%command%'):
        return 'broken'
    return 'missing'


def lo_merge(s, dlls='winmm', args='', wrap=''):
    """The line to write: the script's own (lo_build). Other variables, wrappers and arguments that
    were there are not kept: the script writes the whole line."""
    return lo_build(dlls, args, wrap)


def lo_files(root):
    files = glob.glob(os.path.join(root, 'userdata', '*', 'config', 'localconfig.vdf'))
    recent = ''
    users = vget(vdf_load(os.path.join(root, 'config', 'loginusers.vdf')), 'users')
    for sid, u in users if isinstance(users, list) else []:
        if isinstance(u, list) and vget(u, 'MostRecent') == '1' and sid.isdigit():
            recent = str(int(sid) - 76561197960265728)
    files.sort(key=lambda f: (f.split(os.sep)[-3] != recent, f))
    return files


def lo_scan(text, appid):
    stack, key = [], None
    apps_open = app_open = lo = None
    for m in TOK.finditer(text):
        q, br, com, bare = m.groups()
        if com is not None:
            continue
        if br == '{':
            stack.append((key or '').lower())
            key = None
            if stack == APPS_PATH and apps_open is None:
                apps_open = m.end()
            if stack == APPS_PATH + [appid] and app_open is None:
                app_open = m.end()
        elif br == '}':
            if stack:
                stack.pop()
            key = None
        else:
            s = q if q is not None else bare
            if key is None:
                key = s
            else:
                if lo is None and stack == APPS_PATH + [appid] and key.lower() == 'launchoptions':
                    lo = (m.start(), m.end(), unesc(s))
                key = None
    return apps_open, app_open, lo


def read_text(path):
    with open(path, encoding='utf-8', errors='surrogateescape') as fh:
        return fh.read()


def put(path, data):
    """Replace a file of Steam's or of the prefix: with a power cut it is the old one or the new one, never empty or half."""
    tmp = path + '.nightcoop-tmp'
    with open(tmp, 'wb') as fh:
        fh.write(data)
        fh.flush()
        os.fsync(fh.fileno())
    shutil.copymode(path, tmp)
    os.replace(tmp, path)


def write_text(path, text):
    put(path, text.encode('utf-8', 'surrogateescape'))


def cmd_lo_status(root, appid, dlls='winmm', args='', wrap=''):
    """state of the full wish (dlls, args and wrappers), current line, state of the winmm override alone."""
    files = lo_files(root)
    if not files:
        out('nofile', '', 'nofile')
        return
    lo = lo_scan(read_text(files[0]), appid)[2]
    cur = lo[2] if lo else ''
    out(lo_state(cur, dlls, args, wrap), cur, lo_state(cur))


def cmd_lo_merge(s, dlls='winmm', args='', wrap=''):
    out(lo_state(s, dlls, args, wrap), lo_merge(s, dlls, args, wrap))


def cmd_lo_uses(s):
    print(' '.join(lo_uses(s)))


def cmd_lo_set(root, appid, dlls='winmm', args='', wrap=''):
    for f in lo_files(root):
        text = read_text(f)
        apps_open, app_open, lo = lo_scan(text, appid)
        cur = lo[2] if lo else ''
        if lo_state(cur, dlls, args, wrap) == 'ok':
            out(f, 'already set')
            continue
        new = lo_merge(cur, dlls, args, wrap)
        if lo:
            text = text[:lo[0]] + '"' + esc(new) + '"' + text[lo[1]:]
        else:
            at = app_open if app_open is not None else apps_open
            if at is None:
                out(f, 'skipped (no apps section)')
                continue
            nl = text.find('\n', at)
            nl = len(text) if nl < 0 else nl
            indent = re.match(r'[ \t]*', text[nl + 1:]).group(0) or '\t'
            if app_open is not None:
                block = indent + '"LaunchOptions"\t\t"' + esc(new) + '"\n'
            else:
                block = (indent + '"' + appid + '"\n' + indent + '{\n' + indent + '\t"LaunchOptions"\t\t"' +
                         esc(new) + '"\n' + indent + '}\n')
            text = text[:nl + 1] + block + text[nl + 1:]
        shutil.copy2(f, f + '.nightcoop-backup-' + time.strftime('%Y%m%d-%H%M%S'))
        write_text(f, text)
        out(f, new)


# ------------------------------------------------------ NightCoop releases
def cmd_pick(path, gamevers, site, local_sha=''):
    try:
        with open(path, encoding='utf-8') as fh:
            d = json.load(fh)
        allrels = [r for r in d.get('releases', []) if isinstance(r, dict) and r.get('version')]
    except (OSError, ValueError, AttributeError) as e:
        out('error', str(e).replace('\n', ' '))
        return
    gvs = {norm_game(g) for g in gamevers.split(',') if g.strip()}

    def games(x):
        g = x.get('game') or []
        return [g] if isinstance(g, str) else [str(i) for i in g]

    def fits(x):
        return any(norm_game(g) in gvs for g in games(x))

    def mods(r):
        return [f for f in r.get('files') or [] if isinstance(f, dict) and f.get('url') and f.get('kind', 'mod') == 'mod']

    def url_of(f):
        u = str(f['url'])
        return u if re.match(r'^[a-z]+://', u) else site.rstrip('/') + '/' + u.lstrip('/')

    def emit(status, r, f):
        f = f or {}
        fits_file = fits(f) or (not games(f) and fits(r))
        out(status, r.get('version'), url_of(f) if f.get('url') else '', f.get('sha256', ''),
            ','.join(games(f) or games(r)), r.get('protocol', ''), f.get('red4ext', ''),
            1 if fits_file else 0, 1 if r.get('yanked') else 0)

    if local_sha:
        for r in allrels:
            for f in mods(r):
                if str(f.get('sha256', '')).lower() == local_sha.lower():
                    emit('match', r, f)
                    return
    rels = [r for r in allrels if not r.get('yanked')]
    if not rels:
        out('none')
        return
    pick = next((r for r in rels if fits(r) or any(fits(f) for f in mods(r))), rels[0])
    ms = mods(pick)
    f = next((x for x in ms if fits(x)), None) or next((x for x in ms if not games(x)), None) or (ms[0] if ms else None)
    emit('ok', pick, f)


# ------------------------------------------------------------ Wine registry
def reg_header(key):
    return '[' + key.replace('\\', '\\\\') + ']'


def reg_load(path):
    with open(path, 'rb') as fh:
        return fh.read().decode('latin-1').split('\n')


def reg_save(path, lines):
    put(path, '\n'.join(lines).encode('latin-1'))


def reg_find(lines, key, name):
    hdr = reg_header(key).lower()
    for i, line in enumerate(lines):
        low = line.lower()
        if low.startswith(hdr) and (len(low) == len(hdr) or low[len(hdr)] in ' \t'):
            j = i + 1
            while j < len(lines) and not lines[j].startswith('['):
                j += 1
            pre = '"' + name.lower() + '"='
            k = next((x for x in range(i + 1, j) if lines[x].lower().startswith(pre)), None)
            return i, j, k
    return None, None, None


def reg_quote(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'


def cmd_reg_get(path, key, name):
    try:
        lines = reg_load(path)
    except OSError:
        sys.exit(1)
    _, _, k = reg_find(lines, key, name)
    if k is None:
        sys.exit(1)
    v = lines[k].split('=', 1)[1]
    if v.startswith('"') and v.endswith('"'):
        v = re.sub(r'\\(.)', r'\1', v[1:-1])
    out(v)


def cmd_reg_set(path, key, name, value):
    lines = reg_load(path)
    i, j, k = reg_find(lines, key, name)
    entry = reg_quote(name) + '=' + reg_quote(value)
    if k is not None:
        lines[k] = entry
    elif i is not None:
        at = i + 1
        while at < j and lines[at].startswith('#'):
            at += 1
        lines.insert(at, entry)
    else:
        while lines and lines[-1] == '':
            lines.pop()
        now = int(time.time())
        lines += ['', '%s %d' % (reg_header(key), now), '#time=%x' % ((now + 11644473600) * 10000000), entry, '']
    reg_save(path, lines)


def cmd_reg_del(path, key, name):
    lines = reg_load(path)
    _, _, k = reg_find(lines, key, name)
    if k is not None:
        del lines[k]
        reg_save(path, lines)


def cmd_wsrv(pfx):
    """PIDs of wineserver processes serving this prefix."""
    target = os.path.realpath(pfx)
    for pid in filter(str.isdigit, os.listdir('/proc')):
        try:
            with open('/proc/%s/comm' % pid) as fh:
                if fh.read().strip() != 'wineserver':
                    continue
            with open('/proc/%s/environ' % pid, 'rb') as fh:
                env = fh.read().split(b'\0')
        except OSError:
            continue
        for e in env:
            if e.startswith(b'WINEPREFIX=') and os.path.realpath(e[11:].decode(errors='replace')) == target:
                print(pid)


# ---------------------------------------------------- archives and folders
def cmd_unzip(zpath, dest):
    try:
        z = zipfile.ZipFile(zpath)
    except (zipfile.BadZipFile, OSError) as e:
        die('not a usable zip archive: %s (%s)' % (zpath, e))
    with z:
        for info in z.infolist():
            name = info.filename.replace('\\', '/')
            parts = [p for p in name.split('/') if p not in ('', '.')]
            if name.startswith('/') or re.match(r'^[A-Za-z]:', name) or '..' in parts:
                die('refusing unsafe path in archive: ' + info.filename)
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                die('refusing symbolic link in archive: ' + info.filename)
            if not parts:
                continue
            target = os.path.join(dest, *parts)
            if name.endswith('/'):
                os.makedirs(target, exist_ok=True)
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            try:
                with z.open(info) as src, open(target, 'wb') as dst:
                    shutil.copyfileobj(src, dst)
            except (RuntimeError, zipfile.BadZipFile, NotImplementedError) as e:
                die('cannot extract %s: %s' % (info.filename, e))
            t = time.mktime(info.date_time + (0, 0, -1))
            os.utime(target, (t, t))


def cmd_zipsize(zpath):
    """The bytes a zip archive unpacks to (0 when it cannot be read: the unpacking says why)."""
    try:
        with zipfile.ZipFile(zpath) as z:
            out(sum(i.file_size for i in z.infolist()))
    except (zipfile.BadZipFile, OSError):
        out(0)


def cmd_ncroot(top):
    """Folder that holds red4ext/plugins/<name>/NightCoop.dll, plus that path."""
    best = None
    for dp, _, fns in os.walk(top):
        for fn in fns:
            if fn.lower() != 'nightcoop.dll':
                continue
            parts = os.path.relpath(os.path.join(dp, fn), top).split(os.sep)
            low = [p.lower() for p in parts]
            if len(low) >= 4 and low[-3] == 'plugins' and low[-4] == 'red4ext':
                cand = (len(parts), os.path.normpath(os.path.join(top, *parts[:-4])), '/'.join(parts[-4:]))
                best = min(best, cand) if best else cand
    if not best:
        sys.exit(1)
    out(best[1], best[2])


def ci_resolve(top, rel):
    cur = top
    for comp in [c for c in rel.replace('\\', '/').split('/') if c]:
        try:
            names = os.listdir(cur)
        except OSError:
            return None
        if comp not in names:
            alt = sorted(n for n in names if n.lower() == comp.lower())
            if not alt:
                return None
            comp = alt[0]
        cur = os.path.join(cur, comp)
    return cur


def cmd_findci(top, rel):
    p = ci_resolve(top, rel)
    if not p or not os.path.lexists(p):
        sys.exit(1)
    out(p)


def cmd_redmods(game):
    """How many REDmod mods the game folder has: folders in mods/ with an info.json."""
    top, n = ci_resolve(game, 'mods'), 0
    if top and os.path.isdir(top):
        for d in os.listdir(top):
            p = os.path.join(top, d)
            if os.path.isdir(p) and any(f.lower() == 'info.json' for f in os.listdir(p)):
                n += 1
    out(n)


def cmd_rmci(top, *rels):
    for rel in rels:
        p = ci_resolve(top, rel)
        if p and os.path.isfile(p):
            os.remove(p)


def tree_map(src_top, dst_top):
    """(source, destination-relative) pairs; existing folder and file names win on case."""
    cache, res = {}, []

    def names(d):
        if d not in cache:
            try:
                cache[d] = os.listdir(d)
            except OSError:
                cache[d] = []
        return cache[d]

    for dp, dns, fns in os.walk(src_top):
        dns.sort()
        for fn in sorted(fns):
            src = os.path.join(dp, fn)
            cur, mapped = dst_top, []
            for comp in os.path.relpath(src, src_top).split(os.sep):
                ns = names(cur)
                if comp not in ns:
                    alt = sorted(n for n in ns if n.lower() == comp.lower())
                    comp = alt[0] if alt else comp
                mapped.append(comp)
                cur = os.path.join(cur, comp)
            rel = '/'.join(mapped)
            if '\t' in rel or '\n' in rel:
                die('unsupported character in file name: %r' % rel)
            res.append((src, rel))
    return res


def cmd_merge(src_top, dst_top):
    """src_top's files into dst_top: hard links where the two share a file system (the working folder), so
    the stage holds no second copy of the mods, copies otherwise. A file there before is replaced, never
    written through, as it may itself be a link to another mod's unpacked file."""
    for src, rel in tree_map(src_top, dst_top):
        dst = os.path.join(dst_top, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if os.path.islink(dst) or os.path.isfile(dst):
            os.remove(dst)
        try:
            os.link(src, dst, follow_symlinks=False)
        except OSError:
            shutil.copy2(src, dst)


def read_manifest(path):
    ents = []
    if path and os.path.isfile(path):
        with open(path, encoding='utf-8', errors='surrogateescape') as fh:
            for line in fh:
                line = line.rstrip('\n')
                if line and not line.startswith('#'):
                    st, _, rel = line.partition('\t')
                    ents.append((st, rel))
    return ents


# What NightCoop's own update guide says to keep when replacing its plugin folder.
PLUGIN_KEEP_FILES = ('servers.txt', 'hub.txt')
PLUGIN_KEEP_DIRS = ('logs',)


OTHERS = set()   # what tree_stale found of mods this script did not install
HALF = '.nightcoop-tmp'   # a file while it is copied: renamed into place at the end, so that a cut-off copy never stands in for it


def keep_match(rel, keeps):
    """rel (lower case) is kept: a file, a folder ("x/"), or a file right in a folder ("x/*")."""
    for k in keeps:
        if k.endswith('/*'):
            if rel.startswith(k[:-1]) and '/' not in rel[len(k) - 1:]:
                return True
        elif rel == k or (k.endswith('/') and rel.startswith(k)):
            return True
    return False


def tree_stale(mapping, game, prev, protect, refresh=''):
    """Files to remove: those the previous installs (prev: their manifests, one a line) put in place that the new archive no
    longer has, and everything else in the plugin folder (refresh) apart from the user's
    servers.txt, hub.txt and logs, so that no file of an older build stays behind.
    A protected path ending in "/" protects everything below it. "clean:<path>" entries name
    the places of other mods (a folder "x/", or files "x/pattern"): what they hold goes too,
    but for "keep:<path>" entries (keep_match), so that only this install's mods stay.
    "drop:<path>" names a folder of NightCoop's that the install leaves out: what it holds goes."""
    cleans = [p[6:].lower() for p in protect if p.startswith('clean:')]
    keeps = [p[5:].lower() for p in protect if p.startswith('keep:')]
    drops = [p[5:] for p in protect if p.startswith('drop:')]
    protect = [p for p in protect if not p.startswith(('clean:', 'keep:', 'drop:'))]
    current = {rel.lower() for _, rel in mapping} | {p.lower() for p in protect if not p.endswith('/')}
    entries = [e for path in prev.split('\n') for e in read_manifest(path)]
    current |= {rel.lower() + HALF for _, rel in mapping + entries}   # cmd_tree_sweep removes these
    folders = tuple(p.lower() for p in protect if p.endswith('/'))
    stale = []

    def add(p):
        r = os.path.relpath(p, game).replace(os.sep, '/')
        if (os.path.isfile(p) or os.path.islink(p)) and r.lower() not in current \
                and not r.lower().startswith(folders) and r not in stale:
            stale.append(r)

    for st, rel in entries:
        if st in ('added', 'replaced', 'same'):
            p = ci_resolve(game, rel)
            if p:
                add(p)
    for top in [ci_resolve(game, x) for x in [refresh] + drops if x]:
        if not top or not os.path.isdir(top) or os.path.islink(top):
            continue
        for dp, dns, fns in os.walk(top):
            dns[:] = sorted(d for d in dns if d.lower() not in PLUGIN_KEEP_DIRS)
            for fn in sorted(fns):
                if fn.lower() not in PLUGIN_KEEP_FILES:
                    add(os.path.join(dp, fn))

    def other(p):
        if not keep_match(os.path.relpath(p, game).replace(os.sep, '/').lower(), keeps):
            n = len(stale)
            add(p)
            OTHERS.update(stale[n:])

    for c in cleans:   # the other mods: what their places hold that this install does not put in place
        d, _, pat = c.rstrip('/').rpartition('/') if not c.endswith('/') else (c.rstrip('/'), '', '')
        top = ci_resolve(game, d) if d else None
        if not top or not os.path.isdir(top) or os.path.islink(top):
            continue
        if pat:
            for fn in sorted(os.listdir(top)):
                if fnmatch.fnmatchcase(fn.lower(), pat):
                    other(os.path.join(top, fn))
            continue
        for dp, dns, fns in os.walk(top):
            dns.sort()
            for fn in sorted(fns):
                other(os.path.join(dp, fn))
    return stale


def plan(stage, game, prev, protect, refresh='', force=False):
    """Entries: added, replaced, same (already identical: left alone unless force) and
    removed (stale), plus the folders to create."""
    mapping = tree_map(stage, game)
    stale = tree_stale(mapping, game, prev, protect, refresh)
    mk, ents = [], []
    for src, rel in mapping:
        parts = rel.split('/')
        for i in range(1, len(parts)):
            d = '/'.join(parts[:i])
            full = os.path.join(game, d)
            if not os.path.isdir(full):
                if os.path.lexists(full):
                    die('a file is in the way of the folder ' + d)
                if d not in mk:
                    mk.append(d)
        dst = os.path.join(game, rel)
        if os.path.isdir(dst) and not os.path.islink(dst):
            die('a folder is in the way of ' + rel)
        if not os.path.lexists(dst):
            st = 'added'
        elif not force and os.path.isfile(dst) and not os.path.islink(dst) and filecmp.cmp(src, dst, shallow=False):
            st = 'same'
        else:
            st = 'replaced'
        ents.append((st, rel))
    ents += [('removed', rel) for rel in stale]
    return mapping, mk, ents


STATES = ('added', 'replaced', 'removed', 'same')


def cmd_tree_plan(stage, game, prev, refresh, force, *protect):
    """The number of files of each state; the bytes the game folder grows by, at most, while they are copied, and those of
    the backup; then the files that go."""
    mapping, _, ents = plan(stage, game, prev, protect, refresh, force == '1')
    new, had = {rel: os.path.getsize(src) for src, rel in mapping}, {}
    for st, rel in ents:
        if st in ('replaced', 'removed'):
            had[rel] = os.lstat(os.path.join(game, rel)).st_size
    copied = [rel for st, rel in ents if st in ('added', 'replaced')]
    grow = sum(max(new[rel] - had.get(rel, 0), 0) for rel in copied) + max([new[rel] for rel in copied] or [0])
    out(*[sum(1 for e in ents if e[0] == s) for s in STATES] + [grow, sum(had.values())])
    for st, rel in ents:
        if st == 'removed':
            out('other' if rel in OTHERS else 'stale', rel)


def flush(path):
    """What was written to the drive of this path is on it before the next step. Without that, a power cut can leave what came
    later whole and what came earlier empty."""
    import subprocess
    try:
        done = subprocess.run(['sync', '-f', path], stderr=subprocess.DEVNULL).returncode == 0
    except OSError:
        done = False
    if not done:
        os.sync()


def cmd_tree_sweep(game, prev, *more):
    """Remove what installs that were cut off (prev: their manifests, one a line) left half copied."""
    for rel in {rel for path in prev.split('\n') for st, rel in read_manifest(path) if st != 'mkdir'} | set(more):
        if os.path.isfile(os.path.join(game, rel) + HALF):
            os.remove(os.path.join(game, rel) + HALF)


def cmd_tree_apply(stage, game, bgame, manifest, prev, refresh, force, *protect):
    cmd_tree_sweep(game, prev, *[rel for _, rel in tree_map(stage, game)])
    mapping, mk, ents = plan(stage, game, prev, protect, refresh, force == '1')
    for st, rel in ents:                      # 1. back up everything that will change
        if st in ('replaced', 'removed'):
            b = os.path.join(bgame, rel)
            os.makedirs(os.path.dirname(b), exist_ok=True)
            shutil.copy2(os.path.join(game, rel), b, follow_symlinks=False)
    flush(os.path.dirname(manifest))          # the copies first: restore goes by the manifest, and would put empty ones back
    with open(manifest + HALF, 'w', encoding='utf-8', errors='surrogateescape') as fh:   # 2. record it
        # v2 adds "same": a file that already matched, left alone and not backed up
        fh.write('# nightcoop-install manifest v2; paths are relative to the game folder\n')
        fh.writelines('mkdir\t%s\n' % d for d in mk)
        fh.writelines('%s\t%s\n' % e for e in ents)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(manifest + HALF, manifest)
    flush(manifest)                           # then that: the game can be on another drive, which writes sooner
    same = {rel for st, rel in ents if st == 'same'}
    for src, rel in mapping:                  # 3. change it
        if rel in same:
            continue
        dst = os.path.join(game, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        try:
            shutil.copy2(src, dst + HALF)
            os.replace(dst + HALF, dst)
        except BaseException:
            if os.path.lexists(dst + HALF):
                os.remove(dst + HALF)
            raise
    for st, rel in ents:
        if st == 'removed':
            os.remove(os.path.join(game, rel))
            d = os.path.dirname(rel)
            while d:   # folders the removal left empty go too; restore makes them again
                try:
                    os.rmdir(os.path.join(game, d))
                except OSError:
                    break
                d = os.path.dirname(d)
    out(*[sum(1 for e in ents if e[0] == s) for s in STATES])


def cmd_tree_restore(manifest, bgame, game):
    ents, missing = read_manifest(manifest), 0
    for st, rel in reversed(ents):
        dst = os.path.join(game, rel)
        if st != 'mkdir' and os.path.isfile(dst + HALF):   # left by an install that was cut off
            os.remove(dst + HALF)
        if st == 'added':
            if os.path.islink(dst) or os.path.isfile(dst):
                os.remove(dst)
        elif st in ('replaced', 'removed'):
            b = os.path.join(bgame, rel)
            if not os.path.lexists(b):
                missing += 1
                continue
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if os.path.islink(dst) or os.path.isfile(dst):
                os.remove(dst)
            shutil.copy2(b, dst, follow_symlinks=False)
    left = []
    for st, rel in reversed(ents):
        if st == 'mkdir':
            try:
                os.rmdir(os.path.join(game, rel))
            except OSError:
                if os.path.isdir(os.path.join(game, rel)):
                    left.append(rel)
    # report only the top-most folders that had to stay
    left = [d for d in left if not any(d != o and d.startswith(o + '/') for o in left)]
    out(missing, ' '.join(sorted(left)))


# Folders that hold one folder per mod; the deepest that fits wins, so a Cyber Engine Tweaks
# mod (bin/x64/plugins/cyber_engine_tweaks/mods/<mod>) is not taken for part of CET itself.
MOD_CONTAINERS = ('bin/x64/plugins/cyber_engine_tweaks/mods', 'bin/x64/plugins/cyber_engine_tweaks',
                  'bin/x64/plugins', 'red4ext/plugins', 'r6/scripts', 'r6/tweaks', 'mods')
GAME_TOPS = ('archive', 'bin', 'engine', 'mods', 'r6', 'red4ext')


def cmd_roots(top):
    """What a mod archive owns in the game folder: its own folder in a folder of mods (see
    MOD_CONTAINERS), and each file it puts anywhere else."""
    roots = []
    for _, rel in tree_map(top, top):
        low, r = rel.lower(), rel
        for c in MOD_CONTAINERS:
            if low.startswith(c + '/'):
                rest = rel[len(c) + 1:].split('/')
                if len(rest) > 1:
                    r = rel[:len(c) + 1] + rest[0] + '/'
                break
        if r not in roots:
            roots.append(r)
    for r in roots:
        out(r)


# An archive with no game folders may hold only archive/pc/mod's files, as mod managers take it;
# besides them it may hold notes and pictures, nothing else.
BARE_EXTS = ('.archive', '.xl')
NOTE_EXTS = ('', '.txt', '.md', '.pdf', '.png', '.jpg', '.jpeg', '.webp', '.gif', '.url', '.html', '.htm')   # '': LICENSE, README


def bare_files(top):
    """The .archive and .xl files of an unpacked archive with no game folders, when they lie at its
    root or in one folder below it, all in the same folder, and nothing else is there but notes. A
    fomod installer, files in several folders (versions to choose from) or another kind of file
    (a script, whose place cannot be told): none."""
    found = []
    for dp, dns, fns in os.walk(top):
        rel = os.path.relpath(dp, top)
        if 'fomod' in (n.lower() for n in dns + [os.path.basename(dp)]):
            return []
        dns[:] = [n for n in dns if n.lower() != '__macosx']
        for fn in fns:
            ext = os.path.splitext(fn)[1].lower()
            if ext in BARE_EXTS:
                found.append((rel, os.path.join(dp, fn)))
            elif ext not in NOTE_EXTS:
                return []
    if not found or len({r for r, _ in found}) > 1 or found[0][0].count(os.sep) > 0:
        return []
    return sorted(p for _, p in found)


def cmd_split_roots(addons, *entries):
    """The roots of each component (entries "component<TAB>root"), with a folder that more than one
    component puts files in replaced, for each of them, by its own files there (from <addons>/
    <component>.files, its unpacked game folders), so that keeping one does not keep the others'."""
    owners = {}
    for e in entries:
        c, r = e.split('\t', 1)
        if r.endswith('/'):
            owners.setdefault(r.lower(), set()).add(c)
    for e in entries:
        c, r = e.split('\t', 1)
        top = os.path.join(addons, c + '.files', r)
        if len(owners.get(r.lower(), ())) < 2 or not os.path.isdir(top):
            out(e)
            continue
        for dp, dns, fns in os.walk(top):
            dns.sort()
            for fn in sorted(fns):
                out(c + '\t' + r + os.path.relpath(os.path.join(dp, fn), top).replace(os.sep, '/'))


def cmd_modroot(top):
    """The folder in an unpacked mod archive that holds the game folders (r6, archive, bin,
    red4ext, engine, mods): the archive root, or a folder at most two levels below it. With none,
    an archive of bare .archive and .xl files (see bare_files) is moved into a new folder's
    archive/pc/mod, and that folder is the root."""
    level = [top]
    for _ in range(3):
        for d in level:
            if any(n.lower() in GAME_TOPS and os.path.isdir(os.path.join(d, n)) for n in os.listdir(d)):
                out(d)
                return
        level = [os.path.join(d, n) for d in level for n in sorted(os.listdir(d))
                 if os.path.isdir(os.path.join(d, n)) and n.lower() not in ('fomod', '__macosx')]
    bare = bare_files(top)
    if bare:
        root = os.path.join(top, '.bare-files')
        os.makedirs(os.path.join(root, 'archive', 'pc', 'mod'), exist_ok=True)
        for p in bare:
            os.replace(p, os.path.join(root, 'archive', 'pc', 'mod', os.path.basename(p)))
        out(root)
        return
    die('no game folders (r6, archive, bin, red4ext, engine, mods) or .archive files in the archive')


# How Nexus Mods names a download: <file name>-<mod id>-<version>-<upload time>.<ext> until 2026
# (the version's dots as dashes), <file name> <mod id> <version> <YYYY-MM-DDTHH-MMZ> <file key>.<ext>
# since. A browser adds " (1)" to a second copy.
NEXUS_NAMES = (
    (r'^(?P<name>.+)[ _]%s[ _](?P<ver>.+?)[ _](?P<iso>\d{4}-\d\d-\d\dT\d\d-\d\dZ)[ _][A-Za-z0-9]+(?: \(\d+\))?\.(?:zip|7z|rar)$', True),
    (r'^(?P<name>.+)-%s-(?P<ver>[vV]?[0-9][0-9a-zA-Z-]*?)(?:-(?P<ts>[0-9]{9,11}))?(?: \(\d+\))?\.(?:zip|7z|rar)$', False),
)


def nexus_name(fn, mod_id):
    """(file name, version, upload time) of a Nexus download of the mod, or None."""
    for pat, iso in NEXUS_NAMES:
        m = re.match(pat % re.escape(mod_id), fn, re.I)
        if m:
            ver = m.group('ver') if iso else m.group('ver').replace('-', '.')
            if ver[:1] in 'vV' and ver[1:2].isdigit():
                ver = ver[1:]
            t = calendar.timegm(time.strptime(m.group('iso'), '%Y-%m-%dT%H-%MZ')) if iso else int(m.group('ts') or 0)
            return m.group('name'), ver, t
    return None


def until_of(s):
    """(patch, seconds) from "2.51=2027-03-01T11:00Z": a game patch a newer one replaced, and when that one
    came out (UTC); ('', 0) for "-"."""
    if not s or s == '-':
        return '', 0
    patch, _, when = s.partition('=')
    return patch, calendar.timegm(time.strptime(when, '%Y-%m-%dT%H:%MZ'))


def nexus_rank(entries, mod_id, prefer, avoid, minver, until=('', 0)):
    """The files of a Nexus mod among entries, each (file name, path, mtime), best first, as
    [(path, version, "preferred" or "other", (preferred, upload time))]. A file whose name has
    <prefer> in it (e.g. "light") comes first, then the newest; "+word" means only such files count
    (a mod with several files that go together, each its own component). A file with one of the
    comma-separated <avoid> words in its name, or older than <minver>, is never listed: when there
    is nothing else, the newest such is, as (path, version, "avoided" or "old", None); "~word" is
    never named (another component takes it). In the words "_" stands for a space. Each upload is
    listed once, or once per size here, as one copy may have been cut off. "-" means no word or
    version. "+@<upload time>" keeps only that upload, for a mod whose files share one name.
    until: (patch, time) for a game patch a newer one replaced, and when that one came out; a file
    uploaded after it is left out, as a build for the newer patch, unless the rule takes only files
    named for the patch ("+(2.51)", for a mod that uploads a file per patch)."""
    pin = prefer.lstrip('+')[1:] if prefer.lstrip('+').startswith('@') else ''
    if pin:
        prefer = '+'
    need = prefer.startswith('+')
    prefer = '' if prefer in ('-', '+') else prefer.lstrip('+').lower().replace('_', ' ')
    patch, cut = until
    named = need and patch and re.search(r'(?<![\d.])%s(?!\.?\d)' % re.escape(patch), prefer)   # "(2.5)", not "(2.51)"
    avoid = [] if avoid == '-' else [w.replace('_', ' ') for w in avoid.lower().split(',') if w]
    quiet = [w[1:] for w in avoid if w.startswith('~')]
    avoid = [w for w in avoid if not w.startswith('~')]
    found, shunned, old = [], [], []
    for n, p, mtime in entries:
        got = nexus_name(n, mod_id)
        if not got:
            continue
        name, ver, t = got
        if pin and str(t) != pin:
            continue
        if cut and t > cut and not named:   # made after the newer patch came out: a build for it
            continue
        low = name.lower().replace('_', ' ')
        if (need and prefer not in low) or any(w in low for w in quiet):
            continue
        key = (t, mtime, p, ver, low)
        if any(w in low for w in avoid):
            shunned.append(key)
        elif minver != '-' and vcmp(ver, minver) < 0:
            old.append(key)
        else:
            found.append((1 if prefer and prefer in low else 0,) + key)
    ranked, seen = [], set()
    for fav, t, mtime, p, ver, low in sorted(found, reverse=True):
        upload = (t, ver, low, os.path.getsize(p) if mtime else 0)   # no time: a file on Nexus Mods, not here
        if upload not in seen:
            seen.add(upload)
            ranked.append((p, ver, 'preferred' if fav or not prefer else 'other', (fav, t)))
    if not found:
        for kind, keys in (('avoided', shunned), ('old', old)):
            if keys:
                _, _, p, ver, _ = max(keys)
                ranked.append((p, ver, kind, None))
    return ranked


def nexus_local(mod_id, dirs):
    """(file name, path, mtime) of each file in the folders named as a Nexus download of the mod."""
    entries = []
    for d in dirs:
        try:
            names = os.listdir(d)
        except OSError:
            continue
        for n in names:
            p = os.path.join(d, n)
            if nexus_name(n, mod_id) and os.path.isfile(p):
                entries.append((n, p, os.path.getmtime(p)))
    return entries


def cmd_nexus_find(mod_id, prefer, avoid, minver, until, *dirs):
    """The downloads of a Nexus mod in the given folders (see NEXUS_NAMES), ranked by nexus_rank,
    one per line: path, version, and "preferred", "other", "avoided" or "old"."""
    for p, ver, kind, _ in nexus_rank(nexus_local(mod_id, dirs), mod_id, prefer, avoid, minver, until_of(until)):
        out(p, ver, kind)


# ---------------------------------------------------------- Nexus Mods API
# With the player's own API key, the files of the Nexus mods come from Nexus Mods: the file
# lists of every account, the download links of Premium accounts only (Nexus Mods gives others
# none through its API). The key comes in the environment (NIGHTCOOP_NEXUS_KEY), never on a
# command line, and nothing of it or of the account is printed or written anywhere.
NEXUS_GAME = 'cyberpunk2077'
NEXUS_CURRENT = ('MAIN', 'UPDATE', 'OPTIONAL', 'MISCELLANEOUS')   # not OLD_VERSION, ARCHIVED or DELETED
NEXUS_FORMER = ('OLD_VERSION', 'ARCHIVED')   # for a patch a newer one replaced, when its file moved there
NEXUS_HOSTS = ('.nexusmods.com', '.nexus-cdn.com')   # where its download links point
NEXUS_KEEP = ('file_id', 'name', 'file_name', 'version', 'category_name', 'size_in_bytes', 'uploaded_timestamp',
              'external_virus_scan_url')   # its address holds the upload's SHA-256, for files md5_search does not know


class NexusError(Exception):
    def __init__(self, msg, code=0, stop=False):
        Exception.__init__(self, msg)
        self.code, self.stop = code, stop   # stop: no more requests this run (a rejected key, the hourly limit)


def nexus_get(base, appver, path, tries=3):
    """What the API answers (JSON) for path, under its v1; transient failures are retried."""
    import urllib.error, urllib.request
    url = base.rstrip('/') + '/v1/' + path
    headers = {'apikey': os.environ.get('NIGHTCOOP_NEXUS_KEY', ''), 'Application-Name': 'nightcoop-linux',
               'Application-Version': appver, 'User-Agent': 'nightcoop-linux/%s' % appver, 'Accept': 'application/json'}
    why, code = 'no answer', 0
    for n in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30) as r:
                return json.loads(r.read().decode('utf-8'))
        except urllib.error.HTTPError as e:
            if e.code == 401:
                raise NexusError('Nexus Mods does not accept the API key (401); make a new one at '
                                 'https://next.nexusmods.com/settings/api-keys', 401, True)
            if e.code == 429:
                reset = e.headers.get('X-RL-Hourly-Reset', '')
                raise NexusError('the hourly limit of Nexus Mods API requests is reached%s' % (
                    ' (it resets at %s)' % reset if reset else ''), 429, True)
            if e.code < 500:
                raise NexusError({403: 'Nexus Mods refused the request (403)', 404: 'not on Nexus Mods (404)'}.get(
                    e.code, 'Nexus Mods answered %d' % e.code), e.code)
            why, code = 'Nexus Mods answered %d, a fault on its side (run the script again later)' % e.code, e.code
        except urllib.error.URLError as e:
            if isinstance(e.reason, FileNotFoundError):   # a file:// answer that is not there (the test suite)
                raise NexusError('not on Nexus Mods (404)', 404)
            why = 'could not reach Nexus Mods (%s)' % e.reason
        except (OSError, ValueError) as e:   # a timeout, an answer cut off, or one that is not JSON
            why = 'Nexus Mods gave no usable answer (%s)' % (e.__class__.__name__ if not str(e) else e)
        if n + 1 < tries:
            time.sleep(2 * (n + 1))
    raise NexusError(why, code)


def cmd_nexus_validate(base, appver):
    """Whether the API key is a Premium account's: "premium", "free", or "error" and why."""
    try:
        d = nexus_get(base, appver, 'users/validate.json')
    except NexusError as e:
        out('error', 'Nexus Mods did not answer as its API does (404)' if e.code == 404 else str(e))
        return
    if not isinstance(d, dict):
        out('error', 'Nexus Mods gave no usable answer')
    else:
        out('premium' if d.get('is_premium') or d.get('is_premium?') else 'free', '')


def nexus_list_path(d, mod_id):
    return os.path.join(d, '%s.files.json' % mod_id)


def cmd_nexus_sync(base, appver, cache, work, *ids):
    """Brings the file lists of the mods up to date: a list in cache is kept unless the mod's files
    changed since it was fetched (one request, updated.json, says which); other lists are fetched,
    four at a time, into work. Prints the status ("ok", or "stop" when the API stopped answering),
    how many lists were fetched, kept and not fetched, and the first failure."""
    from concurrent.futures import ThreadPoolExecutor
    ids = sorted(set(ids), key=int)
    os.makedirs(work, exist_ok=True)
    have = {}
    for i in ids:
        try:
            with open(nexus_list_path(cache, i), encoding='utf-8') as fh:
                files = json.load(fh).get('files') or []
            if all(k in files[0] for k in NEXUS_KEEP) if files else True:   # else an older version's list
                have[i] = os.path.getmtime(nexus_list_path(cache, i))
        except (OSError, ValueError, AttributeError, TypeError, IndexError):
            pass
    stale = [i for i in ids if i not in have]
    if have:   # the smallest period that covers the oldest list; older than a month: fetch them all
        age = time.time() - min(have.values())
        period = next((p for p, s in (('1d', 86400), ('1w', 604800), ('1m', 2419200)) if age < s - 3600), None)
        if not period:
            stale = ids
        else:
            try:
                changed = {str(e.get('mod_id')): max(e.get('latest_file_update') or 0, e.get('latest_mod_activity') or 0)
                           for e in nexus_get(base, appver, 'games/%s/mods/updated.json?period=%s' % (NEXUS_GAME, period))
                           if isinstance(e, dict)}
            except (NexusError, TypeError) as e:   # the lists at hand serve this run
                if getattr(e, 'stop', False):
                    out('stop', 0, len(have), len(stale), str(e))
                    return
                changed = {}
            # changed after (or within the hour before) it was fetched: the clocks may differ a little
            stale += [i for i in have if changed.get(i, 0) > have[i] - 3600]
    failures = []

    def fetch(i):
        if len(failures) >= 3 or any(e.stop for e in failures):   # Nexus Mods is not answering: no more tries
            return NexusError('not fetched')
        try:
            d = nexus_get(base, appver, 'games/%s/mods/%s/files.json' % (NEXUS_GAME, i))
            lst = {'files': [{k: f.get(k) for k in NEXUS_KEEP} for f in d.get('files', []) if isinstance(f, dict)]}
        except NexusError as e:
            if e.code != 404:
                failures.append(e)
                return e
            lst = {'files': [], 'gone': True}   # hidden or removed: its downloads only, if any
        except (AttributeError, TypeError) as e:
            failures.append(NexusError('Nexus Mods gave no usable answer (%s)' % e))
            return failures[-1]
        tmp = nexus_list_path(work, i) + '.part'
        with open(tmp, 'w', encoding='utf-8') as fh:
            json.dump(lst, fh)
        os.replace(tmp, nexus_list_path(work, i))
        return None

    stale = sorted(set(stale), key=int)
    with ThreadPoolExecutor(4) as pool:
        failed = [e for e in pool.map(fetch, stale) if e]
    stop = [e for e in failures if e.stop]
    out('stop' if stop else 'ok', len(stale) - len(failed), len(ids) - len(stale), len(failed),
        str((stop or failures)[0]) if failures else '')


def nexus_list(cache, work, mod_id):
    for d in (work, cache):
        try:
            with open(nexus_list_path(d, mod_id), encoding='utf-8') as fh:
                return json.load(fh)
        except (OSError, ValueError):
            continue
    return None


def cmd_nexus_pick(cache, work, mod_id, prefer, avoid, minver, until, *dirs):
    """The file of the mod to install, chosen by nexus_rank among its current files on Nexus Mods
    (this run's list in work, else the one in cache): "have" and the path of a download in the
    folders that is as good; "get", its file id, file name, size, version, and whether it is the
    preferred file; "none" and why ("avoided" or "old", and the version; "gone" for a mod no longer
    on Nexus Mods; "nothing"); "nolist" without a list of its files. With until (a patch a newer one
    replaced), a file the author moved to the old files once the newer patch came out is taken
    when no current file qualifies."""
    lst = nexus_list(cache, work, mod_id)
    if not isinstance(lst, dict):
        out('nolist')
        return
    cut = until_of(until)
    files, former = {}, {}
    for f in lst.get('files') or []:
        n = str(f.get('file_name') or '')
        if n == os.path.basename(n) and not n.startswith('.') and not any(ord(c) < 32 for c in n):
            if f.get('category_name') in NEXUS_CURRENT:
                files[str(f.get('file_id'))] = f
            elif cut[1] and f.get('category_name') in NEXUS_FORMER:
                former[str(f.get('file_id'))] = f
    ranked = nexus_rank([(f['file_name'], fid, 0) for fid, f in files.items()], mod_id, prefer, avoid, minver, cut)
    if (not ranked or ranked[0][3] is None) and former:
        again = nexus_rank([(f['file_name'], fid, 0) for fid, f in former.items()], mod_id, prefer, avoid, minver, cut)
        if again and again[0][3] is not None:
            ranked, files = again, former
    if not ranked or ranked[0][3] is None:
        out('none', ranked[0][2] if ranked else 'gone' if lst.get('gone') else 'nothing', ranked[0][1] if ranked else '')
        return
    fid, ver, which, rank = ranked[0]
    size = int(files[fid].get('size_in_bytes') or 0)
    here = [e for e in nexus_rank(nexus_local(mod_id, dirs), mod_id, prefer, avoid, minver, cut)
            if e[3] and (e[3] != rank or os.path.getsize(e[0]) == (size or os.path.getsize(e[0])))]   # not a copy that was cut off
    if here and here[0][3] >= rank:
        out('have', here[0][0])
        return
    scan = re.search(r'/file/([0-9a-f]{64})', str(files[fid].get('external_virus_scan_url') or ''))
    out('get', fid, files[fid]['file_name'], size, ver, which, scan.group(1) if scan else '')


def cmd_nexus_link(base, appver, mod_id, file_id):
    """The download link of a file (Premium accounts), on a Nexus Mods server, its path quoted:
    "ok" and the link, or "error" (or "stop") and why."""
    import urllib.parse
    try:
        links = nexus_get(base, appver, 'games/%s/mods/%s/files/%s/download_link.json' % (NEXUS_GAME, mod_id, file_id))
    except NexusError as e:
        out('stop' if e.stop else 'error', 'Nexus Mods gives download links through its API to Premium members only (403)'
            if e.code == 403 else str(e))
        return
    own = urllib.parse.urlsplit(base).scheme
    links = [e for e in links if isinstance(e, dict)] if isinstance(links, list) else []
    for e in sorted(links, key=lambda e: e.get('short_name') != 'Nexus CDN'):
        sp = urllib.parse.urlsplit(str(e.get('URI') or ''))
        if (sp.scheme == 'https' and (sp.hostname or '').lower().endswith(NEXUS_HOSTS)) or sp.scheme == own == 'file':
            path = urllib.parse.quote(sp.path, safe="/%:@!$&'()*+,;=-._~")
            out('ok', urllib.parse.urlunsplit((sp.scheme, sp.netloc, path, sp.query, '')))
            return
    out('error', 'Nexus Mods gave no download link on its own servers')


def cmd_nexus_verify(base, appver, mod_id, file_id, path, size, sha256=''):
    """Whether a download is the file Nexus Mods lists: its size, then the SHA-256 that Nexus Mods
    recorded for this file's upload (its VirusTotal scan, sha256 from the file list), which settles it
    when it matches. Otherwise its MD5 looked up on Nexus Mods (md5_search) must name this mod and file:
    for an upload without a recorded SHA-256, or one whose list predates it. The MD5 index lags behind
    new uploads and fails while Nexus Mods has trouble (500, 525), so it is the fallback.
    "ok", or "bad" (or "error") and why."""
    got = os.path.getsize(path)
    if int(size or 0) and got != int(size):
        out('bad', 'it is %d bytes, and Nexus Mods lists %s' % (got, size))
        return
    try:
        h = hashlib.md5(usedforsecurity=False)
    except TypeError:
        h = hashlib.md5()
    h2 = hashlib.sha256()
    with open(path, 'rb') as fh:
        for block in iter(lambda: fh.read(1 << 20), b''):
            h.update(block)
            h2.update(block)
    if re.fullmatch(r'[0-9a-f]{64}', sha256 or '') and h2.hexdigest() == sha256:
        out('ok')   # the very bytes Nexus Mods recorded for this file's upload
        return
    try:
        hits = nexus_get(base, appver, 'games/%s/mods/md5_search/%s.json' % (NEXUS_GAME, h.hexdigest()))
    except NexusError as e:
        if e.code == 404:
            out('bad', 'no file on Nexus Mods has its MD5')
        else:
            out('stop' if e.stop else 'error', 'it could not be checked: %s' % e)
        return
    for hit in hits if isinstance(hits, list) else []:
        m, f = (hit.get('mod') or {}, hit.get('file_details') or {}) if isinstance(hit, dict) else ({}, {})
        if str(m.get('mod_id')) == str(mod_id) and str(f.get('file_id')) == str(file_id):
            out('ok')
            return
    out('bad', 'its MD5 is that of another file on Nexus Mods')


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, 'rb') as fh:
        for block in iter(lambda: fh.read(1 << 20), b''):
            h.update(block)
    return h.hexdigest()


def cmd_cfg(kind, dst, src, *entries):
    """Settings of a mod written for co-op: dst gets src (a file, or "-" for none) with each entry set,
    "where<SEP>key<SEP>value". kind "ini": where is the [section]; a key line is changed in place, or added
    at the section's end, a section added at the end; other lines stay as they are. kind "json": where is
    a path of objects ("/" or "/a/b"), value a JSON literal. kind "xml": the element with name="where" has
    the attribute value key replaced by value (an input binding: IK_O -> IK_K). In a json path, "a[name=x]" is the
    element of the list a whose "name" is x (left alone when there is none); kind "json-if-unset" sets a member only
    when it is missing, null or 0, so that a player's own choice stays. When nothing changes, dst is
    an exact copy of src, so that a rerun finds the file the same. Prints "same" or "changed"."""
    ents = [e.split(SEP) for e in entries]
    old = b''
    if src != '-' and os.path.isfile(src):
        with open(src, 'rb') as fh:
            old = fh.read()
    text = old.decode('utf-8-sig', errors='surrogateescape')
    new = text
    if kind == 'ini':
        lines = text.splitlines(True)
        for where, key, val in ents:
            head = next((i for i, l in enumerate(lines) if l.strip().lower() == '[%s]' % where.lower()), None)   # as Mod Settings reads it
            if head is None:
                if lines and not lines[-1].endswith('\n'):
                    lines[-1] += '\n'
                lines += (['\n'] if lines and lines[-1].strip() else []) + ['[%s]\n' % where, '%s = %s\n' % (key, val)]
                continue
            end = next((i for i in range(head + 1, len(lines)) if lines[i].strip().startswith('[')), len(lines))
            at = next((i for i in range(head + 1, end) if re.match(r'\s*%s\s*=' % re.escape(key), lines[i], re.I)), None)
            if at is not None:
                if lines[at].split('=', 1)[1].strip() != val:
                    lines[at] = '%s = %s\n' % (key, val)
            else:
                while end > head + 1 and not lines[end - 1].strip():
                    end -= 1
                if not lines[end - 1].endswith('\n'):
                    lines[end - 1] += '\n'
                lines.insert(end, '%s = %s\n' % (key, val))
        new = ''.join(lines)
    elif kind in ('json', 'json-if-unset'):
        try:
            data = json.loads(text) if text.strip() else {}
        except ValueError:
            data = {}
        before = json.dumps(data, sort_keys=True)
        for where, key, val in ents:
            node = data
            for part in [x for x in where.split('/') if x]:
                m = re.match(r'^(.+)\[(\w+)=(.*)\]$', part)
                if m:   # an element of a list, chosen by a member's value
                    lst = node.get(m.group(1)) if isinstance(node, dict) else None
                    node = next((e for e in lst if isinstance(e, dict) and str(e.get(m.group(2))) == m.group(3)), None) \
                        if isinstance(lst, list) else None
                    if node is None:
                        break
                    continue
                if not isinstance(node.get(part), dict):
                    node[part] = {}
                node = node[part]
            if node is None or (kind == 'json-if-unset' and node.get(key) not in (None, 0)):
                continue
            node[key] = json.loads(val)
        if json.dumps(data, sort_keys=True) != before or not text.strip():
            new = json.dumps(data, indent=2) + '\n'
    elif kind == 'xml':
        for where, key, val in ents:
            m = re.search(r'<(\w+)[^>]*\bname="%s"[^>]*>.*?</\1>' % re.escape(where), new, re.S)
            if m:
                block = re.sub(r'(\bid=")%s(")' % re.escape(key), r'\g<1>%s\2' % val, m.group(0))
                new = new[:m.start()] + block + new[m.end():]
    else:
        die('cfg: unknown kind %r' % kind)
    os.makedirs(os.path.dirname(dst) or '.', exist_ok=True)
    # dst is replaced, not written through: a staged file can be a hard link to the unpacked mod's
    if new == text and old:
        if os.path.abspath(src) != os.path.abspath(dst):
            shutil.copyfile(src, dst + '.nightcoop-tmp')
            os.replace(dst + '.nightcoop-tmp', dst)
        out('same')
        return
    with open(dst + '.nightcoop-tmp', 'wb') as fh:
        fh.write(new.encode('utf-8', errors='surrogateescape'))
    os.replace(dst + '.nightcoop-tmp', dst)
    out('changed')


def cmd_keep_state(files, game, recorded, *patterns):
    """Files a mod writes to while the game runs (patterns, matched without case against paths
    relative to the game folder). recorded: a file of "path<TAB>SHA-256" lines, the copy of each
    such file this script last installed. Where the game folder has the file and the mod ships the
    same copy as then (or there is no record of it), the game folder's copy replaces the one in the
    unpacked mod (files), so the player's copy stays; otherwise the new copy is installed (and the
    player's is backed up as replaced). Prints each such file with the SHA-256 the mod ships."""
    pats = [x.lower() for x in patterns]
    last = {}
    try:
        with open(recorded, encoding='utf-8', errors='surrogateescape') as fh:
            for line in fh:
                rel, _, sha = line.rstrip('\n').partition('\t')
                if rel:
                    last[rel.lower()] = sha
    except OSError:
        pass
    for src, rel in sorted(tree_map(files, files), key=lambda e: e[1].lower()):
        if not any(fnmatch.fnmatchcase(rel.lower(), x) for x in pats):
            continue
        sha = sha256_of(src)
        have = ci_resolve(game, rel)
        if have and os.path.isfile(have) and not os.path.islink(have) and last.get(rel.lower(), sha) == sha:
            shutil.copy2(have, src)
        out(rel, sha)


CMDS = {
    'cfg': cmd_cfg, 'redmods': cmd_redmods, 'roots': cmd_roots, 'split-roots': cmd_split_roots, 'modroot': cmd_modroot, 'nexus-find': cmd_nexus_find, 'keep-state': cmd_keep_state,
    'nexus-validate': cmd_nexus_validate, 'nexus-sync': cmd_nexus_sync, 'nexus-pick': cmd_nexus_pick,
    'nexus-link': cmd_nexus_link, 'nexus-verify': cmd_nexus_verify,
    'pever': cmd_pever, 'gamever': cmd_gamever, 'r4ok': cmd_r4ok, 'pestr': cmd_pestr, 'vge': cmd_vge, 'older': cmd_older, 'builtin': cmd_builtin, 'pecrt': cmd_pecrt,
    'libs': cmd_libs, 'proton': cmd_proton, 'slr': cmd_slr,
    'ct-get': cmd_ct_get, 'ct-list': cmd_ct_list, 'ct-pick': cmd_ct_pick, 'ct-set': cmd_ct_set,
    'lo-status': cmd_lo_status, 'lo-set': cmd_lo_set, 'lo-merge': cmd_lo_merge, 'lo-uses': cmd_lo_uses,
    'pick': cmd_pick, 'reg-get': cmd_reg_get, 'reg-set': cmd_reg_set, 'reg-del': cmd_reg_del, 'wsrv': cmd_wsrv,
    'unzip': cmd_unzip, 'zipsize': cmd_zipsize, 'ncroot': cmd_ncroot, 'findci': cmd_findci, 'rmci': cmd_rmci, 'merge': cmd_merge,
    'tree-plan': cmd_tree_plan, 'tree-apply': cmd_tree_apply, 'tree-restore': cmd_tree_restore, 'tree-sweep': cmd_tree_sweep,
}
if len(sys.argv) < 2 or sys.argv[1] not in CMDS:
    die('nightcoop helper: unknown command %r' % sys.argv[1:2])
try:
    try:
        CMDS[sys.argv[1]](*sys.argv[2:])
    finally:
        sys.stdout.flush()   # here, not at exit, where a reader already gone made Python print "Exception ignored"
except BrokenPipeError:   # the reader took what it needed, or the script ended first: nothing to tell
    devnull = os.open(os.devnull, os.O_WRONLY)
    os.dup2(devnull, sys.stdout.fileno())
    os.dup2(devnull, sys.stderr.fileno())
    sys.exit(1)
except OSError as e:   # a full disk, a card pulled out: said in a line, not with a traceback
    die('  %s: %s' % (e.strerror or e, str(e.filename2 or e.filename or sys.argv[1]).replace(HALF, '')), 1)
PY

py()     { python3 -I -c "$PYHELPER" "$@"; }
pever()  { py pever "$1" "${2:-file}"; }
ver_ge() { py vge "$1" "$2"; }
findci() { py findci "$@"; }

# Hidden entry point for the test suite and for debugging: run one helper command.
if [ "${1:-}" = "__py" ]; then shift; py "$@"; exit $?; fi

# ---------------------------------------------------------------- output ----
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    C_B=$'\033[1m' C_G=$'\033[32m' C_Y=$'\033[33m' C_R=$'\033[31m' C_0=$'\033[0m'
else
    C_B="" C_G="" C_Y="" C_R="" C_0=""
fi
bold() { printf '%s== %s%s\n' "$C_B" "$*" "$C_0"; }
info() { printf '  %s\n' "$*"; }
ok()   { printf '  %s[ok]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '  %s[!!]%s %s\n' "$C_Y" "$C_0" "$*"; }
fail() { printf '  %s[XX]%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }
row()  { printf '  %-22s %s\n' "$1:" "$2"; }
human() { numfmt --to=iec --suffix=B "$1" 2>/dev/null || echo "$1 bytes"; }

confirm() {
    [ "$ASSUME_YES" = 1 ] && return 0
    if [ ! -t 0 ]; then info "no terminal to ask on; rerun with --yes to proceed"; return 1; fi
    local a
    read -r -p "  $1 [y/N] " a
    [[ "$a" =~ ^[Yy]([Ee][Ss])?$ ]]
}

usage() {   # the header comment, with the name this was started as (nightcoop-install when packaged)
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" | sed "s/nightcoop-install\.sh/$(basename "$0")/g"
}

# ---------------------------------------------------------- argument parse ----
need_arg() { [ "$2" -ge 2 ] || fail "$1 needs a value"; }
if [ $# -gt 0 ]; then
    case "$1" in
        install|update) MODE=install; shift ;;
        check|restore|uninstall) MODE="$1"; shift ;;
        -h|--help) usage; exit 0 ;;
        --version) echo "nightcoop-install $SCRIPT_VERSION"; exit 0 ;;
    esac
fi
if [ "$MODE" = restore ] && [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then RESTORE_DIR="$1"; shift; fi
while [ $# -gt 0 ]; do
    case "$1" in
        --nightcoop-zip)  need_arg "$1" $#; NIGHTCOOP_ZIP="$(readlink -m "$2")"; shift 2 ;;
        --red4ext-zip)    need_arg "$1" $#; RED4EXT_ZIP="$(readlink -m "$2")"; shift 2 ;;
        --vcredist)       need_arg "$1" $#; VCREDIST="$(readlink -m "$2")"; shift 2 ;;
        --steam-root)     need_arg "$1" $#; OPT_STEAM_ROOT="$(readlink -m "$2")"; shift 2 ;;
        --close-steam)    CLOSE_STEAM=1; shift ;;
        --no-close-steam) CLOSE_STEAM=0; shift ;;
        --proton)         need_arg "$1" $#; PROTON_WANT="$2"; shift 2 ;;
        --no-launcher-skip) GAME_ARGS=""; shift ;;
        --game-performance) GP_OPT=on; shift ;;
        --no-game-performance) GP_OPT=off; shift ;;
        --mangohud)       MH_OPT=on; shift ;;
        --no-mangohud)    MH_OPT=off; shift ;;
        --redmod)         RM_OPT=on; shift ;;
        --no-redmod)      RM_OPT=off; shift ;;
        --no-save-backup) SAVE_BACKUP=0; shift ;;
        --backup-saves)   SAVE_BACKUP=1; shift ;;
        --with-flight)    SET_WANT+=(+flight); shift ;;
        --without-flight) SET_WANT+=(-flight); shift ;;
        --with-mods)      SET_WANT+=(+mods); shift ;;
        --without-mods)   SET_WANT+=(-mods); shift ;;
        --with-equipment-ex) SET_WANT+=(+eqex); shift ;;
        --without-equipment-ex) SET_WANT+=(-eqex); shift ;;
        --mods-from)      need_arg "$1" $#; NEXUS_DIRS+=("$(readlink -m "$2")"); shift 2 ;;
        --nexus-key-file) need_arg "$1" $#; NEXUS_KEY_FILE="$(readlink -m "$2")"; shift 2 ;;
        --save-nexus-key) SAVE_NEXUS_KEY=1; shift ;;
        --no-nexus-api)   NEXUS_API_USE=0; shift ;;
        --no-github-downloads) NO_GITHUB=1; shift ;;
        --keep-other-mods) KEEP_OTHERS=1; shift ;;
        --force)          FORCE=1; shift ;;
        --dry-run)        DRY_RUN=1; shift ;;
        -y|--yes)         ASSUME_YES=1; shift ;;
        -h|--help)        usage; exit 0 ;;
        *) fail "unknown option: $1 (see --help)" ;;
    esac
done

# --------------------------------------------------------------- system ----
OS_ID="" OS_LIKE="" OS_NAME="Linux" OS_FAMILY="other" DEVICE=""
detect_os() {
    local f="${NIGHTCOOP_OS_RELEASE:-/etc/os-release}"
    osr() { sed -n "s/^$1=//p" "$f" 2>/dev/null | head -n1 | sed -e 's/^["'\'']//' -e 's/["'\'']$//'; }
    if [ -r "$f" ]; then
        OS_ID="$(osr ID)"; OS_LIKE="$(osr ID_LIKE)"
        OS_NAME="$(osr PRETTY_NAME)"; OS_NAME="${OS_NAME:-${OS_ID:-Linux}}"
    fi
    case "$OS_ID" in
        steamos) OS_FAMILY=steamos ;;
        cachyos) OS_FAMILY=cachyos ;;
        arch)    OS_FAMILY=arch ;;
        *) case " $OS_LIKE " in *" arch "*) OS_FAMILY=archlike ;; esac ;;
    esac
    case "$(cat /sys/class/dmi/id/board_vendor 2>/dev/null || true):$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)" in
        Valve:Jupiter) DEVICE="Steam Deck LCD" ;;
        Valve:Galileo) DEVICE="Steam Deck OLED" ;;
    esac
}
is_arch_family() { case "$OS_FAMILY" in cachyos|arch|archlike) return 0 ;; esac; return 1; }

need_tools() {
    local t missing=() pkgs=()
    for t in python3 curl sha256sum timeout find pgrep; do
        command -v "$t" >/dev/null 2>&1 && continue
        missing+=("$t")
        case "$t" in python3) pkgs+=(python) ;; sha256sum|timeout) pkgs+=(coreutils) ;;
                     find) pkgs+=(findutils) ;; pgrep) pkgs+=(procps-ng) ;; *) pkgs+=("$t") ;; esac
    done
    [ ${#missing[@]} -eq 0 ] && return 0
    if is_arch_family; then
        fail "missing tools: ${missing[*]}. Install them with: sudo pacman -S --needed ${pkgs[*]}"
    elif [ "$OS_FAMILY" = steamos ]; then
        fail "missing tools: ${missing[*]}. SteamOS ships these; a missing one points to a damaged system image (Settings > System > Software updates, or a SteamOS repair)."
    else
        fail "missing tools: ${missing[*]}. Install them with your package manager."
    fi
}

game_running()  { pgrep -u "$(id -u)" -x 'Cyberpunk2077.e' >/dev/null 2>&1 || pgrep -u "$(id -u)" -x 'REDprelauncher.' >/dev/null 2>&1; }
steam_running() {   # a steam or steamwebhelper process of this user that is not a zombie: where the first process
    local p s       # reaps nothing (a container's), a Steam that was closed stays listed as a zombie
    for p in $(pgrep -u "$(id -u)" -x steam 2>/dev/null) $(pgrep -u "$(id -u)" -x steamwebhelper 2>/dev/null); do
        s=""; read -r _ _ s _ 2>/dev/null < "/proc/$p/stat" || continue
        [ "$s" != Z ] && return 0
    done
    return 1
}
in_game_mode()  { [ "${XDG_CURRENT_DESKTOP:-}" = gamescope ] || [ "${XDG_SESSION_DESKTOP:-}" = gamescope ]; }
fs_type()       { findmnt -n -o FSTYPE --target "$1" 2>/dev/null || stat -f -c %T "$1" 2>/dev/null || echo unknown; }

sha_check() { [ "$(sha256sum "$1" | cut -d' ' -f1)" = "${2,,}" ]; }

download() {    # download <url> <dest> [quiet | what]: "downloading <what>" (by default the URL's file name)
    local -a progress=(-sS)
    [ "${3:-}" != quiet ] && info "downloading ${3:-$(basename "${1%%\?*}")}" && [ -t 1 ] && progress=(--progress-bar)
    curl -fL "${progress[@]}" --proto '=https,file' --proto-redir '=https' --retry 3 \
         --connect-timeout 20 -o "$2" "$1"
}

# ----------------------------------------------------- locate Steam & game ----
STEAM_ROOT="" STEAM_KIND="" GAME_LIB="" GAME_DIR="" GAME_VER="" GAME_VER_ALT="" GAME_FILEVER=""
COMPAT="" PFX="" SYS32="" USERREG="" SAVES="" PROTON_DIR="" PROTON_SRC="" SLR_ENTRY=""
LIBS=()

steam_candidates() {
    local c
    if [ -n "$OPT_STEAM_ROOT" ]; then echo "$OPT_STEAM_ROOT"; return 0; fi
    for c in "$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.steam/root" "$HOME/.steam/debian-installation" \
             "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam" "$HOME/.var/app/com.valvesoftware.Steam/data/Steam"; do
        if [ -d "$c/steamapps" ]; then readlink -f "$c"; fi
    done | awk '!seen[$0]++'
}
steam_kind() { case "$1" in */.var/app/com.valvesoftware.Steam/*) echo flatpak ;; *) echo native ;; esac; }

locate_game() {
    bold "Steam and Cyberpunk 2077"
    local root kind lib inst checked=()
    local -a roots
    if [ -n "$OPT_STEAM_ROOT" ] && [ ! -d "$OPT_STEAM_ROOT/steamapps" ]; then fail "--steam-root $OPT_STEAM_ROOT has no steamapps folder"; fi
    mapfile -t roots < <(steam_candidates)
    [ ${#roots[@]} -gt 0 ] || fail "no Steam installation found in ~/.local/share/Steam, ~/.steam or the Flatpak location; pass --steam-root DIR if it is elsewhere"
    for root in "${roots[@]}"; do
        kind="$(steam_kind "$root")"; LIBS=()
        while IFS=$'\x1f' read -r lib inst; do
            LIBS+=("$lib"); checked+=("$lib")
            if [ -z "$GAME_DIR" ] && [ -f "$lib/steamapps/common/${inst:-Cyberpunk 2077}/$GAME_EXE_REL" ]; then
                GAME_LIB="$lib"; GAME_DIR="$lib/steamapps/common/${inst:-Cyberpunk 2077}"
            fi
        done < <(py libs "$root" "$kind" "$APPID")
        if [ -n "$GAME_DIR" ]; then STEAM_ROOT="$root"; STEAM_KIND="$kind"; break; fi
    done
    [ -n "$GAME_DIR" ] || fail "Cyberpunk 2077 is not installed in any Steam library (checked: ${checked[*]:-none}). Install it, or mount the drive or SD card that holds it."
    ok "Steam ($STEAM_KIND client): $STEAM_ROOT"
    [ "$STEAM_KIND" = flatpak ] && info "Flatpak Steam: the files are reachable from outside the sandbox, so the install works the same way"
    ok "game folder: $GAME_DIR"
    IFS=$'\x1f' read -r GAME_VER GAME_VER_ALT GAME_FILEVER < <(py gamever "$GAME_DIR/$GAME_EXE_REL" "$MIN_GAME_FILEVER=$MIN_GAME_PATCH") || true
    GAME_VER="${GAME_VER:-$GAME_VER_ALT}"
    if [ -n "$GAME_VER" ]; then ok "game version: $GAME_VER${GAME_FILEVER:+ (Cyberpunk2077.exe $GAME_FILEVER)}"
    else warn "could not read the game version from Cyberpunk2077.exe"; fi
}

no_prefix_help() {
    warn "no Proton prefix yet for Cyberpunk 2077"
    if [ "$OS_FAMILY" = steamos ]; then
        cat <<'EOF'

  The game has not been started on this device yet. Launch Cyberpunk 2077 once
  from Steam (Game Mode is fine), wait for the main menu, quit, then run this again.
EOF
    else
        local tool="Proton Experimental"
        [ "$OS_FAMILY" = cachyos ] && tool="proton-cachyos (sudo pacman -S proton-cachyos-slr) or Proton Experimental"
        cat <<EOF

  The game has never been started with Proton here. Do this first:
    1. In Steam: right-click Cyberpunk 2077 > Properties > Compatibility, tick
       "Force the use of a specific Steam Play compatibility tool" and pick
       $tool.
    2. Launch the game once, wait for the main menu, then quit.
    3. Run this script again.
EOF
    fi
}

locate_prefix() {
    local lib c fs
    for lib in "$GAME_LIB" "${LIBS[@]}"; do
        c="$lib/steamapps/compatdata/$APPID"
        if [ -d "$c/pfx/drive_c/windows/system32" ]; then COMPAT="$c"; break; fi
    done
    [ -n "$COMPAT" ] || return 1
    PFX="$COMPAT/pfx"; SYS32="$PFX/drive_c/windows/system32"; USERREG="$PFX/user.reg"
    SAVES="$PFX/drive_c/users/steamuser/Saved Games/CD Projekt Red/Cyberpunk 2077"
    fs="$(fs_type "$COMPAT")"
    ok "Proton prefix: $COMPAT ($fs)"
    case "$fs" in
        ntfs|ntfs3|fuseblk|exfat|vfat|msdos)
            warn "the prefix is on $fs. Proton prefixes on Windows file systems break in odd ways; move the game to an ext4 or btrfs library (Steam > Settings > Storage)." ;;
    esac
    return 0
}

locate_proton() {
    IFS=$'\x1f' read -r PROTON_DIR PROTON_SRC < <(py proton "$STEAM_ROOT" "$STEAM_KIND" "$COMPAT" "$APPID" "${LIBS[@]}") || true
    if [ -z "$PROTON_DIR" ]; then
        warn "could not find the Proton build this game uses"
        return 0
    fi
    ok "Proton: $(proton_label) (from $PROTON_SRC)"
    SLR_ENTRY="$(py slr "$PROTON_DIR" "${LIBS[@]}" || true)"
}
proton_label() {
    local v=""
    [ -f "$PROTON_DIR/version" ] && v="$(head -n1 "$PROTON_DIR/version" | cut -s -d' ' -f2-)"
    echo "$(basename "$PROTON_DIR")${v:+ ($v)}"
}

# ----------------------------------------------------------- state readers ----
runtime_version() {
    local f
    f="$(findci "$SYS32" msvcp140.dll 2>/dev/null)" || { echo ""; return 0; }
    pever "$f" file
}
red4ext_core_version() {   # red4ext_core_version <dir> : version if RED4ext.dll and its loader are both there
    local f
    if f="$(findci "$1" red4ext/RED4ext.dll 2>/dev/null)" && findci "$1" bin/x64/winmm.dll >/dev/null 2>&1; then
        pever "$f" product
    else
        echo ""
    fi
}
runtime_kind() {   # prints: microsoft | builtin | missing
    local f
    f="$(findci "$SYS32" msvcp140.dll 2>/dev/null)" || { echo missing; return 0; }
    if py builtin "$f"; then echo builtin; else echo microsoft; fi
}
dll_overrides() {   # DLLs that must load native-first: RED4ext's loader, plus Cyber Engine Tweaks' if present or about to be
    # (an install clears a loader it does not install itself, unless --keep-other-mods)
    if { { [ "$MODE" != install ] || [ "$KEEP_OTHERS" = 1 ]; } && findci "$GAME_DIR" bin/x64/version.dll >/dev/null 2>&1; } \
            || { [ -n "${TMP:-}" ] && findci "$TMP/stage" bin/x64/version.dll >/dev/null 2>&1; }; then echo winmm,version
    else echo winmm; fi
}

# Launch wrappers. CachyOS's game-performance runs the game in the performance power profile;
# it goes into the launch options when it can run, and out when it cannot, because Steam then
# fails to start the game. MangoHud's overlay goes in only when asked (--mangohud), as
# MANGOHUD=1: under Proton the game draws with Vulkan, for which that variable is what turns
# MangoHud's layer on (the mangohud wrapper sets it too, with an OpenGL hook the game does not
# use), and unlike the wrapper it cannot stop the game from starting once MangoHud is gone.
have_tool() {   # have_tool <name>: where it is on PATH (on NIGHTCOOP_TOOL_PATH in the tests)
    local d
    while IFS= read -r -d : d; do
        if [ -n "$d" ] && [ -f "$d/$1" ] && [ -x "$d/$1" ]; then echo "$d/$1"; return 0; fi
    done <<< "${NIGHTCOOP_TOOL_PATH-$PATH}:"
    return 1
}
gp_problem() {   # why game-performance cannot start the game here (nothing when it can)
    local gp
    if [ "$STEAM_KIND" = flatpak ]; then echo "Flatpak Steam cannot run it"
    elif ! gp="$(have_tool game-performance)"; then echo "it is not installed"
    elif have_tool powerprofilesctl >/dev/null; then :
    elif ! grep -q tlpctl "$gp" 2>/dev/null; then   # TLP's tlpctl came with cachyos-settings 1.4.2
        echo "it needs powerprofilesctl (power-profiles-daemon), which is not installed"
    elif ! have_tool tlpctl >/dev/null; then
        echo "it needs powerprofilesctl (power-profiles-daemon) or tlpctl (TLP), and neither is installed"
    fi
}
mh_missing() {   # why MangoHud's overlay cannot show in the game (nothing when it can)
    local fp br=""
    if [ "$STEAM_KIND" = flatpak ]; then   # its Vulkan layer, a Flatpak extension for the runtime Steam uses
        if fp="$(have_tool flatpak)"; then
            br="$("$fp" info --show-runtime com.valvesoftware.Steam 2>/dev/null | head -n1 || true)"; br="${br##*/}"
            [ -n "$br" ] && "$fp" info "org.freedesktop.Platform.VulkanLayer.MangoHud//$br" >/dev/null 2>&1 && return 0
        fi
        echo "its Flatpak extension is not installed (flatpak install flathub org.freedesktop.Platform.VulkanLayer.MangoHud${br:+//$br})"
    elif ! have_tool mangohud >/dev/null; then
        if is_arch_family; then echo "it is not installed (sudo pacman -S mangohud)"
        else echo "it is not installed (install it with your package manager)"; fi
    fi
}
setting() { if [ -f "$DATA_DIR/settings.tsv" ]; then sed -n "s/^$1\t//p" "$DATA_DIR/settings.tsv" | tail -n1; fi; }
save_settings() {   # remember --no-game-performance (or --game-performance) and --redmod (or --no-redmod)
    { [ -n "$GP_OPT" ] || [ -n "$RM_OPT" ]; } && [ "$DRY_RUN" != 1 ] || return 0
    local f="$DATA_DIR/settings.tsv" gp red
    gp="${GP_OPT:-$(setting game-performance)}" red="${RM_OPT:-$(setting redmod)}"
    mkdir -p "$DATA_DIR"
    { if [ -f "$f" ]; then grep -v -e $'^game-performance\t' -e $'^redmod\t' "$f" || true; fi
      if [ "$gp" = off ]; then printf 'game-performance\toff\n'; fi
      if [ "$red" = on ]; then printf 'redmod\ton\n'; fi; } > "$f.new"
    if [ -s "$f.new" ]; then mv "$f.new" "$f"; else rm -f "$f.new" "$f"; fi
}
wrap_plan() {   # wrap_plan <launch options>: WRAP, the wrapper wishes for the lo-* helpers, and why
    local used; used=" $(py lo-uses "$1") "
    GP_USED=0 MH_USED=0 MH_WRAPPER=0
    [[ "$used" != *" game-performance "* ]] || GP_USED=1
    [[ "$used" != *" mangohud "* ]] || MH_USED=1 MH_WRAPPER=1
    [[ "$used" != *" MANGOHUD=1 "* ]] || MH_USED=1
    GP_WANT="${GP_OPT:-$(setting game-performance)}"
    GP_WHY="$(gp_problem)" MH_MISSING="$(mh_missing)"
    MH_WHY="$MH_MISSING"
    [ "$OS_FAMILY" != steamos ] || MH_WHY="SteamOS has its own performance overlay (Quick Access menu > Performance)"
    if [ "$GP_WANT" = off ] || [ -n "$GP_WHY" ]; then WRAP="-game-performance"; else WRAP="+game-performance"; fi
    # the script writes the whole line: MangoHud stays when it was there and can run, or when asked for
    local mh="$MH_OPT"; [ -n "$mh" ] || [ "$MH_USED" = 0 ] || mh=on
    case "$mh" in on) [ -n "$MH_WHY" ] || WRAP+=",+mangohud" ;; off) WRAP+=",-mangohud" ;; esac
    redmod_plan "$1"
}
redmod_plan() {   # redmod_plan <launch options>: -modded among the game arguments when REDmod is on
    RM_USED=0; [[ " $1 " != *" -modded "* ]] || RM_USED=1
    RM_WANT="${RM_OPT:-$(setting redmod)}" RM_MODS="$(py redmods "$GAME_DIR" 2>/dev/null || echo 0)"
    if [ "$RM_WANT" = on ] && [[ " $GAME_ARGS " != *" -modded "* ]]; then GAME_ARGS="${GAME_ARGS:+$GAME_ARGS }-modded"; fi
}
has_redmod_tool() { findci "$GAME_DIR" tools/redmod/bin/redMod.exe >/dev/null 2>&1; }   # the REDmod DLC is installed
redmod_notes() {   # install: what happens to -modded (REDmod) in the launch options
    if [ "$RM_WANT" = on ]; then
        if [ "$RM_USED" = 0 ]; then
            info "REDmod: -modded goes in the launch options, so the game loads deployed REDmod mods (--no-redmod takes it out)"
        elif [ "$RM_OPT" = on ]; then ok "REDmod: -modded is already in the launch options"; fi
        if ! has_redmod_tool; then
            warn "REDmod's tool is not installed: install the free REDmod DLC in Steam (the game's Properties > DLC) to deploy REDmod mods"
        elif [ "$RM_USED" = 0 ] && [[ " $GAME_ARGS " == *" --launcher-skip "* ]]; then
            info "REDmod mods need a deploy after each change. CDPR's launcher runs it when its mods setting is on, but"
            info "--launcher-skip skips the launcher: run with --no-launcher-skip once after a change, or run"
            info "tools/redmod/bin/redMod.exe deploy in the game's Proton prefix"
        fi
    elif [ "$RM_USED" = 1 ] && [ "$RM_OPT" = off ]; then
        info "REDmod: -modded taken out of the launch options (--no-redmod)"
    elif [ "$RM_USED" = 1 ]; then
        warn "the launch options had -modded, which REDmod mods need; it is taken out with the rest of the line."
        warn "Run this again with --redmod to keep it (the choice is remembered)"
    elif [ "$RM_MODS" -gt 0 ] && [ "$KEEP_OTHERS" = 1 ]; then
        info "REDmod: $RM_MODS mod(s) in the game's mods folder load only with -modded; --redmod adds it"
    elif [ "$RM_MODS" -gt 0 ]; then
        info "REDmod: $RM_MODS mod(s) in the game's mods folder go with the other mods; --redmod keeps them and adds -modded"
    fi
}
redmod_rows() {   # check: -modded (REDmod)
    local tool="the REDmod DLC is installed"
    has_redmod_tool || tool="the REDmod DLC is not installed (Steam: the game's Properties > DLC)"
    if [ "$RM_USED" = 1 ]; then row "REDmod" "-modded in the launch options; $RM_MODS mod(s) in mods/; $tool"
    elif [ "$RM_WANT" = on ]; then row "REDmod" "on (--redmod), not in the launch options yet: run '$0' with Steam closed"
    elif [ "$RM_MODS" -gt 0 ]; then row "REDmod" "$RM_MODS mod(s) in mods/, which load only with -modded ('$0 --redmod' adds it)"
    fi
    return 0
}
wrap_notes() {   # install: what happens to game-performance and MangoHud in the launch options
    if [ "$GP_USED" = 1 ] && [ -n "$GP_WHY" ]; then
        warn "the launch options run game-performance, but $GP_WHY: the game would not start, so it is taken out"
    elif [ "$GP_WANT" = off ]; then
        local how="left out of"; [ "$GP_USED" = 0 ] || how="taken out of"
        info "game-performance: $how the launch options (--no-game-performance; --game-performance adds it again)"
    elif [ -z "$GP_WHY" ] && [ "$GP_USED" = 0 ]; then
        info "game-performance found: the game will run in the performance power profile (--no-game-performance leaves it out)"
    elif [ -n "$GP_WHY" ] && [ "$GP_OPT" = on ]; then
        info "game-performance is not added: $GP_WHY"
    fi
    case "$MH_OPT" in
        on) if [ -n "$MH_WHY" ] && [ "$MH_USED" = 1 ]; then info "MangoHud: taken out of the launch options: $MH_WHY"
            elif [ -n "$MH_WHY" ]; then info "MangoHud is not added: $MH_WHY"
            elif [ "$MH_USED" = 1 ]; then ok "MangoHud is already in the launch options"
            else info "MangoHud: MANGOHUD=1 shows its overlay in the game (--no-mangohud takes it out)"; fi ;;
        off) if [ "$MH_USED" = 1 ]; then info "MangoHud: taken out of the launch options (--no-mangohud)"
             else info "--no-mangohud: MangoHud is not in the launch options"; fi ;;
        *) if [ "$MH_USED" = 1 ] && [ -n "$MH_WHY" ]; then
               info "MangoHud: taken out of the launch options: $MH_WHY"
           elif [ "$MH_USED" = 0 ] && [ -z "$MH_WHY" ]; then
               info "MangoHud is installed: --mangohud shows its overlay in the game"
           fi ;;
    esac
}
wrap_rows() {   # check: game-performance and MangoHud
    if [ "$GP_USED" = 1 ] && [ -n "$GP_WHY" ]; then
        row "game-performance" "in the launch options, but $GP_WHY"
        warn "the game will not start this way; run '$0' with Steam closed to take it out"
    elif [ "$GP_USED" = 1 ]; then row "game-performance" "in the launch options"
    elif [ -z "$GP_WHY" ] && [ "$GP_WANT" = off ]; then row "game-performance" "installed; left out (--no-game-performance)"
    elif [ -z "$GP_WHY" ]; then row "game-performance" "installed; run '$0' to start the game with it"
    fi
    if [ "$MH_WRAPPER" = 1 ] && [ -n "$MH_MISSING" ]; then
        row "MangoHud" "in the launch options, but $MH_MISSING"
        warn "the game will not start this way; install MangoHud, or run '$0' with Steam closed to take it out"
    elif [ "$MH_USED" = 1 ]; then row "MangoHud" "in the launch options"
    elif [ -z "$MH_WHY" ]; then row "MangoHud" "installed; '$0 --mangohud' shows its overlay in the game"
    fi
    return 0
}
reg_state() {   # reg_state [dlls] : ok | missing | noreg
    local v d
    [ -f "$USERREG" ] || { echo noreg; return 0; }
    for d in $(tr ',' ' ' <<<"${1:-winmm}"); do
        if ! v="$(py reg-get "$USERREG" "$REG_KEY" "$d")" || [[ "${v,,}" != n* ]]; then echo missing; return 0; fi
    done
    echo ok
}
r4_supported() { py r4ok "$1" "$GAME_FILEVER" "$RED4EXT_COMPAT"; }   # r4_supported <RED4ext version>
r4_compat() {   # r4_compat [folder]: the RED4ext there (or in the game folder) is NightCoop's own build of it for this
    # patch ("1.31.1+compat-2.51.<commit>...")
    local f; f="$(findci "${1:-$GAME_DIR}" red4ext/RED4ext.dll 2>/dev/null)" || return 1
    [ -n "$GAME_VER" ] && [[ "$(py pestr "$f" ProductVersion)." == *"+compat-$GAME_VER."* ]]
}
newer_game() { [ -n "$GAME_FILEVER" ] && ! ver_ge "${RED4EXT_COMPAT##*:}" "$GAME_FILEVER"; }   # a game patch newer than this script knows
r4_instead() {   # r4_instead <installed> <bundled>: the release is not to be had. The installed one stays if it fits; without any
    # add-on NightCoop's own build for this patch does (the frameworks need a newer one)
    if [ -n "$1" ] && r4_supported "$1"; then
        py rmci "$TMP/stage" "${RED4EXT_CORE[@]}"
        R4_CHOICE=installed; R4_FINAL="$1"
        ok "keeping the installed RED4ext $1, which supports this game"
    elif [ -n "$2" ] && [ "${#SET_WANT[@]}" = 0 ] && [ -z "$SETS_RECORDED" ] && [ "${#ROOTS_REC[@]}" = 0 ] && r4_compat "$TMP/stage"; then
        R4_CHOICE=bundled; R4_FINAL="$2"
        ok "using RED4ext $2 from the NightCoop archive instead, its own build for game $GAME_VER"
    else return 1; fi
}
r4_needed() {   # the RED4ext line this game needs, for messages
    local row best="" top=""
    for row in $RED4EXT_COMPAT; do
        if [ -z "$top" ] || ver_ge "${row%%:*}" "$top"; then top="${row%%:*}"; fi
        if ver_ge "$GAME_FILEVER" "${row#*:}" && { [ -z "$best" ] || ver_ge "${row%%:*}" "$best"; }; then best="${row%%:*}"; fi
    done
    if [ -z "$best" ]; then echo "an older release"
    elif [ "$best" = "$top" ]; then echo "$best or newer"
    else echo "$best (newer releases need a newer game patch)"; fi
}
backups() {   # the backups that have not been restored yet (new or legacy layout), newest first
    local d
    for d in "$BACKUP_ROOT"/*/ "$HOME"/nightcoop-backup-*/; do
        d="${d%/}"
        [ -d "$d" ] && [ ! -e "$d/RESTORED" ] || continue
        # this script's backups always have a manifest (one without it was interrupted);
        # the earlier Bazzite script's have a game folder instead
        case "$d" in
            "$BACKUP_ROOT"/*) [ -f "$d/manifest.tsv" ] || continue ;;
            *) [ -d "$d/game" ] || continue ;;
        esac
        printf '%s\t%s\n' "$(basename "$d" | sed 's/^nightcoop-backup-//')" "$d"
    done | sort -r | cut -f2
}
latest_backup() { backups | sed -n 1p; }
ended() {   # ended <backup>: its install came to its end (record_install), not cut off before; releases before 2.2 did not note it
    grep -qE $'^(dll_sha256\t|script\t2\\.[01]\\.)' "$1/info.tsv" 2>/dev/null
}
prev_manifests() {   # the manifests of what this script has put in place: the last install's, and those before it back to the last
    local d          # one that ended, as what an install that was cut off meant to remove may still be there
    [ -n "$PREV_BACKUP" ] || return 0
    while IFS= read -r d; do
        [ -f "$d/manifest.tsv" ] || return 0
        printf '%s\n' "$d/manifest.tsv"
        if ended "$d"; then return 0; fi
    done < <(backups)
}
wait_prefix_idle() {   # wait up to $1 s for the prefix's wineserver to exit
    local t="${1:-20}"
    while [ -n "$(py wsrv "$PFX")" ]; do
        [ "$t" -le 0 ] && return 1
        sleep 1; t=$((t - 1))
    done
    return 0
}

newest() {   # newest <dir> <depth> [name pattern] : most recently modified log below dir
    find "$1" -maxdepth "$2" -type f -iname "${3:-*.log}" -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n1 | cut -d' ' -f2- || true
}

runtime_verdict() {   # runtime_verdict <version> <wanted> [kind]
    if [ "${3:-}" = builtin ]; then echo "Wine's built-in runtime (works with RED4ext; Steam's first launch normally replaces it)"
    elif [ -z "$1" ]; then echo "msvcp140.dll missing"
    elif ver_ge "$1" "$2"; then echo "$1 (ok)"
    elif ver_ge "$1" "$RUNTIME_FLOOR"; then echo "$1 (works; $2 or newer recommended)"
    else echo "$1 (too old: RED4ext fails with error 998; needs $RUNTIME_FLOOR or newer)"; fi
}

# --------------------------------------------------------- install record ----
flush() { sync -f "$@" 2>/dev/null || sync || true; }   # flush <path>...: what was written to their drives is on them before the next step (a power cut)
# What the last install put in place, in $DATA_DIR/installed.tsv. The SHA-256 of
# NightCoop.dll tells whether the plugin is still that build, not one copied in since.
nc_dll() {   # the NightCoop.dll in the game folder, if any
    local plugins; plugins="$(findci "$GAME_DIR" red4ext/plugins 2>/dev/null || true)"
    [ -n "$plugins" ] || return 0
    find "$plugins" -maxdepth 2 -type f -iname nightcoop.dll 2>/dev/null | head -n1 || true
}
read_installed() {   # NC_RECORDED: the release on record; NC_INSTALLED: the same, while NightCoop.dll still matches;
                     # SETS_RECORDED, ROOTS_REC and VERS_REC: the add-on sets on record, what they own, their releases;
                     # PATCH_REC: the game patch they were chosen for (records from before 4.0.0 do not say: an older one)
    local f="$DATA_DIR/installed.tsv" gd sha dll
    NC_RECORDED="" NC_INSTALLED="" SETS_RECORDED="" PATCH_REC="" ROOTS_REC=() VERS_REC=() STATE_REC=()
    [ -r "$f" ] || return 0
    NC_RECORDED="$(sed -n 's/^version\t//p' "$f")"
    gd="$(sed -n 's/^game_dir\t//p' "$f")"; sha="$(sed -n 's/^dll_sha256\t//p' "$f")"
    [ -z "$gd" ] || [ "$gd" = "$GAME_DIR" ] || return 0
    SETS_RECORDED="$(sed -n 's/^set\t//p' "$f" | tr '\n' ' ')"
    if grep -qx $'flight\t1' "$f" && [[ " $SETS_RECORDED " != *" flight "* ]]; then SETS_RECORDED="flight $SETS_RECORDED"; fi
    SETS_RECORDED="${SETS_RECORDED% }"
    PATCH_REC="$(sed -n 's/^patch\t//p' "$f")"
    mapfile -t ROOTS_REC < <(sed -n -e 's/^root\t//p' -e 's/^flight_root\t//p' "$f")
    mapfile -t VERS_REC < <(sed -n -e 's/^ver\t//p' -e 's/^flight_ver\t//p' "$f")
    mapfile -t STATE_REC < <(sed -n 's/^state\t//p' "$f")
    if [ -n "$sha" ]; then   # records from 2.1.0 have no hash and are taken as they are
        dll="$(nc_dll)"
        [ -n "$dll" ] && [ "$(sha256sum "$dll" | cut -d' ' -f1)" = "$sha" ] || return 0
    fi
    NC_INSTALLED="$NC_RECORDED"
}
addon_record_lines() {   # addon_record_lines [recorded]: the add-ons as this run leaves them (or as recorded), for the record
    local s
    if [ "${1:-}" = recorded ]; then
        for s in $SETS_RECORDED; do printf 'set\t%s\n' "$s"; done
        if [ -n "$PATCH_REC" ]; then printf 'patch\t%s\n' "$PATCH_REC"; fi
        if [ "${#ROOTS_REC[@]}" -gt 0 ]; then printf 'root\t%s\n' "${ROOTS_REC[@]}"; fi
        if [ "${#VERS_REC[@]}" -gt 0 ]; then printf 'ver\t%s\n' "${VERS_REC[@]}"; fi
        if [ "${#STATE_REC[@]}" -gt 0 ]; then printf 'state\t%s\n' "${STATE_REC[@]}"; fi
        return 0
    fi
    for s in $SETS_ON; do printf 'set\t%s\n' "$s"; done
    if [ -n "$ADDON_PATCH" ]; then printf 'patch\t%s\n' "$ADDON_PATCH"; fi
    if [ "${#ADDON_ROOTS[@]}" -gt 0 ]; then printf 'root\t%s\n' "${ADDON_ROOTS[@]}"; fi
    if [ "${#ADDON_VERS[@]}" -gt 0 ]; then printf 'ver\t%s\n' "${ADDON_VERS[@]}"; fi
    if [ "${#ADDON_STATE_NEW[@]}" -gt 0 ]; then printf 'state\t%s\n' "${ADDON_STATE_NEW[@]}"; fi
}
write_record() {   # write_record <version> <protocol> <games> <red4ext> <backup> <dll sha256> <add-on lines>
    local f="$DATA_DIR/installed.tsv"; mkdir -p "$DATA_DIR"
    { printf 'version\t%s\nprotocol\t%s\ngame\t%s\nred4ext\t%s\ninstalled\t%s\nbackup\t%s\ngame_dir\t%s\ndll_sha256\t%s\n' \
          "${1:-unknown}" "$2" "$3" "$4" "$(date -Is)" "$5" "$GAME_DIR" "$6"
      if [ -n "$7" ]; then printf '%s\n' "$7"; fi
    } > "$f.part"
    flush "$f.part"; mv -f -- "$f.part" "$f"; flush "$f"
}
record_install() {   # record_install <version> <protocol> <games> <red4ext> <backup or "">: what is in place now
    local dll sha="" fl
    dll="$(nc_dll)"; [ -z "$dll" ] || sha="$(sha256sum "$dll" | cut -d' ' -f1)"
    fl="$(addon_record_lines)"
    write_record "$1" "$2" "$3" "$4" "$5" "$sha" "$fl"
    # the backup keeps it too, for the record to go back to when a later install is undone
    if [ -n "$5" ] && [ -f "$5/info.tsv" ]; then
        { printf 'dll_sha256\t%s\n' "$sha"; if [ -n "$fl" ]; then printf '%s\n' "$fl"; fi; } >> "$5/info.tsv"; flush "$5/info.tsv"
    fi
    NC_RECORDED="${1:-unknown}" NC_INSTALLED="${1:-unknown}" SETS_RECORDED="$SETS_ON" PATCH_REC="$ADDON_PATCH"
    ROOTS_REC=("${ADDON_ROOTS[@]}") VERS_REC=("${ADDON_VERS[@]}") STATE_REC=("${ADDON_STATE_NEW[@]}")
}
rerecord() {   # after a restore: the record describes the newest install still in place that came to its end, if any
    local b d; b="$(latest_backup)"
    while IFS= read -r d; do if ended "$d"; then b="$d"; break; fi; done < <(backups)
    if [ -n "$b" ] && [ -f "$b/info.tsv" ]; then
        write_record "$(sed -n 's/^nightcoop\t//p' "$b/info.tsv")" "" "" "$(sed -n 's/^red4ext\t//p' "$b/info.tsv")" "$b" \
            "$(sed -n 's/^dll_sha256\t//p' "$b/info.tsv" | tail -n1)" \
            "$(grep -E $'^(set|patch|root|ver|state|flight|flight_root|flight_ver)\t' "$b/info.tsv" || true)"
    else
        rm -f "$DATA_DIR/installed.tsv"
    fi
    read_installed
}
latest_release() {   # LATEST_STATUS (ok, none, error, offline) and LATEST_VER: the site's build for this game patch;
    # LATEST_FITS=0: no build lists the game's version (LATEST_VER is then the newest build)
    LATEST_STATUS=offline LATEST_VER="" LATEST_FITS=1
    [ -s "$TMP/releases.json" ] || download "$NIGHTCOOP_SITE/releases.json" "$TMP/releases.json" quiet 2>/dev/null || return 0
    IFS=$'\x1f' read -r LATEST_STATUS LATEST_VER _ _ _ _ _ LATEST_FITS _ < <(py pick "$TMP/releases.json" "$GAME_VER,$GAME_VER_ALT" "$NIGHTCOOP_SITE") \
        || LATEST_STATUS=error
}

# ------------------------------------------------------------------ check ----
do_check() {
    bold "Current state"
    if game_too_old; then warn "game ${GAME_VER:-$GAME_FILEVER} is older than patch $MIN_GAME_PATCH, the oldest this installer supports; update it in Steam"; fi
    local f v crt who lo lo_val lo_winmm mm log plugins rv kind want dlls app def rel
    v="$(red4ext_core_version "$GAME_DIR")"
    if [ -n "$v" ]; then
        if r4_supported "$v"; then row "RED4ext" "$v (supports game ${GAME_VER:-?})"
        elif r4_compat; then row "RED4ext" "$v, NightCoop's own build of it for game $GAME_VER"
        else row "RED4ext" "$v (DOES NOT support game ${GAME_VER:-?}; needs $(r4_needed); run install again)"; fi
    elif findci "$GAME_DIR" red4ext/RED4ext.dll >/dev/null 2>&1; then row "RED4ext" "RED4ext.dll present but bin/x64/winmm.dll (its loader) is missing"
    else row "RED4ext" "not installed"; fi
    plugins="$(findci "$GAME_DIR" red4ext/plugins 2>/dev/null || true)"
    f="$(nc_dll)"
    if [ -n "$f" ]; then
        v="$(pever "$f" product)"
        if [ -n "$NC_INSTALLED" ]; then rel=", release $NC_INSTALLED"
        elif [ -n "$NC_RECORDED" ]; then rel=", changed since this script installed $NC_RECORDED"
        else rel=""; fi
        row "NightCoop" "${v:+$v, }$(date -r "$f" +%F)$rel"
    else row "NightCoop" "not installed"; fi
    latest_release
    case "$LATEST_STATUS" in
        ok) if [ "$LATEST_FITS" != 1 ] && [ -n "$GAME_VER" ]; then
                row "NightCoop update" "NO BUILD for game $GAME_VER yet (the newest is $LATEST_VER, for other game versions); co-op waits for one"
            elif [ -z "$f" ]; then row "NightCoop update" "$LATEST_VER is the build for game ${GAME_VER:-?}; run '$0' to install it"
            elif [ "$NC_INSTALLED" = "$LATEST_VER" ]; then row "NightCoop update" "none; $LATEST_VER is the latest for game ${GAME_VER:-?}"
            elif [[ "$NC_INSTALLED" == local:* ]]; then row "NightCoop update" "installed from a local archive; the site's build for game ${GAME_VER:-?} is $LATEST_VER"
            elif [ -n "$NC_INSTALLED" ]; then row "NightCoop update" "$NC_INSTALLED -> $LATEST_VER available; run '$0 update'"
            else row "NightCoop update" "the site's build for game ${GAME_VER:-?} is $LATEST_VER; run '$0 update' to make sure it is the one installed"; fi ;;
        none) row "NightCoop update" "the site lists no builds" ;;
        *) row "NightCoop update" "unknown (could not reach $NIGHTCOOP_SITE)" ;;
    esac
    addon_rows
    nexus_rows
    IFS=$'\x1f' read -r app def < <(py ct-get "$STEAM_ROOT" "$APPID") || true
    if [ -n "$app" ]; then row "Proton for the game" "$app (chosen in Steam)"
    else row "Proton for the game" "not chosen; Steam uses ${def:-its default}"; fi
    if [ -z "$COMPAT" ]; then row "Proton prefix" "missing (launch the game once)"; return 0; fi
    IFS=$'\x1f' read -r crt who < <(py pecrt "$GAME_DIR/red4ext" "$GAME_DIR/bin/x64/winmm.dll") || true
    want="$RUNTIME_FLOOR"; [ -n "$crt" ] && ver_ge "$crt" "$want" && want="$crt"
    rv="$(runtime_version)"; kind="$(runtime_kind)"
    row "C++ runtime (prefix)" "$(runtime_verdict "$rv" "$want" "$kind")"
    if [ "$kind" != builtin ] && { [ -z "$rv" ] || ! ver_ge "$rv" "$RUNTIME_FLOOR"; }; then
        info "fix: run '$0' again (it installs the runtime); if that does not help:"
        protontricks_hint
    fi
    [ -n "$crt" ] && row "DLLs built with" "MSVC $crt (newest: $who)"
    dlls="$(dll_overrides)"
    case "$(reg_state "$dlls")" in
        ok) row "DLL override" "$dlls = native,builtin in the prefix registry" ;;
        noreg) row "DLL override" "prefix has no user.reg" ;;
        *) row "DLL override" "$dlls not set in the prefix registry" ;;
    esac
    IFS=$'\x1f' read -r lo lo_val lo_winmm < <(py lo-status "$STEAM_ROOT" "$APPID" "$dlls" "$GAME_ARGS") || true
    case "$lo" in ok|broken|missing)
        wrap_plan "$lo_val"
        IFS=$'\x1f' read -r lo lo_val lo_winmm < <(py lo-status "$STEAM_ROOT" "$APPID" "$dlls" "$GAME_ARGS" "$WRAP") || true ;;
    esac
    case "$lo" in
        ok) row "launch options" "$lo_val" ;;
        broken) row "launch options" "WINEDLLOVERRIDES present but placed after %command% or without it: $lo_val" ;;
        missing) row "launch options" "${lo_val:-empty}; recommended: $(py lo-merge "$lo_val" "$dlls" "$GAME_ARGS" "$WRAP" | cut -d$'\x1f' -f2)" ;;
        *) row "launch options" "Steam user config not found" ;;
    esac
    case "$lo" in ok|broken|missing) wrap_rows; redmod_rows ;; esac
    if [ "$(reg_state winmm)" != ok ] && [ "${lo_winmm:-}" != ok ]; then
        warn "neither override is set: Proton will ignore RED4ext's loader and the mod will not start"
    fi
    mm="$(cat /proc/sys/vm/max_map_count 2>/dev/null || echo 0)"
    if [ "$mm" -ge 1048576 ] 2>/dev/null; then row "vm.max_map_count" "$mm"
    else
        warn "vm.max_map_count is $mm; Cyberpunk 2077 wants 1048576 or more"
        is_arch_family && info "fix: echo 'vm.max_map_count = 1048576' | sudo tee /etc/sysctl.d/80-cyberpunk.conf && sudo sysctl --system"
    fi
    local logs; logs="$(findci "$GAME_DIR" red4ext/logs 2>/dev/null || echo /nonexistent)"
    log="$(newest "$logs" 1 'red4ext*.log')"
    if [ -n "$log" ]; then
        row "latest RED4ext log" "$(basename "$log")"
        grep -E 'is initializing|Product version|successfully initialized|did not initialize|plugin\(s\) loaded|has been loaded|\[error|\[critical' "$log" 2>/dev/null | head -n8 | sed 's/^/      /' || true
        [ -s "$log" ] || warn "the log is empty: RED4ext stopped before it could write (the error 998 symptom; run install again)"
    else
        row "latest RED4ext log" "none yet (game not started since install)"
    fi
    log="$(newest "$logs" 1 'nightcoop*.log')"; [ -n "$log" ] && row "latest NightCoop log" "$(basename "$log")"
    log=""; [ -n "$plugins" ] && log="$(newest "$plugins" 3 '*.log')"
    [ -n "$log" ] && row "crash/hang logs" "${log#"$GAME_DIR"/}"
    f="$(latest_backup)"; [ -n "$f" ] && row "latest backup" "$f"
    if [ -n "$f" ] && [ -f "$f/manifest.tsv" ] && ! ended "$f" && [ "$MODE" = check ]; then warn "the last install was cut off before its end: run '$0 update', which finishes it"; fi
    return 0
}

# ------------------------------------------------------- restore/uninstall ----
ASIDE=""   # where the player's settings files are copied to before an install is undone
settings_aside() {   # settings_aside <backup>: copy the files in which the mods of the sets keep settings (ADDON_STATE) into
    # <backup>/settings, but for those still as the mod shipped them. The first copy counts, should this have to run twice
    local e c p h fresh=(); local -A shipped=()
    ASIDE="$1/settings"
    for e in "${STATE_REC[@]}"; do IFS=$'\t' read -r c p h <<<"$e"; shipped["${p,,}"]="$h"; done
    while IFS= read -r e; do
        if [ -e "$ASIDE/$e" ] || [ "$(sha256sum < "$GAME_DIR/$e" | cut -d' ' -f1)" = "${shipped["${e,,}"]:-}" ]; then continue; fi
        if ! { mkdir -p "$ASIDE/$(dirname "$e")" && cp -p -- "$GAME_DIR/$e" "$ASIDE/$e.part"; }; then
            for e in "$e" "${fresh[@]}"; do rm -f -- "$ASIDE/$e.part"; done
            fail "your mods' settings could not be copied into $ASIDE (see above), so nothing was undone. Make room there, then run this again"
        fi
        fresh+=("$e")
    done < <(state_paths)
    if [ "${#fresh[@]}" = 0 ]; then return 0; fi
    flush "$ASIDE"   # whole before they get their names, as the first copy counts
    for e in "${fresh[@]}"; do mv -f -- "$ASIDE/$e.part" "$ASIDE/$e"; done
    flush "$ASIDE"
}
settings_note() {   # after that: those the game folder still has as they were need no copy; the others are named
    local e n=0
    if [ -z "$ASIDE" ] || [ ! -d "$ASIDE" ]; then return 0; fi
    while IFS= read -r e; do
        if cmp -s "$ASIDE/$e" "$GAME_DIR/$e"; then rm -f -- "$ASIDE/$e"; else n=$((n + 1)); fi
    done < <(cd "$ASIDE" && find . -type f -printf '%P\n')
    find "$ASIDE" -depth -type d -empty -delete
    if [ "$n" -gt 0 ]; then
        info "Your mods' settings, as they were ($n files), are kept in $ASIDE:"
        info "to have them back, copy what is in that folder into the game folder once the mods are installed again."
    fi
}
restore_one() {   # restore_one <backup dir>
    local b="$1" missing left had key name prev
    bold "Restoring from $b"
    if [ -f "$b/info.tsv" ]; then
        local recorded; recorded="$(sed -n 's/^game_dir\t//p' "$b/info.tsv")"
        [ -z "$recorded" ] || [ "$recorded" = "$GAME_DIR" ] || warn "this backup was made for $recorded; restoring into $GAME_DIR"
    fi
    if [ -f "$b/manifest.tsv" ]; then
        [ -n "$ASIDE" ] || settings_aside "$b"
        IFS=$'\x1f' read -r missing left < <(py tree-restore "$b/manifest.tsv" "$b/game" "$GAME_DIR") \
            || fail "restoring the game folder from $b failed (see above). Run this again once that is solved: it starts over"
        ok "game folder restored"
        [ "${missing:-0}" = 0 ] || warn "$missing backed-up file(s) were missing from the backup"
        [ -z "$left" ] || info "left in place because they now hold other files (logs, other mods): $left"
    elif [ -d "$b/game" ] && [[ "$(basename "$b")" == nightcoop-backup-* ]]; then   # backup made by the 1.x (Bazzite) script
        settings_aside "$b"
        if [ -f "$b/game/bin/x64/winmm.dll" ]; then cp -a "$b/game/bin/x64/winmm.dll" "$GAME_DIR/bin/x64/winmm.dll"; else rm -f "$GAME_DIR/bin/x64/winmm.dll"; fi
        rm -rf "$GAME_DIR/red4ext"
        if [ -d "$b/game/red4ext" ]; then cp -a "$b/game/red4ext" "$GAME_DIR/red4ext"; fi
        ok "game folder restored (backup from the earlier script)"
    else fail "$b is not complete: its install stopped before it changed anything, so there is nothing to undo"
    fi
    if [ -n "$COMPAT" ] && [ -d "$b/prefix-runtime" ] && [ -n "$(ls -A "$b/prefix-runtime" 2>/dev/null)" ]; then
        cp -a "$b/prefix-runtime/." "$SYS32/"
        ok "prefix C++ runtime restored ($(runtime_version))"
    fi
    if [ -n "$COMPAT" ] && [ -f "$b/registry.tsv" ] && [ -f "$USERREG" ]; then
        wait_prefix_idle 30 || fail "Wine is still running in the game's prefix; wait a moment and try again"
        while IFS=$'\t' read -r had key name prev; do
            if [ "$had" = 1 ]; then py reg-set "$USERREG" "$key" "$name" "$prev"; else py reg-del "$USERREG" "$key" "$name"; fi
        done < "$b/registry.tsv"
        ok "prefix registry override restored"
    fi
    flush "$GAME_DIR" ${COMPAT:+"$COMPAT"}; date -Is > "$b/RESTORED"; flush "$b/RESTORED"
}

old_note() {   # old_note <what to do>: after a restore, what is back in the game folder may be for an older game patch
    local v e list=()
    if game_too_old; then return 0; fi
    v="$(red4ext_core_version "$GAME_DIR")"
    if [ -n "$v" ] && ! r4_supported "$v" && ! r4_compat; then list+=("RED4ext $v"); fi
    old_parts any
    for e in $TOO_OLD; do list+=("$(name_of "$e")"); done
    [ "${#list[@]}" -gt 0 ] || return 0
    warn "back in place, but made for an older game patch: $(listing "${list[@]}")"
    info "Game ${GAME_VER:-?} can end while it starts with them: $1"
}

do_restore() {
    game_running && fail "Cyberpunk 2077 is running; quit it first"
    local latest b; latest="$(latest_backup)"; b="${RESTORE_DIR:-$latest}"
    [ -n "$b" ] || fail "no backup to restore (looked in $BACKUP_ROOT)"
    [ -d "$b" ] || fail "no such backup folder: $b"
    [ -n "$RESTORE_DIR" ] || info "most recent backup: $b"
    confirm "Restore the game folder and prefix from this backup?" || { info "aborted"; exit 1; }
    restore_one "$b"
    # the game folder is back to the install before this one; an older backup restored
    # out of turn leaves it in no recorded state
    if [ "$b" = "$latest" ]; then rerecord; else rm -f "$DATA_DIR/installed.tsv"; read_installed; fi
    b="$(latest_backup)"
    if [ -n "$b" ] && [ -f "$b/manifest.tsv" ] && ! ended "$b"; then
        warn "the install before this one was cut off, and its part of the files is in place again: run '$0 restore' once more to undo that too, or '$0 update' to finish it"
    fi
    old_note "run '$0' before you play."
    settings_note
    info "Steam's launch options and Proton choice were not changed; adjust them under Properties if you wish."
}

do_uninstall() {
    game_running && fail "Cyberpunk 2077 is running; quit it first"
    local b n=0
    [ -n "$(latest_backup)" ] || fail "nothing to uninstall: no install backups in $BACKUP_ROOT"
    confirm "Undo every NightCoop install made by this script, newest first?" || { info "aborted"; exit 1; }
    while b="$(latest_backup)" && [ -n "$b" ]; do restore_one "$b"; n=$((n + 1)); done
    rm -f "$DATA_DIR/installed.tsv"; read_installed
    echo
    ok "$n install(s) undone; backups (and any save copies) remain in $BACKUP_ROOT"
    old_note "update or delete them before you play."
    settings_note
    info "Steam's launch options and Proton choice were not changed; adjust them under Properties if you wish."
}

# ---------------------------------------------------------------- install ----
NC_STATUS="" NC_VER="" NC_URL="" NC_SHA="" NC_GAMES="" NC_PROTO="" NC_R4="" NC_MATCHED="" NC_YANKED="" NC_PRESENT=""
PLAN_ADDED=0 PLAN_REPLACED=0 PLAN_REMOVED=0 PLAN_SAME=0 PLAN_GROW=0 PLAN_KEEP=0 ROOM_HOME=0 PREV_MANIFESTS="" PLAN_STALE=() PLAN_OTHER=() FILES_CHANGE=0 PREFIX_CHANGE=0 STEAM_CHANGE=0 SAVE_AUTO=""
CUT_SETS="" SETS_ON="" ADDON_PATCH="" ADDON_ROOTS=() ADDON_VERS=() ADDON_STATE_NEW=() ADDON_PLAN=() ADDON_KEEP=() ADDON_DROP=() ADDON_GONE=() ADDON_NOPL=() ADDON_MISSING=() ADDON_FAILED=() ADDON_OLD=() ADDON_HAVE=" " ADDON_USED=" " TOO_OLD=" " TAKEN=" " PROTECT=()
NC_ROOT="" NC_DLL_REL="" NC_PLUGIN_DIR="" NC_PORT="r6/scripts/NightCoopFlight" R4_CHOICE="" R4_FINAL="" RT_WANT="" RT_TARGET="" RV="" RK="" NEED_RT=0
VCREDIST_VER="" REG_STATE="" LO_STATE="" LO_VALUE="" LO_WINMM="" RESTART_STEAM=0 DLLS="winmm"
WRAP="" GP_WANT="" GP_WHY="" GP_USED=0 MH_WHY="" MH_MISSING="" MH_USED=0 MH_WRAPPER=0 RM_USED=0 RM_WANT="" RM_MODS=0
TOOL_NAME="" TOOL_DIR="" TOOL_REASON="" TOOL_LABEL="" TOOL_STATE="none"

step_nightcoop() {
    bold "NightCoop build"
    local local_sha=""
    if [ -n "$NIGHTCOOP_ZIP" ]; then
        [ -f "$NIGHTCOOP_ZIP" ] || fail "no such file: $NIGHTCOOP_ZIP"
        local_sha="$(sha256sum "$NIGHTCOOP_ZIP" | cut -d' ' -f1)"
        ok "local archive: $NIGHTCOOP_ZIP"
    fi
    NC_STATUS=offline
    if download "$NIGHTCOOP_SITE/releases.json" "$TMP/releases.json" quiet 2>/dev/null; then
        IFS=$'\x1f' read -r NC_STATUS NC_VER NC_URL NC_SHA NC_GAMES NC_PROTO NC_R4 NC_MATCHED NC_YANKED \
            < <(py pick "$TMP/releases.json" "$GAME_VER,$GAME_VER_ALT" "$NIGHTCOOP_SITE" "$local_sha") || NC_STATUS=error
    else
        warn "could not reach $NIGHTCOOP_SITE; working offline"
    fi
    case "$NC_STATUS" in
        match)
            ok "archive verified: NightCoop $NC_VER for game $NC_GAMES, protocol $NC_PROTO${NC_R4:+, bundles RED4ext $NC_R4} (SHA-256 matches the site)"
            [ "$NC_YANKED" = 1 ] && warn "the developers have withdrawn (yanked) this build"
            [ "$NC_MATCHED" = 1 ] || warn "this build does not list game version '${GAME_VER:-unknown}'; it may refuse to load" ;;
        ok)
            if [ -n "$NIGHTCOOP_ZIP" ]; then
                [ "$(basename "$NIGHTCOOP_ZIP")" != "$(basename "${NC_URL:-none}")" ] || \
                    fail "SHA-256 mismatch: $NIGHTCOOP_ZIP has the name of the published $NC_VER archive but different content; delete it and run again without --nightcoop-zip"
                warn "this archive is not listed on $NIGHTCOOP_SITE, so it cannot be verified (the site's build for this game version is $NC_VER)"
                NC_VER="local:$(basename "$NIGHTCOOP_ZIP")"; NC_PROTO=""
            else
                if [ "$NC_MATCHED" != 1 ] && [ -n "$GAME_VER" ]; then   # it would load, analyse nothing and offer no Co-op
                    fail "NightCoop has no build for game $GAME_VER yet (the newest is $NC_VER), and a build turns co-op off on a game version it has not analysed. Nothing was changed; run this again once $NIGHTCOOP_SITE lists a build for $GAME_VER, or play on a game version it lists."
                fi
                ok "build for game ${GAME_VER:-?}: NightCoop $NC_VER (for game $NC_GAMES, protocol $NC_PROTO${NC_R4:+, bundles RED4ext $NC_R4})"
                [ "$NC_MATCHED" = 1 ] || warn "NightCoop $NC_VER does not list game version '${GAME_VER:-unknown}'; it may refuse to load"
                [ -n "$NC_URL" ] || fail "the site lists no download for $NC_VER; download it from $NIGHTCOOP_SITE and pass --nightcoop-zip FILE"
                local name cache="$CACHE_DIR/nightcoop"; name="$(basename "${NC_URL%%\?*}")"
                if [ -n "$NC_SHA" ] && [ -f "$cache/$name" ] && sha_check "$cache/$name" "$NC_SHA"; then
                    NIGHTCOOP_ZIP="$cache/$name"
                    ok "$name was downloaded before; SHA-256 matches the site's release list"
                else
                    NIGHTCOOP_ZIP="$TMP/$name"
                    download "$NC_URL" "$NIGHTCOOP_ZIP" || fail "download failed: $NC_URL"
                    if [ -z "$NC_SHA" ]; then warn "the site publishes no checksum for this archive"
                    elif sha_check "$NIGHTCOOP_ZIP" "$NC_SHA"; then
                        ok "SHA-256 matches the site's release list"
                        if [ "$DRY_RUN" != 1 ] && mkdir -p "$cache"; then   # kept for the next run, in place of older builds
                            find "$cache" -mindepth 1 -maxdepth 1 -type f ! -name "$name" -delete 2>/dev/null || true
                            cp "$NIGHTCOOP_ZIP" "$cache/$name.part" && mv -f "$cache/$name.part" "$cache/$name" || true
                        fi
                    else fail "SHA-256 mismatch for the downloaded $NIGHTCOOP_ZIP"; fi
                fi
            fi ;;
        none|error|offline)
            [ "$NC_STATUS" = none ] && warn "the site lists no builds"
            [ "$NC_STATUS" = error ] && warn "the site's release list could not be read"
            [ -n "$NIGHTCOOP_ZIP" ] || fail "cannot work out what to download; get the archive from $NIGHTCOOP_SITE and pass --nightcoop-zip FILE"
            warn "installing $NIGHTCOOP_ZIP without verification"
            NC_VER="local:$(basename "$NIGHTCOOP_ZIP")" ;;
    esac
    return 0
}

step_stage() {
    mkdir -p "$TMP/nc" "$TMP/stage"
    py unzip "$NIGHTCOOP_ZIP" "$TMP/nc" || fail "could not unpack $NIGHTCOOP_ZIP"
    IFS=$'\x1f' read -r NC_ROOT NC_DLL_REL < <(py ncroot "$TMP/nc") \
        || fail "the archive has no red4ext/plugins/<name>/NightCoop.dll; is it a NightCoop release?"
    find "$NC_ROOT" -mindepth 1 -maxdepth 1 -type d ! -name __MACOSX -exec cp -a {} "$TMP/stage/" \;
    local skipped port; skipped="$(find "$NC_ROOT" -mindepth 1 -maxdepth 1 -type f -printf '%f ' || true)"
    NC_PLUGIN_DIR="$(dirname "$NC_DLL_REL")"
    port="$(findci "$TMP/stage" "$NC_PORT" 2>/dev/null || true)"
    if [ -n "$port" ]; then mv -- "$port" "$TMP/port"; fi
    ok "archive holds $(find "$TMP/stage" -type f | wc -l) files for the game folder, plugin $NC_DLL_REL"
    [ -z "$skipped" ] || info "top-level documents left out of the game folder: $skipped"
    # NightCoop's co-op port of Let There Be Flight stays out: it reads members of the scripts of 0.3, which closes game
    # 2.51 while it starts. 0.4 removed them, so the port does not compile beside it, and one script that does not
    # compile stops every mod's, NightCoop's included. (Without Let There Be Flight it compiles to nothing.)
    if [ -z "$port" ]; then return 0; fi
    # (grep -c reads to the end: with -q, sed would be stopped early, and find would say so)
    if [ "$(find "$TMP/port" -type f -iname '*.reds' -exec sed 's://.*::' {} + | grep -cE 'audioUpdate|UpdateAudioParams|UpdateDynamic')" != 0 ]; then
        info "left out: NightCoop's port of Let There Be Flight 0.3 ($NC_PORT), which beside 0.4, the first for game 2.51, would stop every script from compiling"
    else
        info "left out: NightCoop's port of Let There Be Flight ($NC_PORT), which has changed since this script was made; look for a newer nightcoop-linux"
    fi
}

step_red4ext() {
    bold "RED4ext"
    local inst bundled rel_ver="$RED4EXT_VER" src r4dir="$TMP/r4" c d v name="red4ext-$RED4EXT_VER.zip" cache="$CACHE_DIR/red4ext"
    inst="$(red4ext_core_version "$GAME_DIR")"
    bundled="$(red4ext_core_version "$TMP/stage")"
    if [ -n "$RED4EXT_ZIP" ]; then   # a local archive may hold a different release than the pinned one
        [ -f "$RED4EXT_ZIP" ] || fail "no such file: $RED4EXT_ZIP"
        mkdir -p "$r4dir"; py unzip "$RED4EXT_ZIP" "$r4dir" || fail "could not unpack $RED4EXT_ZIP"
        rel_ver="$(red4ext_core_version "$r4dir")"
        [ -n "$rel_ver" ] || fail "$RED4EXT_ZIP is not a RED4ext release (needs red4ext/RED4ext.dll and bin/x64/winmm.dll)"
    fi
    info "installed: ${inst:-none}; bundled with NightCoop: ${bundled:-none}; ${RED4EXT_ZIP:+local }release: $rel_ver"
    [ -z "$GAME_FILEVER" ] || info "game ${GAME_VER:-?} needs RED4ext $(r4_needed)"
    # The newest candidate that supports the installed game. On a tie the bundled copy wins
    # (NightCoop pairs it with its build), then the release, then what is installed.
    R4_CHOICE=""
    for c in bundled release installed; do
        case "$c" in bundled) v="$bundled" ;; release) v="$rel_ver" ;; installed) v="$inst" ;; esac
        if [ -n "$v" ] && r4_supported "$v" && { [ -z "$R4_CHOICE" ] || ! ver_ge "$R4_FINAL" "$v"; }; then
            R4_CHOICE="$c"; R4_FINAL="$v"
        fi
    done
    if newer_game && [ -n "$bundled" ] && [ -z "$RED4EXT_ZIP" ]; then   # a patch newer than this script knows: the
        R4_CHOICE=bundled; R4_FINAL="$bundled"   # RED4ext NightCoop bundles is made for it, whatever its number
        info "game ${GAME_VER:-?} is newer than this script knows: it gets the RED4ext that NightCoop bundles for it"
    elif [ -z "$R4_CHOICE" ]; then
        if [ -n "$bundled" ]; then R4_CHOICE=bundled; R4_FINAL="$bundled"; else R4_CHOICE=release; R4_FINAL="$rel_ver"; fi
        warn "no RED4ext at hand is known to support game ${GAME_VER:-?}; using $R4_FINAL"
    fi
    if [ -n "$inst" ] && ! r4_supported "$inst" && ! r4_compat; then
        warn "the installed RED4ext $inst does not support game ${GAME_VER:-?} (NightCoop would not load); it will be replaced"
    fi
    case "$R4_CHOICE" in
        bundled)
            ok "using RED4ext $bundled from the NightCoop archive" ;;
        installed)
            py rmci "$TMP/stage" "${RED4EXT_CORE[@]}"
            ok "keeping the installed RED4ext $inst, which is newer and supports this game" ;;
        release)
            if [ -n "$RED4EXT_ZIP" ]; then
                src="$RED4EXT_ZIP"
            else
                src=""   # a copy at hand, with the pinned SHA-256: an earlier run's, or one downloaded in a browser
                for d in "$cache" "${NEXUS_DIRS[@]}"; do
                    if [ -f "$d/$name" ] && sha_check "$d/$name" "$RED4EXT_SHA"; then src="$d/$name"; break; fi
                done
                if [ -z "$src" ] && [ "$NO_GITHUB" = 1 ]; then
                    if r4_instead "$inst" "$bundled"; then return 0; fi
                    fail "--no-github-downloads: download $RED4EXT_URL in a browser into $(listing "${NEXUS_DIRS[@]}") and run this again (or pass --red4ext-zip FILE)"
                elif [ -z "$src" ]; then
                    src="$TMP/$name"
                    if ! download "$RED4EXT_URL" "$src"; then
                        warn "RED4ext $RED4EXT_VER could not be downloaded from GitHub"
                        if r4_instead "$inst" "$bundled"; then return 0; fi
                        fail "run this again later, or download $RED4EXT_URL in a browser into $(listing "${NEXUS_DIRS[@]}") first"
                    fi
                fi
                mkdir -p "$r4dir"; py unzip "$src" "$r4dir" || fail "could not unpack $src"
                [ -n "$(red4ext_core_version "$r4dir")" ] || fail "unexpected RED4ext archive layout"
            fi
            if sha_check "$src" "$RED4EXT_SHA"; then
                ok "RED4ext $rel_ver archive verified (SHA-256)"
                if [ "$DRY_RUN" != 1 ] && [ "$(dirname "$src")" != "$cache" ] && mkdir -p "$cache"; then   # kept for the next run, in
                    find "$cache" -mindepth 1 -maxdepth 1 -type f ! -name "$name" -delete 2>/dev/null || true   # place of an older one
                    cp "$src" "$cache/$name.part" && mv -f "$cache/$name.part" "$cache/$name" || true
                fi
            elif [ -n "$RED4EXT_ZIP" ] && [ "$(py vge "$rel_ver" "$RED4EXT_VER" && py vge "$RED4EXT_VER" "$rel_ver" && echo same)" != same ]; then
                warn "RED4ext $rel_ver from $RED4EXT_ZIP cannot be verified (only $RED4EXT_VER is pinned)"
            else fail "SHA-256 mismatch for $src (expected $RED4EXT_SHA)"; fi
            py rmci "$TMP/stage" "${RED4EXT_CORE[@]}"
            py merge "$r4dir" "$TMP/stage"
            if [ -n "$bundled" ]; then ok "RED4ext $rel_ver will replace the bundled $bundled"; else ok "RED4ext $rel_ver will be installed"; fi ;;
    esac
}

# ------------------------------------------------------------------ add-ons ----
addon_lines() {   # addon_lines [all]: the add-on table's lines for the installed game patch (or all of them)
    local comp patch rest
    while read -r comp patch rest; do
        [ -n "$comp" ] || continue
        if [ "${1:-}" = all ] || [ "$patch" = "$GAME_VER" ] || [ "$patch" = "$GAME_VER_ALT" ]; then echo "$comp $patch $rest"; fi
    done <<<"$ADDON_SETS"
}
addon_parts() {   # each component once: name sets kind rule version-file
    local comp patch sets kind rule probe rest seen=" "
    while read -r comp patch sets kind rule probe rest; do
        if [[ "$seen" != *" $comp "* ]]; then seen+="$comp "; echo "$comp $sets $kind $rule $probe"; fi
    done < <(addon_lines all)
}
name_of() { echo "${1//_/ }"; }   # name_of <component>: its name for people
nexus_until() {   # nexus_until <patch>: "<patch>=<time>" once a newer patch replaced it (NEXUS_UNTIL), or "-"
    local e
    for e in $NEXUS_UNTIL; do if [ "${e%%=*}" = "$1" ]; then echo "$e"; return 0; fi; done
    echo -
}
set_label() { case "$1" in flight) echo "Let There Be Flight" ;; eqex) echo "Equipment-EX" ;; *) echo "the mod set" ;; esac; }
listing() { local IFS=,; local s="$*"; echo "${s//,/, }"; }   # listing <items...>: "a, b, c"
listing_and() { listing "$@" | sed 's/, \([^,]*\)$/ and \1/'; }   # listing_and <items...>: "a, b and c"
in_sets_on() {   # in_sets_on <sets>: one of its comma-separated sets is on ("mods+eqex": both of them)
    local s p
    for s in ${1//,/ }; do
        for p in ${s//+/ }; do [[ " $SETS_ON " == *" $p "* ]] || continue 2; done
        return 0
    done
    return 1
}
has_pl() { findci "$GAME_DIR" archive/pc/ep1 >/dev/null 2>&1; }   # Phantom Liberty is installed
needs_pl() { [[ " $(needs_of "$1") " == *" Phantom_Liberty "* ]]; }
recorded_roots() {   # recorded_roots <component>: what the last install put in place for it
    local e; for e in "${ROOTS_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then echo "${e#*$'\t'}"; fi; done
}
min_of() { local e; for e in $FRAMEWORK_MIN; do if [ "${e%%:*}" = "$1" ]; then echo "${e#*:}"; fi; done; }   # min_of <framework>: its first release for the patch
old_parts() {   # TOO_OLD: the components the last install put in place for an older game patch: a framework before its first
    # release for this one (FRAMEWORK_MIN), a Nexus mod before the oldest known to work with it (the table's version), or
    # one that uploads a file per patch, at times with the same version ("+(2.51)"), put in place for another patch.
    # old_parts any: the frameworks in the game folder that nobody recorded as well
    local comp patch probe ver src v min e list=() other=" "
    local -A put=() got=()
    for e in "${ROOTS_REC[@]}"; do put["${e%%$'\t'*}"]=1; done
    for e in "${VERS_REC[@]}"; do IFS=$'\t' read -r comp v _ <<<"$e"; got["$comp"]="$v"; done
    while read -r comp patch _ _ _ probe ver src _; do
        [ -n "${put["$comp"]:-}" ] || { [ "${1:-}" = any ] && [[ "$src" != nexus:* ]]; } || continue
        if [[ "$src" == nexus:*":+($patch)"* ]] && [ "$PATCH_REC" != "$patch" ]; then other+="$comp "; continue; fi
        if [[ "$src" == nexus:* ]]; then min="$ver" v="${got["$comp"]:-}"
        else
            min="$(min_of "$comp")" v=""
            e="$(findci "$GAME_DIR" "$probe" 2>/dev/null || true)"; [ -z "$e" ] || v="$(release_of "$comp" "$e")"
        fi
        if [ -n "$min" ] && [ -n "$v" ]; then list+=("$comp=$v=$min"); fi
    done < <(addon_lines)
    TOO_OLD=" "; [ "${#list[@]}" = 0 ] || TOO_OLD+="$(py older "${list[@]}" | tr '\n' ' ')"
    TOO_OLD+="${other# }"
}
ends_newer() {   # on a game patch newer than the table knows: what the add-ons in place can do, and the way out
    echo "a framework made for an older game patch can end game ${GAME_VER:-?} while it starts: if it does, run '$0 uninstall' (it keeps a copy of your mods' settings) until a newer nightcoop-linux is out"
}
with_release() {   # with_release <component>: its name for people, with the release on record
    local e c v; for e in "${VERS_REC[@]}"; do IFS=$'\t' read -r c v _ <<<"$e"; if [ "$c" = "$1" ]; then echo "$(name_of "$1") $v"; return 0; fi; done
    name_of "$1"
}
present_root() {   # present_root <component>: the first of its recorded files or folders still in the game folder
    local r d; while IFS= read -r r; do d="$(findci "$GAME_DIR" "${r%/}" 2>/dev/null || true)"; if [ -n "$d" ]; then echo "$d"; return 0; fi; done < <(recorded_roots "$1")
}
gone_parts() {   # components an earlier version installed that the table no longer has (their files go as stale)
    local e c known=" " seen=" "
    while read -r c _; do known+="$c "; done < <(addon_parts)
    for e in "${ROOTS_REC[@]}"; do
        c="${e%%$'\t'*}"
        if [[ "$known$seen" != *" $c "* ]]; then seen+="$c "; echo "$c"; fi
    done
}
needs_of() { local e; for e in $ADDON_NEEDS; do if [ "${e%%:*}" = "$1" ]; then tr ',' ' ' <<<"${e#*:}"; fi; done; }
restage() {   # restage <root>...: these files and folders as the game folder has them, so the plan finds
    # them unchanged and the new manifest still counts them as this script's (a later drop removes them)
    local r d rel
    for r in "$@"; do
        d="$(findci "$GAME_DIR" "${r%/}" 2>/dev/null || true)"; [ -n "$d" ] || continue
        rel="${d#"$GAME_DIR"/}"; mkdir -p "$TMP/stage/$(dirname "$rel")"
        cp -a --remove-destination "$d" "$TMP/stage/$(dirname "$rel")/"   # a staged file may be a hard link: replaced, not written through
    done
}
keep_recorded() {   # keep_recorded <component>: leave it as the last install put it
    local r e roots=()
    while IFS= read -r r; do roots+=("$r"); ADDON_ROOTS+=("$1"$'\t'"$r"); done < <(recorded_roots "$1")
    restage "${roots[@]}"
    if [ "$1" = GEAR ]; then gear_props "$TMP/stage"; fi   # a copy from before 4.0.0 lacks the line
    for e in "${VERS_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then ADDON_VERS+=("$e"); fi; done
    for e in "${STATE_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then ADDON_STATE_NEW+=("$e"); fi; done
    ADDON_HAVE+="$1 "
}
leave_out() {   # leave_out <component>: it is not put in place this time. What an earlier install put in place for it goes
    # (into the backup); what the player set in it stays for its return: its settings files (ADDON_STATE) in the game
    # folder, and on record its release and the copies of them it shipped
    local e known=0
    if [ -n "$(recorded_roots "$1")" ]; then ADDON_OLD+=("$(with_release "$1")"); TAKEN+="$1 "; fi
    for e in "${VERS_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then ADDON_VERS+=("$e"); known=1; fi; done
    [ "$known" = 1 ] || return 0   # this script never installed it
    for e in "${STATE_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then ADDON_STATE_NEW+=("$e"); fi; done
    keep_settings "$1"
}
state_paths() {   # state_paths [component]: the settings files (ADDON_STATE) in the game folder, of one component or of all
    local c p args=()
    while read -r c p; do
        if [ -n "$c" ] && [ "$c" != "*" ] && [ "$c" = "${1:-$c}" ]; then args+=(-o -ipath "./$p"); fi
    done <<<"$ADDON_STATE"
    [ "${#args[@]}" -gt 0 ] || return 0
    (cd "$GAME_DIR" && find . -type f \( "${args[@]:1}" \) -printf '%P\n' 2>/dev/null || true)
}
keep_settings() {   # keep_settings <component>: its settings files in the game folder are not removed as stale
    local e; while IFS= read -r e; do PROTECT+=("$e"); done < <(state_paths "$1")
}
kept_notes() {   # --keep-other-mods: what was installed by hand and does not go with this game patch, or with the mod set
    local comp probe f v min old=()
    while read -r comp _ _ _ _ probe _; do
        min="$(min_of "$comp")"
        if [ -z "$min" ] || [[ "$ADDON_HAVE" == *" $comp "* ]] || [ -n "$(recorded_roots "$comp")" ]; then continue; fi
        f="$(findci "$GAME_DIR" "$probe" 2>/dev/null || true)"; [ -n "$f" ] || continue
        v="$(pever "$f" | cut -d. -f1-3)"
        if [ -n "$v" ] && ! ver_ge "$v" "$min"; then old+=("$(name_of "$comp") $v"); fi
    done < <(addon_lines)
    if [ "${#old[@]}" -gt 0 ]; then
        warn "$(listing_and "${old[@]}"), which this script did not install, $([ "${#old[@]}" = 1 ] && echo "is" || echo "are") for an older game patch and can end game ${GAME_VER:-?} while it starts: update or delete $([ "${#old[@]}" = 1 ] && echo "it" || echo "them")"
    fi
    if in_sets_on mods && findci "$GAME_DIR" r6/scripts/GarageCore >/dev/null 2>&1; then
        warn "Garage 1 (r6/scripts/GarageCore), which this script did not install, stops every script from compiling beside the set's Vehicle Core 2: update or delete it"
    fi
}
gear_props() {   # gear_props <folder with its files>: GEAR's file for ArchiveXL does not say which parts of V its patches change
    # (props), and ArchiveXL 1.29 skips such a patch, where 1.28 took it as all of them. So all are named here: without
    # them its weapons would not show on V. A file that names them (a later release) stays as it is
    local f; f="$(findci "$1" archive/pc/mod/GEAR.archive.xl 2>/dev/null || true)"
    if [ -z "$f" ] || grep -q 'props:' "$f"; then return 0; fi
    sed -i 's/^\( *\)targets:\(\r\{0,1\}\)$/\1props: [ appearances, entity, components, resolvedDependencies, visualTags ]\2\n&/' "$f"
}
state_files() {   # state_files <component> <its unpacked files>: the player keeps the files the mod writes to
    local c p e pats=()
    while read -r c p; do if [ -n "$c" ] && { [ "$c" = "*" ] || [ "$c" = "$1" ]; }; then pats+=("$p"); fi; done <<<"$ADDON_STATE"
    [ "${#pats[@]}" -gt 0 ] || return 0
    : > "$TMP/addons/$1.state"
    for e in "${STATE_REC[@]}"; do if [ "${e%%$'\t'*}" = "$1" ]; then printf '%s\n' "${e#*$'\t'}" >> "$TMP/addons/$1.state"; fi; done
    while IFS=$'\x1f' read -r p e; do
        if [ -n "$p" ]; then ADDON_STATE_NEW+=("$1"$'\t'"$p"$'\t'"$e"); fi
    done < <(py keep-state "$2" "$GAME_DIR" "$TMP/addons/$1.state" "${pats[@]}")
    keep_settings "$1"   # also those its new release no longer brings
}
nexus_file() {   # nexus_file <component>: which file to download, of a mod with several
    case "$1" in
        A.G.I.S.) echo "the main file, A.G.I.S. - All Game Items Store" ;;
        No_Intro_Videos) echo "the archive file" ;;
        Virtual_Atelier) echo "the main file Virtual Atelier, not its Translation sources" ;;
        Virtual_Car_Dealer) echo "the main file Virtual Car Dealer, not its ClaimVehicles or Browser Extension files" ;;
        Drive_an_Aerial_Vehicle) echo "the main file Drive an Aerial Vehicle, not the translation or sample files" ;;
        Himiko_Buns_Hair) echo "the main file, ZXR - CCXL - Himiko Hair Buns, not the Immersive Third Person Patch" ;;
        Cyber_Drift) echo "the Light file" ;;
        Zenitex_Virtual_Atelier) ;;
        Zenitex_Core_Dependency) echo "the main file, not No Camo, Black Decals or a colour set" ;;
        Zenitex_*_*) echo "the main file, not Alt. Colors or GS" ;;
        Comfy_Boots) echo "the Female V and Male V file" ;;
        Vehicle_Pack_Basic_1) echo "Car Pack 1" ;;
        Vehicle_Pack_Basic_2) echo "Car Pack 2" ;;
        Bikes_of_the_Dark_Future) echo "the mandatory main file, BDF_DRe_ArchV4" ;;
        Toyota_Supra_HKS) echo "the main file, KRNLNIK Toyota Supra MK5 HKS Widebody" ;;
        Porsche_911_GT3_RS) echo "the Main File" ;;
        Material_and_Texture_Override) echo "the Legacy file, not REDmod" ;;
        Vehicle_Customizer) echo "the main file, SVE 4dot1" ;;
        Immersive_Audio_Distance) echo "the main file for 2.51, Immersive Audio Distance (2.51)" ;;
        Toyota_GR_Yaris) echo "the main file Toyota Yaris GR All Purpose Drive Spec, not the Drift Handling Spec" ;;
        Toyota_GR_Yaris_Rocket_Bunny) echo "GR YARIS Rocket Bunny Kit, among the main files" ;;
        Nissan_Silvia_S14) echo "the main file, S14 Nomad Main files and Livery 1" ;;
        VendorsXL) echo "the main file, not the template and example files" ;;
        Equipment_EX) echo "the main file, not the Hide Hub Buttons patch" ;;
        Fifth_Element_Collection) echo "ALL IN ONE - Fifth Element Collection" ;;
        Dexter_Pants) echo "Dexter's Pants" ;;
        Dexter_Vest) echo "Dexter's Vest" ;;
        Dexter_Shoes) echo "Dexter's Shoes" ;;
        Street_Ninja_Remake) echo "the main file, STREET NINJA REMAKE - MAIN" ;;
        Street_Ninja_Shop) echo "STREET NINJA STREETWEAR SHOP, among the optional files" ;;
        Nola_Virtual_Boutique) echo "ND_female_virtual_boutique" ;;
        Preem_Hair) echo "Preem Hair (2K), not the 4K file" ;;
        Wolfcut_Messy) echo "Messy Wolfcut - CCXL" ;;
        Wolfcut_Emo) echo "Emo Wolfcut - CCXL" ;;
        Wolfcut_Hime_Short) echo "Hime Short - CCXL" ;;
        Wolfcut_Hime_Medium) echo "Hime Medium - CCXL" ;;
        Wolfcut_Hime_Long) echo "Hime Long Jelly - CCXL" ;;
        Subleader_Hair_Pack) echo "CCXL Sub Hair Pack - AllInOne" ;;
        Hyst_Hair_Collection) echo "1. AIO - ALL IN ONE - HYST HAIR COLLECTION" ;;
        Meluminary_Hair_Megapak) echo "CCXL - HAIR MEGAPAK" ;;
        Undercut_Slickback) echo "HAIR 01 - Slickback Undercut" ;;
        Undercut_Sidewave) echo "HAIR 02 - Sidewave Undercut" ;;
        Undercut_ManBun) echo "HAIR 03 - ManBun Undercut" ;;
        Undercut_Slickback_Braids) echo "HAIR 04 - Slickback Braids Undercut" ;;
        Chain_Jewelry) echo "Chain Jewelry - Main" ;;
        raem_Accessory_Store) echo "Accessories - Main Store, among the optional files" ;;
        Browser_Extension) echo "the main file, BrowserExtensionFramework" ;;
        Immersive_First_Person) echo "the main file Immersive First Person, not its Height file" ;;
        Immersive_First_Person_Height) echo "Immersive First Person - Height, among the optional files" ;;
        Katana_Pack_2) echo "Katana Pack 2, the main file with every blade" ;;
        The_Empathy_Club_Unlocked) echo "the main file for 2.5, The_Empathy_Club_Unlocked_1.2_2.5, not Remastered or No Bouncers" ;;
        Dicky_Twister_Club_Unlocked) echo "the main file Dicky Twister Club Unlocked 1.1, not the one for game 2.31" ;;
        Heavy_Hearts_Club_Unlocked) echo "the newest main file, for 2.5: Heavy Hearts Club Unlocked _1.3_2.5" ;;
        Afterlife_Unlocked_and_Remastered) echo "the main file Afterlife Unlocked and Remastered 1.3, for 2.5, not the Doors file" ;;
        Night_City_Traffic_Overhaul) echo "the main file for 2.51, NightCityTrafficOverhaul (2.51), not the files for 2.31 and 2.5" ;;
        Bike_Overhaul) echo "the main file, Handling Only, not the ArchV4 compatibility patch" ;;
        Polestar_1_Hero) echo "the main file, not the spoiler delete patch" ;;
        Loot_Icons_Extension) echo "the main file Loot Icons Extension, one file since 1.63, not LIExt - Over 600 Shuriken" ;;
        Dual_Wielding_Fix) echo "the main file, Dual Wielding Fix (2.51), not the (2.5) file among the optional files" ;;
        Crowd_Voice_Unlocked) echo "the main file Crowd Voice Unlocked, with lip sync, not Crowd Voice Unlocked - No Lip Sync or a file for an older patch (2.31)" ;;
        Fluff_Vendor_Fixes) echo "the main file, not Street Vendors - Only Drinks" ;;
        Beautiful_Exotics_Eyes) echo "the main file, Beautiful Exotics Eyes CCXL by protossvoid, not the NO EYE HIGHLIGHTS version" ;;
        Updo_Hair_Collection) echo "Updo Hair Collection - ALL-IN-ONE, not the single styles" ;;
        Modded_Save_Loading_Screen_Fix) echo "the main file, Modded Save Loading Screen Fix, not No Load Popups" ;;
        Always_First_Equip) echo "the main file, not the Translation sources" ;;
        Purify_The_UI) echo "the main file Disable ONLY 2D Effect For UI And Disable Chrom Ab, not the Keep Vanilla Chrom Ab one" ;;
        Makeup_Enhancer) echo "MAKE UP - ENHANCER - 256x256 pixels, not the 64x64 file" ;;
        Beautiful_Makeup) echo "Beautiful MAKEUP - BASE of 2 May 2026 (38.6 MB), for the basegame head, not the 5 MB file of the same name" ;;
        Beautiful_Makeup_II) echo "the main file for the basegame head, Beautiful MAKEUP II - BASE - Basegame Head, not EKT and Custom Head" ;;
        Beautiful_Eyebrows) echo "Beautiful Eyebrows - 01 - Default - CCXL, not the Fuller file" ;;
        Beautiful_Eyebrows_II) echo "Beautiful Eyebrows - 02 - Default - CCXL, not the Fuller file" ;;
        Eyelashes_CCXL) echo "Sedth_CCXL_eyelashes_FEM_V1, not V2 to V4 or the EKT Asian files" ;;
        Eyelashes_CCXL_Male) echo "SEDTH_ccxl eyelashes(MALE), among the update files" ;;
        Preem_Mirrors) echo "Preem Mirrors (Lite), among the main files, not the Full file or the Player Reflection INI" ;;
        Playable_Roulette) echo "the main file Gambling System - Roulette, not the Roulette Props or example addon files" ;;
        Ferrari_458_Spider_WBK) echo "the main file 458spiderWBK MainFile, not the Livery Template" ;;
        VW_Super_Beetle) echo "the main file VW Super Beetle, not the Livery Template" ;;
        Nissan_GTR_Lone_Wanderer) echo "the main file 1. R35 nomad main, not the livery, neon, rims or exhaust options" ;;
        Nissan_GTR_Lone_Wanderer_Sound) echo "2. R35 nomad shion nomad engine sounds, among the optional files: the game's engine sound in place of SDH0's Vehicle Audio, which needs AudioXL" ;;
        Quadra_Turbo_Z) echo "the main file Quadra Turbo-Z, not the rim, neon, grip or colour options" ;;
        Quadra_Turbo_Z_Hotfix) echo "Turbo Z update 2.5 hotfix, among the update files (it goes over the main file)" ;;
        Quadra_Turbo_Z_Tuning) echo "Quadra Turbo-Z - Garage Tuning Scripts, among the main files" ;;
        Bugatti_Tourbillon) echo "the main file Bugatti Tourbillon - Main, not the Extras" ;;
        Lamborghini_Diablo_VT) echo "the main file Diablo_MainFile, not the ColorPack or Tuning Parts" ;;
        Lexus_LC500_Liberty_Walk) echo "the main file Lexus LC 500 All in One, not LC 500 Modifications, the Dedka support or the paintjob files" ;;
        Nissan_Skyline_R34_HYCADE) echo "the main file hycade r34, not the liveries, the infinity rims or the UV template" ;;
        Countach_KS_Edition) echo "the main file Countach (without Neon), not the With Neon, No Spoiler, wheel or neon colour files" ;;
        Countach_KS_Edition_update) echo "Countach tweaks 2.1 update, among the update files" ;;
        Audi_R8_Liberty_Walk) echo "the main file KRNLNIK Audi R8 LBW, not its SPOILERS STICKERS AND AERODISC file" ;;
        Harley-Davidson_Thundergod) echo "the main file Harley-Davidson Thundergod, not the PROP or the pose template" ;;
        Lamborghini_Huracan_EVO) echo "the main file Lamborghini Huracan EVO, not Disable Mirrors or Custom Audio, which needs AudioXL" ;;
        Comfy_Boots_Texture_Fix) echo "Patch for Comfy Boots, among the main files of the Zenitex clothing patch, not The patch file" ;;
        Finisher_Grace_Fix) echo "Finisher Grace Fix - Fixed Version, not the Removed Version" ;;
        Disappearing_Enemy_Health_Bar_Fix) echo "1. Better Enemy Health Bar, not the LHUD files or Show Player Health Bar When Scanning" ;;
        Impact_Kill_Looting_Fix) echo "the main file Impact Kill Looting Fix, not the Experimental (Driver loot) one" ;;
        Leaky_Interiors_Fixed) echo "LeakyInteriorsFixed - AIO, among the main files" ;;
        Leaky_Interiors_Voodoo_Crypt) echo "Voodoo Boys cript fixed, among the main files (a rar archive)" ;;
        Stash_Search) echo "Stash Search, among the main files" ;;
        Backpack_Search) echo "Backpack Search, among the main files" ;;
        Ringbrothers_Camaro_Valkyrja) echo "RB Camaro Valkyrja - Main, not the Extras" ;;
        Stamina_Regen_Fixes) echo "Stamina Regen Fixes No CET, not the file for Cyber Engine Tweaks" ;;
        Sandevistan_Preemptive_End_Fix) echo "Sandevistan Preemptive End Fix, not QuickMelee Sandevistan Fix or Sandevistan Aiming Blocked Fix" ;;
        Apex_Grapple) echo "the main file ApexGrapple, not the one For v2.31 Kobat" ;;
        No_Crowd_Panic_From_Devices) echo "the redscript file, not the CET one" ;;
        Parking_Spots_Enhanced) echo "the main file, not Parking Spots Enhanced (alt), a build for patch 2.21" ;;
        Nissan_240SX) echo "the main file Nissan 240SX, not the bodykit, colour, wheel or interior options" ;;
        Aerial_Takedowns_Fix_Mantis_Blades) echo "Mantis Blades Aerial Takedown Fix - Lethal, among the main files, not the Non Lethal one" ;;
        Aerial_Takedowns_Fix_Gorilla_Arms) echo "Gorilla Arms Aerial Takedown Fix - Lethal, among the main files" ;;
        Preem_Scopes) echo "the main file Preem Scopes, not the FOMOD, compatibility or No Scope Crosshairs files" ;;
        Preem_Scopes_Smart_Weapons) echo "Preem Scopes - Smart Weapons, among the optional files" ;;
        Preem_Scopes_Binoculars) echo "Preem Scopes - Binoculars, among the optional files, not Binoculars with Frame" ;;
        Apartment_Cats_Corpo_Plaza) echo "the main file Apartment Cats - Corpo Plaza 3.0.0, not the Colour Variants file of 2022" ;;
        Apartment_Cats_Custom_Cats) echo "the main file Apartment Cats Customs - Base files, with a look for each apartment, not the 4k replacer or the apartment variants files" ;;
    esac
}
nexus_avoided() {   # nexus_avoided <component>: what a file of it that is never installed is
    case "$1" in
        A.G.I.S.) echo "an extension example or a template for A.G.I.S., not its main file (take A.G.I.S. - All Game Items Store)" ;;
        No_Intro_Videos) echo "the redscript file of No Intro Videos, which hooks the game's start-up, where NightCoop skips the intro itself, or Autoload Latest Save, which loads a save there (take the archive file)" ;;
        Modded_Save_Loading_Screen_Fix) echo "No Load Popups, which replaces the game's Continue step in a menu NightCoop wraps and skips its modded-save checks (take the main file)" ;;
        Bike_Overhaul) echo "the ArchV4 compatibility patch of Bike Overhaul, which overwrites Bikes of the Dark Future's files (take the Handling Only file)" ;;
        Aerial_Takedowns_Fix_Mantis_Blades) echo "Mantis Blades Aerial Takedown Fix - Non Lethal, which replaces the Lethal file's script (take Mantis Blades Aerial Takedown Fix - Lethal)" ;;
        Apartment_Cats_Corpo_Plaza) echo "the Colour Variants file of Apartment Cats - Corpo Plaza: loose TweakXL files to swap in by hand, which beside the main file would define Leia twice (take the main file)" ;;
        Apartment_Cats_Custom_Cats) echo "the 4k replacer of Apartment Cats - Custom Cats, which replaces its base archive and can crash the game, its author says (take the Base files file)" ;;
        Countach_KS_Edition) echo "Countach (without Neon) (No Spoiler), another build of the main file's archive (take Countach (without Neon))" ;;
        Audi_R8_Liberty_Walk) echo "the R8's Spoilers, Stickers and Aerodisc file: loose archives to pick by hand, which change the car only on your screen (take KRNLNIK Audi R8 LBW)" ;;
        Harley-Davidson_Thundergod) echo "the Thundergod's PROP and pose-template files, for Appearance Menu Mod, World Builder and pose making, which the set does not have (take the main file)" ;;
        Ferrari_458_Spider_WBK) echo "the Ferrari 458 Spider WBK's SDH0's Vehicle Audio Ver file, which needs AudioXL, left out of the set (take 458spiderWBK MainFile)" ;;
        Lamborghini_Huracan_EVO) echo "the Huracan EVO's Disable Mirrors file, a personal choice, or its Custom Audio file, which needs AudioXL, left out of the set (take Lamborghini Huracan EVO)" ;;
        Comfy_Boots_Texture_Fix) echo "The patch file of the Zenitex clothing patch: an untested stats add-on (Zenitex Core 5 classes) for nine older Zenitex packs, most of whose edits are for item rarities the set's packs do not have (take Patch for Comfy Boots)" ;;
        Finisher_Grace_Fix) echo "Finisher Grace Fix - Removed Version, which takes the finisher grace away altogether (take the Fixed Version)" ;;
        Disappearing_Enemy_Health_Bar_Fix) echo "the Limited HUD files of Disappearing Enemy Health Bar Fix, for a HUD mod the set does not have, or its scanning add-on (take 1. Better Enemy Health Bar)" ;;
        Impact_Kill_Looting_Fix) echo "Impact Kill Looting Fix Experimental (Driver loot), which also lets V loot and carry bodies seated in cars (take the main file)" ;;
        Ringbrothers_Camaro_Valkyrja) echo "RB Camaro Valkyrja - Extras: patches that take off the wing or the wipers, a personal look (take the Main file)" ;;
        Sandevistan_Preemptive_End_Fix) echo "QuickMelee Sandevistan Fix and Sandevistan Aiming Blocked Fix, which call a function that no script of the game or the set declares: one script that fails to compile stops every mod's scripts, NightCoop's included (take Sandevistan Preemptive End Fix)" ;;
        *) h="$(nexus_file "$1")"; echo "another file of $(name_of "$1") than the one this script takes${h:+ ($h)}" ;;
    esac
}
cache_it() {   # cache_it <archive>: kept for later runs (not by a dry run); this run's Nexus downloads move there
    if [ "$DRY_RUN" != 1 ] && [ "$(dirname "$1")" != "$CACHE_DIR/mods" ] && mkdir -p "$CACHE_DIR/mods"; then
        if [ "$(dirname "$1")" = "$NEXUS_DL" ]; then mv -f "$1" "$CACHE_DIR/mods/" 2>/dev/null || true
        else
            local to; to="$CACHE_DIR/mods/$(basename "$1")"
            if cp "$1" "$to.part" 2>/dev/null; then mv -f "$to.part" "$to"; else rm -f "$to.part"; fi   # whole, or not at all
        fi
    fi
}

# ------------------------------------------------------- Nexus Mods API ----
# With a Nexus Mods API key, the files of the Nexus mods come from Nexus Mods, for a Premium
# account (Nexus Mods gives other accounts no download links through its API; for those, the
# list of what to download links each file). The key is read from --nexus-key-file, NEXUS_API_KEY
# or $CONFIG_DIR/nexus-api-key; it goes to the helper in its environment, never on a command
# line, and is not passed on to anything else this script starts (Steam, the game).
NEXUS_KEY="" NEXUS_KEY_FROM="" NEXUS_STATE="" NEXUS_DL="" NEXUS_WORK="" NEXUS_FID="" NEXUS_LATER=0 NEXUS_WOULD=()
NEXUS_KEY_RE='^[A-Za-z0-9+/=_-]{16,1024}$'
nexus_key_load() {   # NEXUS_KEY and NEXUS_KEY_FROM (where it is from), for install, update and check
    local f="" k="${NEXUS_API_KEY:-}" mode
    [ "$NEXUS_API_USE" = 1 ] || return 0
    if [ -n "$NEXUS_KEY_FILE" ]; then
        f="$NEXUS_KEY_FILE" k=""; [ -f "$f" ] && [ -r "$f" ] || fail "--nexus-key-file: there is no readable file $f"
    elif [ -n "$k" ]; then NEXUS_KEY_FROM=NEXUS_API_KEY
    elif [ -f "$CONFIG_DIR/nexus-api-key" ]; then f="$CONFIG_DIR/nexus-api-key"; fi
    if [ -n "$f" ]; then
        k="$(tr -d ' \t\r\n' < "$f" 2>/dev/null || true)" NEXUS_KEY_FROM="$f"
        mode="$(stat -c %a "$f" 2>/dev/null || echo 600)"
        if [ "${mode: -2}" != 00 ]; then warn "$f can be read by other users: make it yours alone (chmod 600 '$f')"; fi
        if [ -z "$k" ]; then warn "$f is empty; the Nexus Mods API is not used"; return 0; fi
    fi
    [ -n "$k" ] || return 0
    if [[ ! "$k" =~ $NEXUS_KEY_RE ]]; then
        warn "the Nexus Mods API key in $NEXUS_KEY_FROM does not look like one (letters, digits and + / = -); it is not used"
        NEXUS_KEY_FROM=""; return 0
    fi
    NEXUS_KEY="$k"
}
nexus_key_save() {   # --save-nexus-key: ask for the key (hidden) and keep it in the key file, for this user alone
    local k tmp f="$CONFIG_DIR/nexus-api-key"
    [ -t 0 ] || fail "--save-nexus-key asks for the key on a terminal; or put the key in $f yourself (chmod 600)"
    info "Your Nexus Mods API key is the Personal API Key at https://next.nexusmods.com/settings/api-keys"
    read -r -s -p "  Paste it here (it is not shown): " k; echo
    k="$(tr -d ' \t\r\n' <<<"$k")"
    [[ "$k" =~ $NEXUS_KEY_RE ]] || fail "that does not look like a Nexus Mods API key; nothing was saved"
    if ! { mkdir -p "$CONFIG_DIR" && tmp="$(mktemp "$CONFIG_DIR/.nexus-api-key.XXXXXX")"; }; then fail "could not write in $CONFIG_DIR"; fi
    if ! { printf '%s\n' "$k" > "$tmp" && mv -f "$tmp" "$f"; }; then rm -f "$tmp"; fail "could not write $f"; fi
    ok "the Nexus Mods API key is saved in $f, for you alone; this run and later ones use it"
    NEXUS_KEY_FILE="$f"
}
napi() { NIGHTCOOP_NEXUS_KEY="$NEXUS_KEY" py "nexus-$1" "$NEXUS_API" "$SCRIPT_VERSION" "${@:2}"; }   # napi <command> <args...>
nexus_api_start() {   # nexus_api_start <table lines>: check the key, and bring the file lists of the Nexus mods that are on up to date
    local comp patch sets kind rule probe ver src sha id st msg n m failed ids=()
    [ -n "$NEXUS_KEY" ] || return 0
    while read -r comp patch sets kind rule probe ver src sha; do
        if [[ "$src" != nexus:* ]] || ! in_sets_on "$sets"; then continue; fi
        if needs_pl "$comp" && ! has_pl; then continue; fi
        IFS=: read -r _ id _ <<<"$src"; ids+=("$id")
    done <<<"$1"
    [ "${#ids[@]}" -gt 0 ] || return 0
    IFS=$'\x1f' read -r st msg < <(napi validate) || true
    case "$st" in
        premium) NEXUS_STATE=premium ;;
        free) NEXUS_STATE=free ;;
        *) warn "Nexus Mods API: ${msg:-no answer}; the Nexus mods are taken from your downloads only"; return 0 ;;
    esac
    # the file lists are kept, to ask Nexus Mods only about mods that changed since; the downloads go
    # to disk (the whole set is over 5 GB), and a dry run only lists them
    if [ "$DRY_RUN" = 1 ]; then NEXUS_WORK="$TMP/nexus-api"
    else NEXUS_WORK="$CACHE_DIR/nexus-api" NEXUS_DL="$CACHE_DIR/incoming"
         mkdir -p "$NEXUS_DL" && find "$NEXUS_DL" -maxdepth 1 -type f -delete   # what an interrupted run left
    fi
    IFS=$'\x1f' read -r st n m failed msg < <(napi sync "$CACHE_DIR/nexus-api" "$NEXUS_WORK" "${ids[@]}") || true
    case "$st" in
        ok|stop) if [ "${n:-0}" -gt 0 ]; then ok "Nexus Mods: the file lists of $n mod$([ "$n" = 1 ] || echo s) fetched$([ "${m:-0}" = 0 ] || echo " ($m unchanged since the last run)")"; fi
                 if [ "${failed:-0}" -gt 0 ]; then warn "Nexus Mods: $failed file lists were not fetched: $msg"; fi
                 if [ "$st" = stop ]; then NEXUS_STATE=stopped; fi ;;
        *) warn "Nexus Mods API: the file lists were not fetched"; NEXUS_STATE=stopped ;;
    esac
    if [ "$NEXUS_STATE" = premium ]; then ok "Nexus Mods: a Premium account's key ($NEXUS_KEY_FROM); the files of the Nexus mods are downloaded as needed"
    elif [ "$NEXUS_STATE" = free ]; then
        info "The Nexus Mods account of the API key ($NEXUS_KEY_FROM) is not Premium: Nexus Mods gives others no download"
        info "links through its API, so what is not downloaded yet is listed below, file by file."
    fi
}
nexus_api_get() {   # nexus_api_get <component> <mod id> <prefer> <avoid> <minver> <cutoff>: unless a download as good is
    # here, its file on Nexus Mods, downloaded (Premium) into NEXUS_DL; NEXUS_FID: that file's id;
    # NEXUS_LATER=1: a dry run, which lists it instead
    local st a b c d e f url part r
    NEXUS_FID="" NEXUS_LATER=0
    [ "$NEXUS_STATE" = premium ] || [ "$NEXUS_STATE" = free ] || return 0
    IFS=$'\x1f' read -r st a b c d e f < <(py nexus-pick "$CACHE_DIR/nexus-api" "$NEXUS_WORK" "$2" "$3" "$4" "$5" "${6:--}" \
        "${NEXUS_DIRS[@]}" "$CACHE_DIR/mods" ${NEXUS_DL:+"$NEXUS_DL"}) || true
    case "$st" in
        get) NEXUS_FID="$a" ;;
        none) case "$a" in
                  old) warn "Nexus Mods has $(name_of "$1") $b at the newest; game ${GAME_VER:-?} needs $5 or newer" ;;
                  gone) warn "$(name_of "$1") is no longer on Nexus Mods (hidden or removed)" ;;
                  *) r="$(nexus_file "$1")"; warn "Nexus Mods lists no file of $(name_of "$1") that this script takes${r:+ ($r)}" ;;
              esac
              return 0 ;;
        *) return 0 ;;   # a download as good is here, or no list of its files
    esac
    [ "$NEXUS_STATE" = premium ] || return 0
    for r in $(needs_of "$1"); do   # left out anyway
        if [ "$r" != Phantom_Liberty ] && [[ "$ADDON_HAVE" != *" $r "* ]]; then return 0; fi
    done
    if [ "$DRY_RUN" = 1 ]; then NEXUS_WOULD+=("$1"$'\t'"$d"$'\t'"$c"); NEXUS_LATER=1; return 0; fi   # listed after the add-ons
    IFS=$'\x1f' read -r st url < <(napi link "$2" "$a") || true
    case "$st" in
        ok) ;;
        stop) NEXUS_STATE=stopped; warn "Nexus Mods API: $url; what is left is listed below, to download by hand"; return 0 ;;
        *) warn "$(name_of "$1") was not downloaded from Nexus Mods: ${url:-no answer}"; return 0 ;;
    esac
    part="$NEXUS_DL/$b.part"
    if ! download "$url" "$part" "$b$([ "${c:-0}" = 0 ] || echo " ($(human "$c"))") from Nexus Mods"; then
        rm -f "$part"; warn "the download of $b from Nexus Mods failed"; return 0
    fi
    IFS=$'\x1f' read -r st r < <(napi verify "$2" "$a" "$part" "$c" "$f") || true
    case "$st" in
        ok) mv -f "$part" "$NEXUS_DL/$b" ;;
        stop) rm -f "$part"; NEXUS_STATE=stopped; warn "Nexus Mods API: $r; what is left is listed below, to download by hand" ;;
        *) rm -f "$part"; warn "$b from Nexus Mods is not installed: ${r:-it could not be checked}" ;;
    esac
}
nexus_api_end() {   # what a dry run would download; what this run downloaded and did not use goes (a usable download is in the cache)
    local e c v n total=0 names=()
    for e in "${NEXUS_WOULD[@]}"; do
        IFS=$'\t' read -r c v n <<<"$e"; names+=("$(name_of "$c") $v"); total=$((total + ${n:-0}))
    done
    if [ "${#names[@]}" -gt 0 ]; then
        info "A real run downloads these from Nexus Mods ($(human "$total")) and installs them: $(listing "${names[@]}")"
    fi
    if [ -n "$NEXUS_DL" ] && [ -d "$NEXUS_DL" ]; then
        find "$NEXUS_DL" -maxdepth 1 -type f -delete; rmdir "$NEXUS_DL" 2>/dev/null || true
    fi
}
nexus_rows() {   # check: the Nexus Mods API key
    local st msg r="Nexus Mods API"
    if [ -z "$NEXUS_KEY" ]; then
        if [ "$NEXUS_API_USE" != 1 ]; then row "$r" "not used (--no-nexus-api)"
        elif [[ " $SETS_RECORDED " == *" mods "* ]] || [[ " $SETS_RECORDED " == *" eqex "* ]]; then
            row "$r" "no key: the Nexus mods are downloaded by hand (with a Premium account, --save-nexus-key lets this script do it)"
        fi
        return 0
    fi
    IFS=$'\x1f' read -r st msg < <(napi validate) || true
    case "$st" in
        premium) row "$r" "a Premium account's key ($NEXUS_KEY_FROM): this script downloads the Nexus mods" ;;
        free) row "$r" "the key of an account without Premium ($NEXUS_KEY_FROM): the Nexus mods are downloaded by hand, as listed file by file" ;;
        *) row "$r" "the key in $NEXUS_KEY_FROM was not checked: ${msg:-no answer}" ;;
    esac
}
unpack_any() {   # unpack_any <archive> <dir>: zip with the helper, 7z and rar with bsdtar (libarchive); prints why not
    local why
    case "${1,,}" in
        *.zip) why="$(py unzip "$1" "$2" 2>&1 >/dev/null)" || { echo "${why##*$'\n'}"; return 1; } ;;
        *) if ! command -v bsdtar >/dev/null 2>&1; then echo "a .${1##*.} archive needs bsdtar (from libarchive) to unpack"; return 1; fi
           why="$(bsdtar -xf "$1" -C "$2" 2>&1 >/dev/null)" || { echo "${why##*$'\n'}"; return 1; } ;;
    esac
    # an archive can mark folders read-only (Windows' attribute, which bsdtar keeps): nothing in them could be
    # taken out (the files left out, the links), nor the temporary folder removed. chmod -R follows no link.
    chmod -R u+rwX -- "$2" 2>/dev/null || true
}
drop_tree() { chmod -R u+rwX -- "$1" 2>/dev/null || true; rm -rf -- "$1"; }   # drop_tree <dir>: read-only folders too
free_on() {   # free_on <folder>: the bytes free on its drive; nothing when that cannot be told
    local n; n="$(df -B1 --output=avail -- "$1" 2>/dev/null | tail -n1 | tr -d ' ')" || true
    case "$n" in *[!0-9]*) ;; *) echo "$n" ;; esac
}
room_in_place() {   # the game folder's drive has room for the new files, and the backups' for what they replace, or the run stops
    # here, before anything has changed. ROOM_HOME: what this takes on the backups' drive
    local b="$BACKUP_ROOT" g=$((PLAN_GROW + 64 * 1024 * 1024)) avail
    while [ ! -d "$b" ]; do b="$(dirname "$b")"; done
    ROOM_HOME=$((PLAN_KEEP + 64 * 1024 * 1024))
    if [ "$(df --output=source -- "$b" 2>/dev/null | tail -n1)" = "$(df --output=source -- "$GAME_DIR" 2>/dev/null | tail -n1)" ]; then
        g=$((g + PLAN_KEEP)); ROOM_HOME=$g
    else
        avail="$(free_on "$b")"
        [ -z "$avail" ] || [ "$ROOM_HOME" -le "$avail" ] || fail "not enough space for the backup of what this install replaces: it needs $(human "$ROOM_HOME") in $BACKUP_ROOT, which has $(human "$avail") free. Nothing was changed; free some space there and run this again"
    fi
    avail="$(free_on "$GAME_DIR")"
    [ -z "$avail" ] || [ "$g" -le "$avail" ] || fail "not enough space for the new files: they need $(human "$g") on the drive of the game folder, which has $(human "$avail") free. Nothing was changed; free some space there and run this again"
}
room_for() {   # room_for <archive>: the working folder has room to unpack it, or the run stops here, before
    local need avail   # anything in the game folder has changed
    case "${1,,}" in
        *.zip) need="$(py zipsize "$1" 2>/dev/null)" || need=0 ;;
        *) need="$(bsdtar -tvf "$1" 2>/dev/null | awk '{ s += $5 } END { printf "%d", s }')" || need=0 ;;
    esac
    need=$(( ${need:-0} + 64 * 1024 * 1024 ))
    avail="$(free_on "$TMP")"
    [ -z "$avail" ] || [ "$need" -le "$avail" ] || fail "not enough space to unpack $(basename "$1"): it needs $(human "$need") in $WORK_ROOT, which has $(human "$avail") free (all the mods together need about 6 GB there while the script runs). Free some space on that drive, or run again with NIGHTCOOP_TMPDIR set to a folder on a drive with more room"
}
newer_same_line() {   # newer_same_line <installed DLL> <our DLL> <rule>: the installed copy is newer and for this patch
    local a b
    a="$(pever "$1")"; b="$(pever "$2")"
    { [ -n "$a" ] && [ -n "$b" ] && ver_ge "$a" "$b" && ! ver_ge "$b" "$a"; } || return 1
    case "$3" in
        game) [ "$(py pestr "$1" ProductVersion)" = "$(py pestr "$2" ProductVersion)" ] ;;
        minor) [ "$(cut -d. -f1,2 <<<"$a")" = "$(cut -d. -f1,2 <<<"$b")" ] ;;
        *) return 1 ;;
    esac
}
step_addons() {   # the add-on sets (--with-flight, --with-mods), matched to the game patch
    local s w r on="" lines comp patch sets kind rule probe ver src sha id prefer avoid cutoff path which dir root files t inst ours e why n h v old half
    local -a cands found stop=() refit=() retired=() again=()
    for s in flight mods eqex; do   # which sets are on this time: as recorded, unless an option says otherwise
        w=""
        for r in "${SET_WANT[@]}"; do if [ "${r:1}" = "$s" ]; then w="${r:0:1}"; fi; done
        if [ "$w" = + ] || { [ -z "$w" ] && [[ " $SETS_RECORDED " == *" $s "* ]]; }; then on+=" $s"; fi
        if [ "$w" = - ] && [[ " $SETS_RECORDED $CUT_SETS " != *" $s "* ]] && { [ "$s" != flight ] || [ -z "$(recorded_roots Let_There_Be_Flight)" ]; }; then
            info "--without-${s/eqex/equipment-ex}: this script has not installed $(set_label "$s"); nothing to remove"
        fi
    done
    SETS_ON="${on# }"
    # with no set on, the frameworks an earlier install left are still kept as it left them
    [ -n "$SETS_ON$SETS_RECORDED${CUT_SETS// /}" ] || [ "${#ROOTS_REC[@]}" -gt 0 ] || return 0
    bold "Add-ons${SETS_ON:+: ${SETS_ON// /, }}"
    lines="$(addon_lines)"
    while read -r comp; do if [ -n "$comp" ]; then ADDON_GONE+=("$(name_of "$comp")"); fi; done < <(gone_parts)
    if [ -z "$lines" ]; then   # a game patch the table does not know: what is there stays as it is
        warn "no add-on builds are known for game ${GAME_VER:-?}; what is installed is left as it is (a newer nightcoop-linux may know them)"
        if [ "${#ROOTS_REC[@]}" -gt 0 ]; then info "$(ends_newer)"; fi
        if [ "${#ADDON_GONE[@]}" -gt 0 ]; then ok "$(listing "${ADDON_GONE[@]}") will be removed: no longer part of the set"; fi
        while read -r comp _; do
            if [ -n "$(present_root "$comp")" ]; then keep_recorded "$comp"
            elif [ -z "$(recorded_roots "$comp")" ]; then leave_out "$comp"; fi   # its settings, if it was taken out before
        done < <(addon_parts)
        SETS_ON="$SETS_RECORDED" ADDON_PATCH="$PATCH_REC"
        return 0
    fi
    read -r _ ADDON_PATCH _ <<<"$lines"   # for the record: the patch the add-ons are chosen for
    mkdir -p "$TMP/addons"
    old_parts
    nexus_api_start "$lines"   # with a Nexus Mods API key
    while read -r comp patch sets kind rule probe ver src sha; do
        if [ "${#stop[@]}" -gt 0 ] && [[ "$src" == nexus:* ]]; then break; fi   # the run ends below
        old=0   # 1: what is there does not stay: made for an older patch, or its scripts would not compile without what goes
        [[ "$TOO_OLD" != *" $comp "* ]] || old=1
        if [ "$TAKEN" != " " ]; then for r in $(needs_of "$comp"); do [[ "$TAKEN" != *" $r "* ]] || old=1; done; fi
        half=0   # 1: a framework that an install which was cut off was putting in place
        if [ "$kind" = lib ] && SETS_ON="$CUT_SETS" in_sets_on "$sets,$comp"; then half=1; fi
        if ! in_sets_on "$sets"; then   # its sets are off: a lib stays as it is (no longer managed), a mod goes
            [ -n "$(recorded_roots "$comp")" ] || [ "$half" = 1 ] || continue
            # a framework stays as the last install put it, still recorded as this script's, so that
            # clearing other mods leaves it (redscript replaces the game's script compiler: only
            # uninstall puts that back). One made for an older patch would end the game: it gets this patch's release,
            # or goes when that is a download of Nexus Mods, which only its set asks for (they are scripts, not DLLs: with
            # --keep-other-mods it stays, as one installed by hand may import it, and no script compiles when that fails)
            if [ "$kind" != lib ]; then ADDON_DROP+=("$(name_of "$comp")"); continue; fi
            if [ "$old" = 1 ] && [[ "$src" == nexus:* ]]; then
                if [ "$KEEP_OTHERS" = 1 ]; then keep_recorded "$comp"; continue; fi
                ADDON_DROP+=("$(name_of "$comp")"); retired+=("$(with_release "$comp")"); TAKEN+="$comp "; continue
            elif [ "$old" = 1 ]; then refit+=("$(name_of "$comp")")
            elif [ "$half" = 0 ]; then keep_recorded "$comp"; continue; fi
        fi
        if needs_pl "$comp" && ! has_pl; then ADDON_NOPL+=("$(name_of "$comp")"); continue; fi   # needs the expansion
        cands=()   # the archives to try, best first: path, version, and whether it is the preferred file
        case "$src" in
            nexus:*)   # the user's downloads, and the copies kept from earlier runs; ver: the oldest release for the patch
                IFS=: read -r _ id prefer avoid <<<"$src"
                cutoff="$(nexus_until "$patch")"   # "-", or when a newer patch came out: no upload after it
                nexus_api_get "$comp" "$id" "${prefer:--}" "${avoid:--}" "$ver" "$cutoff"   # from Nexus Mods, with a Premium account's key
                mapfile -t found < <(py nexus-find "$id" "${prefer:--}" "${avoid:--}" "$ver" "$cutoff" "${NEXUS_DIRS[@]}" "$CACHE_DIR/mods" ${NEXUS_DL:+"$NEXUS_DL"} || true)
                for e in "${found[@]}"; do
                    IFS=$'\x1f' read -r path v which <<<"$e"
                    case "$which" in
                        avoided) warn "$(basename "$path") is not installed: it is $(nexus_avoided "$comp")" ;;
                        old) warn "$(basename "$path") is $(name_of "$comp") $v; game ${GAME_VER:-?} needs $ver or newer (download the newest)" ;;
                        *) cands+=("$e") ;;
                    esac
                done
                if [ "${#cands[@]}" = 0 ]; then   # not downloaded yet: listed below; installed before: stays as it is
                    if [ "$NEXUS_LATER" = 1 ]; then old=0; fi   # a dry run: a real run downloads it
                    if [ "$old" = 0 ] && [ -n "$(recorded_roots "$comp")" ]; then keep_recorded "$comp"
                    elif [ "$NEXUS_LATER" = 1 ]; then ADDON_HAVE+="$comp "
                    elif in_sets_on "$sets"; then
                        ADDON_MISSING+=("$comp $id $NEXUS_FID")
                        if [ "$kind" = lib ] && [ "$KEEP_OTHERS" = 1 ] && [ -n "$(present_root "$comp")" ]; then keep_recorded "$comp"   # as above
                        else leave_out "$comp"; fi
                    fi
                    continue
                fi ;;
            *)
                path=""   # a copy at hand, with the pinned SHA-256: the cache's, or one downloaded in a browser
                for d in "$CACHE_DIR/mods" "${NEXUS_DIRS[@]}"; do
                    e="$d/$(basename "${src%%\?*}")"
                    if [ -f "$e" ] && sha_check "$e" "$sha"; then path="$e"; break; fi
                done
                if [ -z "$path" ]; then
                    path="$TMP/addons/$(basename "${src%%\?*}")"
                    if [ "$NO_GITHUB" = 1 ] || ! download "$src" "$path"; then   # listed below, to download in a browser; installed before: stays
                        rm -f "$path"
                        if [ "$old" = 1 ] && [ "$kind" = lib ]; then stop+=("$comp $src"); ADDON_HAVE+="$comp "   # see below
                        elif [ "$old" = 1 ] || [ -z "$(recorded_roots "$comp")" ]; then ADDON_FAILED+=("$comp $src"); leave_out "$comp"
                        elif [ "$NO_GITHUB" = 1 ]; then keep_recorded "$comp"
                        else keep_recorded "$comp"; warn "keeping the installed $(name_of "$comp"): its download failed"; fi
                        continue
                    fi
                    sha_check "$path" "$sha" || fail "SHA-256 mismatch for $(basename "$path") (expected $sha)"
                fi
                cands=("$path"$'\x1f'"$ver"$'\x1f'preferred) ;;
        esac
        for r in $(needs_of "$comp"); do   # everything it needs must be here, or it is left out
            if [ "$r" != Phantom_Liberty ] && [[ "$ADDON_HAVE" != *" $r "* ]]; then
                warn "$(name_of "$comp") needs $(name_of "$r"), which is not here; $(name_of "$comp") is left out"
                for e in "${cands[@]}"; do ADDON_USED+="$(basename "${e%%$'\x1f'*}") "; done   # the cache keeps it for later
                if [ "$old" = 0 ] && [ -n "$(recorded_roots "$comp")" ]; then keep_recorded "$comp"; else leave_out "$comp"; fi
                continue 2
            fi
        done
        root="" n=0
        for e in "${cands[@]}"; do   # the first that unpacks to game folders
            IFS=$'\x1f' read -r path ver which <<<"$e"
            ADDON_USED+="$(basename "$path") "
            n=$((n + 1)); dir="$TMP/addons/$comp.$n"; mkdir -p "$dir"
            room_for "$path"
            if ! why="$(unpack_any "$path" "$dir")"; then warn "could not unpack $(basename "$path"): ${why:-unknown error}"; drop_tree "$dir"; continue; fi
            find "$dir" -type l -delete   # nothing that points out of the game folder
            if root="$(py modroot "$dir" 2>/dev/null)"; then break; fi
            warn "$(basename "$path") has no game folders (r6, archive, bin, red4ext) or .archive files in it"; drop_tree "$dir"
        done
        if [ -z "$root" ]; then
            if [ "$old" = 0 ] && [ -n "$(recorded_roots "$comp")" ]; then
                keep_recorded "$comp"; warn "keeping the installed $(name_of "$comp"): none of its downloads can be used"
            else
                warn "$(name_of "$comp") is left out: none of its downloads can be used (download it again, or install it by hand)"
                [[ "$src" != nexus:* ]] || ADDON_MISSING+=("$comp $id $NEXUS_FID")
                leave_out "$comp"
            fi
            continue
        fi
        if [ "$which" != preferred ]; then warn "$(basename "$path") does not look like the ${prefer} file of $(name_of "$comp"); using it anyway"; fi
        cache_it "$path"   # a usable archive only
        files="$TMP/addons/$comp.files"; mkdir -p "$files"
        for t in "$root"/*; do   # the game folders only: no read-me files, installer scripts or fomod data
            case "$(basename "$t" | tr '[:upper:]' '[:lower:]')" in archive|bin|engine|mods|r6|red4ext) mv -- "$t" "$files/" ;; esac
        done
        drop_tree "$dir"   # the rest of the archive (read-me files and the like): one copy of the mod is kept, not two
        while read -r e r; do   # files left out for the mod's default configuration in co-op
            if [ "$e" = "$comp" ]; then py rmci "$files" "$r" >/dev/null 2>&1 || warn "could not leave $r out of $(name_of "$comp")"; fi
        done <<<"$ADDON_SKIP"
        if [ "$comp" = GEAR ]; then gear_props "$files"; fi
        state_files "$comp" "$files"
        while IFS= read -r r; do ADDON_ROOTS+=("$comp"$'\t'"$r"); done < <(py roots "$files")
        inst="" ours=""
        if [ "$probe" != - ]; then
            inst="$(findci "$GAME_DIR" "$probe" 2>/dev/null || true)"; ours="$(findci "$files" "$probe" 2>/dev/null || true)"
        fi
        if [ "$rule" != - ] && [ -n "$inst" ] && [ -n "$ours" ] && newer_same_line "$inst" "$ours" "$rule"; then   # a newer copy for this patch stays
            mapfile -t cands < <(py roots "$files"); restage "${cands[@]}"
            ADDON_KEEP+=("$(name_of "$comp") $(pever "$inst" | cut -d. -f1-3)"); ADDON_HAVE+="$comp "
            ok "keeping the installed $(name_of "$comp") $(pever "$inst" | cut -d. -f1-3), which is newer than $ver and for the same patch"
            continue
        fi
        py merge "$files" "$TMP/stage"
        ADDON_PLAN+=("$(name_of "$comp") $ver"); ADDON_HAVE+="$comp "
        if [ "$old" = 0 ] && ! in_sets_on "$sets"; then again+=("$(name_of "$comp")"); fi
        if [ -n "$ours" ]; then e="$(sha256sum "$ours" | cut -d' ' -f1)"; else e=-; fi
        ADDON_VERS+=("$comp"$'\t'"$ver"$'\t'"$e")
    done <<<"$lines"
    if [ "${#stop[@]}" -gt 0 ]; then   # the old release would end the game, and the mods cannot do without it
        warn "these frameworks are installed in releases for an older game patch, which end game ${GAME_VER:-?} while it starts."
        if [ "$NO_GITHUB" = 1 ]; then warn "Their releases for ${GAME_VER:-?} are not in $(listing "${NEXUS_DIRS[@]}") (--no-github-downloads): download each in a browser there,"
        else warn "Their releases for ${GAME_VER:-?} could not be downloaded (see above): download each in a browser into $(listing "${NEXUS_DIRS[@]}"),"; fi
        warn "keeping its name:"
        for e in "${stop[@]}"; do read -r comp src <<<"$e"; info "    $(name_of "$comp"): $src"; done
        fail "nothing was changed; run this again with those files there, or once GitHub answers"
    fi
    # a folder that several components put files in (Zenitex Core Dependency's and the outfits'
    # r6/tweaks/scorpiontank) is recorded file by file: a framework kept later keeps only its own
    if [ "${#ADDON_ROOTS[@]}" -gt 0 ]; then mapfile -t ADDON_ROOTS < <(py split-roots "$TMP/addons" "${ADDON_ROOTS[@]}"); fi
    if [ "${#ADDON_PLAN[@]}" -gt 0 ]; then ok "for game ${GAME_VER:-?}: $(listing "${ADDON_PLAN[@]}")"; fi
    if [ "${#ADDON_DROP[@]}" -gt 0 ]; then ok "$(listing "${ADDON_DROP[@]}") will be removed; the frameworks stay, since other mods use them"; fi
    if [ "${#retired[@]}" -gt 0 ]; then
        info "$(listing_and "${retired[@]}"), left by an earlier mod set, $([ "${#retired[@]}" = 1 ] && echo "goes" || echo "go") too: made for an older game patch, or in need of a mod that is"
    fi
    if [[ " ${ADDON_DROP[*]} " == *" Let There Be Flight "* ]] && in_sets_on mods; then
        info "Let There Be Flight is no longer in the mod set: its release 0.3 closes game 2.51 while it starts, and NightCoop's co-op"
        info "port of it does not go with 0.4. --with-flight installs 0.4 without the port (partners do not see it well)."
    fi
    if [ "${#ADDON_GONE[@]}" -gt 0 ]; then ok "$(listing "${ADDON_GONE[@]}") will be removed: no longer part of the set"; fi
    if [ "${#ADDON_OLD[@]}" -gt 0 ]; then
        warn "$(listing "${ADDON_OLD[@]}") will be taken out: made for an older game patch, or in need of a mod that is"
        info "Your settings in them stay for their return: download their new files, as listed below, and run this again."
    fi
    if [ "${#refit[@]}" -gt 0 ]; then
        info "$(listing_and "${refit[@]}"), left by an earlier mod set, $([ "${#refit[@]}" = 1 ] && echo "goes" || echo "go") to the release for game ${GAME_VER:-?}: one for an older patch ends it while it starts"
    fi
    if [ "${#again[@]}" -gt 0 ]; then info "$(listing_and "${again[@]}"), of a set that is off now, $([ "${#again[@]}" = 1 ] && echo "stays" || echo "stay"): put in place whole, as the install that was cut off may have left half"; fi
    if [ "${#ADDON_NOPL[@]}" -gt 0 ]; then info "Phantom Liberty is not installed: $(listing "${ADDON_NOPL[@]}"), which need it, are left out"; fi
    if [[ "$ADDON_HAVE" == *" Let_There_Be_Flight "* ]]; then
        info "Let There Be Flight in co-op: without NightCoop's port of it (left out, see above), partners see your car glide on its"
        info "wheels, without thrusters or sound, and it may drop when another car touches it."
    fi
    if [[ "$ADDON_HAVE" == *" Quick_Stash "* ]]; then
        info "Quick Stash in co-op: NightCoop brings a guest's own stash into the host's world and home again, but a car there"
        info "belongs to the host's world: move items into a car only in your own game."
    fi
    if [[ "$ADDON_HAVE" == *" Virtual_Car_Dealer "* ]] || [[ "$ADDON_HAVE" == *" Drive_an_Aerial_Vehicle "* ]]; then
        info "Cars and AVs in co-op: partners see a car of a mod (one Virtual Car Dealer sells, an AV of Drive an"
        info "Aerial Vehicle) only when they have that mod too; otherwise NightCoop shows a game car with as many seats."
    fi
    if [[ "$ADDON_HAVE" == *" Katana_Pack_2 "* ]]; then
        info "Katana Pack 2 in co-op: a partner without it sees a game blade of the same kind in your hands, and the"
        info "blades' charge effects show only on your screen; their hits count for everyone."
    fi
    local o outfit=0 layered=0
    for o in $ADDON_HAVE; do
        if [[ " ${OUTFITS//$'\n'/ } " == *" $o "* ]]; then outfit=1; fi
        if [ "$o" = Street_Ninja_Remake ]; then layered=1; fi
    done
    if [ "$outfit" = 1 ]; then
        info "Outfits of mods in co-op: a partner without the same outfit mod sees a plain game piece for that body"
        info "part (head, face and accessories stay empty), so share the outfit mods with everyone you play with."
    fi
    if [ "$layered" = 1 ] && [[ "$ADDON_HAVE" != *" Equipment_EX "* ]]; then
        info "Street Ninja's four layers are worn together with Equipment-EX (--with-equipment-ex); without it,"
        info "each piece takes its game slot on its own."
    fi
    local hair=0
    for o in $ADDON_HAVE; do if [[ " ${HAIRS//$'\n'/ } " == *" $o "* ]]; then hair=1; fi; done
    if [ "$hair" = 1 ]; then
        info "Hairstyles of mods in co-op: choose them in the character creator, at a mirror or at a ripperdoc. A partner"
        info "without the same hair mod sees your V without that hairstyle, so keep the mod set the same for everyone."
    fi
    if [[ "$ADDON_HAVE" == *" Nola_Mini_Dress "* ]] && [[ "$ADDON_HAVE" != *" Nola_Virtual_Boutique "* ]]; then   # her boutique sells it
        info "No store of the set sells Nola Dreamer's mini dress: add it in Cyber Engine Tweaks' console"
        info "(Game.AddToInventory), with the codes listed on its Nexus Mods page."
    fi
    if [[ "$ADDON_HAVE" == *" Equipment_EX "* ]]; then
        info "Equipment-EX in co-op: NightCoop shows partners one piece per game slot of your outfit, the outer one,"
        info "with Equipment-EX or without: the layers under it are not seen, and a bracelet, watch or ring takes"
        info "your shirt's place. For a session, wear one piece per game slot, or choose No outfit in its wardrobe."
    fi
    if [[ "$ADDON_HAVE" == *" Traffic_Lights_Resolved "* ]]; then
        info "Traffic Lights Resolved shows lights, lamps and signs from further away, on your own screen; in a session it calms"
        info "the car behind a stopped V only for the host, whose game leads the traffic."
    fi
    if [[ "$ADDON_HAVE" == *" Perks_And_Skills_Fixes "* ]]; then
        info "Perks And Skills Fixes in co-op: your perks act in your own game, and its fixes to effects on enemies (Spatial"
        info "Mapping's cripple, Dread's spread) in the game that leads the enemy, so every partner needs it too. High Noon's"
        info "slow motion stays off in a session, like all world slow motion."
    fi
    if [[ "$ADDON_HAVE" == *" Playable_Roulette "* ]]; then
        info "Playable Roulette in co-op: its tables (the Ho-Oh, the Tyger Claws casino) are world edits every partner needs; the"
        info "wheel, ball and chips are your own game's, so partners see you at the table but not your spins. Chips are your"
        info "eddies and are not saved: cash out before a save or a load."
    fi
    if [[ "$ADDON_HAVE" == *" Ferrari_458_Spider_WBK "* ]]; then
        info "Ferrari 458 Spider WBK: its roof opens with Home (Mod Settings, Vehicle Core), moved off O, the flight key of Let"
        info "There Be Flight (--with-flight); the roof moves on your screen only."
    fi
    if [[ "$ADDON_HAVE" == *" Quadra_Turbo_Z_Tuning "* ]]; then
        info "The Quadra Turbo-Z's tuneable versions are made for Vehicle Core 1: beside Vehicle Core 2 they show their base"
        info "parts, and a message after each load names them until their author updates them."
    fi
    if [[ "$ADDON_HAVE" == *" Ferrari_458_Spider_WBK "* || "$ADDON_HAVE" == *" VW_Super_Beetle "* || "$ADDON_HAVE" == *" Quadra_Turbo_Z_Tuning "* ]]; then
        info "Vehicle Core's cars in co-op: the set has no tuning garage, as each player's game would show its own tuning on every"
        info "copy of a car."
    fi
    if [[ "$ADDON_HAVE" == *" Machete_Finisher_Kill_Fix "* ]]; then
        info "Machete Finisher Kill Fix in co-op: a machete finisher kills its target. The game of the V who finishes decides"
        info "and NightCoop passes the kill on, so every partner needs the mod too; its wound shows only on that player's screen."
    fi
    if [[ "$ADDON_HAVE" == *" Melee_Attacks_Fixes_And_Enhancements "* ]]; then
        info "Melee Attacks Fixes And Enhancements in co-op: your swings are your own game's, and enemies react to them in the"
        info "game that leads them, so every partner needs it too."
    fi
    if [[ "$ADDON_HAVE" == *" Sandevistan_Activation_Fix "* ]]; then
        info "Sandevistan Activation Fix in co-op: a Sandevistan you press while other slow motion runs (a partner's Sandevistan"
        info "near you included) waits without spending its charge, and starts when that ends."
    fi
    if [[ "$ADDON_HAVE" == *" Impact_Kill_Looting_Fix "* ]]; then
        info "Impact Kill Looting Fix in co-op: only a player who has it can loot or carry a body that a car killed."
    fi
    if [[ "$ADDON_HAVE" == *" GEAR "* ]]; then
        info "GEAR shows the weapons you carry on your V on your own screen, photo mode included: NightCoop does not share a"
        info "mod's props, so partners do not see them, with GEAR or without."
    fi
    if [[ "$ADDON_HAVE" == *" VendorsXL "* ]]; then
        info "VendorsXL changes how every vendor restocks (larger stock limits). The RVC00N Dumpster 3's shop is"
        info "behind Dakota's garage; the computer next to it sells the whole catalogue."
    fi
    if [[ "$ADDON_HAVE" == *" VAZ_Oka_Yozakura "* ]]; then
        info "VAZ Oka Yozakura's hood and hatch keys start unbound (Cyber Engine Tweaks > Bindings > FIGI6_Oka). Its page"
        info "suggests Home and End: NightCoop uses End (held, the host starts the story), so pick another key than End,"
        info "PageUp, PageDown or Delete."
    fi
    if [[ "$ADDON_HAVE" == *" Vehicle_Customizer "* ]]; then
        info "Vehicle Customizer works only with the game's language set to English."
    fi
    local world=0 eyes=0 makeup=0 brows=0 colours=0 npcs=() scenes=() layered=()
    for o in $ADDON_HAVE; do
        if [[ " ${WORLD//$'\n'/ } " == *" $o "* ]]; then world=1; fi
        if [[ " ${NPC_MODS//$'\n'/ } " == *" $o "* ]]; then npcs+=("$(name_of "$o")"); fi
        case "$o" in Immersive_Rippers|Immersive_Bartenders) scenes+=("$(name_of "$o")") ;; esac
        if [[ " ${EYES//$'\n'/ } " == *" $o "* ]]; then eyes=1; fi
        if [[ " ${MAKEUP//$'\n'/ } " == *" $o "* ]]; then makeup=1; fi
        if [[ " ${BROWS//$'\n'/ } " == *" $o "* ]]; then brows=1; fi
        if [[ " ${HAIR_COLOURS//$'\n'/ } " == *" $o "* ]]; then colours=1; fi
        case "$o" in MaxTac_Suit|The_Division_Hunter_Outfit|Prestige_Glasses) layered+=("$(name_of "$o")") ;; esac
    done
    if [ "$makeup" = 1 ]; then
        info "Eye makeup of mods in co-op: choose it in the character creator, at a mirror or at a ripperdoc. A partner"
        info "without the same makeup mod sees your V without that makeup."
    fi
    if [ "$brows" = 1 ]; then
        info "Eyebrows and eyelashes of mods in co-op: choose them in the character creator, at a mirror or at a ripperdoc. A"
        info "partner without the same mod sees your V without them."
    fi
    if [ "$colours" = 1 ]; then
        info "Hair Color Profiles in co-op: its colours for hair, brows, lashes and beard show for a partner only with the mod"
        info "too, otherwise one of the game's. Pick a game colour before you remove the set: hair whose colour is gone can vanish."
    fi
    if [[ "$ADDON_HAVE" == *" Himiko_Buns_Hair "* ]] && [[ "$ADDON_HAVE" != *" Equipment_EX "* ]]; then
        info "Himiko Buns Hair's bangs are items for the face slot without Equipment-EX (--with-equipment-ex): not with"
        info "glasses or a mask."
    fi
    if [ "$world" = 1 ]; then
        info "Places, scenes and quests of mods in co-op (the clubs and the Afterlife opened, Brendan's quest, the ripperdocs'"
        info "and bars' scenes, the parking spots, Deceptious Bug Fixes, the apartment cats, the Immersion Patch quest fixes, the"
        info "air traffic fix, the roulette tables, the canyon's fixes and the Epistrophy cab fix): every partner needs the same files;"
        info "a partner without them sees locked doors and walls where you walk, or other scenes and vote choices. Quests and"
        info "their progress are the host's."
    fi
    if [ "${#scenes[@]}" -gt 0 ]; then
        info "$(listing_and "${scenes[@]}") in co-op: a visit is your own (NightCoop keeps a vendor's scene personal), and partners"
        info "see you in the chair or at the bar. Fingers' apology is quest progress, which in a session is the host's."
    fi
    if [[ "$ADDON_HAVE" == *" Parking_Spots_Enhanced "* ]]; then
        info "Parking Spots Enhanced starts once V has been in the H10 apartment; in a session it is the host's quest, and it"
        info "moves the host's cars."
    fi
    if [ "${#npcs[@]}" -gt 0 ]; then
        info "Mods that change how NPCs act ($(listing_and "${npcs[@]}")): the game that leads an NPC applies them, so"
        info "every partner needs the same."
    fi
    if [[ "$ADDON_HAVE" == *" Silent_Silencers "* ]]; then
        info "Silent Silencers in co-op: its settings are written the same for everyone on every run, and its cover debuff is"
        info "off, as it would go to the V of the game that leads the NPC hit, which may not be yours."
    fi
    if [[ "$ADDON_HAVE" == *" Apex_Grapple "* ]]; then
        info "Apex Grapple in co-op: partners see your V fly, but not its hook, rope or launcher. Pulling people, grabbing people"
        info "and pulling motorcycles to V stay off (each would act only on your copy of an NPC a partner leads). A profile's own"
        info "key must be none of NightCoop's keys, as NightCoop cannot see it. Runs of this script before 3.9.0 set its arm"
        info "implant to none, which stays until you choose another in Mod Settings (since 1.1.9 V's nails stay on the hand)."
    fi
    if [[ "$ADDON_HAVE" == *" Sit_Anywhere "* ]]; then
        info "Sit Anywhere in co-op: a partner sees you sit only with Sit Anywhere too (otherwise you stand on the spot). The"
        info "HUD stays on while you sit, as hiding it tells NightCoop that a scene holds your V."
    fi
    if [[ "$ADDON_HAVE" == *" Aerial_Takedowns_Fix_Mantis_Blades "* ]] || [[ "$ADDON_HAVE" == *" Aerial_Takedowns_Fix_Gorilla_Arms "* ]]; then
        info "Aerial Takedowns Fix in co-op: an aerial takedown with Mantis Blades or Gorilla Arms kills instead of knocking out."
        info "The game of the V who drops decides and NightCoop passes the kill on, so every partner needs the mod too; its blood"
        info "and head wounds show only on that player's screen."
    fi
    if [[ "$ADDON_HAVE" == *" Cutscene_Weapon_Swapper "* ]]; then
        info "Cutscene Weapon Swapper in co-op: each game puts its own V's gun into the supported cutscenes, so partners may hold"
        info "different guns there; the scenes stay the host's."
    fi
    if [[ "$ADDON_HAVE" == *" Deceptious_Bug_Fixes "* ]]; then
        info "Deceptious Bug Fixes in co-op: its quest fixes act in the host's world in a session; a fix for an older save comes"
        info "when you play your own world."
    fi
    if [[ "$ADDON_HAVE" == *" Story_Quest_Fixes "* ]] || [[ "$ADDON_HAVE" == *" Minor_Activities_Quest_Fixes "* ]] \
       || [[ "$ADDON_HAVE" == *" Quest_Vehicle_Motion_Fixes "* ]]; then
        info "Immersion Patch quest fixes in co-op: in a session they follow the host's quest progress, which NightCoop shares,"
        info "and each game runs them on it; keep their fixes on (the default) for everyone. With Polish voices, four of"
        info "Brendan's lines run longer on that player's screen."
    fi
    if [[ "$ADDON_HAVE" == *" Story_Quest_Fixes "* ]]; then
        info "Story Quest Fixes' bar fix in side quest sq031 is off: each game would remove the first person it finds at that"
        info "bar, which on a partner's screen can be someone the host still sees. The person standing in another there stays."
    fi
    if [[ "$ADDON_HAVE" == *" Story_Quest_Fixes "* ]] && [[ "$ADDON_HAVE" == *" Immersive_Bartenders "* ]]; then
        info "Pepe at El Coyote Cojo plays Story Quest Fixes' scene, which loads before Immersive Bartenders': he serves no"
        info "Immersive Bartenders drinks; the other bartenders do."
    fi
    if [[ "$ADDON_HAVE" == *" Apartment_Cats_"* ]]; then
        info "Apartment cats in co-op: the apartments and what V bought are the host's. NightCoop keeps V's home scenes"
        info "personal, so petting a cat is your own, and a cat may sit elsewhere on a partner's screen; a partner without the"
        info "same cat mods sees no cat there. Custom Cats' looks show only where it is installed. Their files date from before"
        info "patches 2.5 and 2.51: try each apartment's bed, shower, wardrobe, mirror and stash once."
    fi
    if [[ "$ADDON_HAVE" == *" Dynamic_Wanted_Stars "* ]]; then
        info "Dynamic Wanted Stars in co-op: your stars show your own wanted level, coloured by the district your own V is in"
        info "(Dogtown, the Badlands); each partner's HUD shows their own."
    fi
    if [[ "$ADDON_HAVE" == *" Crowd_Voice_Unlocked "* ]]; then
        info "Crowd Voice Unlocked in co-op: each game voices the people near its own V, so you may hear different lines from"
        info "the same person; a partner without it hears the game's crowd."
    fi
    if [ "$eyes" = 1 ]; then
        info "Eye colours of mods in co-op: choose them in the character creator, at a mirror or at a ripperdoc. A partner"
        info "without the same eye mod sees your V with one of the game's eye colours."
    fi
    if [[ "$ADDON_HAVE" == *" Night_City_Traffic_Overhaul "* ]]; then
        info "Night City Traffic Overhaul in co-op: the host's traffic is everyone's, so keep the same version for every partner."
        info "Gang members in traffic answer a gun aimed at them, perhaps only yours when your game leads their car."
    fi
    if [[ "$ADDON_HAVE" == *" Fluff_Vendor_Fixes "* ]]; then
        info "Fluff Vendor Fixes changes the street vendors' records: every partner needs it too."
    fi
    if [[ "$ADDON_HAVE" == *" Always_First_Equip "* ]]; then
        info "Always First Equip: its keys are F11 (draw with the first-equip move; with a weapon out, tap for an idle"
        info "break, hold to inspect) and Insert (lower or raise the weapon), off NightCoop's F-key quickhack set."
    fi
    if [[ "$ADDON_HAVE" == *" Reset_Attributes_Always_Available "* ]]; then
        info "Reset Attributes always available: a reset changes only your own character, in the host's world too."
    fi
    if [[ "$ADDON_HAVE" == *" FPP_Speedometer "* ]]; then
        info "FPP Speedometer shows the speedometer in first person; its toggle key is left out, as it is the flight key of Let"
        info "There Be Flight (O, --with-flight)."
    fi
    local console=()
    for o in MaxTac_Suit Prestige_Glasses Himiko_Buns_Hair; do if [[ "$ADDON_HAVE" == *" $o "* ]]; then console+=("$(name_of "$o")"); fi; done
    if [ "${#console[@]}" -gt 0 ]; then
        info "No store of the set sells $(listing "${console[@]}" | sed 's/, \([^,]*\)$/ or \1/'): add them in Cyber Engine Tweaks' console"
        info "(Game.AddToInventory), with the codes listed on their Nexus Mods pages."
    fi
    if [ "${#layered[@]}" -gt 0 ] && [[ "$ADDON_HAVE" != *" Equipment_EX "* ]]; then
        info "The pieces of $(listing_and "${layered[@]}") are worn together with Equipment-EX (--with-equipment-ex);"
        info "without it, each piece takes its game slot on its own."
    fi
    if [ "${#ADDON_FAILED[@]}" -gt 0 ]; then   # GitHub answers 504 for some releases at times, a browser does not
        if [ "$NO_GITHUB" = 1 ]; then warn "not found in $(listing "${NEXUS_DIRS[@]}") (--no-github-downloads): download each in a browser there,"
        else warn "could not be downloaded (see above): download each in a browser into $(listing "${NEXUS_DIRS[@]}"),"; fi
        warn "keeping its name, then run this again; its SHA-256 is checked against the one this script pins:"
        for e in "${ADDON_FAILED[@]}"; do read -r comp src <<<"$e"; info "    $(name_of "$comp"): $src"; done
    fi
    if [ "${#ADDON_MISSING[@]}" -gt 0 ]; then
        case "$NEXUS_STATE" in
            premium|stopped) warn "not downloaded from Nexus Mods (see above), nor found in $(listing "${NEXUS_DIRS[@]}"):"
                             warn "download them there by hand, or run this again later:" ;;
            free) warn "not found in $(listing "${NEXUS_DIRS[@]}"): these are published only on Nexus Mods. Download them"
                  warn "there (each link opens the file to download), then run this again:" ;;
            *) warn "not found in $(listing "${NEXUS_DIRS[@]}"): these are published only on Nexus Mods, which lets scripts"
               warn "download only for Premium members (--save-nexus-key). Download them there (a free account is"
               warn "enough), then run this again:" ;;
        esac
        for e in "${ADDON_MISSING[@]}"; do
            read -r comp id fid <<<"$e"; h="$(nexus_file "$comp")"
            info "    $(name_of "$comp")${h:+ ($h)}: https://www.nexusmods.com/cyberpunk2077/mods/$id?tab=files${fid:+&file_id=$fid}"
        done
    fi
    nexus_api_end
    if [ "$DRY_RUN" != 1 ] && [ -d "$CACHE_DIR/mods" ]; then   # the cache keeps what this run uses
        for path in "$CACHE_DIR/mods"/*; do [[ "$ADDON_USED" == *" $(basename "$path") "* ]] || rm -f "$path"; done
    fi
    return 0
}

step_configs() {   # the settings of ADDON_CONFIG, for the mods this install has, written into the stage
    local comp kind path where key val f rel src st n=0 names=() order=() files
    declare -A ents=()
    while read -r comp kind path where key val; do
        [ -n "$comp" ] && [[ "$ADDON_HAVE" == *" $comp "* ]] || continue
        f="$kind ${path//%20/ }"
        if [ -z "${ents[$f]+x}" ]; then order+=("$f"); ents[$f]=""; fi
        ents[$f]+="$where"$'\x1f'"$key"$'\x1f'"$val"$'\n'
        [[ " ${names[*]} " == *" $(name_of "$comp") "* ]] || names+=("$(name_of "$comp")")
    done <<<"$ADDON_CONFIG"
    [ "${#order[@]}" -gt 0 ] || return 0
    for f in "${order[@]}"; do
        kind="${f%% *}" path="${f#* }"
        rel="$(findci "$GAME_DIR" "$path" 2>/dev/null || true)"; rel="${rel:+${rel#"$GAME_DIR"/}}"; rel="${rel:-$path}"
        src="$(findci "$TMP/stage" "$rel" 2>/dev/null || true)"   # the mod's copy, or the player's kept one
        [ -n "$src" ] || src="$(findci "$GAME_DIR" "$rel" 2>/dev/null || true)"
        if [ "$kind" = xml ] && [ -z "$src" ]; then continue; fi   # a binding in a file the mod does not ship
        mapfile -t files < <(printf '%s' "${ents[$f]}")
        st="$(py cfg "$kind" "$TMP/stage/$rel" "${src:--}" "${files[@]}")" || fail "could not write the settings in $rel"
        if [ "$st" = changed ]; then n=$((n + 1)); fi
    done
    ok "settings for co-op: $(listing "${names[@]}") (written on every run; your other settings stay)"
    return 0
}
release_of() {   # release_of <component> <file>: the release this script recorded for it, else what the file says
    local sha e c v h
    sha="$(sha256sum "$2" 2>/dev/null | cut -d' ' -f1)"
    for e in "${VERS_REC[@]}"; do
        IFS=$'\t' read -r c v h <<<"$e"
        if [ "$c" = "$1" ] && { [ "$h" = - ] || [ "$h" = "$sha" ]; }; then echo "$v"; return 0; fi
    done
    [ -f "$2" ] && pever "$2" | cut -d. -f1-3
    return 0
}
addon_rows() {   # check: each add-on set
    local set comp sets kind rule probe d v mods libs missing alt q ok old=()
    old_parts
    for set in flight mods eqex; do
        mods=() libs=() missing=()
        while read -r comp sets kind rule probe; do
            if [[ ",$sets," != *",$set,"* ]]; then   # "mods+eqex" shows with eqex, when all its sets are on
                ok=0
                for alt in ${sets//,/ }; do
                    [[ "$alt" == *"+$set" ]] || continue
                    ok=1; for q in ${alt//+/ }; do [[ " $SETS_RECORDED " == *" $q "* ]] || ok=0; done
                done
                [ "$ok" = 1 ] || continue
            fi
            if needs_pl "$comp" && ! has_pl; then continue; fi
            if [ "$probe" != - ]; then d="$(findci "$GAME_DIR" "$probe" 2>/dev/null || true)"; else d="$(present_root "$comp")"; fi
            if [ -z "$d" ]; then missing+=("$(name_of "$comp")"); continue; fi
            v="$(release_of "$comp" "$d")"
            if [ "$kind" = mod ]; then mods+=("$(name_of "$comp")${v:+ $v}"); else libs+=("$(name_of "$comp")${v:+ $v}"); fi
        done < <(addon_parts)
        if [ "$set" = flight ]; then
            v="${mods[0]:-}"; v="${v#Let There Be Flight}"; v="${v# }"
            if [[ " $SETS_RECORDED " == *" flight "* ]]; then
                row "Let There Be Flight" "${v:-missing}, with $(listing "${libs[@]:-nothing}") (kept up to date by this script)"
            elif [ -n "$v" ] && [ -n "$(recorded_roots Let_There_Be_Flight)" ]; then row "Let There Be Flight" "$v, of an earlier mod set"
            elif [ -n "$v" ]; then row "Let There Be Flight" "$v (installed by hand; --with-flight keeps it and what it needs up to date)"
            else row "Let There Be Flight" "not installed (--with-flight adds its flying cars, which partners do not see well)"; fi
            if [ -n "$v" ] && ! game_too_old && ! ver_ge "$v" "$(min_of Let_There_Be_Flight)" \
                    && { [ -n "$(addon_lines)" ] || [ -z "$(recorded_roots Let_There_Be_Flight)" ]; }; then   # update leaves a recorded one on a patch it does not know
                warn "Let There Be Flight $v closes game ${GAME_VER:-?} while it starts: run '$0 update'"
            elif [ -n "$v" ] && ver_ge "$v" 0.4 && findci "$GAME_DIR" "$NC_PORT" >/dev/null 2>&1; then
                warn "NightCoop's port of Let There Be Flight ($NC_PORT) does not compile beside $v, which stops every script mod: run '$0 update', which leaves it out"
            fi
        elif [ "$set" = eqex ]; then
            if [[ " $SETS_RECORDED " == *" eqex "* ]]; then row "Equipment-EX" "$(listing "${mods[@]:-missing}"), with $(listing "${libs[@]:-nothing}") (kept up to date by this script)"
            else row "Equipment-EX" "not installed by this script (add --with-equipment-ex to wear layered outfits)"; missing=(); fi
        elif [[ " $SETS_RECORDED " == *" mods "* ]]; then
            row "Mods" "$(listing "${mods[@]:-none yet}"), with $(listing "${libs[@]:-nothing}") (kept up to date by this script)"
        else
            row "Mods" "not installed by this script (add --with-mods)"; missing=()
        fi
        if [ "${#missing[@]}" -gt 0 ] && [[ " $SETS_RECORDED " == *" $set "* ]]; then
            warn "missing: $(listing "${missing[@]}"); run '$0 update' to install them (it lists what to download)"
        fi
    done
    if [ "${#ROOTS_REC[@]}" -gt 0 ] && ! game_too_old && [ -z "$(addon_lines)" ]; then warn "$(ends_newer)"; fi
    while read -r comp _ sets kind _ _ _ q _; do
        if [[ "$TOO_OLD" != *" $comp "* ]] || [ "$comp" = Let_There_Be_Flight ]; then continue; fi
        if [ "$kind" = lib ] && [[ "$q" == nexus:* ]] && ! SETS_ON="$SETS_RECORDED" in_sets_on "$sets"; then continue; fi   # no run replaces it
        old+=("$(name_of "$comp")")
    done < <(addon_lines)
    if [ "${#old[@]}" -gt 0 ]; then
        warn "made for an older game patch: $(listing "${old[@]}"); run '$0 update' before you start the game, which some of them would end"
    fi
}

pick_vcredist() {   # sets VCREDIST and VCREDIST_VER to the newest installer at hand
    local c v best="" bestv="" lib cache="$CACHE_DIR/vc_redist.x64.exe" url recent=0
    vc_ok() { [[ "$(py pestr "$1" FileDescription)$(py pestr "$1" ProductName)" == *"Visual C++"* ]] && ver_ge "$(pever "$1")" 14.0; }
    consider() { v="$(pever "$1")"; if [ -n "$v" ] && { [ -z "$bestv" ] || ! ver_ge "$bestv" "$v"; }; then best="$1"; bestv="$v"; fi; }
    if [ -n "$VCREDIST" ]; then
        if [ ! -f "$VCREDIST" ] || ! vc_ok "$VCREDIST"; then fail "$VCREDIST is not a Visual C++ redistributable installer"; fi
        consider "$VCREDIST"
    else
        for lib in "${LIBS[@]}"; do
            for c in "$lib/steamapps/common/Steamworks Shared/_CommonRedist/vcredist"/*/VC_redist.x64.exe; do
                if [ -f "$c" ] && vc_ok "$c"; then consider "$c"; fi
            done
        done
        if [ -f "$cache" ] && vc_ok "$cache"; then
            consider "$cache"; if [ -n "$(find "$cache" -mtime -7 2>/dev/null)" ]; then recent=1; fi
        fi
        if { [ -z "$bestv" ] || ! ver_ge "$bestv" "$RT_WANT"; } && [ "$recent" = 0 ]; then
            if [ "$DRY_RUN" = 1 ]; then
                VCREDIST="${VCREDIST_URLS[0]}"; VCREDIST_VER="newest from Microsoft"; return 0
            else
                mkdir -p "$CACHE_DIR"
                for url in "${VCREDIST_URLS[@]}"; do
                    if download "$url" "$cache.part" && vc_ok "$cache.part"; then flush "$cache.part"; mv -f "$cache.part" "$cache"; consider "$cache"; break; fi
                    rm -f "$cache.part"; warn "no usable installer from $url"
                done
            fi
        fi
    fi
    VCREDIST="$best"; VCREDIST_VER="$bestv"
}

step_runtime() {
    bold "Microsoft Visual C++ runtime in the Proton prefix"
    local crt who
    local -a extra=()
    if [ "$R4_CHOICE" = installed ]; then
        extra=("$(findci "$GAME_DIR" red4ext/RED4ext.dll)" "$(findci "$GAME_DIR" bin/x64/winmm.dll)")
    fi
    IFS=$'\x1f' read -r crt who < <(py pecrt "$TMP/stage" "${extra[@]}") || true
    RT_WANT="$RUNTIME_FLOOR"; [ -n "$crt" ] && ver_ge "$crt" "$RT_WANT" && RT_WANT="$crt"
    RV="$(runtime_version)"; RK="$(runtime_kind)"
    if [ "$RK" = builtin ]; then
        info "the mod's DLLs are built with MSVC ${crt:-unknown}${who:+ ($who)}; the prefix has Wine's built-in runtime"
        info "that works, but Steam's redistributable step can put Microsoft's 2019 runtime in its place (error 998); the current one prevents that"
        RV=""
    else
        info "the mod's DLLs are built with MSVC ${crt:-unknown}${who:+ ($who)}; the prefix has ${RV:-no msvcp140.dll}"
        if [ -n "$RV" ] && ver_ge "$RV" "$RT_WANT"; then ok "runtime $RV is new enough"; return 0; fi
    fi
    pick_vcredist
    if [ "$DRY_RUN" = 1 ] && [[ "$VCREDIST" == *://* ]]; then
        NEED_RT=1; RT_TARGET="$RT_WANT"; info "(dry run) would download the newest runtime from Microsoft"; return 0
    fi
    if [ -z "$VCREDIST" ]; then
        if [ -n "$RV" ] && ver_ge "$RV" "$RUNTIME_FLOOR"; then warn "no installer available; keeping runtime $RV, which usually works"; return 0; fi
        fail "no Visual C++ runtime installer available; download VC_redist.x64.exe from Microsoft and pass --vcredist FILE"
    fi
    if [ -n "$RV" ] && ver_ge "$RV" "$VCREDIST_VER"; then
        if ver_ge "$RV" "$RUNTIME_FLOOR"; then ok "runtime $RV is the newest Microsoft offers right now; it works with builds from MSVC $RT_WANT"
        else warn "runtime $RV is too old and no newer installer is available"; fi
        return 0
    fi
    NEED_RT=1
    RT_TARGET="$RT_WANT"; ver_ge "$VCREDIST_VER" "$RT_WANT" || RT_TARGET="$VCREDIST_VER"
    ok "installer: ${VCREDIST} ($VCREDIST_VER)"
    [ -n "$PROTON_DIR" ] || warn "no Proton build found to run it with; the runtime step will be skipped"
}

steam_settings_note() {   # how a Steam setting will be written, for the plan
    if ! steam_running; then return 0; fi
    if [ "$CLOSE_STEAM" = 1 ]; then
        in_game_mode && fail "--close-steam would end the Game Mode session; run this from Desktop Mode"
        steam_launcher_ok || fail "--close-steam: the steam command was not found in PATH"
    fi
    if will_close_steam; then info "Steam will be closed and reopened to write it"
    elif in_game_mode; then info "Steam is running in Game Mode, so it will not be written now (run this from Desktop Mode; the steps are shown at the end)"
    elif [ "$CLOSE_STEAM" = 0 ]; then info "Steam is running, so it will not be written (--no-close-steam; the steps are shown at the end)"
    else info "Steam is running and the steam command was not found, so it will not be written (the steps are shown at the end)"; fi
}

step_override() {
    bold "DLL overrides and launch options"
    DLLS="$(dll_overrides)"
    [ "$DLLS" = winmm ] || info "Cyber Engine Tweaks found (bin/x64/version.dll); its loader gets the same override"
    REG_STATE="$(reg_state "$DLLS")"
    case "$REG_STATE" in
        ok) ok "prefix registry already has $DLLS = native,builtin" ;;
        missing) info "prefix registry: will add $DLLS = native,builtin for Cyberpunk2077.exe (works while Steam is open)" ;;
        *) warn "the prefix has no user.reg; relying on the launch options" ;;
    esac
    IFS=$'\x1f' read -r LO_STATE LO_VALUE LO_WINMM < <(py lo-status "$STEAM_ROOT" "$APPID" "$DLLS" "$GAME_ARGS") || LO_STATE=nofile
    if [ "$LO_STATE" != nofile ]; then
        wrap_plan "$LO_VALUE"; wrap_notes; redmod_notes
        IFS=$'\x1f' read -r LO_STATE LO_VALUE LO_WINMM < <(py lo-status "$STEAM_ROOT" "$APPID" "$DLLS" "$GAME_ARGS" "$WRAP") || LO_STATE=nofile
    fi
    case "$LO_STATE" in
        ok) ok "launch options already set: $LO_VALUE" ;;
        nofile) warn "Steam's per-user config was not found; launch options cannot be checked" ;;
        *) info "launch options: will be set to $(py lo-merge "$LO_VALUE" "$DLLS" "$GAME_ARGS" "$WRAP" | cut -d$'\x1f' -f2)"
           [[ " $GAME_ARGS " != *" --launcher-skip "* ]] || info "(--launcher-skip starts the game without CDPR's launcher window; --no-launcher-skip keeps it)"
           steam_settings_note ;;
    esac
}

step_proton_tool() {
    bold "Proton build for the game"
    local cur def now
    IFS=$'\x1f' read -r cur def < <(py ct-get "$STEAM_ROOT" "$APPID") || true
    now="$cur"; [ -n "$now" ] || now="Steam's default${def:+ ($def)}"
    if [ "$PROTON_WANT" = keep ]; then
        info "left as it is (--proton keep): $now"; return 0
    fi
    IFS=$'\x1f' read -r TOOL_NAME TOOL_DIR TOOL_REASON TOOL_LABEL < <(py ct-pick "$STEAM_ROOT" "$PROTON_WANT" "$OS_FAMILY" "${LIBS[@]}") \
        || fail "--proton $PROTON_WANT cannot be used (see the message above)"
    TOOL_LABEL="${TOOL_LABEL:-$TOOL_NAME}"
    if [ "$TOOL_NAME" = "$cur" ]; then ok "$TOOL_LABEL ($TOOL_REASON)"; TOOL_STATE=ok; return 0; fi
    TOOL_STATE=pending
    info "will choose $TOOL_LABEL ($TOOL_REASON); now: $now"
    if [ -z "$TOOL_DIR" ]; then info "Steam downloads it the next time the game starts"
    else info "Steam updates the prefix to it on the next start; the runtime installed here is kept"; fi
    steam_settings_note
}

# The places of other mods, cleared on install unless --keep-other-mods: folders ("x/"), and
# files in a folder ("x/pattern"; bin/x64 holds the game's own DLLs too, so only loaders and plugins)
OTHER_MODS=(archive/pc/mod/ mods/ r6/scripts/ r6/tweaks/ r6/audioware/ r6/input/ r6/config/redsUserHints/
            r6/config/cybercmd/ r6/cache/modded/ red4ext/ bin/x64/plugins/ 'bin/x64/*.asi' bin/x64/version.dll
            bin/x64/global.ini bin/x64/dinput8.dll bin/x64/powrprof.dll bin/x64/d3d11.dll bin/x64/dxgi.dll)
CLEAN=()
clean_args() {   # CLEAN: the planner's drop:, clean: and keep: entries (see tree_stale); with --keep-other-mods only the first
    local c e
    CLEAN=("drop:$NC_PORT")   # NightCoop's port of Let There Be Flight, which step_stage leaves out
    if [ "$KEEP_OTHERS" = 1 ]; then   # and what Vehicle Core 1, installed by hand, left in the folder of the set's 2: their
        # scripts define the same classes, which stops every script from compiling
        if [[ "$ADDON_HAVE" == *" Vehicle_Core "* ]]; then CLEAN+=("drop:r6/scripts/VehicleCore"); fi
        return 0
    fi
    for e in "${OTHER_MODS[@]}"; do   # with --redmod, the REDmod mods you install yourself stay
        if [ "${RM_OPT:-$(setting redmod)}" = on ] && { [ "$e" = mods/ ] || [ "$e" = r6/cache/modded/ ]; }; then continue; fi
        CLEAN+=("clean:$e")
    done
    for e in "${ADDON_ROOTS[@]}"; do   # this install's mods keep what they write while playing; not in their folders of
        # scripts and tweaks, which they only read: there, a file an older release left could stop every script from compiling
        e="${e#*$'\t'}"; case "${e,,}" in r6/scripts/*|r6/tweaks/*) ;; *) CLEAN+=("keep:$e") ;; esac
    done
    while read -r c e; do   # and what ADDON_STATE names, also in a folder that two components share (recorded file by
        # file): "x/*" keeps the files a mod creates right in x
        if [ -n "$c" ] && [ "$c" != "*" ] && [[ "$ADDON_HAVE" == *" $c "* ]] && [[ "${e%/\*}" != *"*"* ]]; then CLEAN+=("keep:$e"); fi
    done <<<"$ADDON_STATE"
    CLEAN+=("keep:red4ext/logs/" "keep:red4ext/config.ini" "keep:$NC_PLUGIN_DIR/servers.txt" "keep:$NC_PLUGIN_DIR/hub.txt" "keep:$NC_PLUGIN_DIR/logs/")
    if [[ "$ADDON_HAVE" == *" Cyber_Engine_Tweaks "* ]]; then   # its settings, key bindings and logs
        CLEAN+=("keep:bin/x64/plugins/cyber_engine_tweaks/*" "keep:bin/x64/plugins/cyber_engine_tweaks/logs/")
    fi
}
other_summary() {   # the folders the other mods' files are in, with how many each
    printf '%s\n' "${PLAN_OTHER[@]}" | awk -F/ '{ k = ($1 == "bin" || $1 == "r6" || $1 == "archive") ? $1 "/" $2 (NF > 3 ? "/" $3 : "") : $1; n[k]++ }
        END { for (k in n) printf "%s%s (%d)", (i++ ? ", " : ""), k, n[k] }'
}
plan_files() {   # PLAN_*: what copying the staged files would change in the game folder
    local plan line kind
    clean_args
    plan="$(py tree-plan "$TMP/stage" "$GAME_DIR" "$PREV_MANIFESTS" "$NC_PLUGIN_DIR" "$FORCE" "${PROTECT[@]}" "${CLEAN[@]}")" \
        || fail "the game folder cannot take the new files (see above)"
    IFS=$'\x1f' read -r PLAN_ADDED PLAN_REPLACED PLAN_REMOVED PLAN_SAME PLAN_GROW PLAN_KEEP <<<"${plan%%$'\n'*}"
    PLAN_STALE=() PLAN_OTHER=()
    while IFS=$'\x1f' read -r kind line; do
        if [ -z "$line" ]; then continue; elif [ "$kind" = other ]; then PLAN_OTHER+=("$line"); else PLAN_STALE+=("$line"); fi
    done < <(tail -n +2 <<<"$plan")
    FILES_CHANGE=0; [ $((PLAN_ADDED + PLAN_REPLACED + PLAN_REMOVED)) = 0 ] || FILES_CHANGE=1
    # dropping a set always writes a manifest without its mods: otherwise the next run would
    # read the frameworks left in place as leftovers of the previous install and remove them
    [ "${#ADDON_DROP[@]}" = 0 ] || FILES_CHANGE=1
    PREFIX_CHANGE=0; { [ "$NEED_RT" = 1 ] || [ "$REG_STATE" = missing ]; } && PREFIX_CHANGE=1
    STEAM_CHANGE=0; { [ "$LO_STATE" = missing ] || [ "$LO_STATE" = broken ] || [ "$TOOL_STATE" = pending ]; } && STEAM_CHANGE=1
    return 0
}

print_plan() {
    echo
    bold "Plan"
    local later="" same=""
    steam_running && ! will_close_steam && later=" (when Steam is closed)"
    if [ "$FILES_CHANGE" = 1 ] || [ "$PREFIX_CHANGE" = 1 ]; then
        if [ -d "$SAVES" ]; then
            if [ "$SAVE_BACKUP" = 1 ]; then info "back up saves   -> $BACKUP/Saved Games ($(du -sh "$SAVES" 2>/dev/null | cut -f1))"
            elif [ -n "$SAVE_AUTO" ]; then info "saves           not copied on an update (add --backup-saves to copy them)"
            else info "saves           not copied (--no-save-backup)"; fi
        fi
        info "back up files   -> $BACKUP"
    fi
    if [ "$FILES_CHANGE" = 1 ]; then
        if [ -n "$NC_PRESENT" ] && [ "${NC_INSTALLED:-}" != "${NC_VER:-}" ]; then
            local from="${NC_INSTALLED:-${NC_RECORDED:+$NC_RECORDED, changed since it was installed}}"
            info "update          NightCoop ${from:-(a build this script did not install)} -> ${NC_VER:-?}"
        fi
        [ "$PLAN_SAME" = 0 ] || same=", $PLAN_SAME already up to date"
        info "install         NightCoop ${NC_VER:-?}${ADDON_PLAN:+ and the add-ons}: $PLAN_ADDED new, $PLAN_REPLACED replaced file(s) in the game folder$same"
        [ "${#PLAN_STALE[@]}" = 0 ] || info "remove          ${#PLAN_STALE[@]} file(s) of an earlier build: ${PLAN_STALE[*]}"
        if [ "${#PLAN_OTHER[@]}" -gt 0 ]; then
            info "remove          ${#PLAN_OTHER[@]} file(s) of mods this script did not install, into the backup (restore brings"
            info "                them back; --keep-other-mods leaves them): $(other_summary)"
        fi
        info "RED4ext         $R4_FINAL ($R4_CHOICE)"
        if [ "${#ADDON_PLAN[@]}" -gt 0 ]; then info "add-ons         $(listing "${ADDON_PLAN[@]}") (for game ${GAME_VER:-?})"; fi
        if [ "${#ADDON_KEEP[@]}" -gt 0 ]; then info "keep            $(listing "${ADDON_KEEP[@]}") (installed, newer)"; fi
        if [ "${#ADDON_DROP[@]}" -gt 0 ]; then info "remove          $(listing "${ADDON_DROP[@]}"); the frameworks stay"; fi
        if [ "${#ADDON_GONE[@]}" -gt 0 ]; then info "remove          $(listing "${ADDON_GONE[@]}") (no longer part of the set)"; fi
        if [ "${#ADDON_OLD[@]}" -gt 0 ]; then info "take out        $(listing "${ADDON_OLD[@]}") until the files listed above are here"; fi
    fi
    [ "$NEED_RT" = 1 ] && info "run             VC_redist.x64.exe ${VCREDIST_VER} quietly in the game's Proton prefix"
    [ "$REG_STATE" = missing ] && info "registry        $DLLS = native,builtin for Cyberpunk2077.exe"
    if [ "$LO_STATE" = missing ] || [ "$LO_STATE" = broken ]; then
        info "launch options  $(py lo-merge "$LO_VALUE" "$DLLS" "$GAME_ARGS" "$WRAP" | cut -d$'\x1f' -f2)$later"
    fi
    [ "$TOOL_STATE" = pending ] && info "Proton          $TOOL_LABEL for Cyberpunk 2077$later"
    return 0
}

run_in_prefix() {   # run_in_prefix direct|slr <windows exe> [args...]
    local how="$1"; shift
    local libpaths; libpaths="$(IFS=:; echo "${LIBS[*]}")"
    # runinprefix runs the program with Proton's Wine directly. "run" goes through Proton's
    # steam.exe, which needs Steam's client library and fails without it.
    local verb=run
    grep -q '"runinprefix"' "$PROTON_DIR/proton" 2>/dev/null && verb=runinprefix
    local -a cmd=("$PROTON_DIR/proton" "$verb" "$@")
    [ "$how" = slr ] && cmd=("$SLR_ENTRY" --verb=waitforexitandrun -- "$PROTON_DIR/proton" "$verb" "$@")
    env STEAM_COMPAT_CLIENT_INSTALL_PATH="$STEAM_ROOT" STEAM_COMPAT_DATA_PATH="$COMPAT" \
        STEAM_COMPAT_INSTALL_PATH="$GAME_DIR" STEAM_COMPAT_LIBRARY_PATHS="$libpaths" \
        STEAM_COMPAT_APP_ID="$APPID" SteamAppId="$APPID" SteamGameId="$APPID" \
        PRESSURE_VESSEL_FILESYSTEMS_RO="$(dirname "$1")" PROTONFIXES_DISABLE=1 \
        timeout 900 "${cmd[@]}"
}

apply_runtime() {
    [ "$NEED_RT" = 1 ] && [ -n "$PROTON_DIR" ] || return 0
    bold "Installing the Visual C++ runtime into the prefix"
    [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || warn "no graphical session found (DISPLAY is unset); if the installer fails, run this from a desktop terminal (Steam Deck: Desktop Mode > Konsole)"
    info "running the Microsoft installer with $(proton_label); this takes a minute or two"
    local how rc
    for how in direct slr; do
        if [ "$how" = slr ]; then
            [ -n "$SLR_ENTRY" ] || break
            info "retrying inside the Steam Linux Runtime ($(basename "$(dirname "$SLR_ENTRY")"))"
        fi
        rc=0; run_in_prefix "$how" "$VCREDIST" /install /quiet /norestart >>"$BACKUP/vcredist.log" 2>&1 || rc=$?
        wait_prefix_idle 60 || true
        case "$rc" in
            0) ;; 194) info "the installer asked for a reboot (Windows code 3010); not needed under Proton" ;;
            102) info "the installer reports a newer runtime is already registered (code 1638)" ;;
            124) warn "the installer timed out" ;; *) warn "the installer exited with code $rc" ;;
        esac
        RV="$(runtime_version)"
        if [ -n "$RV" ] && ver_ge "$RV" "$RT_TARGET"; then ok "prefix runtime is now $RV"; return 0; fi
    done
    warn "the prefix runtime is still ${RV:-missing} (log: $BACKUP/vcredist.log)"
    protontricks_hint
}

protontricks_hint() {
    info "Fallback: install the runtime with protontricks, then run '$0 check':"
    case "$OS_FAMILY" in
        steamos)
            info "  1. Desktop Mode > Discover: install \"Protontricks\" (Flathub)"
            info "  2. flatpak run com.github.Matoking.protontricks $APPID --force vcrun2022"
            info "  If the game is on an SD card, first: flatpak override --user --filesystem=/run/media com.github.Matoking.protontricks" ;;
        cachyos|arch|archlike)
            info "  paru -S protontricks   (any AUR helper; or Flathub com.github.Matoking.protontricks)"
            info "  protontricks $APPID --force vcrun2022" ;;
        *)
            info "  protontricks $APPID --force vcrun2022   (Flathub: com.github.Matoking.protontricks)" ;;
    esac
}

close_steam() {
    if [ "$STEAM_KIND" = flatpak ]; then flatpak run com.valvesoftware.Steam -shutdown >/dev/null 2>&1 &
    else steam -shutdown >/dev/null 2>&1 & fi
    local _
    for _ in $(seq 1 60); do steam_running || return 0; sleep 1; done
    return 1
}
start_steam() {
    if [ "$STEAM_KIND" = flatpak ]; then setsid -f flatpak run com.valvesoftware.Steam >/dev/null 2>&1 </dev/null || warn "could not reopen Steam"
    else setsid -f steam >/dev/null 2>&1 </dev/null || warn "could not reopen Steam"; fi
}
steam_launcher_ok() { if [ "$STEAM_KIND" = flatpak ]; then command -v flatpak >/dev/null 2>&1; else command -v steam >/dev/null 2>&1; fi; }
will_close_steam() {   # Steam is closed and reopened to write its settings: by default, unless in Game Mode (closing
    # Steam would end the session) or without the steam command; --close-steam insists, --no-close-steam never
    case "$CLOSE_STEAM" in 1) return 0 ;; 0) return 1 ;; esac
    ! in_game_mode && steam_launcher_ok
}

apply_steam_settings() {
    local need=0 f res
    case "$LO_STATE" in missing|broken) need=1 ;; esac
    [ "$TOOL_STATE" = pending ] && need=1
    [ "$need" = 1 ] || return 0
    if steam_running; then
        will_close_steam || return 0
        bold "Closing Steam to write its settings"
        if close_steam; then RESTART_STEAM=1; else warn "Steam did not close within a minute; its settings were not written"; return 0; fi
    fi
    if [ "$TOOL_STATE" = pending ]; then
        bold "Choosing the Proton build"
        mkdir -p "$BACKUP"   # the earlier choice, for reference (restore leaves Steam's settings alone)
        py ct-get "$STEAM_ROOT" "$APPID" | cut -d$'\x1f' -f1 > "$BACKUP/compat-tool.txt"; flush "$BACKUP"
        if py ct-set "$STEAM_ROOT" "$APPID" "$TOOL_NAME" >/dev/null && [ "$(py ct-get "$STEAM_ROOT" "$APPID" | cut -d$'\x1f' -f1)" = "$TOOL_NAME" ]; then
            TOOL_STATE=ok; ok "Cyberpunk 2077 > Properties > Compatibility: $TOOL_LABEL"
        else warn "could not write the compatibility tool to Steam's config.vdf"; fi
    fi
    case "$LO_STATE" in missing|broken) ;; *) return 0 ;; esac
    bold "Writing Steam launch options"
    if [ -n "$LO_VALUE" ]; then   # the script writes the whole line: the earlier one, for reference
        mkdir -p "$BACKUP" && printf '%s\n' "$LO_VALUE" > "$BACKUP/launch-options.txt"; flush "$BACKUP"
        info "the launch options are replaced as a whole; the earlier ones are kept in $BACKUP/launch-options.txt"
    fi
    while IFS=$'\x1f' read -r f res; do info "user $(basename "$(dirname "$(dirname "$f")")"): $res"; done \
        < <(py lo-set "$STEAM_ROOT" "$APPID" "$DLLS" "$GAME_ARGS" "$WRAP")
    IFS=$'\x1f' read -r LO_STATE LO_VALUE LO_WINMM < <(py lo-status "$STEAM_ROOT" "$APPID" "$DLLS" "$GAME_ARGS" "$WRAP") || true
    if [ "$LO_STATE" = ok ]; then ok "launch options set"; else warn "could not set the launch options automatically"; fi
}

print_followups() {   # what is left to set in Steam by hand
    local merged; merged="$(py lo-merge "$LO_VALUE" "$DLLS" "$GAME_ARGS" "$WRAP" | cut -d$'\x1f' -f2)"
    if [ "$REG_STATE" != ok ] && [ "${LO_WINMM:-}" != ok ]; then
        bold "One manual step left"
        info "In Steam: right-click Cyberpunk 2077 > Properties > General > Launch Options, and enter:"
        echo; info "    $merged"; echo
        info "Without it Proton ignores RED4ext's loader and the mod never starts."
    elif [ "$LO_STATE" != ok ] && [ "$LO_STATE" != nofile ]; then
        info "Recommended (the prefix override already lets the mod load): in Steam, right-click"
        info "Cyberpunk 2077 > Properties > General > Launch Options, and enter:"
        info "    $merged"
    fi
    if [ "$TOOL_STATE" = pending ]; then
        info "Recommended: in Steam, right-click Cyberpunk 2077 > Properties > Compatibility, tick"
        info "\"Force the use of a specific Steam Play compatibility tool\" and choose $TOOL_LABEL."
    fi
    return 0
}

game_too_old() { [ -n "$GAME_FILEVER" ] && ! ver_ge "$GAME_FILEVER" "$MIN_GAME_FILEVER"; }
cut_off() {   # the last install was cut off: SET_WANT gets the add-on sets it was asked for, but for those an option names now;
    # CUT_SETS: those sets, and the frameworks it was putting in place, of which half can be of one release and half of another
    local s comp sets kind probe asked note=1 new=" " runs=() pats
    info "the last install was cut off before its end; this run finishes it"
    while IFS= read -r s; do ended "$(dirname "$s")" || runs+=("$s"); done <<<"$PREV_MANIFESTS"
    if grep -qs '^asked' "$PREV_BACKUP/info.tsv"; then asked=" $(sed -n 's/^asked\t//p' "$PREV_BACKUP/info.tsv") "
    else note=0 asked=" $SETS_RECORDED "; fi   # releases before 4.0.0 left no note of them
    while read -r comp _ sets kind _ probe _; do
        [ "$kind" = lib ] && [ "$probe" != - ] || continue
        pats=(-e $'added\t'"$probe" -e $'replaced\t'"$probe")
        s="$(recorded_roots "$comp")"; if [ -z "$s" ]; then pats+=(-e $'same\t'"$probe"); fi   # the player's own, the same as the set's
        grep -qsixF "${pats[@]}" /dev/null "${runs[@]}" || continue
        CUT_SETS+=" $comp"; if [ -z "$s" ]; then new+="$sets "; fi
    done < <(addon_lines)
    if [ "$note" = 0 ] && [[ "$new" == *" mods "* ]]; then asked+="mods "   # a framework that only the mod set has
    elif [ "$note" = 0 ] && [ "$new" != " " ] && [ "${#SET_WANT[@]}" = 0 ]; then
        info "it was to add a set of add-ons, but left no note of which: name it (--with-flight or --with-equipment-ex), or what it put in place of it goes"
    fi
    CUT_SETS="$asked$CUT_SETS"
    for s in flight mods eqex; do
        if [[ " ${SET_WANT[*]} " == *[+-]"$s "* ]]; then continue; fi
        if [[ "$asked" == *" $s "* ]]; then SET_WANT+=("+$s"); elif [[ " $SETS_RECORDED " == *" $s "* ]]; then SET_WANT+=("-$s"); fi
    done
}
do_install() {
    game_running && fail "Cyberpunk 2077 is running. Quit it and run this again."
    if game_too_old; then
        fail "Cyberpunk 2077 ${GAME_VER:-$GAME_FILEVER} is older than patch $MIN_GAME_PATCH, the oldest this installer supports. Update the game in Steam (Properties > Updates), start it once, then run this again."
    fi
    [ -n "$COMPAT" ] || { no_prefix_help; exit 1; }
    STAMP="$(date +%Y-%m-%d-%H%M%S)"; BACKUP="$BACKUP_ROOT/$STAMP"
    PREV_BACKUP="$(latest_backup)"
    # The saves are copied on the first install. Later runs leave them to that copy unless
    # --backup-saves asks for another: an update does not touch them, and they can be GBs.
    if [ -z "$SAVE_BACKUP" ]; then
        SAVE_AUTO=1; if [ -n "$PREV_BACKUP" ]; then SAVE_BACKUP=0; else SAVE_BACKUP=1; fi
    fi
    [ -n "$PREV_BACKUP" ] && [ ! -f "$PREV_BACKUP/manifest.tsv" ] && PREV_BACKUP=""
    PREV_MANIFESTS="$(prev_manifests)"
    if [ -n "$PREV_BACKUP" ] && ! ended "$PREV_BACKUP"; then cut_off; fi
    NC_PRESENT="$(nc_dll)"
    PROTECT=("${RED4EXT_CORE[@]}")

    step_nightcoop
    step_stage
    step_red4ext
    step_addons
    if [ "$KEEP_OTHERS" = 1 ]; then kept_notes; fi
    step_configs
    step_runtime
    step_override
    step_proton_tool
    plan_files
    if [ "$FILES_CHANGE" = 0 ] && [ "$PREFIX_CHANGE" = 0 ]; then   # an update with nothing new
        local cut=""; if [ -n "$PREV_BACKUP" ] && ! ended "$PREV_BACKUP"; then cut="$PREV_BACKUP"; fi   # cut off after its last file
        echo
        ok "all $PLAN_SAME files of NightCoop ${NC_VER:-?} (with RED4ext $R4_FINAL${ADDON_PLAN:+ and the add-ons}) are already in place; nothing to replace (--force reinstalls them)"
        if [ "$DRY_RUN" != 1 ] && { [ -n "$cut" ] || [ "${NC_INSTALLED:-}" != "${NC_VER:-}" ] || ! grep -q '^dll_sha256' "$DATA_DIR/installed.tsv" 2>/dev/null \
                || [ "$(addon_record_lines)" != "$(addon_record_lines recorded)" ]; }; then
            if [ -n "$cut" ]; then py tree-sweep "$GAME_DIR" "$PREV_MANIFESTS"; flush "$GAME_DIR"; fi
            record_install "${NC_VER:-}" "${NC_PROTO:-}" "${NC_GAMES:-}" "$R4_FINAL" "$cut"
            info "recorded as the installed build, for later update checks"
        fi
        if [ "$STEAM_CHANGE" = 0 ]; then save_settings; ok "everything is up to date; nothing to do"; return 0; fi
        if steam_running && ! will_close_steam; then save_settings; echo; print_followups; return 0; fi
    fi
    if [ "$FILES_CHANGE" = 1 ]; then room_in_place; fi
    print_plan
    if [ "$DRY_RUN" = 1 ]; then echo; ok "dry run finished; nothing was changed"; return 0; fi
    echo
    confirm "Go ahead?" || { info "aborted"; exit 1; }
    save_settings

    if [ "$FILES_CHANGE" = 1 ] || [ "$PREFIX_CHANGE" = 1 ]; then
        bold "Backing up"
        mkdir -p "$BACKUP/game"
        printf 'created\t%s\nscript\t%s\ngame_dir\t%s\nprefix\t%s\nnightcoop\t%s\nred4ext\t%s\nasked\t%s\n' \
            "$(date -Is)" "$SCRIPT_VERSION" "$GAME_DIR" "$COMPAT" "${NC_VER:-unknown}" "$R4_FINAL" "$SETS_ON" > "$BACKUP/info.tsv"
        if [ "$SAVE_BACKUP" = 1 ] && [ -d "$SAVES" ]; then
            local need avail
            need="$(du -sb "$SAVES" | cut -f1)"; avail="$(free_on "$BACKUP")"
            if [ -z "$avail" ] || [ "$need" -lt $((avail - 1073741824 - ROOM_HOME)) ]; then
                cp -a --reflink=auto "$SAVES" "$BACKUP/Saved Games"
                ok "saves copied ($(human "$need"), $(find "$BACKUP/Saved Games" -mindepth 1 -maxdepth 1 | wc -l) entries)"
            else
                warn "not enough free space to copy the saves ($(human "$need") needed); skipped"
            fi
        fi
        if [ "$NEED_RT" = 1 ]; then
            mkdir -p "$BACKUP/prefix-runtime"
            find "$SYS32" -maxdepth 1 -type f \( -iname 'msvcp140*.dll' -o -iname 'vcruntime140*.dll' -o -iname concrt140.dll -o -iname vccorlib140.dll \) \
                -exec cp -a {} "$BACKUP/prefix-runtime/" \;
        fi
        [ -f "$USERREG" ] && cp -a "$USERREG" "$BACKUP/user.reg"

        # Runs even when no file changes: its manifest is what restore and later updates read.
        if [ "$FILES_CHANGE" = 1 ]; then bold "Installing NightCoop and RED4ext"; else bold "Game folder (no file changes)"; fi
        local added replaced removed same
        IFS=$'\x1f' read -r added replaced removed same < <(py tree-apply "$TMP/stage" "$GAME_DIR" "$BACKUP/game" \
            "$BACKUP/manifest.tsv" "$PREV_MANIFESTS" "$NC_PLUGIN_DIR" "$FORCE" "${PROTECT[@]}" "${CLEAN[@]}") || {
            if [ -f "$BACKUP/manifest.tsv" ]; then
                fail "copying into the game folder failed (see above). Run this again once that is solved: it goes on from there. To undo it instead: $0 restore \"$BACKUP\""
            fi
            drop_tree "$BACKUP"
            fail "the backup of what this install replaces could not be made (see above); nothing was changed"
        }
        ok "$added added, $replaced replaced, $removed stale removed, $same unchanged; backup: $BACKUP"
        local r4; r4="$(red4ext_core_version "$GAME_DIR")"
        if [ -n "$r4" ] && ver_ge "$r4" "$R4_FINAL"; then ok "RED4ext $r4 in place"; else fail "RED4ext reports '${r4:-nothing}' after the install"; fi

        if [ "$REG_STATE" = missing ]; then
            bold "Adding the DLL override to the prefix registry"
            wait_prefix_idle 30 || fail "Wine is still running in the game's prefix (wineserver $(py wsrv "$PFX" | tr '\n' ' ')); close it and run again"
            local prev had d
            : > "$BACKUP/registry.tsv"
            for d in $(tr ',' ' ' <<<"$DLLS"); do
                had=0; if prev="$(py reg-get "$USERREG" "$REG_KEY" "$d")"; then had=1; else prev=""; fi
                printf '%s\t%s\t%s\t%s\n' "$had" "$REG_KEY" "$d" "$prev" >> "$BACKUP/registry.tsv"
            done
            flush "$BACKUP"
            for d in $(tr ',' ' ' <<<"$DLLS"); do py reg-set "$USERREG" "$REG_KEY" "$d" native,builtin; done
            ok "HKCU\\$REG_KEY: $DLLS = native,builtin"
        fi
        apply_runtime
    fi
    apply_steam_settings
    REG_STATE="$(reg_state "$DLLS")"

    if [ "$PLAN_GROW" -gt 268435456 ]; then info "writing it all out to the drive, which can take minutes on a slow one"; fi
    flush "$GAME_DIR" "$COMPAT"   # before the record says that it is there
    record_install "${NC_VER:-}" "${NC_PROTO:-}" "${NC_GAMES:-}" "$R4_FINAL" "$BACKUP"
    [ "$RESTART_STEAM" = 1 ] && { info "reopening Steam"; start_steam; }

    echo
    bold "Done"
    do_check
    echo
    print_followups
    echo
    if [ "$OS_FAMILY" = steamos ]; then
        info "Return to Game Mode (or stay in Desktop Mode) and launch Cyberpunk 2077 from Steam."
    else
        info "Launch Cyberpunk 2077 from Steam."
    fi
    cat <<EOF
  The main menu should show a Co-op entry ("Совместная игра" in Russian builds).
  If it does not, run:  $0 check
EOF
    if [ -f "$BACKUP/manifest.tsv" ]; then
        printf '\n  Backups of everything replaced are in: %s\n  To undo this install:  %s restore\n' "$BACKUP" "$0"
    fi
}

# ------------------------------------------------------------------- main ----
# shellcheck disable=SC2317,SC2329   # called by the trap in main
cleanup() {   # a read-only folder copied in (from an archive or the game folder) must not keep it from going;
    local i     # the folders made for it go too when empty, so that a run that changes nothing leaves nothing
    if [ -n "${TMP:-}" ]; then drop_tree "$TMP"; fi
    for ((i = ${#WORK_NEW[@]} - 1; i >= 0; i--)); do rmdir -- "${WORK_NEW[i]}" 2>/dev/null || break; done
}
stale_work() {   # working folders of runs that could not clean up (killed, a power cut), once a day old
    local d
    while IFS= read -r -d '' d; do drop_tree "$d" || true; done \
        < <(find "$WORK_ROOT" -mindepth 1 -maxdepth 1 -type d -name 'nightcoop.*' -mmin +1440 -print0 2>/dev/null)
}
main() {
    [ "$(id -u)" != 0 ] || [ "${NIGHTCOOP_ALLOW_ROOT:-0}" = 1 ] || fail "run this as your normal user, not root (no sudo needed)"
    [ -n "${HOME:-}" ] && [ -d "$HOME" ] || fail "HOME is not set"
    detect_os
    need_tools
    local wd; WORK_ROOT="$(realpath -m -- "$WORK_ROOT")"; wd="$WORK_ROOT"   # NIGHTCOOP_TMPDIR may be relative
    while [ ! -e "$wd" ] && [ "$wd" != / ]; do WORK_NEW=("$wd" ${WORK_NEW[@]+"${WORK_NEW[@]}"}); wd="$(dirname -- "$wd")"; done
    mkdir -p -- "$WORK_ROOT" 2>/dev/null || fail "cannot create the working folder $WORK_ROOT (NIGHTCOOP_TMPDIR picks another)"
    stale_work
    TMP="$(mktemp -d "$WORK_ROOT/nightcoop.XXXXXX")" || fail "cannot create a working folder in $WORK_ROOT"; trap cleanup EXIT
    case "$MODE" in install|check) if [ "$SAVE_NEXUS_KEY" = 1 ]; then nexus_key_save; fi; nexus_key_load ;; esac
    unset NEXUS_API_KEY   # not passed on to what this script starts (Steam, and the game with it)

    bold "System"
    ok "$OS_NAME${DEVICE:+ on a $DEVICE}"
    [ "$OS_FAMILY" = other ] && info "not SteamOS, CachyOS or Arch; using the generic Linux path"
    if [ "${#NEXUS_DIRS[@]}" = 0 ]; then   # the Downloads folder (xdg-user-dir names the home folder when none is set)
        local dl; dl="$(xdg-user-dir DOWNLOAD 2>/dev/null || true)"
        if [ -z "$dl" ] || [ "$(readlink -m "$dl")" = "$(readlink -m "$HOME")" ]; then dl="$HOME/Downloads"; fi
        NEXUS_DIRS=("$dl")
    fi
    locate_game
    read_installed
    if ! locate_prefix && [ "$MODE" = check ]; then warn "no Proton prefix yet (launch the game once)"; fi
    [ -n "$COMPAT" ] && locate_proton

    case "$MODE" in
        check)     do_check ;;
        restore)   do_restore ;;
        uninstall) do_uninstall ;;
        install)   do_install ;;
    esac
}
NC_INSTALLED="" NC_RECORDED="" LATEST_STATUS="" LATEST_VER="" LATEST_FITS=1 SETS_RECORDED="" PATCH_REC="" ROOTS_REC=() VERS_REC=() STATE_REC=()
main; exit   # on one line: bash reads a script as it goes, and "git pull" may replace this file during a run
