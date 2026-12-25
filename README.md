# NightCoop on Arch Linux and SteamOS

[NightCoop](https://nightcoop.net/) is an unofficial co-op mod for Cyberpunk 2077, and
its site supports Windows only. The mod runs well under Proton, but three problems stop
it from loading out of the box. `nightcoop-install.sh` fixes all three, installs the mod
and sets up Proton for the game on SteamOS (Steam Deck), CachyOS and other Arch-based
systems. It can also install popular mods chosen to work alongside NightCoop (see
[Other mods](#other-mods)).

## Supported systems

| System | Notes |
| --- | --- |
| **SteamOS 3** (Steam Deck LCD and OLED, other SteamOS devices) | Run from Desktop Mode. Games on an SD card are found. Nothing is installed into the read-only system, and Steam may stay open. |
| **CachyOS** | Uses `proton-cachyos` when it is installed, otherwise Proton Experimental. Starts the game with `game-performance`, CachyOS's performance power profile. Installable as a pacman package. |
| **Arch Linux** and derivatives (EndeavourOS, Manjaro, Garuda, …) | Steam from `[multilib]`. Installable as a pacman package. |
| **Flatpak Steam** (any distribution) | Detected automatically. |
| Bazzite and other distributions | Same code path. |

The game must be the Steam version of Cyberpunk 2077 at **patch 2.51** (8 December 2026).
The script refuses older patches, 2.5 included, before it changes anything; update the game
in Steam first. NightCoop 0.2.3-beta (13 December 2026) added the build for 2.51. Everyone
in a session needs game 2.51 and NightCoop 0.2.3-beta (protocol 236).

## Quick start

First, on any system: **launch Cyberpunk 2077 once through Steam, wait for the main
menu, and quit.** This creates the Proton prefix the script works on.

### Steam Deck and SteamOS

1. Switch to Desktop Mode: press the Steam button, then select Power > Switch to Desktop.
2. Open **Konsole** and run:

   ```bash
   curl -LO https://raw.githubusercontent.com/Jadocee/nightcoop-linux/main/nightcoop-install.sh
   chmod +x nightcoop-install.sh
   ./nightcoop-install.sh
   ```

3. Review the plan, confirm with `y`, then return to Game Mode and launch the game.

You do not need `sudo`, a password or a writable system partition. Do not use the pacman
package on SteamOS, because every SteamOS update replaces the system partition.

### CachyOS and Arch

Install the command as a package, then run it as your normal user. Do not use `sudo`,
because the mod goes into your own Steam library.

```bash
git clone https://github.com/Jadocee/nightcoop-linux.git
cd nightcoop-linux/packaging/arch
makepkg -si
nightcoop-install
```

Alternatively, without a package:

```bash
curl -LO https://raw.githubusercontent.com/Jadocee/nightcoop-linux/main/nightcoop-install.sh
chmod +x nightcoop-install.sh
./nightcoop-install.sh
```

The main menu then shows a **Co-op** entry ("Совместная игра" in Russian builds).

## What goes wrong under Proton, and what the script does about it

1. **Wine ignores RED4ext's loader.** NightCoop is a RED4ext plugin, and RED4ext starts
   through its own `bin/x64/winmm.dll`. By default Wine loads its built-in `winmm.dll`
   instead, even with RED4ext's copy in the game folder. The script fixes this in two
   places:
   - It adds `winmm = native,builtin` for `Cyberpunk2077.exe` to the prefix's registry.
     This works while Steam is open.
   - When Steam is closed, it also writes the game's launch options, starting with
     `WINEDLLOVERRIDES="winmm=n,b"` (see [Launch options](#launch-options)).

   If Cyber Engine Tweaks is installed, by you or with the mod set, its `version.dll`
   loader gets the same override.
2. **Steam installs an old C++ runtime.** On the game's first launch, Steam installs the
   Visual C++ 2019 runtime (14.29) into the prefix. RED4ext is built with MSVC 14.52.
   Loaded into the 2019 runtime, it fails with *"RED4ext (error 998) No access to memory
   location"* and an empty log. The script runs Microsoft's current installer (14.52)
   quietly inside the prefix. It uses the Proton build that last ran the game, through
   Proton's `runinprefix`, so Steam need not be running.
3. **Each RED4ext release supports one game patch.** For patch 2.51 that is RED4ext 1.32.
   NightCoop publishes one archive per patch with a RED4ext inside; the one for 2.51 holds
   a 1.31.1 that NightCoop modified for that patch. The script reads the patch from
   `Cyberpunk2077.exe` and picks that archive. It installs the newest RED4ext the game
   supports from three candidates: the bundled copy, the release pinned in the script, and
   the installed copy. On 2.51 that puts the pinned one, the official RED4ext 1.32.3, in
   place of the bundled copy. A working RED4ext is never replaced by an older one, but one
   that cannot run on the installed patch is replaced. On a patch newer than the script
   knows, it installs the bundled copy, unless you pass `--red4ext-zip`.

It also sets the game up for Proton:

- **Proton build** (`--proton`, see below): chosen in Steam's settings for the game.
- **Launch options** (see [Launch options](#launch-options)): besides the DLL overrides,
  `--launcher-skip` and, where it can run, `game-performance`. MangoHud is optional.

Before it changes anything, the script does the following:

- It checks the archive's SHA-256 against nightcoop.net's release list, and the pinned
  RED4ext's against the script.
- It prints a plan and asks for confirmation.
- It copies every file it will replace into
  `~/.local/share/nightcoop-linux/backups/<date>/`, with a manifest of every file it adds.
  On the first install it copies your saves there too.

## Choosing the Proton build

`--proton auto`, the default, works as follows:

1. If you have already chosen a compatibility tool for Cyberpunk 2077 in Steam, it is
   kept.
2. On **CachyOS**, `proton-cachyos` is used when installed. The `proton-cachyos-slr`
   build is preferred, because it is built for the Steam Linux Runtime, the environment
   Valve's Proton runs in. The native build is the fallback.
3. Otherwise, **Proton Experimental** is used. It carries Valve's newest fixes, and Steam
   downloads it on the next launch if it is missing.

| `--proton` value | When to use it |
| --- | --- |
| `experimental` | Valve's tested base with the latest fixes. The safest choice on a Steam Deck. |
| `cachyos` | CachyOS's build: newer Wine, NTSYNC, FSR 4 upgrades. Usually the fastest on CachyOS. |
| `ge` | The newest GE-Proton in `compatibilitytools.d`, for its extra game fixes. |
| `keep` | Leave Steam's setting alone. On the Deck, this keeps Valve's per-game default. |
| a tool name | For example `proton_11` or `GE-Proton11-19`, exactly as Steam lists it. |

Whichever you choose, the runtime installed by the script is kept. When Steam moves the
prefix to another Proton version, it replaces only Wine's own files.

## Launch options

Steam's launch options take the form `[variables] [wrappers] %command% [game arguments]`.
The script writes the whole line from the parts below and nothing else: other variables,
wrappers (`gamemoderun`, `prime-run`, `gamescope … --`) and game arguments are replaced.
The earlier line is kept in the run's backup folder (`launch-options.txt`), and the script
says so; add anything you need back under Properties after the run.

| Part | Added | What it does |
| --- | --- | --- |
| `WINEDLLOVERRIDES="winmm=n,b"` | Always. It becomes `winmm,version` once Cyber Engine Tweaks is installed. | Required: without it, Wine ignores RED4ext's loader (and Cyber Engine Tweaks'). |
| `game-performance` | When it can run: native Steam, CachyOS's `game-performance`, and `powerprofilesctl` (power-profiles-daemon) or, from cachyos-settings 1.4.2, TLP's `tlpctl`. | Runs the game in the performance power profile, and restores the previous profile when the game exits. It goes last, right before `%command%`. |
| `MANGOHUD=1` | With `--mangohud`, or when the line had MangoHud already; only where MangoHud is installed. | Shows MangoHud's overlay in the game. |
| `--launcher-skip` | Unless `--no-launcher-skip` is given. | Starts the game without CDPR's launcher window, which adds nothing under Proton. |
| `-modded` | Only with `--redmod`, which is remembered; `--no-redmod` takes it out. | Loads REDmod mods once they are deployed (see below). It goes after the other game arguments. |

Nothing else is required: no mod in the sets is a REDmod, and Audioware, Mod Settings and
the other frameworks need no variables.

- **game-performance** stops the game from starting where it cannot run:
  - under Flatpak Steam, which starts the game inside its sandbox, without the host's
    programs;
  - without `powerprofilesctl` (or `tlpctl`, from cachyos-settings 1.4.2), when it exits
    with an error.

  In those cases the script takes it out of the launch options, and says why.
  `--no-game-performance` leaves it out on later runs too; `--game-performance` undoes that.
- **MangoHud** is optional.
  - `--mangohud` writes `MANGOHUD=1` rather than the `mangohud` wrapper. Under Proton the
    game draws with Vulkan, and for Vulkan that variable is what turns MangoHud's layer on.
    The wrapper sets it too, along with an OpenGL hook the game does not use. Unlike the
    wrapper, the variable cannot stop the game from starting if MangoHud is removed later.
  - It is not added on SteamOS, whose own performance overlay (Quick Access menu >
    Performance) shows the same.
  - Once in the line, it stays on later runs while MangoHud can run there.
  - Flatpak Steam needs the `org.freedesktop.Platform.VulkanLayer.MangoHud` extension for
    Steam's runtime; the script names the one to install.
  - `--no-mangohud` takes MangoHud out again, including the `mangohud` wrapper.
- **REDmod** is CDPR's own mod format: mods in `mods/<name>/`, each with an `info.json`. The
  game loads them only when started with `-modded`, after a deploy that compiles them into
  `r6/cache/modded`. No mod in the sets is one, so the script leaves `-modded` out unless
  you run it with `--redmod`, which it remembers.
  - A `-modded` that was in the line before goes with the rest of it. The script says so
    and names `--redmod`, as it does when REDmod mods are in `mods/` without `-modded`;
    `check` shows them.
  - Deploying needs the free REDmod DLC (the game's Properties > DLC in Steam). CDPR's
    launcher deploys when its mods setting is on, but `--launcher-skip` skips the launcher:
    after adding or changing a REDmod mod, run the script once with `--no-launcher-skip`,
    or run `tools/redmod/bin/redMod.exe deploy` in the game's Proton prefix. The script
    does not deploy.
  - redscript compiles its scripts on top of the deployed ones. NightCoop cannot check
    REDmod script mods (`mods/<name>/scripts/`) for overlaps with what co-op relies on,
    since they replace whole game script files, so try each one in co-op first.

On CachyOS with Cyber Engine Tweaks installed, a run with `--mangohud` gives:

```
WINEDLLOVERRIDES="winmm,version=n,b" MANGOHUD=1 game-performance %command% --launcher-skip
```

## Commands and options

| Command | Effect |
| --- | --- |
| `nightcoop-install` (or `./nightcoop-install.sh`) | Install, or update in place to the latest build for your game patch. |
| `… update` | The same as `install`. |
| `… check` | Report the installed versions, whether a newer NightCoop build exists, which components were made for an older game patch, the Proton choice, the runtime, the overrides, the Nexus Mods API key's state and the latest RED4ext and NightCoop logs. Changes nothing. |
| `… restore [DIR]` | Undo the most recent install (or the given backup). |
| `… uninstall` | Undo every install, newest first, leaving the game folder as it was. |

| Option | Effect |
| --- | --- |
| `--dry-run` | Detect, download and verify everything; change nothing. The files a Nexus Mods API key would download are only listed, with their total size. |
| `-y`, `--yes` | Do not ask for confirmation. |
| `--proton TOOL` | Choose the Proton build for the game (see above). |
| `--no-launcher-skip` | Do not add `--launcher-skip` to the launch options. |
| `--no-game-performance` | Do not start the game with `game-performance`, and take it out of the launch options. Remembered in `~/.local/share/nightcoop-linux/settings.tsv`; `--game-performance` undoes it. |
| `--mangohud` | Show MangoHud's overlay in the game (`MANGOHUD=1` in the launch options). Not on SteamOS. `--no-mangohud` takes it out. |
| `--redmod` | Start the game with `-modded`, which loads REDmod mods. Remembered; `--no-redmod` takes it out. |
| `--no-close-steam` | Do not close Steam to write its settings (launch options, Proton choice); they wait for a run with Steam closed. By default the script closes Steam when those settings must change and reopens it afterwards, except in Game Mode, where closing Steam would end the session. `--close-steam` insists, and stops in Game Mode. |
| `--force` | Reinstall every mod file, even those that already match the latest build. |
| `--backup-saves` | Copy the saves before an update too. By default only the first install copies them. |
| `--no-save-backup` | Skip the copy of the saves on the first install. The copy is skipped anyway when disk space is short. |
| `--nightcoop-zip FILE` | Use a NightCoop archive you downloaded yourself. |
| `--red4ext-zip FILE` | Use a RED4ext release archive, for example a newer one than the script pins. |
| `--vcredist FILE` | Use a `VC_redist.x64.exe` you downloaded yourself. |
| `--steam-root DIR` | Use this Steam installation instead of detecting one. |
| `--with-flight` | Also install Let There Be Flight (flying cars) and the mods it needs; the mod set does not include it. In a session, partners see the car glide on its wheels, without thrusters or sound (see below). Later runs keep them up to date. |
| `--without-flight` | Remove Let There Be Flight again. The mods it needed stay, because other mods use them too. |
| `--with-mods` | Also install the mod set: Virtual Atelier with clothing and item stores and their outfits (Zenitex, The RVC00N Dumpster, Nola Dreamer, Street Ninja), hairstyles, Virtual Car Dealer with car and bike packs, Drive an Aerial Vehicle, Vehicle Customizer, Curbside, Cyber Drift, Impact FX, Immersive Audio Distance, Immersive First Person, Katana Pack 2, Quick Stash, No Intro Videos, and the frameworks they need (see below). Later runs keep it up to date. |
| `--without-mods` | Remove the mod set's mods again. The frameworks stay. |
| `--with-equipment-ex` | Also install Equipment-EX, to wear layered outfits, and with `--with-mods` raem's jewellery made for its slots (see below). In a session, partners see one piece per game slot of a layered outfit, with Equipment-EX or without. |
| `--without-equipment-ex` | Remove Equipment-EX again. |
| `--mods-from DIR` | Look for the Nexus Mods downloads in DIR instead of your Downloads folder. |
| `--save-nexus-key` | Ask for your Nexus Mods API key (it is not shown) and keep it in `~/.config/nightcoop-linux/nexus-api-key`, readable by you alone. With a Premium account's key, this run and later ones download the Nexus mods themselves (see [Downloads through the Nexus Mods API](#downloads-through-the-nexus-mods-api)). |
| `--nexus-key-file FILE` | Read the key from FILE this time. Without this option the key comes from `NEXUS_API_KEY`, or else from the file above. |
| `--no-nexus-api` | Do not use a Nexus Mods API key this time. |
| `--keep-other-mods` | Leave mods the script did not install in the game folder. By default an install clears them (see [Other mods are cleared](#other-mods-are-cleared)). |
| `--no-github-downloads` | Download nothing from GitHub: take RED4ext and the frameworks' release archives (redscript, ArchiveXL, TweakXL and the rest) from your Downloads folder, or the `--mods-from` folder, under their release names. Each is checked against the SHA-256 the script pins; the run lists the links of any it does not find. |

When Steam is running and one of its two settings must change, the script closes Steam,
writes them and reopens it. In Game Mode (or with `--no-close-steam`) it leaves Steam open:
the registry override alone lets the mod load, and the script prints the launch options and
the Proton choice for you to set under Properties, or to write on a run from Desktop Mode.

## Other mods

NightCoop needs only RED4ext, which comes with it (the script installs the official release
in its place); it does not need Cyber Engine Tweaks. By default an install leaves only
NightCoop and the sets below in the game folder: it moves all other mods into its backup,
and `uninstall` brings them back (see [Other mods are cleared](#other-mods-are-cleared)).
`--keep-other-mods` leaves them where they are. Mods built for NightCoop's SDK work in
co-op with partners who have them too. Other mods are not synced, so it is safest for
everyone in a session to use the same ones.

Add an optional set once; later runs keep it up to date:

```bash
nightcoop-install --with-mods
```

### Let There Be Flight (`--with-flight` only)

NightCoop's archive holds a co-op port of **Let There Be Flight** (flying cars, by Jack
Humbert), which shows your flight on your partners' screens. The port was written for
Let There Be Flight 0.3.20, which closes game 2.51 while it starts. The first release for
2.51 is 0.4.18, and the port does not compile beside 0.4. So the script leaves the port
out, and the mod set no longer includes the mod. `--with-flight` installs it on its own,
without the port and with only what it needs:

| Mod | Game 2.51 | Why it is needed |
| --- | --- | --- |
| Let There Be Flight | 0.4.19 | The flight itself |
| ArchiveXL | 1.29.4 | Loads its game assets |
| TweakXL | 1.13.2 | Loads its game data changes |
| Input Loader | 0.2.7 | Adds its key bindings |
| redscript | 0.5.32 | Compiles its scripts |

- **In a session**, NightCoop does not know that your car is flying. Partners see it glide on
  its wheels, without thrusters or sound, and it may drop when another car touches it. This
  is read from the port and NightCoop's page on it, not tried in a session.
- **Why the port stays out:** the 0.4 releases dropped members it reads
  (`FlightComponent.audioUpdate` and `UpdateAudioParams`, `FlightStats.UpdateDynamic`), and
  one script that does not compile stops every script mod, NightCoop's scripts included. The
  script never installs the port's folder, `r6/scripts/NightCoopFlight`, and removes one that
  an earlier or manual install left, also with `--keep-other-mods`. Without Let There Be
  Flight the port does nothing.
- **A partner who installs NightCoop by hand** and uses Let There Be Flight 0.4 must delete
  `r6/scripts/NightCoopFlight`.
- **Updating from the old mod set** removes its 0.3.20, and the run says why. With
  `--with-flight`, a copy you installed by hand stays only when it is newer than 0.4.19 and
  made for the same game patch.
- **Settings:** the key bindings are in
  `red4ext/plugins/let_there_be_flight/inputs.xml`. Its menu in Mod Settings is optional.
  The mod set installs Mod Settings, for Virtual Atelier (see below why that is safe);
  `--with-flight` alone does not.

### The mod set (`--with-mods`)

The set includes the mods below and the frameworks they need. The Nexus numbers link to each
mod's files; "for game 2.51" is the oldest release known to work with the patch.

**Stores and outfits** (Virtual Atelier, on in-game computers)

| Mod | Nexus | For game 2.51 | What it is |
| --- | --- | --- | --- |
| Virtual Atelier | [2987](https://www.nexusmods.com/cyberpunk2077/mods/2987?tab=files) | 1.6.4 or newer | The online stores themselves |
| A.G.I.S. (All Game Items Store), its main file | [10909](https://www.nexusmods.com/cyberpunk2077/mods/10909?tab=files) | 2.0.0 or newer | Almost every item in the game, those of patch 2.51 included: 35 stores of brands and 8 of gangs (iconics, quest items and special clothes), which Mod Settings can turn off |
| Night City Marketplace | [4433](https://www.nexusmods.com/cyberpunk2077/mods/4433?tab=files) | 2.3.0 or newer | Lore-friendly stores of the game's own items |
| All Vanilla Clothes Atelier Store | [5544](https://www.nexusmods.com/cyberpunk2077/mods/5544?tab=files) | 1.0 or newer | Every outfit the game's own shops sell |
| Iconic Shops | [7215](https://www.nexusmods.com/cyberpunk2077/mods/7215?tab=files) | 3.6.1 or newer | Every iconic item, 74 clothes among them |
| Zenitex Virtual Atelier | [10090](https://www.nexusmods.com/cyberpunk2077/mods/10090?tab=files) | 4.13 or newer | ScorpionTank's Zenitex military gear |
| Zenitex Ballistic Mask, Tactical Harness, Combat Jacket, Armor Pads, Panam Pants, Combat Gloves, and Comfy Boots | [12422](https://www.nexusmods.com/cyberpunk2077/mods/12422?tab=files), [9774](https://www.nexusmods.com/cyberpunk2077/mods/9774?tab=files), [19119](https://www.nexusmods.com/cyberpunk2077/mods/19119?tab=files), [12044](https://www.nexusmods.com/cyberpunk2077/mods/12044?tab=files), [10842](https://www.nexusmods.com/cyberpunk2077/mods/10842?tab=files), [19432](https://www.nexusmods.com/cyberpunk2077/mods/19432?tab=files), [11212](https://www.nexusmods.com/cyberpunk2077/mods/11212?tab=files) | 4.1, 4.0, 2.0.1, 4.1, 4.0, 2.0.1, 1.1 | Seven of the outfits the Zenitex store sells: each main file (not Alt. Colors or GS); for Comfy Boots, the Female V and Male V file |
| Zenitex Military Combat Armor, Ballistic Vest, Combat Boots and Underwear | [13212](https://www.nexusmods.com/cyberpunk2077/mods/13212?tab=files), [14348](https://www.nexusmods.com/cyberpunk2077/mods/14348?tab=files), [14781](https://www.nexusmods.com/cyberpunk2077/mods/14781?tab=files), [20394](https://www.nexusmods.com/cyberpunk2077/mods/20394?tab=files) | 3.3, 3.6, 3.4, 1.5 or newer | Four more Zenitex outfits, each main file (not Garment Support or Alt. Colors) |
| Zenitex Ops-Core FAST Helmet, Pistol Holsters and Backpack | [13557](https://www.nexusmods.com/cyberpunk2077/mods/13557?tab=files), [18002](https://www.nexusmods.com/cyberpunk2077/mods/18002?tab=files), [18152](https://www.nexusmods.com/cyberpunk2077/mods/18152?tab=files) | 3.4, 1.5, 1.5 or newer | Three more, each main file; they need Phantom Liberty, and are left out without it |
| The Zenitex clothing patch's Comfy Boots file | [37842](https://www.nexusmods.com/cyberpunk2077/mods/37842?tab=files) | 0.1 or newer | A texture that Comfy Boots' four meshes name and no archive has; installed with Comfy Boots (not the patch's main file, below). Its page is now titled "No need for this anymore (check comments)", but no other archive of the set has the texture |
| Zenitex Combat Goggles and Balaclava Pack | [17049](https://www.nexusmods.com/cyberpunk2077/mods/17049?tab=files), [17411](https://www.nexusmods.com/cyberpunk2077/mods/17411?tab=files) | 1.4, 2.1 or newer | Military accessories: goggles and balaclavas, each main file |
| The RVC00N Dumpster 3 | [25981](https://www.nexusmods.com/cyberpunk2077/mods/25981?tab=files) | 21.0.0 or newer | PinkyDude's store: on computers, and at its own shop behind Dakota's garage (VendorsXL) |
| The RVC00N Dumpster: Goliath Coat and Cityfolk Hoodie | [36516](https://www.nexusmods.com/cyberpunk2077/mods/36516?tab=files), [37493](https://www.nexusmods.com/cyberpunk2077/mods/37493?tab=files) | 1.0.0, 1.0.2 or newer | Two of PinkyDude's garments |
| The RVC00N Dumpster: 24 more of the garments its store sells (not the Fingers Tank Top, marked adult on Nexus) | [26000](https://www.nexusmods.com/cyberpunk2077/mods/26000?tab=files), [26996](https://www.nexusmods.com/cyberpunk2077/mods/26996?tab=files), [27128](https://www.nexusmods.com/cyberpunk2077/mods/27128?tab=files), [27304](https://www.nexusmods.com/cyberpunk2077/mods/27304?tab=files), [33439](https://www.nexusmods.com/cyberpunk2077/mods/33439?tab=files), [34748](https://www.nexusmods.com/cyberpunk2077/mods/34748?tab=files), [27709](https://www.nexusmods.com/cyberpunk2077/mods/27709?tab=files), [27736](https://www.nexusmods.com/cyberpunk2077/mods/27736?tab=files), [31662](https://www.nexusmods.com/cyberpunk2077/mods/31662?tab=files), [20042](https://www.nexusmods.com/cyberpunk2077/mods/20042?tab=files), [12757](https://www.nexusmods.com/cyberpunk2077/mods/12757?tab=files), [26048](https://www.nexusmods.com/cyberpunk2077/mods/26048?tab=files), [26873](https://www.nexusmods.com/cyberpunk2077/mods/26873?tab=files), [31111](https://www.nexusmods.com/cyberpunk2077/mods/31111?tab=files), [16402](https://www.nexusmods.com/cyberpunk2077/mods/16402?tab=files), [26049](https://www.nexusmods.com/cyberpunk2077/mods/26049?tab=files), [26050](https://www.nexusmods.com/cyberpunk2077/mods/26050?tab=files), [26818](https://www.nexusmods.com/cyberpunk2077/mods/26818?tab=files), [35536](https://www.nexusmods.com/cyberpunk2077/mods/35536?tab=files), [26982](https://www.nexusmods.com/cyberpunk2077/mods/26982?tab=files), [32638](https://www.nexusmods.com/cyberpunk2077/mods/32638?tab=files), [32329](https://www.nexusmods.com/cyberpunk2077/mods/32329?tab=files), [28660](https://www.nexusmods.com/cyberpunk2077/mods/28660?tab=files), [27455](https://www.nexusmods.com/cyberpunk2077/mods/27455?tab=files) | the current file of each | Knife Bandolier, Bunny Slippers, Saul's Pants, Collarless CrystalJock Bomber, Master Chief Evolved Suit, Indiana Jones Outfit, The Fifth Element Collection (its ALL IN ONE file), Cityfolk Short Jacket, Jackie's Jacket, Stinky Burnt Top, Stinky Slashed Top, Stinky Croptop, Yeehaw Collar Shirt, Chuckwalla Tight T-Shirt, Stinky Mechanic Pants, Stinky Quilted Pants, Stinky Bootcut Jeans, Stinky Leather Jeans, David Martinez's Pants, Yeehaw Spur Boots, Latex Succubus Tail, Trauma Team Jumpsuit, Dexter DeShawn's outfit (Pants, Vest and Shoes), PinkyBlume Croptop Shirt |
| Street Ninja Remake: its MAIN file and its Streetwear Shop | [36978](https://www.nexusmods.com/cyberpunk2077/mods/36978?tab=files) | 1.14.0, 1.12.0 or newer | 652 streetwear pieces for both V, in four layers |
| Nola Dreamer's Accessories store, with AirPods Max and six accessories | [14299](https://www.nexusmods.com/cyberpunk2077/mods/14299?tab=files), [28288](https://www.nexusmods.com/cyberpunk2077/mods/28288?tab=files), [14371](https://www.nexusmods.com/cyberpunk2077/mods/14371?tab=files), [16722](https://www.nexusmods.com/cyberpunk2077/mods/16722?tab=files), [11685](https://www.nexusmods.com/cyberpunk2077/mods/11685?tab=files), [15704](https://www.nexusmods.com/cyberpunk2077/mods/15704?tab=files), [14324](https://www.nexusmods.com/cyberpunk2077/mods/14324?tab=files), [14269](https://www.nexusmods.com/cyberpunk2077/mods/14269?tab=files) | 1.8, 1.1 and the current file of each | AirPods Max, Barbed accessories, Bracelets collection, heart choker and garters, Mini dress and glasses, Moon accessories, Spiked Collar. The store sells the glasses of Mini dress and glasses; Nola Dreamer Virtual Boutique (below) sells the dress |
| Nola Dreamer Virtual Boutique: ND_female_virtual_boutique | [5114](https://www.nexusmods.com/cyberpunk2077/mods/5114?tab=files) | 7.6 or newer | Nola Dreamer's clothes store; of what the set installs, it sells the mini dress |
| MaxTac Suit | [26517](https://www.nexusmods.com/cyberpunk2077/mods/26517?tab=files) | 1.0 or newer | MaxTac's armour in 33 pieces for both bodies, added in Cyber Engine Tweaks' console (layers with Equipment-EX); needs Phantom Liberty |
| Prestige Glasses | [27118](https://www.nexusmods.com/cyberpunk2077/mods/27118?tab=files) | 2.0.1 or newer | 12 frames (six finishes, gold or silver), three lens tints and two placements (lowered, on the head) for both bodies, added in Cyber Engine Tweaks' console; the tints and placements are worn over the frames with Equipment-EX |
| Nike Jordan 1s x Off-White, with Catherwood's - Virtual Atelier Shop | [27597](https://www.nexusmods.com/cyberpunk2077/mods/27597?tab=files), [27599](https://www.nexusmods.com/cyberpunk2077/mods/27599?tab=files) | 1.12.0, 1.0.2 or newer | Sneakers for both bodies, and the store that sells them |
| The Division Hunter Outfit | [24902](https://www.nexusmods.com/cyberpunk2077/mods/24902?tab=files) | 1.1 or newer | The Division's Hunter armour in 15 pieces for both bodies, a tomahawk and 163 patches, sold in two Virtual Atelier stores (layers with Equipment-EX; a 1 GB download) |

**Hair, makeup and eyes** (the character creator, a mirror in an apartment, or a ripperdoc)

| Mod | Nexus | For game 2.51 | What it is |
| --- | --- | --- | --- |
| Preem Hair: its 2K file | [8223](https://www.nexusmods.com/cyberpunk2077/mods/8223?tab=files) | 3.0.0 or newer | Sharper textures for the game's own hairstyles, V's and NPCs' (it replaces them) |
| Wolfcut Hair Collection: Messy Wolfcut, Emo Wolfcut, Hime Short, Hime Medium and Hime Long Jelly, each its CCXL file | [16697](https://www.nexusmods.com/cyberpunk2077/mods/16697?tab=files) | 2.0 or newer | 14 wolfcut hairstyles with physics; Messy and Emo for both V, the Hime cuts for Fem V |
| Subleader Hair Pack: its AllInOne file | [19268](https://www.nexusmods.com/cyberpunk2077/mods/19268?tab=files) | 1.09 or newer | 14 hairstyles for Fem V (a rar archive) |
| Hyst Hair Collection: its ALL IN ONE file | [21766](https://www.nexusmods.com/cyberpunk2077/mods/21766?tab=files) | 1.2 or newer | 7 hairstyles for Fem V |
| Original Collection (meluminary): its HAIR MEGAPAK | [19197](https://www.nexusmods.com/cyberpunk2077/mods/19197?tab=files) | 5.0.0 or newer | 20 hairstyles for Fem V |
| Undercut Hair Collection: HAIR 01 to 04 | [19907](https://www.nexusmods.com/cyberpunk2077/mods/19907?tab=files) | 1.0, 1.0, 1.0, 1.1 or newer | Four undercuts for Masc V |
| Beautiful Exotics Eyes Pack - CCXL Version, its main file | [25718](https://www.nexusmods.com/cyberpunk2077/mods/25718?tab=files) | 1.0 or newer | 39 eye colours (not the NO EYE HIGHLIGHTS file); a partner without it sees one of the game's |
| Violet, Yumeko and Soft Blunt Bob (Atomiic), each its CCXL file | [35739](https://www.nexusmods.com/cyberpunk2077/mods/35739?tab=files), [36291](https://www.nexusmods.com/cyberpunk2077/mods/36291?tab=files), [35463](https://www.nexusmods.com/cyberpunk2077/mods/35463?tab=files) | 1 or newer | Three hairstyles for Fem V |
| CCXL Updo Hair Collection: its ALL-IN-ONE file | [26834](https://www.nexusmods.com/cyberpunk2077/mods/26834?tab=files) | 1.4 or newer | Nine buns and ponytails for Fem V, with physics (a rar archive; not the single styles). Its Bel Air and Corvette ponytails have no variants for cyberware |
| Himiko Buns Hair and Bangs, its main file | [34688](https://www.nexusmods.com/cyberpunk2077/mods/34688?tab=files) | 1 or newer | Buns for Fem V (not the Immersive Third Person Patch). The bangs are items, added in Cyber Engine Tweaks' console; without Equipment-EX they take the face slot, so not with glasses or a mask |
| XYLA Shag Mullet | [36246](https://www.nexusmods.com/cyberpunk2077/mods/36246?tab=files) | 1 or newer | A mullet for Fem V |
| House of Vesna: Geralt of Rivia CCXL Hair | [36769](https://www.nexusmods.com/cyberpunk2077/mods/36769?tab=files) | 1 or newer | Geralt's hair for Masc V |
| Selkie Hair CCXL (Atomiic) | [37381](https://www.nexusmods.com/cyberpunk2077/mods/37381?tab=files) | 1 or newer | A hairstyle for Fem V |
| House of Vesna: Kai'sa CCXL Hair with Physics | [37302](https://www.nexusmods.com/cyberpunk2077/mods/37302?tab=files) | 1 or newer | Two hairstyles for Fem V: Firestarter Kai'sa, with physics, and Kai'sa [NO BACK PHYSICS] |
| Makeup Enhancer, its 256x256 file | [28869](https://www.nexusmods.com/cyberpunk2077/mods/28869?tab=files) | 1 or newer | Sharper eye makeup for both V and NPCs; it replaces a texture of the game, so only your screen shows it |
| Beautiful Makeup and Beautiful Makeup II, each its file for the basegame head | [29336](https://www.nexusmods.com/cyberpunk2077/mods/29336?tab=files), [29513](https://www.nexusmods.com/cyberpunk2077/mods/29513?tab=files) | 1 or newer | 60 eye makeups (casual and gothic) for both V; a partner without them sees none. Beautiful Makeup's two main files share a name: the script takes the one of 2 May 2026 |
| Mecha Robotic Eyes and its Part 2 (protossvoid) | [35373](https://www.nexusmods.com/cyberpunk2077/mods/35373?tab=files), [35807](https://www.nexusmods.com/cyberpunk2077/mods/35807?tab=files) | 1 or newer | 58 robotic eyes for both V; a partner without them sees one of the game's |
| Hair Color Profiles CCXL | [19115](https://www.nexusmods.com/cyberpunk2077/mods/19115?tab=files) | 1.02 or newer | 45 colours for hair, brows, lashes and beard, for the game's hair and the set's; a partner without it sees one of the game's |
| Beautiful Eyebrows and Beautiful Eyebrows II, each its Default file | [18783](https://www.nexusmods.com/cyberpunk2077/mods/18783?tab=files), [26168](https://www.nexusmods.com/cyberpunk2077/mods/26168?tab=files) | 1.0 or newer | 80 eyebrows for both V (not the Fuller files, which define the same ones) |
| Eyelashes CCXL: its FEM V1 file and its MALE file | [25068](https://www.nexusmods.com/cyberpunk2077/mods/25068?tab=files) | 2 and 1 or newer | Lashes in 9 shapes and 21 colours for Fem V, 5 shapes and 35 colours for Masc V (not V2 to V4 or the EKT Asian files) |

**Vehicles** (Virtual Car Dealer, on in-game computers)

| Mod | Nexus | For game 2.51 | What it is |
| --- | --- | --- | --- |
| Virtual Car Dealer | [4454](https://www.nexusmods.com/cyberpunk2077/mods/4454?tab=files) | 2.3.0 or newer | The car dealer; it sells the vehicles of the mods below |
| Vehicle Pack - Basic: Car Pack 1 and Car Pack 2 | [4625](https://www.nexusmods.com/cyberpunk2077/mods/4625?tab=files) | 1.8.2 and 1.9.0 or newer | About 20 cars built from the game's own models, in many variants |
| Cyberpunk Bikes - Edge | [14719](https://www.nexusmods.com/cyberpunk2077/mods/14719?tab=files) | 1.03 or newer | A lore-friendly bike with 10 appearances |
| Bikes of the Dark Future: Arch V4, its main file BDF_DRe_ArchV4, with Vehicle Exit Fix | [18736](https://www.nexusmods.com/cyberpunk2077/mods/18736?tab=files), [22786](https://www.nexusmods.com/cyberpunk2077/mods/22786?tab=files) | 1.3, 1.0 or newer | 52 Arch V4 bikes |
| Toyota Supra Mk5 HKS Widebody, with Vehicle manufacturer fix | [12652](https://www.nexusmods.com/cyberpunk2077/mods/12652?tab=files), [28744](https://www.nexusmods.com/cyberpunk2077/mods/28744?tab=files) | 1.0.5, 1.0 or newer | A Supra with an HKS body kit |
| Porsche 911 GT3 RS, its Main File, with Material and Texture Override's Legacy file | [11180](https://www.nexusmods.com/cyberpunk2077/mods/11180?tab=files), [5266](https://www.nexusmods.com/cyberpunk2077/mods/5266?tab=files) | 1.2, 1.2 or newer | A 911 GT3 RS |
| Drive an Aerial Vehicle | [13842](https://www.nexusmods.com/cyberpunk2077/mods/13842?tab=files) | 3.6.0 or newer | Fly AVs and helicopters, with an autopilot; buy them at Virtual Car Dealer (3.5.0 closes game 2.51 while it starts) |
| Vehicle Customizer (stolen vehicles edition), its main file, SVE 4dot1 | [9034](https://www.nexusmods.com/cyberpunk2077/mods/9034?tab=files) | 4.1 or newer | Switch a car you own or claim between the appearances the game has for it |
| VAZ Oka Yozakura Sport | [36381](https://www.nexusmods.com/cyberpunk2077/mods/36381?tab=files) | 4 or newer | A VAZ-1111 Oka in a night-sakura livery; hood and hatch on two CET hotkeys you bind |
| Toyota GR Yaris: its All Purpose Drive Spec and its Rocket Bunny Kit | [34357](https://www.nexusmods.com/cyberpunk2077/mods/34357?tab=files) | 3.3, 3.2 or newer | A GR Yaris with an optional widebody kit |
| Nissan Silvia S14 'Marked One', its main file, with Vehicle Manufacturers Resource | [25997](https://www.nexusmods.com/cyberpunk2077/mods/25997?tab=files), [7855](https://www.nexusmods.com/cyberpunk2077/mods/7855?tab=files) | 1.1, 1.1 or newer | A nomad-tuned S14 (a 7z archive) |
| Edgerunner Emperor (Oranje3) | [28185](https://www.nexusmods.com/cyberpunk2077/mods/28185?tab=files) | 1.0.2 or newer | A four-seat armoured car; Virtual Car Dealer sells it |
| Toyota Supra Mk3 | [27955](https://www.nexusmods.com/cyberpunk2077/mods/27955?tab=files) | 1.1 or newer | A two-seat Supra with pop-up headlights; Virtual Car Dealer sells it (a 137 MB download) |
| Polestar 1 Hero Edition, its main file | [26891](https://www.nexusmods.com/cyberpunk2077/mods/26891?tab=files) | 1.1 or newer | A two-seat Polestar 1; Virtual Car Dealer sells it (not the spoiler delete patch) |
| 1993 Nissan 240SX (S13), its main file | [8730](https://www.nexusmods.com/cyberpunk2077/mods/8730?tab=files) | 1.32 or newer | A 240SX; Virtual Car Dealer sells it (a rar archive from 2023: try it once on 2.51). Its optional body kits, colours and wheels are left out, as partners' cars would differ |
| Bike Overhaul - TweakXL, its Handling Only file | [27989](https://www.nexusmods.com/cyberpunk2077/mods/27989?tab=files) | 1.0 or newer | Reworked bike handling and lean (not the ArchV4 compatibility patch, which overwrites Bikes of the Dark Future's files) |
| Night City Traffic Overhaul, its file for 2.51 | [25552](https://www.nexusmods.com/cyberpunk2077/mods/25552?tab=files) | 3.10 or newer | Traffic by district and time of day, with roaming Afterlife mercs, and gangs in traffic that react to a gun aimed at them (v3 has not been tried in co-op; not the files for 2.31 and 2.5). It runs on its defaults: its settings need Redscript Configuration Framework, which the set does not include |
| Fixed NPC Vehicle Reactions | [19530](https://www.nexusmods.com/cyberpunk2077/mods/19530?tab=files) | 1.0.0 or newer | Pedestrians dodge cars instead of jumping in front of them; every partner needs it |
| Parking Spots Enhanced, its main file | [15708](https://www.nexusmods.com/cyberpunk2077/mods/15708?tab=files) | 1.2.5 or newer | V's car waits in a parking spot near each home after a stay (not the alt file, a build for 2.21); in a session it is the host's quest. Its fix for an occupied spot at a Northside motel replaces that place's world data with a copy from patch 2.5: try the gig The Man Who Killed Jason Foreman once |
| Traffic Lights Resolved (404TLR) | [27956](https://www.nexusmods.com/cyberpunk2077/mods/27956?tab=files) | 1.8.4 or newer | Traffic lights no longer turn green as V comes near, and lights, lamps and signs show from further away; every partner needs it |
| Vehicle Core and SDH0's Vehicle Resources | [31684](https://www.nexusmods.com/cyberpunk2077/mods/31684?tab=files), [20956](https://www.nexusmods.com/cyberpunk2077/mods/20956?tab=files) | 2.0.0 and 2.0.1 or newer | Frameworks of SDH0's cars and the Quadra Turbo-Z's tuneable versions. Vehicle Core 2 fits the parts only of cars made for it; a message after each load names those still made for version 1, now the two Quadra Turbo-Z versions |
| Ferrari 458 Spider WBK (Garage), its main file | [24910](https://www.nexusmods.com/cyberpunk2077/mods/24910?tab=files) | 2.0.1 or newer | A two-seat 458 Spider with an opening roof (its key: Home) and the game's engine sound; 2.0.1 is its first release for Vehicle Core 2 |
| Volkswagen Super Beetle 1971 (Garage) | [20785](https://www.nexusmods.com/cyberpunk2077/mods/20785?tab=files) | 2.0.3 or newer | A Super Beetle, with the game's engine sound; 2.0.3 is its first release for Vehicle Core 2 |
| Nissan GT-R 'Lone Wanderer', its main file and its shion nomad engine sounds file | [20237](https://www.nexusmods.com/cyberpunk2077/mods/20237?tab=files) | 1.1 or newer | A four-seat armed GT-R nomad build; the sounds file gives it the game's engine sound in place of SDH0's Vehicle Audio |
| Quadra Turbo-Z, its main file, its 2.5 hotfix and its Garage Tuning Scripts | [29122](https://www.nexusmods.com/cyberpunk2077/mods/29122?tab=files) | 2.11, 2.11.1 and 2.11 or newer | A Quadra Turbo-Z in several builds, two of them tuneable; those two are made for Vehicle Core 1, so they show their base parts until their author updates them |
| Bugatti Tourbillon, its main file | [22107](https://www.nexusmods.com/cyberpunk2077/mods/22107?tab=files) | 1.0.0 or newer | A two-seat Tourbillon (a file from June 2025: try it once on 2.51) |
| Lamborghini Diablo VT 6.0, its main file | [17998](https://www.nexusmods.com/cyberpunk2077/mods/17998?tab=files) | 0.9.4.5 or newer | A Diablo with pop-up headlights (a file from January 2025: try it once on 2.51) |
| 2021 Lexus LC 500 Liberty Walk, its All in One file | [16979](https://www.nexusmods.com/cyberpunk2077/mods/16979?tab=files) | 1.4 or newer | Six LC 500 bundles, built on the Quadra Turbo-R |
| Nissan Skyline GTR R34 HYCADE Bodykit, its main file | [16570](https://www.nexusmods.com/cyberpunk2077/mods/16570?tab=files) | 1.12 or newer | An R34 with the HYCADE kit; needs Phantom Liberty, and its author lists a possible crash on getting out: try it once |
| Lamborghini Countach K.S Edition: its main file without neon, and its tweaks 2.1 update | [11110](https://www.nexusmods.com/cyberpunk2077/mods/11110?tab=files) | 1.0 and 1.11 or newer | The 1974 Countach in 12 colours (a file from 2023: try it once on 2.51) |
| Ford Mustang RTR Spec 5 and Audi R8 Liberty Walk (KRNLNIK), each its main file | [8912](https://www.nexusmods.com/cyberpunk2077/mods/8912?tab=files), [8827](https://www.nexusmods.com/cyberpunk2077/mods/8827?tab=files) | 1.4 and 1.3 or newer | A Mustang RTR and an R8 LBW (not the R8's spoilers, stickers and aerodisc file) |
| Harley-Davidson Thundergod | [21522](https://www.nexusmods.com/cyberpunk2077/mods/21522?tab=files) | 1.1.0 or newer | A Thundergod bike on the Arch's frame; Virtual Car Dealer sells its default look |
| Lamborghini Huracan EVO, its main file | [37520](https://www.nexusmods.com/cyberpunk2077/mods/37520?tab=files) | 1.0.0 or newer | A Huracan EVO in five looks, two of them armed and one with a police light bar (not the Disable Mirrors file, or the Custom Audio file, which needs AudioXL) |
| Ford Hennessey VelociRaptor 6x6 (weaponized) - Remastered | [36409](https://www.nexusmods.com/cyberpunk2077/mods/36409?tab=files) | 3 (its v1.2) or newer | A six-wheeled pickup with four doors, in black, silver and an armed combat build |
| Ford Bronco First Edition (CORNMILF) | [29942](https://www.nexusmods.com/cyberpunk2077/mods/29942?tab=files) | 1 or newer | A four-seat Bronco |
| Vehicle Destruction Mesh Fix (SDH0) | [35121](https://www.nexusmods.com/cyberpunk2077/mods/35121?tab=files) | 1.2 or newer | A burnt wreck for the Mahir MT28 bus, the Kaukaz Aras sweeper and the Bratsk extended truck, on your own screen |
| Ringbrothers Valkyrja (Chevrolet Camaro SS), its Main file | [25602](https://www.nexusmods.com/cyberpunk2077/mods/25602?tab=files) | 1.0.1 or newer | Two Camaro restomods, the Valkyrja and the Strode Alt. (not the Extras file; a rar from November 2025: try it once) |
| Ford GT (CORNMILF) | [27722](https://www.nexusmods.com/cyberpunk2077/mods/27722?tab=files) | 1.0.5 or newer | A 2017 Ford GT |
| Aston Martin Valkyrie AMR Pro (Okrasha) | [29039](https://www.nexusmods.com/cyberpunk2077/mods/29039?tab=files) | 1.2 or newer | A Valkyrie AMR Pro |
| Porsche 911 (992) Dakar (Carryhan) | [28557](https://www.nexusmods.com/cyberpunk2077/mods/28557?tab=files) | 1.1 or newer | A 911 Dakar (its copy of Vehicle Manufacturer Fix's script is left out: the set's own is used) |

**Gameplay**

| Mod | Nexus | For game 2.51 | What it is |
| --- | --- | --- | --- |
| Cyber Drift 2.0, its Light file | [8306](https://www.nexusmods.com/cyberpunk2077/mods/8306?tab=files) | 2.31 or newer | Smoother drifting over a wider range of angles |
| Quick Stash | [30016](https://www.nexusmods.com/cyberpunk2077/mods/30016?tab=files) | 1.1 or newer | Moves your inventory to V's stash or your car in one go (not equipped or quest items) |
| No Intro Videos, its archive file | [533](https://www.nexusmods.com/cyberpunk2077/mods/533?tab=files) | 0.5 or newer | Skips the logo videos at start-up |
| Native Settings UI | [3518](https://www.nexusmods.com/cyberpunk2077/mods/3518?tab=files) | 1.97 or newer | The settings pages of Drive an Aerial Vehicle and Cyber Drift |
| Impact FX | [36631](https://www.nexusmods.com/cyberpunk2077/mods/36631?tab=files) | 0.8.6 or newer | Dust, smoke and debris that linger after a gunfight (not 0.8.4 or 0.8.5, whose RED4ext plugin is for game 2.5 only) |
| Immersive Audio Distance, its file for 2.51 | [36809](https://www.nexusmods.com/cyberpunk2077/mods/36809?tab=files) | 1.2.2 or newer | Voices, TVs, adverts, radios and street events fade with distance |
| Immersive First Person: its main file, and its Height file among the optional files | [2675](https://www.nexusmods.com/cyberpunk2077/mods/2675?tab=files) | 2.3.0 or newer | A first-person camera that shows more of V's body, FreeLook (look around without turning V), and, with the Height file, a height slider in Cyber Engine Tweaks' overlay |
| Katana Pack 2, its file with every blade | [36164](https://www.nexusmods.com/cyberpunk2077/mods/36164?tab=files) | 1.1 or newer | Seventeen katanas and swords, some with charged attacks (a RAR archive) |
| Curbside | [35922](https://www.nexusmods.com/cyberpunk2077/mods/35922?tab=files) | 1.0.1 or newer | A summoned car or bike comes to your level, stops beside you, and follows you if you walk off |
| Apex Grapple | [36443](https://www.nexusmods.com/cyberpunk2077/mods/36443?tab=files) | 1.1.9 or newer | A grappling hook on the quick-melee key (not its file for 2.31); partners see you fly, but not the hook. Pulling people, grabbing people and pulling motorcycles to V stay off |
| Stealth Fixes | [35951](https://www.nexusmods.com/cyberpunk2077/mods/35951?tab=files) | 1.0.1 or newer | V stays crouched after a stealth melee attack, finisher kills fall with physics, and a car you drive remotely no longer turns a bystander it hits hostile |
| Dual Wielding Fix | [36738](https://www.nexusmods.com/cyberpunk2077/mods/36738?tab=files) | 1.0.3 or newer | Six fixes to patch 2.51's dual-wield perks: its main file, for 2.51 (not the file for 2.5 among the optional files) |
| Silent Silencers and Throwing Knives | [4070](https://www.nexusmods.com/cyberpunk2077/mods/4070?tab=files) | 1.6.3 or newer | A silenced shot or thrown knife that does not kill keeps you hidden; its settings are the same for everyone, its cover debuff off |
| Stealth Finishers (ZKV_Takedowns) | [9360](https://www.nexusmods.com/cyberpunk2077/mods/9360?tab=files) | 2.1.0 or newer | Melee finishers as stealth takedowns, without a grapple first (a beta made for 2.31: try a partner's takedown once) |
| No crowd panic from using devices, its redscript file | [7353](https://www.nexusmods.com/cyberpunk2077/mods/7353?tab=files) | 1.2.0 or newer | Computers, doors and access points no longer make crowds panic (not the CET file) |
| Crowd Voice Unlocked | [36527](https://www.nexusmods.com/cyberpunk2077/mods/36527?tab=files) | 1.1.0 or newer | 1,964 new crowd lines with subtitles and lip sync, about 900 more since 1.2.0, and voices matched to every civilian (it needs Immersive Audio Distance); its main file, with lip sync, not No Lip Sync or a file for an older patch; each game voices the people near its own V |
| Sit Anywhere | [7299](https://www.nexusmods.com/cyberpunk2077/mods/7299?tab=files) | 1.4 or newer | Sit almost anywhere; the HUD stays on while you sit. A partner without it sees you stand on the spot |
| Immersive Rippers and Immersive Bartenders (Deceptious) | [7064](https://www.nexusmods.com/cyberpunk2077/mods/7064?tab=files), [7203](https://www.nexusmods.com/cyberpunk2077/mods/7203?tab=files) | 2.6.2, 2.0.3 or newer | V sits in the ripperdoc's chair and has animated drinks at bars; Fingers can be paid to serve you again. Every partner needs them (Bartenders dates from 2025, and Rippers' world edits were last updated for 2.5: try both once on 2.51) |
| Deceptious Bug Fixes | [18318](https://www.nexusmods.com/cyberpunk2077/mods/18318?tab=files) | 1.4.3 or newer | About forty world, TV and quest fixes in one mod, made for 2.5's world sectors (ArchiveXL skips the edits to a sector whose node count patch 2.51 changed); every partner needs it, and in a session its quest fixes act in the host's world |
| Apartment Cats: Corpo Plaza, Japantown, Northside Motel, The Glen and Dogtown, with Custom Cats' Base files | [6329](https://www.nexusmods.com/cyberpunk2077/mods/6329?tab=files), [6493](https://www.nexusmods.com/cyberpunk2077/mods/6493?tab=files), [6379](https://www.nexusmods.com/cyberpunk2077/mods/6379?tab=files), [6276](https://www.nexusmods.com/cyberpunk2077/mods/6276?tab=files), [10325](https://www.nexusmods.com/cyberpunk2077/mods/10325?tab=files), [6837](https://www.nexusmods.com/cyberpunk2077/mods/6837?tab=files) | 3.0.0, 3.0.1, 3.0.0, 3.0.1, 2.0.0, 1.3.0 or newer | A cat to pet in each of V's other homes (Dogtown's needs Phantom Liberty), each with a look of its own from Custom Cats (not its 4k replacer or the apartment variants files; Corpo Plaza's Leia stays a red hologram, as Custom Cats' look for her needs the Colour Variants file). Their files date from before patches 2.5 and 2.51: try each apartment's bed, shower, wardrobe, mirror and stash once |
| Immersion Patch: Cyberpunk Story Quest Fixes and Minor Activities Quest Fixes (anygoodname) | [29152](https://www.nexusmods.com/cyberpunk2077/mods/29152?tab=files), [27162](https://www.nexusmods.com/cyberpunk2077/mods/27162?tab=files) | 1.24.0, 1.15.1 or newer | Fixes to story, side, gig, cyberpsycho and NCPD quests (scenes, choices, quest cars and people), listed by their author as compatible with 2.51; every partner needs them, and in a session they follow the host's quest progress, which NightCoop shares. Pepe at El Coyote Cojo plays Story Quest Fixes' scene, not Immersive Bartenders'. Story Quest Fixes' bar fix in side quest sq031 is off |
| Immersion Patch: Holdin' On (Kerry's mansion scene) and Quest Vehicle Motion Fixes | [25792](https://www.nexusmods.com/cyberpunk2077/mods/25792?tab=files), [24772](https://www.nexusmods.com/cyberpunk2077/mods/24772?tab=files) | 1.0.0, 1.10.1 or newer | Kerry's whisky glass, and quest vehicles that jump or float; parts of both date from before patch 2.5; their author lists both as compatible with 2.51 |
| Air Traffic Dupe Fix (Deceptious) | [31304](https://www.nexusmods.com/cyberpunk2077/mods/31304?tab=files) | 1.0.0 or newer | No duplicated or clipping AVs in the sky (its sectors date from before patch 2.5: try it once) |
| Fix Advert Animations | [17726](https://www.nexusmods.com/cyberpunk2077/mods/17726?tab=files) | 1.1 or newer | Four billboard adverts move again; only your own screen |
| Delete (A Few Weeks Tops) - Vik Voiceline | [16932](https://www.nexusmods.com/cyberpunk2077/mods/16932?tab=files) | 1.0 or newer | Cuts "a few weeks tops" from Vik's line after the heist, on your own game. Its author marks the file untested, and it brings that scene's English subtitles from 2024 |
| Aerial Takedowns Fix: Mantis Blades and Gorilla Arms, each its Lethal file | [34044](https://www.nexusmods.com/cyberpunk2077/mods/34044?tab=files) | 1.0.1 or newer | Aerial takedowns with Mantis Blades or Gorilla Arms kill, with blood (not the Non Lethal or Bare Hands Bloodless files); every partner needs it, as the game of the V who drops decides |
| Accidental fast travel bug fix | [36600](https://www.nexusmods.com/cyberpunk2077/mods/36600?tab=files) | 1.0.0.0 or newer | Panning the map over a fast-travel point no longer starts a fast travel |
| Cutscene Weapon Swapper | [20743](https://www.nexusmods.com/cyberpunk2077/mods/20743?tab=files) | 1.4.2 or newer | Your own gun instead of a placeholder in some cutscenes; each player's game shows their own |
| Dash Fix | [16272](https://www.nexusmods.com/cyberpunk2077/mods/16272?tab=files) | 1.0.1 or newer | A forward dash in combat no longer pulls V across the map onto a target |
| Don't Hide Stamina Bar on Holster | [9448](https://www.nexusmods.com/cyberpunk2077/mods/9448?tab=files) | 1.0 or newer | The stamina bar comes back after you holster with the holster key |
| Easier Controller Sprint | [26610](https://www.nexusmods.com/cyberpunk2077/mods/26610?tab=files) | 1.1.1 or newer | Sprinting starts more easily on a controller (not 1.1.0 or older: they stop every script compiling on 2.5 and later) |
| Eye In The Sky Highlight Fix | [30246](https://www.nexusmods.com/cyberpunk2077/mods/30246?tab=files) | 1 or newer | Cameras that are off and breached access points are no longer highlighted |
| Melee Finisher Camera Fix | [32173](https://www.nexusmods.com/cyberpunk2077/mods/32173?tab=files) | 1 or newer | The camera no longer stays locked on a dead finisher target |
| The Empathy Club Unlocked, its newest file, for 2.5 | [27380](https://www.nexusmods.com/cyberpunk2077/mods/27380?tab=files) | 1.2 or newer | Opens the club's closed sections (not Remastered or No Bouncers); needs Phantom Liberty (no file for 2.51 yet: visit the club once to check) |
| Dicky Twister Club Unlocked | [27101](https://www.nexusmods.com/cyberpunk2077/mods/27101?tab=files) | 1.1 or newer | Opens the backstage and VIP floor; needs Phantom Liberty (no file for 2.51 yet: visit the club once to check) |
| Heavy Hearts Club Unlocked, its newest file, for 2.5 | [27108](https://www.nexusmods.com/cyberpunk2077/mods/27108?tab=files) | 1.3 or newer | Opens the VIP areas in Dogtown; needs Phantom Liberty (no file for 2.51 yet: visit the club once to check) |
| Afterlife Unlocked and Remastered | [27242](https://www.nexusmods.com/cyberpunk2077/mods/27242?tab=files) | 1.3 or newer | Opens back rooms and dresses the club up, with caged dancers (not the Doors file); needs Phantom Liberty (no file for 2.51 yet: visit the club once to check) |
| Here's Brendan | [25629](https://www.nexusmods.com/cyberpunk2077/mods/25629?tab=files) | 1.2.0 or newer | A short quest that ends with Brendan, the talking vending machine, in V's H10 apartment (with Deceptious Quest Core) |
| Clear Skill Checks | [2805](https://www.nexusmods.com/cyberpunk2077/mods/2805?tab=files) | 1.1.1 or newer | A passed dialogue check shows your value and the one needed |
| Filter Saves by Lifepath and Type | [3400](https://www.nexusmods.com/cyberpunk2077/mods/3400?tab=files) | 1.7.0 or newer | Filters and a quest search in the Load and Save menus |
| Loot Icons Extension | [16386](https://www.nexusmods.com/cyberpunk2077/mods/16386?tab=files) | 1.67 or newer | Richer loot icons (one file since 1.63, without a DLL) |
| Fluff Vendor Fixes | [27795](https://www.nexusmods.com/cyberpunk2077/mods/27795?tab=files) | 1.1.2 or newer | Street vendors keep their stock and get a name (not Street Vendors - Only Drinks) |
| FPP Speedometer | [26156](https://www.nexusmods.com/cyberpunk2077/mods/26156?tab=files) | 1.3.0 or newer | The speedometer in first person; its toggle key is left out, as Let There Be Flight (`--with-flight`) uses O |
| Unified Mod Settings | [28308](https://www.nexusmods.com/cyberpunk2077/mods/28308?tab=files) | 2.8 or newer | One searchable menu for the settings of Native Settings UI and Mod Settings; its keybindings overview opens from that menu (its F11 key is unset, as Always First Equip uses F11) |
| Modded Save Loading Screen Fix, its main file | [35867](https://www.nexusmods.com/cyberpunk2077/mods/35867?tab=files) | 1.0.0 or newer | The story's own loading screens for modded saves (not No Load Popups, which skips the modded-save checks in a menu NightCoop wraps) |
| Always First Equip | [2557](https://www.nexusmods.com/cyberpunk2077/mods/2557?tab=files) | 2.2.3 or newer | V draws a weapon with its first-equip move and inspects it, on F11 and Insert (moved off F2 and F3, which NightCoop's F-key quickhack set uses) |
| Reset Attributes always available | [9240](https://www.nexusmods.com/cyberpunk2077/mods/9240?tab=files) | 1.0.0.6 or newer | Reset your attributes as often as you like; in co-op it changes only your own character |
| Mark To Sell | [4725](https://www.nexusmods.com/cyberpunk2077/mods/4725?tab=files) | 2.5.5 or newer | Mark items as junk, then sell or disassemble them all at once |
| Purify The UI, its file Disable ONLY 2D Effect For UI And Disable Chrom Ab | [2648](https://www.nexusmods.com/cyberpunk2077/mods/2648?tab=files) | 2.00 or newer | Turns off the HUD's ghosting blur and curve (a file from 2023: try it once on 2.51) |
| Better Armor Tooltip | [9706](https://www.nexusmods.com/cyberpunk2077/mods/9706?tab=files) | 1.0.1 or newer | The ripperdoc screen's armour tooltip shows your actual damage reduction, not a level's maximum |
| Cyberware Screen Tooltip Fix | [23615](https://www.nexusmods.com/cyberpunk2077/mods/23615?tab=files) | 1.0 or newer | The cyberware slot tooltips count the items you own and can fit |
| Dynamic Wanted Stars | [15449](https://www.nexusmods.com/cyberpunk2077/mods/15449?tab=files) | 1.0 or newer | Wanted stars coloured by district (Dogtown, the Badlands); each HUD shows its own player's level |
| Preem Scopes, with its Smart Weapons and Binoculars files | [10021](https://www.nexusmods.com/cyberpunk2077/mods/10021?tab=files) | 0.17.2, 1.0.0, 1.0.1 or newer | Scopes without tint, glitches, scanlines or the 3D effect (not the FOMOD, compatibility, Binoculars with Frame or No Scope Crosshairs files); only your own screen changes |
| Perks And Skills Fixes | [37252](https://www.nexusmods.com/cyberpunk2077/mods/37252?tab=files) | 1.0.0 or newer | About 45 fixes to perks and skills, made for 2.5, each one a Mod Settings switch since 1.0.1; every partner needs it |
| Playable Roulette, with Gambling Props | [15450](https://www.nexusmods.com/cyberpunk2077/mods/15450?tab=files), [15229](https://www.nexusmods.com/cyberpunk2077/mods/15229?tab=files) | 1.1.4 and 1.0.1 or newer | Roulette at the Ho-Oh and the Tyger Claws casino, for your own eddies; every partner needs it |
| Preem Mirrors, its Lite file | [25633](https://www.nexusmods.com/cyberpunk2077/mods/25633?tab=files) | 1.3.1 or newer | Mirrors that reflect, on your own screen (not the Full file, which needs a mod that empties thousands of world sectors' inplace data) |
| GEAR - Gear Exhibited Always on Rig | [37913](https://www.nexusmods.com/cyberpunk2077/mods/37913?tab=files) | 2.5-1 or newer | The weapons you carry shown on your V, in the world, in first person, in the inventory and in photo mode, on your own screen (the script adds a line to its `.xl` file that ArchiveXL 1.29 asks for) |
| Enemies Melee Attacks Fixes | [32747](https://www.nexusmods.com/cyberpunk2077/mods/32747?tab=files) | 0.1 or newer | Enemy melee attacks with fixed directions, timings, sounds, katana trails and Mantis Blades; every partner needs it (its AI records and ten animation sets date from before 2.5: try it once) |
| Enemy Melee Moves Unlocked | [34153](https://www.nexusmods.com/cyberpunk2077/mods/34153?tab=files) | 1.0.0 or newer | Enemies use 25 restored game attacks and combos across 12 weapon types; every partner needs it |
| Enemy Quickhack Fixes | [34525](https://www.nexusmods.com/cyberpunk2077/mods/34525?tab=files) | 1.0.0 or newer | Enemy quickhacks' damage, cooldowns, stacking and labels fixed, with a Weapon Jam on Hard and MaxTac hacks by difficulty; every partner needs it |
| Finisher Grace Fix, its Fixed Version | [34456](https://www.nexusmods.com/cyberpunk2077/mods/34456?tab=files) | 1.0.0 or newer | Your killing blows no longer leave an enemy at 1 health at random (not the Removed Version, which takes the grace away altogether) |
| Machete Finisher Kill Fix | [34454](https://www.nexusmods.com/cyberpunk2077/mods/34454?tab=files) | 1 or newer | A machete finisher kills its target, as the game meant; every partner needs it |
| Melee Attacks Fixes And Enhancements | [16921](https://www.nexusmods.com/cyberpunk2077/mods/16921?tab=files) | 0.41 or newer | Your melee attacks' timings, records and animations fixed; every partner needs it (its records and animations date from before 2.5: try it once) |
| Disappearing Enemy Health Bar Fix, its first file | [19815](https://www.nexusmods.com/cyberpunk2077/mods/19815?tab=files) | 1.0 or newer | Enemy health bars show every time they should (not the Limited HUD files or the scanning add-on) |
| Impact Kill Looting Fix, its main file | [28099](https://www.nexusmods.com/cyberpunk2077/mods/28099?tab=files) | 1.0.0 or newer | A body killed by a car can be looted (its NPC interaction files date from before 2.5: try it once; not the Experimental file) |
| Stamina Regen Fixes, its No CET file | [29547](https://www.nexusmods.com/cyberpunk2077/mods/29547?tab=files) | 1 or newer | No hard cap on stamina regeneration, and the same regeneration while a Sandevistan runs (your own V) |
| Stamina Consumption Fix | [23230](https://www.nexusmods.com/cyberpunk2077/mods/23230?tab=files) | 1.0.0 or newer | Stamina spent over time no longer depends on your frame rate |
| Sandevistan Preemptive End Fix (of Sandevistan QuickMelee And Other Bugs Fixes) | [29636](https://www.nexusmods.com/cyberpunk2077/mods/29636?tab=files) | 1 or newer | A Sandevistan no longer ends while it still has charge (not the QuickMelee or Aiming Blocked files) |
| Sandevistan Activation Fix | [30571](https://www.nexusmods.com/cyberpunk2077/mods/30571?tab=files) | 1.1 or newer | A Sandevistan press no longer spends charge without slowing time; one pressed during other slow motion waits for it to end |
| Status Bar Bug Fixes | [4316](https://www.nexusmods.com/cyberpunk2077/mods/4316?tab=files) | 1.8 or newer | Five fixes to the status bar's buff timers and icons and to the weapon wheel |
| Female Standing Peeing Fix | [35082](https://www.nexusmods.com/cyberpunk2077/mods/35082?tab=files) | 1.0.0 or newer | Women in the streets no longer stand at walls to pee; every partner needs it |
| Canyon Fixes | [25918](https://www.nexusmods.com/cyberpunk2077/mods/25918?tab=files) | 1.2.1 or newer | The eastern Badlands canyon and map border fixed, set in Native Settings UI; every partner needs it, as its tunnel walls block cars |
| Epistrophy Delamain Despawn Fix | [29851](https://www.nexusmods.com/cyberpunk2077/mods/29851?tab=files) | 1.21 or newer | The Delamain cabs of Epistrophy leave once it is done, and its last holocall is fixed; install it before you finish Epistrophy; every partner needs it |
| Leaky Interiors Fixed: its AIO file and the Voodoo Boys crypt file | [29002](https://www.nexusmods.com/cyberpunk2077/mods/29002?tab=files) | 1.1 and 1.0 or newer | Walls and ceilings that let light leak into eight interiors closed |
| Basilisk Shadows Fix | [33808](https://www.nexusmods.com/cyberpunk2077/mods/33808?tab=files) | 1.0.0 or newer | No light leaking into the Basilisk's dark cockpit, on your own screen (a copy of the game's Basilisk appearance from September 2026, which its author lists as compatible with 2.51) |
| Better Quality Sort V2 | [20267](https://www.nexusmods.com/cyberpunk2077/mods/20267?tab=files) | 2.3.2 or newer | Sorting by quality counts an item's plus grade and iconic status |
| Looting QoL | [14730](https://www.nexusmods.com/cyberpunk2077/mods/14730?tab=files) | 2.0 or newer | The loot window names who or what you are looting; its options are in Mod Settings since 2.2 |
| Stash and Backpack Search: Stash Search and Backpack Search | [14264](https://www.nexusmods.com/cyberpunk2077/mods/14264?tab=files) | 1.1.0 and 1.2.1 or newer | A search field in the stash and the backpack |

**Left out for now.** Each was checked against patch 2.5 and NightCoop's guides, and again for 2.51 only where the text
names it:

- **No longer on Nexus Mods:** Enemies Dodging Fix and Militech WDG3 (their authors hid them) and Chevrolet Corvette
  C8 ZR1 '26 (removed). The API refuses these downloads, so new players could not get them; an update removes them,
  which keeps the NPC mods and the cars the same for every partner.
- **Left the set with patch 2.51:** Black Lace Load Fix is a RED4ext plugin made for 2.5 only, which RED4ext does not
  load on 2.51. Empty Quickhack Menu Fix is for 2.5 only, and patch 2.51 fixes that bug itself. Let There Be Flight is
  installed with `--with-flight` only: its release for 2.5 closes game 2.51 while it starts, and NightCoop's co-op port
  of it does not work with its releases for 2.51. An update removes them; with `--with-flight`, Let There Be Flight's
  release for 2.51 takes the place of the old one.
- **No build for 2.5 when they were checked**, and patch 2.5 changed the world sectors that their edits target (ArchiveXL skips edits that do not match): More H10 Interactions and Viktor Vektor's clinic overhaul. Their interactions also run on Native Interactions Framework, whose quest facts NightCoop shares from the host, so they need a bridge first. Stats Bar UI Fix's only file is for patch 2.31, and it replaces the whole texture atlas that the full-screen menus share.
- **They would stop every script compiling:** Sandevistan Tech Charge Fix, and the QuickMelee and Aiming Blocked
  files of Sandevistan QuickMelee And Other Bugs Fixes, call `GetStatValue` on a game object, which no script of the
  game, its frameworks or the set declares. One script that fails to compile stops all the mods' scripts, NightCoop's
  included.
- **Removed after co-op play:** Crowd Seat Overlap - Duplication Fix, added in round 14. In a partner's game it
  also acts on NightCoop's copies of the host's people, which that game spawns and seats itself. It destroys crowd
  NPCs by the seats it moved and NPCs on the vendor stands it marks, and stands up people on overlapping seats.
  Which seat of a pair it moves depends on the order in which that game loaded the area. People sitting or at
  stalls in the host's world could vanish, or stand up through their seats, on partners' screens only. It has no
  setting: its other mode, set in its code, stands those same people up instead.
- **A bridge or a native check first:**
  - False Encumbrance Fix runs the game's encumbrance check itself for every player body, partners' included, past
    the guard NightCoop puts on a partner's body; that check sets your HUD's carried weight and can mark your V as
    overburdened. A bridge that lets it act on your own V only would make it safe.
  - Load Begone's plugin detours the splash-screen function NightCoop detours for its own intro skip, and skips the
    original of another; holding Space at launch loads your last save past the main menu, where NightCoop puts its
    Co-op entry; by default it turns the game's mod verification setting off for good; and it changes the Dogtown
    gate's quest phase and sector in memory, in its owner's game only. It also replaces the file No Intro Videos
    replaces, so the two cannot sit side by side; No Intro Videos stays.
  - Eden Plaza - Charter Hill Player Penthouse and its self-playing piano: the penthouse's purchase, beds, wardrobes and
    showers run on Native Interactions Framework, whose scenes start from quest facts that NightCoop shares from the
    host, so one player's interaction would start on every partner. The piano also needs RadioExt.
  - Showerpunk 2077 needs REDGraph, a render host on GitHub (not on Nexus Mods) that replaces the game's shaders and
    records its own GPU work on the game's command lists; its 0.6.1 of 7 November fixed a GPU crash, and it has not
    been tried under Proton here. The shower's water also starts on the game's quest fact for the apartment shower,
    which NightCoop shares from the host, and the mod slows your V with the game's local-player time dilation, which
    NightCoop's time rules watch.
  - Remove Mods (mod.io) Menu replaces the main menu's start-up, which NightCoop wraps for its Co-op entry, with a copy
    of 2.5's, and drops the mod.io menu call that Native Settings UI builds its Mods entry on.
  - Consumable Animations plays its animations through quest facts that NightCoop shares from the host, so one player's snack would animate everyone.
  - Vehicle Navigation System needs three new frameworks and four DLLs, one of which detours the game's GPS functions.
  - Preem Menu replaces the main-menu and pause-menu widgets, where NightCoop's Co-op entry and shared pause live, with copies from patch 2.31.
  - Stock Market and News System keeps each player's portfolio in files named after a quest fact that NightCoop shares from the host, so a guest's portfolio would be lost and the host's hidden. Its latest file (1.4) also predates patch 2.5.
  - Pet Your Cat replaces The Pickup's quest phase and scene, where the game runs Nibbles, with copies from patch 2.31, and its Fuss and Pet choices sit in that main-story scene, which NightCoop puts to a vote in a session. It needs a build for 2.51 and a session test first.
  - Ragdoll Physics Overhaul 3.0 is a beta of 7 November 2026 whose new RED4ext plugin hooks the game's ragdoll and PhysX functions, found by byte patterns, while NightCoop carries ragdolls, deaths and impulses between players. It needs a session test first; its earlier builds are for patch 2.1 and clash with 3.0. (When it joins, its Disable MaxTac option, shipped on by mistake, must be off.)
- **Nothing to use in the set:**
  - The Liberty Walk liveries for SDH0's Ferrari 458 Spider WBK and Ferrari F40 LB-WORKS replace SDH0's livery
    textures, which are picked in a tuning garage the set leaves out, so they would never show. The F40 itself takes
    its engine sound from SDH0's Vehicle Audio, which needs AudioXL: in the set it would drive silent.
  - No uncrouching when melee attacking from stealth: Stealth Fixes, in the set, has the same fix.
  - Garage Manager and Garage tune SDH0's and the Quadra Turbo-Z's parts, which each player's game would show on every
    copy of a car, partners' included. Do not add Garage 1 by hand either: beside Vehicle Core 2, the set's release for
    game 2.51, it stops every script mod, as Vehicle Core's page says.
  - Crystal Coat Fix v2.12 serves hgyi56's CrystalCoat mods, which the set does not have (the game has not needed it
    since 2.13). It replaces ten of the game's car-paint functions with 2025 copies and loads your own saved paint into
    every car as it appears, partners' cars included.
  - Multicolored Hair CCXL's core: no hairstyle of the set uses it.
  - The Zenitex clothing patch's main file (The patch file) moves nine older Zenitex packs to Zenitex Core 5's gear
    classes. Its README calls it an untested beta that does not fix wardrobe crashes, the packs already find every
    stat record they name in Zenitex Core 5.1.8 and 6.0.2, and 1,407 of its 1,638 edits are for rarities (Common to
    Legendary) that the set's packs do not define, which TweakXL would report at every start. The set takes its Comfy
    Boots file.
  - Enhanced Vehicle System, No Crash Reporter and RedData, listed by SDH0's cars, which do not use them.
  - V49 Footwear Atelier is a store for about 45 shoe mods published separately.
- **Not for co-op play:**
  - Okrasha's Nissan 240SX 1993 and the set's Nissan 240SX put different files at the same game paths (the car's
    appearance file and its texts), so one of the two would show up without its body. The set keeps the 240SX it has.
  - Ava's 4k female complexions replace the game's female V head and skin, a material of the game's and the head
    maps of most women in the city with files from patch 2.1: every female V on your screen, partners' included.
  - Low Stamina Dash Fix and the set's Dash Fix change the same dash function, and on low stamina Low Stamina Dash Fix
    brings back the pull onto targets that Dash Fix removes.
  - Shift (Dynamic First Person Camera) and Immersive First Person both move your first-person camera every frame;
    Shift's author lists the clash.
  - Angy's Custom Face Presets each replace the game's head for every V of that body on your screen, partners'
    included: a personal pick, one face per body.
  - Realistic Complexion II needs UNIVERSAL SKIN TONE, which, like the body frameworks it needs, is marked adult.
  - Mazda RX7 FD (Garage) takes its whole sound from SDH0's Vehicle Audio, which needs AudioXL: without them it has
    no engine, horn or door sound.
  - Kai Silva Outfit is made for photo mode, its author says.
  - Teeth and Braces CCXL removes every V's teeth until a set is chosen, and needs Character Customization Anywhere, which replaces the mirror's editor.

**Frameworks**, downloaded from GitHub by the script: Mod Settings 0.2.39 (which Virtual
Atelier needs), Audioware 1.12.3 (mods' own sounds), Cyber Engine Tweaks 1.39.2 (Lua mods),
Input Loader 0.2.7 (the keys of Always First Equip and Mark To Sell), Codeware 1.22.5,
TweakXL 1.13.2, ArchiveXL 1.29.4 and redscript 0.5.32 (the script mods, NightCoop's
included). redscript stays on 0.5.32: Codeware, ArchiveXL and TweakXL ask for 0.5.32 or
newer on game 2.51, and it compiles every script of the sets (checked against the
declarations of 2.51's scripts). Its 1.0 is a new, stricter compiler: 1.0.6 rejects scripts
of Codeware, Mod Settings, Let There Be Flight and 15 mods, and one script it rejects would
stop all of them. From Nexus Mods: VendorsXL 2.2.0 and Deceptious Quest Core 3.3.3, which
The RVC00N Dumpster 3's shop in the world needs; Zenitex Core Dependency 5.1.8 or newer ([16356](https://www.nexusmods.com/cyberpunk2077/mods/16356?tab=files), its
main file, not No Camo, Black Decals or a colour set; about 350 MB, as since 6.0 it also holds
files of its author's location mods), whose stats and class bonuses every
Zenitex outfit refers to; and Browser Extension 0.9.7 ([10038](https://www.nexusmods.com/cyberpunk2077/mods/10038?tab=files), its
BrowserExtensionFramework file), which lists every site, Virtual Atelier's among them, on
the in-game browser's home page.

**Equipment-EX** (`--with-equipment-ex`, from Nexus Mods,
[6945](https://www.nexusmods.com/cyberpunk2077/mods/6945?tab=files), 1.2.10 or newer, its main file)
wears clothes in layers, such as Street Ninja's four layers.
Every piece of the set is wearable without it, one per game slot. It is a set of its own,
left out by default, because partners do not see the layers. NightCoop reads an Equipment-EX
outfit itself and sends partners one piece per game slot (each item's first placement slot):
the outer one, with the layers under it left out, and every partner sees that, with
Equipment-EX or without. Street Ninja's waist piece, trousers and shin guards share the legs
slot, so partners see the shin guards alone. For a session, wear one piece per game slot, or
choose "No outfit" in its wardrobe. Its photo-mode changes also act on NightCoop's photo copies
of partners, and its stash code skips the game's set-up of a stash (a stash still works).
Installing it with the mod set by default would make the cut-down look the default for
everyone; a proper fix belongs in NightCoop, or in a bridge built on NightCoop's SDK, which
could send each item with its Equipment-EX slot. `--without-equipment-ex` removes it again.

With the mod set too, it brings raem's jewellery, made for Equipment-EX's neck, wrist and
hand slots (without it, a ring would take the whole torso slot). In a session, a bracelet,
watch or ring you wear takes your shirt's place for partners (a plain T-shirt for a partner
without the jewellery), and a necklace worn over a shirt is not shown:

| Mod | Nexus | Version | What it adds |
| --- | --- | --- | --- |
| V's Bullet Necklace, its main file | [15076](https://www.nexusmods.com/cyberpunk2077/mods/15076?tab=files) | 1.1 or newer | V's bullet necklace, with physics |
| Chain Jewelry Collection, its main file | [15861](https://www.nexusmods.com/cyberpunk2077/mods/15861?tab=files) | 1.2 or newer | Six chain necklaces and two bracelets |
| Reyes Accessories, its main file | [17069](https://www.nexusmods.com/cyberpunk2077/mods/17069?tab=files) | 1.1 or newer | Reyes' watch, bracelets and rings |
| The Community Palette Project | [10437](https://www.nexusmods.com/cyberpunk2077/mods/10437?tab=files) | 1.1 or newer | The colours Chain Jewelry and Reyes Accessories use: a bare `.archive`, installed into `archive/pc/mod` |
| raem's Atelier Store: Accessories - Main Store, among the optional files | [14210](https://www.nexusmods.com/cyberpunk2077/mods/14210?tab=files) | 2.0 or newer | The store that sells them (not raem's other stores, which would stay empty) |

A download older than its minimum is passed over, with the reason. Nexus Mods lets scripts
download files only through its API, with each user's own key, and gives download links
through it to Premium members only. With a Premium account, give the script your key and it
downloads these mods itself (see [Downloads through the Nexus Mods API](#downloads-through-the-nexus-mods-api)).
Otherwise you download the Nexus mods yourself:

1. Run `nightcoop-install --with-mods`. It installs the frameworks from GitHub and prints
   the Nexus page of each mod you have not downloaded yet, and which file to take where a
   mod has several.
2. Sign in to Nexus Mods (a free account is enough). On each page's Files tab, choose
   **Manual download**. Keep the name Nexus gives the file: it holds the mod's ID, which is
   how the script recognises it. Both of Nexus's names are understood
   (`Name-ID-version-time.zip`, and since 2026 `Name ID version date key.zip`), also when
   the browser adds " (1)" or the spaces became underscores.
3. Run the script again. It finds the files in your Downloads folder (or the folder given
   with `--mods-from`) and installs them. It keeps a copy in
   `~/.cache/nightcoop-linux/mods`, so you may delete the downloads. To update one of
   these mods later, download its newer file and run the script again.

Each archive's game folders (`archive`, `bin`, `engine`, `mods`, `r6`, `red4ext`) are
installed, without read-me files or installer data, also when an archive wraps them in a
folder of its own. An archive without game folders that holds only `.archive` and `.xl` files
(and notes), at its root or in one folder, is installed into `archive/pc/mod`, as mod
managers do; one with such files in several folders (versions to choose from) is passed
over. Zip archives need nothing extra; 7z and RAR archives are unpacked with
`bsdtar` from libarchive, which SteamOS, CachyOS and Arch include. Folders an archive marks
read-only (Windows' attribute, as in the Nissan Silvia S14's) are made writable as they are
unpacked, so files can still be left out of them and nothing stays behind. The mods are
unpacked in `~/.cache/nightcoop-linux/tmp`, on disk beside the downloads, not in `/tmp`,
which these systems keep in memory: with both sets that takes about 6 GB while the script
runs, one copy of each mod, and the folder is removed at the end (`NIGHTCOOP_TMPDIR` picks
another). The script checks the room before it unpacks each mod, and stops before anything
in the game folder changes if there is too little. A download the script cannot use
(damaged, without game folders, or a 7z or RAR archive with no `bsdtar`) is reported and
passed over for an older copy, if there is one. A mod whose requirement is missing is left
out with a warning; for example, a store without Virtual Atelier would stop redscript from
compiling every script, NightCoop's included.

**Copies made for an older game patch do not stay.** A mod of an earlier run that is older
than the minimum in the tables, or whose author uploads a file for each patch and which was
installed for another one, is taken out, into the backup, until you download its new file,
which the run lists. So are the mods that need it. Your settings in them stay for their
return. With a Premium account's API key the same run downloads the new files, so
nothing is taken out. A framework made for an older patch can end the game while it starts:
its release for your patch replaces it, even when its set is off, and when that cannot be
downloaded, the run stops before it changes anything. (Vehicle Core 1, from Nexus Mods, is
taken out instead when the mod set is off. With `--keep-other-mods` it stays until the set
brings Vehicle Core 2: a car you installed by hand may need it, and without it no script would
compile.)

**What the mods write while you play stays yours.** Drive an Aerial Vehicle keeps its
settings, the AVs you own and the map it learns as you fly in `Data/`, and the models you add
in `Import/`; Cyber Drift keeps its car lists and drift models in `custom/`; Vehicle Customizer
keeps the appearances you chose; Unified Mod Settings keeps its favourites, layouts and the
profiles you make; Sit Anywhere, Immersive First Person, Story Quest Fixes, Minor Activities
Quest Fixes, Canyon Fixes, Filter Saves and Silent Silencers keep their settings; Mod
Settings keeps those of all its mods in one file, `user.ini`; every Cyber Engine Tweaks mod
may keep a `db.sqlite3`. Reruns and updates leave these as they are.
A file is replaced only when a new release of the mod changes the file it ships, and your
copy is backed up first. While a mod is out, as made for an older patch, these files stay in
the game folder for its return, all but its `db.sqlite3`, which goes into the backup.

**How the set stays compatible with NightCoop:**

- **Mod Settings, which Virtual Atelier needs.** NightCoop's guide lists it as replacing
  the pause, death and main menus, where NightCoop's co-op entry lives. Its releases since
  0.2.22, for 2.5 and 2.51, no longer replace them: they add their entry beside the game's
  and call the game's own functions. Check once that the co-op entry is still in the main
  and pause menus. (Earlier versions of this script installed Virtual Atelier's Basic
  file to avoid Mod Settings, but that edition ended with 1.2.4 in 2024; every release
  since needs Mod Settings.)
- **Clothing.** NightCoop sends your look by its items. A.G.I.S., Night City Marketplace,
  All Vanilla Clothes and Iconic Shops sell the game's own items, which every partner's game
  has (Phantom Liberty pieces only where the partner owns it). An outfit of a mod shows for a
  partner only when they have the same outfit mod; otherwise NightCoop shows a plain game
  piece for that body part, and head, face and accessories stay empty.
- **Clothes that ask for Equipment-EX** still work without it. In every outfit of the set,
  each item keeps a game slot first (checked in each mod's TweakXL files): Equipment-EX
  only adds its own slots, so that layered pieces can be worn together. NightCoop sends
  looks by the game slot, an Equipment-EX outfit's too (one piece per slot). This also holds for the seven Zenitex
  outfits whose pages list Equipment-EX, which earlier versions of this script left out
  (an earlier note here said ten); the set has them now. So does The Division Hunter Outfit,
  whose page calls Equipment-EX mandatory for the full outfit: each of its 15 pieces keeps a
  game slot first. NC Fashion's store lists Equipment-EX as mandatory and is left out.
- **Hairstyles.** NightCoop draws a partner's V from their character-creator choices, with
  your game's own files, and leaves out an option your game does not have. Preem Hair
  replaces the textures of the game's own hairstyles: a partner without it sees the game's.
  The other hair mods add hairstyles to the character creator (ArchiveXL's CCXL; choose them
  there, at a mirror or at a ripperdoc), so a partner without the same mod sees your V
  without that hairstyle. Keep the mod set the same for everyone, and switch V to a game
  hairstyle before you remove the set.
- **Phantom Liberty.** Three Zenitex pieces need it: the Ops-Core FAST Helmet, the Pistol
  Holsters and the Backpack. So does Iconic Shops, which sells the expansion's iconic items
  too. Without the expansion (no `archive/pc/ep1` in the game folder) the installer leaves
  them out and says so; a partner without it sees no helmet, and plain game pieces for the
  others.
- **Zenitex Core Dependency** holds the stats and class bonuses that every Zenitex outfit's
  items refer to (checked in each outfit's TweakXL files; eight of their pages list it).
  Earlier versions of this script installed the outfits without it; they are now left out
  until it is downloaded.
- **The RVC00N Dumpster 3, VendorsXL and Deceptious Quest Core.** VendorsXL places vendors
  in the world. It replaces the game's vendor restocking for every vendor, with a copy that
  raises stock limits; NightCoop does not list that function. Deceptious Quest Core is
  quest data (a journal and a streaming block), and the store adds its shop area and a
  computer to the world. Everyone in a session should have them, like the outfits.
- **Clothes made for photo mode are left out**, by their authors' own words: Veegee's ("My
  clothes are made for photo mode"), with Veegee Shop 3, which sells only them, and the Dolly
  Go-Go Mini Set ("intended for Photo Mode rather than regular gameplay"). Their downloads are
  passed over; a game folder where an earlier version installed them loses them on the next
  run. Two of Nola Dreamer's accessories are marked adult on Nexus and are left out too; the
  store skips them.
- **Cars and AVs of mods.** A partner sees your modded car, or your Drive an Aerial Vehicle
  AV, only when they have the mod that adds it; otherwise NightCoop shows a game vehicle
  with as many seats in its place. A car bought from Virtual Car Dealer, whichever mod it
  comes from, opens in a guest's garage in the host's world. So the simplest rule is the same
  mods for everyone. Drive an Aerial Vehicle's hooks call the game's own functions, its hook
  on dialogue choices included, which NightCoop relies on. Several of the vehicle mods have
  not been updated since before patch 2.5: Vehicle Pack - Basic (2023), the Porsche (2023),
  Material and Texture Override (2023), and Bikes of the Dark Future with its Vehicle Exit
  Fix, which was made for patch 2.3. Vehicle mods are mostly data and usually outlast patches,
  but try each once.
- **The VAZ Oka, the GR Yaris and the Silvia** are built on game vehicles with the game's
  seats, so a partner riding along sits properly. The VAZ Oka's hood and hatch hotkeys are unbound until you
  bind them in Cyber Engine Tweaks. The GR Yaris and the Silvia are data only. The Silvia's
  file for Dedka Car Dealership, which the set does not have, is left out. The GR Yaris's newest kit (3.2) is a version behind its main file (3.3),
  and the car was tested on 2.31; try the kit once.
- **Nine cars are left out: the Porsche 992 GT3 R, SDH0's five Garage cars** (Porsche 911
  Targa 4 GTS, Porsche Singer 911 Armed and three Mazda RX7s) **and xa1res's Apollo Intensa
  Emozione, Countach LPI 800-4 and Countach Liberty Walk**, which the set had until it was
  found that they drove silent there. They need AudioXL for their engine sounds, and AudioXL watches whichever player body appeared last. NightCoop's
  partners' bodies are player bodies too, so in co-op AudioXL's underwater muffling can
  follow a partner instead of you. AudioXL 0.9.4 (November 2026) still does. SDH0's Ferrari
  458 Spider WBK and VW Super Beetle use the game's engine sounds and are in the set, as is the
  GT-R Lone Wanderer with its game-sound file; the Mazda RX7 FD has no such file.
- **The cars of round 12** are data but for the scripts in which SDH0's cars and the Quadra
  Turbo-Z's tuneable versions describe their parts to Vehicle Core, the Diablo's pop-up
  headlights, and the Bugatti's radio toggle, which wraps a game function and calls the
  original (not one in NightCoop's tables). All use the game's seats. The key for the
  Ferrari's roof, one of Vehicle Core's, moves from O, the flight key of Let There Be Flight
  (`--with-flight`), to Home. Vehicle Core keeps each car model's tuning in your save and
  applies it to every copy of that model, partners' cars included, so the set has no tuning
  garage. The Quadra Turbo-Z's tuneable versions are made for Vehicle Core 1: beside Vehicle
  Core 2, its release for game 2.51, they show their base parts, and a message after each load
  names them until their author updates them. The Audi R8 carries a 2024 copy of a game file, the Herrera Outlaw's cooked
  appearance: if an Outlaw looks wrong on your screen, that is why. The Thundergod rides with
  the Arch's animations. The cars' files for Dedka Car Dealership and Nova Traffic, which the
  set does not have, are left out. (The round's Militech WDG3 left the set when its author hid
  it on Nexus Mods.)
- **The additions of round 14.** The three enemy combat mods and Female Standing Peeing Fix
  change how NPCs act, and the game that leads an NPC applies them, so every
  partner needs the same files. A finisher with Machete Finisher Kill Fix kills, decided by the
  finishing V's game. Melee Attacks Fixes And Enhancements changes your own attacks, and enemies
  react to them in the game that leads them. It replaces `MeleeStrongAttackEvents.OnEnter`, which
  Katana Pack 2 wraps twice; the wraps call the original, so both run: try the Samurai katana's
  charged attack once. Several of these date from before 2.5 and replace whole game files or
  records: Enemies Melee Attacks Fixes (ten NPC animation sets and 773 AI records), Enemy Melee Moves
  Unlocked (nine AI maps), Impact Kill Looting Fix (every NPC's interaction file; the layers NightCoop
  switches keep their names) and Melee Attacks Fixes And Enhancements: try each once. Canyon Fixes' tunnel walls
  block cars, so partners need them too. Better Quality Sort replaces five sort functions and the
  crafting list's sort, Status Bar Bug Fixes three HUD functions, Finisher Grace Fix the grace
  check and Disappearing Enemy Health Bar Fix one nameplate function; none of them is in NightCoop's tables
  or hooked by another mod of the set. Vehicle Destruction Mesh Fix points Night City Traffic
  Overhaul's bus and sweeper at its own wrecks, on purpose. Sandevistan Activation Fix makes a
  Sandevistan pressed during other slow motion wait, a partner's nearby Sandevistan included; try
  it once in a session.
- **The cars of round 13.** The Huracan EVO's one script wraps the switch to driving with
  weapons out and calls the original (not in NightCoop's tables): its two armed builds open
  their rear doors and windows. Its police build's siren sound needs AudioXL, so it is silent
  in the set, and Virtual Car Dealer sells its Classico for 1 eddie, its author's price. The
  VelociRaptor's glass borrows a dirt texture from the Ford Mustang RTR Spec 5's folder,
  which the set has. None of them has files for other mods, and none carries a copy of a
  game file. (The round's Chevrolet Corvette C8 ZR1 left the set when it was removed from
  Nexus Mods.)
- **GEAR** shows the weapons you carry on your own V, on your own screen: it spawns a prop for
  each and binds it to your body, and NightCoop shares a mod's props only when the mod asks
  it to, so partners do not see them, with GEAR or without. It follows your own V only (the
  game's player attach, not partners' bodies), its inventory and photo-mode wraps call the
  originals, and it adds its own slots to every weapon's record after the game's. Its file for
  ArchiveXL does not say which parts of V its patches change: ArchiveXL 1.28 took that as all
  of them, but 1.29, for game 2.51, skips such patches. The script adds the missing line, also
  to a copy from an earlier run, so that the weapons show.
- **Comfy Boots' texture.** The boots' four meshes name a placeholder texture
  (`emissive_texture_here.xbm`, under a template's path) that no archive has; the Zenitex
  clothing patch's Comfy Boots file adds one there.
- **Impact FX** wraps hit and attach functions and calls the originals. When a partner's
  body appears it re-applies its own local settings once. Its smoke and debris are local:
  each player with the mod sees their own.
- **Immersive Audio Distance** hooks nothing. It retunes how far sounds carry in the game's
  audio data when that loads, in your game only.
- **Customising a car.** Vehicle Customizer switches a car between the appearances the
  game itself has for it, so the appearance exists in every partner's game; NightCoop
  shows partners your car's appearance and its CrystalCoat paint (the game's own colour
  system). It works only with the game in English. Car Modification Shop, the most
  endorsed vehicle mod, is left out: it changes performance only, and its author says it
  does not work with Let There Be Flight.
- **Native Settings UI** adds its menu entry through the same function as NightCoop's
  co-op entry and calls the original, which NightCoop's guide names as the safe way.
- **Audioware** is on NightCoop's list of mods it recognises (it hooks the time system,
  saving and menus). Its author lists issues on some Wine setups; if mods' sounds stay
  silent under Proton, that is the likely cause.
- **Cyber Drift** changes only how your own car handles. Partners' cars in your game are
  mirrors that NightCoop moves, so their handling is not affected. Its files are labelled
  for game 2.31 and have not been updated for 2.5 or 2.51.
- **No Intro Videos**: the archive file replaces the start-up videos rather than hooking
  the game. The script never installs its redscript file, which hooks the start-up where
  NightCoop skips the intro itself.
- **Browser Extension** only adds to the in-game browser: its hooks wrap the browser's
  functions and call the originals, and none is in NightCoop's tables. An earlier note
  here said players report it broken since patch 2.3 and left it out; that was wrong for
  2.3, which its 0.9.6 fixed. Its last release (0.9.7, September 2025) predates patches 2.5
  and 2.51, and its page names 2.31 as tested, though players report it working on 2.5 and
  Fullscreen Browser's 2.5 release requires it. Patch 2.51 changed none of the game functions
  it wraps. Try it once.
- **Immersive First Person** changes only your own camera. Its hooks observe or wrap game
  functions and call the originals. Since 2.3.0 its height slider is a file of its own,
  Immersive First Person - Height, which the set has too: its plugin hooks one native
  function, after comparing it with the code it expects, and turns only the height adjustment
  off when they differ. NPCs look at your V's face rather than its chest; partners' bodies
  keep the game's aim. The slider is at 0 cm until you move it; a partner without the mod sees
  your V at the game's height.
- **Katana Pack 2.** A partner without it sees a game blade of the same kind in your hands
  (NightCoop's fallback for weapons), and the charge effects show only on your screen. The
  hits count for everyone, as damage claims. Its scripts wrap the game's melee, charge and
  damage functions and call the originals; none is in NightCoop's tables. One blade, the
  Cyberfang, can also shock enemies hit by bullets it deflects. In co-op that shock would
  show only on your screen for NPCs a partner leads, but its chance is 0 as shipped.
- **Curbside** drives only your own summoned car. A partner sees it arrive through
  NightCoop's car sync, including the jumps it makes when it moves a car out of sight.
- **Makeup, eyes, eyebrows, lashes and hair colours** add options to the character creator
  with ArchiveXL, like the hair, and hook nothing: a partner without the same mod sees your V
  without that makeup, those eyebrows or lashes, or with one of the game's eye or hair
  colours. Before you remove the set, pick a game hair colour: hair whose colour is gone can
  vanish, Hair Color Profiles' author says. Makeup Enhancer replaces one texture of the game,
  so it changes only your own screen.
- **The menus of this round.** Modded Save Loading Screen Fix wraps functions in NightCoop's
  tables and calls the originals; its No Load Popups file returns early from the Continue
  step of a menu NightCoop wraps, and is left out. Always First Equip, Mark To Sell and
  Reset Attributes act on your own V and inventory. Purify The UI replaces one of the
  game's UI composition files.
- **Combat.** Apex Grapple runs in V's own state machine and moves only V; partners see the
  flight through NightCoop's body sync, but not the hook and rope, which are local props.
  Stealth Fixes wraps `ScriptedPuppet.CanRagdoll`, which NightCoop wraps too, and calls it;
  its remote-car fix skips the game's attitude change only while your remote car hits a
  neutral NPC, after NightCoop's own guard. Silent Silencers replaces
  `PlayerPuppet.UpdateVisibility` and Stealth Finishers replaces
  `ScriptedPuppetPS.DetermineInteractionState`, neither in NightCoop's tables; Stealth
  Finishers kills through the takedown function NightCoop wraps to hand the NPC to the
  player doing it. Dual Wielding Fix changes perk records and wraps four functions of V's own
  state machine, none in NightCoop's tables; NightCoop keeps world slow motion off in a
  session, Kerenzikov's included. No crowd panic from devices wraps
  `Device.ResolveIllegalAction`, also not in the tables: no device panics a crowd, the
  host's included.
- **Crowds and scenes.** Crowd Voice Unlocked's wraps call the originals; its lines play on
  your game only. Sit Anywhere overrides the dialogue hub that NightCoop's votes use, but
  skips the game's function only while its own Sit or Stand choice is the one on screen.
  Immersive Rippers and Immersive Bartenders play vendor scenes, which NightCoop keeps
  personal to each player; partners see you seated through NightCoop's scene poses. Parking
  Spots Enhanced is a quest on Deceptious Quest Core, the host's in a session; its motel fix
  replaces one world sector, which no other mod of the set edits, with a copy from patch 2.5.
  Before removing these mods, save at least 100 m from a ripperdoc and Lizzie's, and 20 m from
  other bars, as their author advises.
- **The fixes of round 10.** Accidental fast travel bug fix wraps the world map's input
  handlers, not the fast-travel functions NightCoop wraps. It skips the game's hold handler
  only when a hold did not start on a fast-travel point, so every fast travel you mean still
  goes through NightCoop. Aerial Takedowns Fix changes the takedown that NightCoop passes on
  (a kill instead of a knock-out); its blood and head wounds show on one screen only.
  Cutscene Weapon Swapper patches the loaded scenes in memory for your own V: no scene or
  quest file changes, so the host's scenes stay the same for everyone. Deceptious Bug
  Fixes shares no file with the set's other mods but Deceptious Quest Core, by design.
- **Tooltips, the wanted HUD and scopes.** Better Armor Tooltip and Cyberware Screen
  Tooltip Fix each replace one function of the ripperdoc screen, which NightCoop does not
  hook. Dynamic Wanted Stars replaces how the wanted bar is drawn, not the police system
  that NightCoop shares from the host. Preem Scopes replaces only scope widgets and meshes,
  none of which another mod of the set changes.
- **The gameplay fixes of round 11** hook nothing in NightCoop's tables. Dash Fix replaces the
  dodge state's entry and drops the game's pull onto the target. Easier Controller Sprint and
  Melee Finisher Camera Fix change V's own state machine, which partners' bodies do not run,
  so partners see the result through NightCoop's body sync.
- **The quest fixes of round 11** replace or add quest phases and scenes and patch scenes as
  they load, and their Cyber Engine Tweaks parts move the quest cars they fix to set places.
  In a session those parts run in every game, on the quest facts that NightCoop shares from
  the host, so every partner needs the same files for the scenes and vote choices to match.
  Story Quest Fixes' bar fix in side quest sq031 instead removes the first person its area
  lists at that bar, which in a partner's game can be someone the host still sees; the script
  turns that one fix off. Quest Vehicle Motion Fixes checks each sector's
  node count before it deletes a node, so a sector that a later patch changed is skipped, not
  broken; one Phantom Liberty sector it replaces whole, and the Kerry scene and the air
  traffic sectors are copies from before 2.5.
- **The gameplay additions of round 12.** Traffic Lights Resolved wraps car functions that
  NightCoop does not hook. It calms the car behind a stopped V, in a session for the host only,
  whose game leads the traffic, and its longer view distances show on your own screen. Perks
  And Skills Fixes wraps six functions in NightCoop's tables: five call the original, and one
  skips it only while a Cripple Movement quickhack lands on your V during Unstoppable Force's
  overshield. Playable Roulette's tables are world edits every partner needs; the wheel, ball
  and chips are your own game's, so partners see you at the table but not your spins, and
  chips are your eddies, not saved: cash out before a save or a load. Its choice skips the
  game's dialogue-hub function only while it is alone on screen, as Sit Anywhere's does. Preem
  Mirrors' Lite file replaces mirror meshes and materials, on your own screen.
- **Night City Traffic Overhaul** has had no entry in Mod Settings since version 3. Its
  settings need Redscript Configuration Framework, which the set does not have, so every
  player has its defaults, among them the game's own vehicle security and no modded cars in
  traffic. The host leads the traffic, so keep the same version for every partner. Gang
  members in traffic now attack a player who aims at them, perhaps only when that player's
  game leads their car (read from its scripts, not tried in a session).
- **Apartment cats.** Each cat mod replaces its apartment's home scene, which spawns the cat,
  and the apartment's quest sector, which holds the bowls and boxes; no scripts. NightCoop
  keeps V's home scenes personal, so each game spawns and leads its own cat, and petting is
  your own. Partners see your V through NightCoop's scene poses, but a partner without the
  same cat mods sees no cat. Custom Cats replaces only each cat's look, which shows where it
  is installed. The files date from before patches 2.5 and 2.51 and hold 2.31's copies of
  those scenes and sectors, so try each apartment's bed, shower, wardrobe, mirror and stash
  once.
- **CPU Optimization (and its Plus edition) is left out.** It makes crowds spawn and
  despawn around V, while in co-op the host leads the crowd for every player, so NPCs
  would pop in and vanish near partners. The Plus edition also needs the Ultra Plus
  graphics mod. Its v3 is no different: each of its four files turns pedestrians off, lets
  crowds spawn in view (NightCoop keeps them from popping in where any player looks), and
  changes how police cars chase, which the host leads too.
- **Cyberware-EX and Immersive Third Person are left out for now**: each needs a small
  bridge first. Cyberware-EX replaces the function that starts focus-mode slow motion
  (NightCoop's "time and pause" table) and starts it while a Sandevistan runs, which in a
  session would slow the shared world. Immersive Third Person switches the camera from
  callbacks of player bodies, and partners' bodies are player bodies too, so a partner
  changing view would move yours. A bridge can skip both in a session, through NightCoop's
  SDK; none is shipped until it has been compiled and tried.
- **Equipment-EX NightCoop Compatibility Bridge is left out.** It replaces NightCoop's
  plugin (`red4ext/plugins/NightCoop/NightCoop.dll`) with a modified copy, and Equipment-EX's
  scripts with edited ones, so that each item goes into its Equipment-EX slot. Its page names
  NightCoop 0.2.1-beta and game 2.5, and its newest file (1.30) dates from 16 November: a copy
  of that NightCoop does not support game 2.51, and does not play with 0.2.3-beta (13
  December), which the script installs. Every player would need the same bridge, and NightCoop
  asks mods to ship only their own files. If you install it by hand, `check` reports
  NightCoop's plugin as changed, and the next run puts the official one back (the other is
  kept in the backup).
- **Quick Stash in co-op:** NightCoop brings a guest's own stash along into the host's world,
  and what is in it when you leave the session goes home with you. A car there belongs to the
  host's world, though, and Quick Stash fills any car you look at, so move items into a car
  only in your own game; the script reminds you of this.
- **Cyber Engine Tweaks mods** work with NightCoop. One that replaces a game function
  without calling the original can break parts of co-op; NightCoop names such conflicts
  in its log (`red4ext/logs/nightcoop-*.log`). Cyber Engine Tweaks asks on its first start
  which key opens its overlay, unless one is set; the script sets one ([Settings for co-op](#settings-for-co-op)).

### Both sets

- **Matched to your game patch:** the pairings for the GitHub releases come from each
  project's README and release notes, and from the game version their DLLs are built for.
  Those archives are checked against SHA-256 values pinned in the script. On a game patch
  the script does not know yet, what is installed is left as it is.
- **Shared frameworks** (redscript, ArchiveXL, TweakXL) are installed once.
- **Copies you installed yourself:** a framework copy that is newer and built for the same
  patch is kept. Any other copy is replaced, and backed up like every file the script
  replaces. redscript and Audioware have no readable version, so they are always the
  paired build.
- **Removing them:** `--without-flight` removes Let There Be Flight, and `--without-mods`
  removes the mods of the set, those inside Cyber Engine Tweaks' folder too. The
  frameworks stay, Native Settings UI among them, because many other mods need them.
  `uninstall` removes everything the script installed and puts back the game files it
  replaced: the game's script compiler, which redscript replaces, and the input files
  Input Loader changes.
- **`check`** lists each set with its versions, any mod still to download, and what was made
  for an older game patch.

### Downloads through the Nexus Mods API

With a Nexus Mods **Premium** account, the script downloads the Nexus mods of your sets
itself:

1. Copy your Personal API Key from your
   [Nexus Mods API keys page](https://next.nexusmods.com/settings/api-keys).
2. Run `nightcoop-install --save-nexus-key --with-mods` (with the sets you want) and paste
   the key when asked. It is not shown, and it is kept in
   `~/.config/nightcoop-linux/nexus-api-key`, readable by you alone. Later runs use it
   without asking.

Each run with the key then:

- **Picks the same files** as from your downloads, by the same rules, among each mod's
  current files on Nexus Mods (main, update, optional and miscellaneous files, not old
  versions or archived ones). Nexus Mods is asked for the file lists of the mods in your
  sets; later runs ask again only about mods whose files changed since (one request names
  them), so a run with nothing new makes two requests.
- **Downloads only what you do not have**, in your downloads or in the script's cache,
  into `~/.cache/nightcoop-linux` (the whole mod set is over 5 GB, so not into `/tmp`,
  which is often held in memory), and installs a file only after checking it: its size
  against the one Nexus Mods lists, then its SHA-256 against the one Nexus Mods recorded for
  that file's upload, in its virus scan. For an upload with no recorded SHA-256, its MD5
  checksum is looked up on Nexus Mods instead, and must name that mod and file. That lookup is
  the fallback because its index lags behind new uploads and lacks a few old ones (the Skyline
  R34's), and in November 2026 it failed for a time with errors 500 and 525 while Nexus Mods
  had trouble; a file it cannot check then is named, to be fetched by the next run. An
  error 5xx is Nexus Mods' own: run the script again later. File lists cached by an older
  version of the script are fetched again once, to get those SHA-256 values. Download links
  must point to Nexus Mods' own servers.
- **Keeps the mods up to date:** a new release on Nexus Mods comes in with the next run.
  To stay on what you have, add `--no-nexus-api`.

| When | What happens |
| --- | --- |
| The account is not Premium | Nexus Mods gives others no download links through its API. Nothing is downloaded; the list of what to download links each exact file (`…?tab=files&file_id=…`). |
| The key is rejected, the hourly limit is reached, or Nexus Mods does not answer | A warning; what is missing is listed to download by hand, as without a key. |
| A download is not the file Nexus Mods lists | It is not installed or kept; an installed copy stays, unless it was made for an older game patch. |
| `--dry-run` | It lists what a real run would download, with the total size, and downloads nothing. |

**The key** opens your account to anyone who has it, so the script guards it:

- It reads the key from `--nexus-key-file FILE`, from `NEXUS_API_KEY`, or from
  `~/.config/nightcoop-linux/nexus-api-key`, in that order, and warns when that file can
  be read by other users (`chmod 600` it).
- It sends the key only to `api.nexusmods.com`, in a request header. It never puts the
  key on a command line, where other users could see it, nor prints it or writes it
  anywhere but that file, and it keeps `NEXUS_API_KEY` from what it starts, Steam and the
  game included.
- To stop using it, delete the file (`uninstall` leaves it), or revoke the key on the API
  keys page.

The script names itself to the API as `nightcoop-linux` with its version. A first run
of the whole mod set makes about 480 requests, of the 2,000 an hour Nexus Mods allows.
Nexus Mods' [API Acceptable Use Policy](https://help.nexusmods.com/article/114-api-acceptable-use-policy)
tolerates personal API keys in tools for personal use or testing, and asks tools for a
wider audience to register with it, which also lets their users sign in through Nexus Mods
instead of pasting a key. This script is not registered.

## Settings for co-op

On every install and update the script sets the options below, so that partners play with the
same values and no mod key clashes with NightCoop's. Your other settings stay as they are, and
`restore` and `uninstall` put the files back as they were. An option changed in game lasts until
the script's next run.

| Mod | Option | Value | Why |
| --- | --- | --- | --- |
| Loot Icons Extension | Opacity while aiming and while scanning | 100 (default 0 while aiming, 100 while scanning) | Its aiming and scanning checks also run for partners' bodies, so a partner aiming hid your loot icons |
| Immersive Audio Distance | Quest Dialogue | 200%, close to the game's own (default 100%) | Story lines reach partners standing further from the speaker |
| Drive an Aerial Vehicle | Appearance key | 9 (default 5) | NightCoop's quickhack wheel uses 1 to 8 |
| Cyber Engine Tweaks | Overlay key | `` ` `` (tilde), only when none is set | Spares its first-launch prompt; neither NightCoop nor a mod of the sets uses it. A key you chose stays |
| Always First Equip | Its two keys | F11 and Insert (default F2 and F3) | NightCoop's F-key quickhack set uses F1 to F4 |
| Unified Mod Settings | Keybindings overview key (`ums_config.json`) | None (default F11) | Always First Equip uses F11; the overview still opens from Unified Mod Settings' menu |
| Apex Grapple | Pull people to V, grab people and pull motorcycles to V, in its five profiles | Off (the defaults) | Each would act only on your copy of an NPC a partner leads |
| Silent Silencers and Throwing Knives | Its cover debuff after a hit, with or without a kill | Off (default on without a kill) | It goes to the V of the game that leads the NPC hit, which may be a partner's |
| Silent Silencers and Throwing Knives | Stealthy silenced shots and knives, their minimum distances, the detection chances and delay | Its defaults, pinned | The game that leads an NPC decides whether it heard you |
| Sit Anywhere | Hide UI while sitting | Off (default on) | Hiding it sets V's scene tier to 3, which NightCoop reads as a scene holding V |
| Story Quest Fixes | Its bar fix in side quest sq031 | Off (default on) | On the quest fact that NightCoop shares from the host, each game removes the first person its bar area lists, so on a partner's screen it can remove someone the host still sees. The person standing in another at that bar stays, for everyone |
| FPP Speedometer | Toggle key | Left out | It is O, the flight key of Let There Be Flight (`--with-flight`) |
| Vehicle Core | Roof key (for the Ferrari 458 Spider WBK) | Home (default O) | O is the flight key of Let There Be Flight (`--with-flight`) |

The values of Mod Settings' mods are in `red4ext/plugins/mod_settings/user.ini`. NightCoop's keys
(PageUp, PageDown and End held, T held when downed, F held, Enter and the arrows in votes, 1 to 8 on
the quickhack wheel, or F1 to F4, F6 to F8 and F10 when its F-key set is chosen, P, G and Delete in
photo mode) clash with no other key of the sets; the mods' own hotkeys in Cyber Engine Tweaks start
unbound. Silent Silencers' settings are in its folder's `settings.json`, Sit Anywhere's in
`config/config.json`.

Before 3.9.0 the script also set Apex Grapple's arm implant to none, as the launcher it lent
left the character creator's nails floating where V's hand was; its 1.1.9 keeps them on the hand,
so the script no longer sets it. An earlier install keeps none until you choose another in Mod
Settings.

## Other mods are cleared

Every partner in a session should run the same mods, so an install leaves only NightCoop
and the script's sets in the game folder. Every other mod goes, whoever installed it:

- the folders of mods: `archive/pc/mod`, `mods` (REDmod), `r6/scripts`, `r6/tweaks`,
  `r6/audioware`, `r6/input`, `r6/config/redsUserHints`, `r6/config/cybercmd`,
  `r6/cache/modded`, `red4ext` and `bin/x64/plugins` (Cyber Engine Tweaks and its mods);
- the loaders in `bin/x64`: `version.dll`, `global.ini`, `dinput8.dll`, `powrprof.dll`,
  `d3d11.dll`, `dxgi.dll` (ReShade among them) and `*.asi` files. The game's own DLLs there
  stay.

What stays: NightCoop with your `servers.txt`, `hub.txt` and logs, RED4ext with its logs
and `config.ini`, and the script's sets, with everything their mods write while you play
(the settings of Mod Settings, the databases of the Cyber Engine Tweaks mods, Cyber
Engine Tweaks' own settings and key bindings).

The folders of the sets' own mods under `r6/scripts` and `r6/tweaks` keep only what these
mods ship. Any other file in them goes too, since a script of an older release, copied in by
hand, can stop every script mod (Vehicle Core 1's beside Vehicle Core 2, for example). What
the mods write while you play is in other folders, and Night City Traffic Overhaul's two
files for your own cars stay.

NightCoop's co-op port of Let There Be Flight (`r6/scripts/NightCoopFlight`) is always left
out, and a copy already there is removed, with `--keep-other-mods` too. It does not compile
beside Let There Be Flight 0.4, the first for game 2.51, and one script that does not compile
stops every script mod, NightCoop's scripts included. For the same reason, installing the set's
Vehicle Core 2 always removes the scripts that a Vehicle Core 1 left in its folder: both define
the same classes.

With `--redmod`, the REDmod mods you put in `mods/` stay, with their deployed cache.

What goes is moved into that install's backup and listed in the plan before you confirm:
`restore` and `uninstall` bring it back. Add `--keep-other-mods` to leave other mods
where they are; NightCoop's guides explain what a partner without one of them sees. The
script then warns about frameworks installed by hand for an older game patch, which can end
the game while it starts, and about Garage 1 (`r6/scripts/GarageCore`) beside the set's
Vehicle Core 2, which stops every script mod.

## Updating and undoing

- **New NightCoop build:** run the script again (`update` is another name for
  `install`). It asks nightcoop.net for the latest build for your game patch and
  compares it with the game folder, file by file:
  - When everything matches, it says so and changes nothing.
  - Otherwise it backs up and replaces only the files that differ. As NightCoop's own
    guide asks, files of the old build that the new one no longer has are removed from
    `red4ext/plugins/NightCoop`, while your `servers.txt`, `hub.txt` and `logs` stay.
  - The saves are not copied on an update; add `--backup-saves` for a fresh copy.
    `--force` reinstalls every file.
  - A NightCoop you installed by hand is recognised when its files match the latest
    build, and recorded instead of replaced.
  - The archive is kept in `~/.cache/nightcoop-linux`, so a rerun does not download it
    again.

  `check` shows the installed build and whether the site has a newer one. Everyone in a
  session needs the same game patch, 2.51, and a build with the same protocol number (236 for
  0.2.3-beta, which does not play with earlier builds), so when one player updates, the
  others run the script again too.
- **Mods made for an older game patch:** the next run replaces the frameworks among them and
  takes the Nexus mods out, into the backup, until you download their new files; your
  settings in them stay, and with a Premium account's API key the same run downloads the
  files. When a framework for your patch cannot be downloaded, the run stops before it
  changes anything. `check` names what was made for an older patch (see
  [Other mods](#other-mods)).
- **An install that was cut off** (a full drive, a power cut): run the script again. It goes on
  from there and finishes what was left to do; `check` says when that is needed. To undo what
  it had done instead, run `restore`, once for each run that was cut off (it says when there is
  another). The script has your drive write out the backup before it changes the game folder, so
  that a power cut leaves the backup whole; at the end of a large install this can take some
  minutes on a slow card.
- **Undo the last update:** run `restore`. When this or `uninstall` brings back copies made
  for an older game patch, which can end the game while it starts, the script names them and
  says what to do before you play.
- **Your mods' settings go back with an install that is undone.** `restore` and `uninstall`
  first copy them, as they are, into the `settings` folder of the newest backup, and name that
  folder when they changed or removed any. To have them back, copy what is in it into the game
  folder once the mods are installed again.
- **Remove NightCoop completely:** run `uninstall`. This restores the game folder
  exactly, the other mods an install cleared included, and puts back the prefix runtime
  and registry. Files that the game and the mods created since (logs, or a file a mod
  keeps its data in) stay, and the script names the folders it left for them. Steam's
  launch options and Proton choice are left as they are; change them under Properties if
  you wish (the line from before the first install is in its backup folder,
  `launch-options.txt`). Saves are never touched.
- Backups made by the earlier Bazzite script (`~/nightcoop-backup-*`) can still be
  restored.

## Troubleshooting

Start with `check`.

- **No Co-op entry and an empty RED4ext log** (`red4ext/logs/red4ext-*.log`). RED4ext
  stopped before it could write, which is the runtime problem. Run the script again; if
  the runtime still shows as too old, `check` prints a protontricks command for your
  system.
- **"To use this version of RED4ext, ensure your game is updated to patch …"** in the
  RED4ext log. The game is older than the RED4ext in its folder needs. Update the game in
  Steam, then run the script again: it refuses a game older than patch 2.51, and picks the
  RED4ext that matches.
- **Steam shows the game as running for a moment, and nothing starts.** A wrapper in the
  launch options failed, often `game-performance` or `mangohud` where they are missing.
  `check` names the one that cannot run; rerun the script with Steam closed to take
  `game-performance` out, or add `--no-mangohud`.
- **After a game patch.** Rerun the script before you start the game; it picks the NightCoop
  build and RED4ext for the new patch. While NightCoop lists no build for that patch, the
  script stops before changing anything. If the patch is newer than the script knows, it uses
  the RED4ext that NightCoop bundles, and leaves the mod sets as they are; a newer release of
  the script may have builds for them.
- **"Failed to find the address for the hash … provided by the plugin", and the game closes.**
  A framework or mod made for another game patch is in the game folder. `check` names those of
  an older patch that the script installed; run the script again, which replaces them or takes
  them out. With `--keep-other-mods`, a copy you installed by hand stays: update or delete it.
  After a patch newer than the script knows, `check` says so and a rerun leaves them in place:
  run `uninstall` until a newer release of the script is out. It keeps a copy of your mods'
  settings (see [Updating and undoing](#updating-and-undoing)).
- **No script mod works, NightCoop's scripts included**, and a window titled "Compilation
  error" says "The game will start but no scripts will take effect." One script that does not
  compile stops all of them; the window and `r6/logs/redscript_rCURRENT.log` name the mod. If
  it is `NightCoopFlight`, that is NightCoop's co-op port of Let There Be Flight, which does
  not compile beside Let There Be Flight 0.4. The script always leaves it out, but a NightCoop
  archive unpacked by hand brings it back: delete `r6/scripts/NightCoopFlight`, or run the
  script again. A partner who installs NightCoop by hand and uses Let There Be Flight 0.4 must
  delete that folder too.
- **A mod of the set is not installed.** `check` lists it as missing. Download it from the
  page the script prints, keeping Nexus's file name, and run the script again. A mod that was
  taken out as made for an older game patch comes back the same way.
- **A download from GitHub fails** (GitHub answers 504 for redscript's releases at
  times, while a browser gets the file). A framework of an earlier run that works with your
  patch stays. One that is not installed yet is left out, with the mods that need it, and the
  run lists its link. When the installed one was made for an older patch, which can end the
  game while it starts, the run stops before it changes anything and lists the link. Download
  the file in a browser into your Downloads folder (or the `--mods-from` folder), keeping its
  name, and run the script again. It takes the file only when its SHA-256 matches the one the
  script pins, and keeps a copy in `~/.cache/nightcoop-linux` for later runs. With
  `--no-github-downloads` the script does not try GitHub at all and takes these files from
  that folder only. RED4ext's archive works the same way. When it cannot be had, an installed
  RED4ext that supports your game stays, and with none of the sets the script uses the build
  that NightCoop bundles for your patch; otherwise the run stops.
- **"No space left on device" or "not enough space …".** The script stops before it changes
  anything when it finds too little room:
  - to unpack the mods: this takes about 6 GB with both sets while it runs, in
    `~/.cache/nightcoop-linux/tmp`, which is removed at the end. Free some space on that
    drive, or point the script at a folder on a bigger one:
    `NIGHTCOOP_TMPDIR=/path/to/folder ./nightcoop-install.sh` (or `nightcoop-install`);
  - for the new files in the game folder, up to 6 GB more with both sets;
  - for the backup of what they replace, in `~/.local/share/nightcoop-linux/backups`.

  When a drive fills up while the files are copied, free some space and run the script again.
- **"Nexus Mods does not accept the API key (401)".** The key was revoked or mistyped:
  make a new one on the [API keys page](https://next.nexusmods.com/settings/api-keys) and
  run the script with `--save-nexus-key`.
- **Logs for a bug report.** NightCoop writes `red4ext/logs/nightcoop-*.log`, and crash
  and hang logs go to `red4ext/plugins/NightCoop/logs`. For Proton's own log, add
  `PROTON_LOG=1` to the launch options; it is written to `~/steam-1091500.log`.
- **Game library on an NTFS or exFAT drive.** This is common on dual-boot systems, and
  Proton prefixes misbehave there. The script warns about it; move the game to an ext4
  or btrfs library.
- **`vm.max_map_count` warning.** Cyberpunk 2077 needs at least 1048576. SteamOS,
  CachyOS and current Arch set this by default; `check` prints the fix if yours does not.
- **A deleted prefix** (`steamapps/compatdata/1091500`, sometimes removed to fix other
  problems) is recreated on the next launch with Steam's 2019 runtime. Run the script
  again.
- **"Verify integrity of game files"** does not remove the mod.
- **"NightCoop has no build for game … yet"** (or `check`: "NO BUILD for game … yet"). The
  game was patched before NightCoop. On a game version that NightCoop has not analysed, its
  plugin loads but turns co-op off, and the main menu has no Co-op entry, so the script stops
  before changing anything. Once nightcoop.net lists a build for the patch, run the script
  again, and it takes that build.
- **In cutscenes, people clip, jump or vanish on a partner's screen.**
  - **One voice-over language for everyone.** NightCoop times each cutscene's lines to the
    voice-over, so with different languages the scenes drift apart; NightCoop reports
    "Voice-over differs".
  - **NightCoop's own scene handling.** In a guest's game, NightCoop swaps a scene's people
    between that game's own actors and copies of the host's, and removes a guest's own copy
    of a person the host's game also shows. NightCoop's beta page lists this as a known issue
    (an NPC on a guest's screen jerks, or stands in a T-pose for a second). 0.2.2-beta's
    notes say people stay in sync better, with fewer doubles and less vanishing and popping
    in; 0.2.3-beta's say NPCs teleport and get stuck at walls less often, and story
    characters are each player's own in a conversation, so they jump between poses less
    often. Report scenes where it still happens to NightCoop, with where and when.
  - **Crowd Seat Overlap Fix** made seated people and stall vendors vanish on partners'
    screens. It left the set after round 14, and an update removes it.
  - **Story Quest Fixes' bar fix in side quest sq031** removed the first person its area
    listed at that bar in each game, which on a partner's screen could be someone the host
    still saw. The script turns that fix off.

## How this was verified

The game itself cannot run where the installer is tested, so a stand-in `Cyberpunk2077.exe`
takes its place. It carries the real one's file version for 2.51 and its imports, enough for
RED4ext to start as it does in the game.

**Under real Proton.** On CachyOS with its `proton-cachyos-native` 11.0, the live NightCoop
0.2.3-beta archive for 2.51, RED4ext 1.32.3 and Microsoft's VC++ 2019, 2022 and v14 installers:

| Situation | Result under Proton |
| --- | --- |
| Mod files only, no override | Wine loads its own `winmm.dll`; RED4ext never starts |
| Registry override (Steam open) or launch options | RED4ext's loader runs and RED4ext starts |
| Steam's first-launch 2019 runtime (14.29) | "RED4ext (error 998)", empty log: the reported symptom |
| After the script installs 14.52 (or 14.44) | RED4ext starts |
| VS 2019 installer run again after the fix | 14.52 stays, and RED4ext starts |

The full install ran there online as a normal user, for game 2.51, with Let There Be Flight. A
launch through Proton afterwards started RED4ext both with and without the launch options.
Adding the mod set then installed its frameworks, gave Cyber Engine Tweaks' loader its
override and listed the Nexus downloads, and a rerun changed nothing.

**The whole set, from the real files.** Both sets and Let There Be Flight were installed for
game 2.51 with NightCoop, RED4ext and the frameworks from their sites, and the 256 current
files of 233 Nexus mods from a folder of downloads. The install finished without an error, a
rerun found nothing to do, and `uninstall` gave the game folder back byte for byte.

**The way from 2.5.** The mod set for 2.5, installed from its real files with version 3.9.0 of
the script, was moved to 2.51 in two steps. With the old downloads alone, the run replaced the
frameworks, took out Let There Be Flight, the mods made for 2.5 and those that need them, and
the scripts that stayed still compiled. With the new downloads, the folder ended up with the
same files as a new install. `uninstall` then undid all three runs, byte for byte.

**The installed folder as a whole.** The new install's files were then read as data:

- **Scripts.** Its 541 redscript files compile with redscript 0.5.32, without a message,
  against the declarations of 2.51's game scripts, taken from a public dump of them. No mod
  replaces a function in NightCoop's tables, and 37 of the set's 45 wrappers of those functions
  always call the original. The other eight:
  - Looting QoL draws the loot window with its own copy of the game's function;
  - Loot Icons Extension draws its own loot pins, and Let There Be Flight (two wrappers) its
    landing pads;
  - Mod Settings handles Back on its own page;
  - Filter Saves skips a save it already lists, Stealth Fixes your remote-controlled car
    hitting a neutral NPC, and Perks And Skills Fixes a Cripple Movement quickhack that lands
    on your V during Unstoppable Force's overshield.

  NightCoop's guard runs before every wrapper, and it takes over no call inside these
  functions, so it still sees each of these cases. Where two mods wrap the same function, each
  calls the original or acts only on cases the other leaves alone.
- **Cyber Engine Tweaks mods.** Three override the function that activates a dialogue choice,
  which NightCoop wraps too: Drive an Aerial Vehicle's always calls the original, and Sit
  Anywhere's and Playable Roulette's skip it only while their own choice is the only one on
  screen.
- **Data.** Where two mods ship the same game file (27 files), the copy meant to win loads
  first: Story Quest Fixes' scene over Immersive Bartenders', Custom Cats' looks, the Rocket
  Bunny kit's parts of the GR Yaris, and the mods built on Deceptious Quest Core over its own
  copies of their quests. No two mods change the same object of a world sector. Three record
  properties are set by two mods: the look of two vehicles, where Vehicle Destruction Mesh Fix
  is made to follow Night City Traffic Overhaul, and a car maker's icon.
- **Settings and keys.** Every setting the script writes for co-op was in place after the
  install. Where a key belongs to two mods, or to a mod and NightCoop, each uses it in a
  different place: NightCoop's 1 to 8 only while the quickhack wheel is open and its G only in
  photo mode, Drive an Aerial Vehicle's only around its own vehicle, Let There Be Flight's
  only in flight, Mark To Sell's only in menus. Always First Equip's F2 and F3, two of
  NightCoop's quickhack keys, are moved to F11 and Insert.

**Not covered:**

- the real game on real hardware, with a GPU and the main menu, and a session with two
  players;
- a compile in the game: the scripts were compiled against the declarations of its scripts,
  not against the game's own script file, and they were never run;
- one run that downloads the set for 2.51 through the Nexus Mods API. The script's steps were
  run on it one by one: the file lists, the choice of each file, the links and the checks of
  the downloads.

**Worth a look in a two-player session**, where the checks above could not decide:

- Immersive First Person when a partner joins or leaves. It binds to the newest player
  body, a partner's included, and returns to your V on its next update, so your camera
  may hitch or its height reset for a moment.
- Always First Equip's F11 and Insert, and FPP Speedometer, with a partner near you. Both
  set themselves up on every player body, partners' included, and should change nothing
  on a partner's.
- The stash, and Quick Stash, as host and as guest. Equipment-EX gives stashes their own
  start-up, which leaves out the game's set-up for devices, with or without NightCoop.
- Let There Be Flight (`--with-flight`), which NightCoop does not know of without its port:
  partners should see your car glide on its wheels, and it may drop when another car touches
  it.
- Night City Traffic Overhaul's gang members, who answer a gun aimed at them, perhaps only
  yours when your game leads their car.
- The Afterlife's vending machine, the Heavy Hearts VIP door and the radio in the RVC00N
  Dumpster. Their three mods each add the device to the city's device list under the same
  empty reference, and only the game shows whether all three work.

If you try it, a report of `check` output with the result is welcome.

## Packaging

`packaging/arch/PKGBUILD` builds `nightcoop-linux-git`, which installs the
`nightcoop-install` command. Its `check()` runs only the quick part of the test suite
(`tests/run-tests.sh --quick`, the helpers' tests, a few seconds), so that building the
package takes well under a minute; the whole suite takes most of an hour and runs in CI on
pull requests into `main`. `.SRCINFO` is kept next to it for the AUR; regenerate it with
`makepkg --printsrcinfo > .SRCINFO` after changing the PKGBUILD.

## Development

`tests/run-tests.sh` runs the installer end to end against a synthetic Steam
installation, in most of an hour; `tests/run-tests.sh --quick` runs only the helpers' tests,
without the installs, in a few seconds. The suite covers:

- SD-card and Flatpak libraries;
- `proton-cachyos` and the `--proton` choices;
- Steam open while installing;
- game patch 2.51, the older 2.5 and 2.31 (refused) and a newer one that no NightCoop build
  lists: stopped before anything changes, and named by `check`; with `--nightcoop-zip` the run
  goes on, with the RED4ext that archive bundles, and leaves the add-on sets as they are;
- the pinned RED4ext in place of the build NightCoop bundles, kept for later runs; and when
  GitHub does not answer: a copy from the browser (a broken one passed over), the installed
  one, or without add-ons the bundled build;
- the file rules for a patch that a newer one replaced (2.5 beside 2.51, for the next time):
  no upload made after the newer patch came out, unless the rule names the patch's own file,
  and a file the author moved to the old files still taken;
- the way from the mod set for 2.5 to 2.51:
  - `check` naming what was made for the older patch;
  - the run stopping, with nothing changed, when a framework's release for 2.51 cannot be had;
  - the frameworks replaced, Let There Be Flight 0.3 and NightCoop's port of it taken out;
  - mods made for 2.5, and those that need them, taken out until their new files are there,
    then back with the player's settings, those in Mod Settings' file included; also one whose
    files for both patches have the same version;
  - all of them moved over in one run, with the new files downloaded before it or by a Premium
    account's key, and what the other mods write kept, also after the script for 2.5 was run
    once more on 2.51; a new file that was cut off named, its page in the list;
  - GEAR kept without its download, with the line ArchiveXL 1.29 needs;
  - `restore` warning that the backup does not go with 2.51;
  - `--without-mods` on the way: the frameworks' releases for 2.51, Vehicle Core 1 taken out,
    or kept with `--keep-other-mods`;
- Cyber Engine Tweaks;
- the launch options' wrappers, with stand-ins for their programs:
  - `game-performance` added on CachyOS, and taken out where it cannot run (SteamOS,
    Flatpak Steam, no power-profile tool it supports), with `--no-game-performance`
    remembered;
  - `--mangohud` and `--no-mangohud`, refused on SteamOS, taken out where MangoHud cannot
    run, and with Flatpak Steam only when the extension for Steam's runtime is installed;
  - `--redmod`: `-modded` only when asked, remembered, and taken out by `--no-redmod`; an
    earlier `-modded` dropped with a note; REDmod mods in `mods/` named; the REDmod DLC
    and the deploy;
- a hand-copied old NightCoop build;
- installs that are cut off:
  - a drive that is full while the backup is made (nothing changes, no half a backup stays), or
    while the files are copied or a download goes into the cache; a file left half copied by a
    power cut;
  - the backup, its manifest, the game folder and the record written out to the drives in that
    order;
  - the next run going on from there, also with `--keep-other-mods`, and `check` naming it;
  - a set that was cut off and is then removed: its frameworks left whole, those installed by
    hand before it included; an earlier release's install, which left no note of its sets;
  - `restore` and `uninstall` after one, and a backup without its manifest refused;
  - too little room on the drive of the game folder or of the backups found before anything
    changes;
- updates in place: nothing changed when current, only differing files replaced, saves
  copied once, `--force` and `--backup-saves`;
- the flight set:
  - paired with the game patch, without NightCoop's port of it, and left as it is on an
    unknown patch;
  - a newer copy for the same patch installed by hand kept; a 0.3 release, which ends game
    2.51, and the port named by `check`, and replaced or taken out by the next run;
  - `--without-flight` removing only Let There Be Flight;
  - the mod set without it;
  - an archive with the wrong SHA-256 refused;
- the mod set:
  - the frameworks from GitHub, Cyber Engine Tweaks' override from the first run;
  - the Nexus files under both of Nexus's names, as the browser saves them, found in the
    Downloads folder (a localised one too) and installed from the script's own copy once
    they are deleted;
  - the file to take of a mod with several (Cyber Drift's Light file, A.G.I.S.'s main
    file, No Intro Videos' archive file, the Zenitex outfits' main files), two files of one
    mod as two components (Vehicle Pack - Basic's car packs), an update file only on top of
    its main file (the Quadra Turbo-Z's hotfix), and downloads older than the patch needs
    passed over;
  - files the mods write while playing kept, and replaced only by a release that changes
    them;
  - a missing requirement leaving a mod out, and missing downloads listed;
  - an archive wrapped in a folder, and a damaged one or one without game folders passed
    over for a copy that works;
  - `--without-mods` removing only the mods, those inside Cyber Engine Tweaks' folder
    too, while the flight set keeps the frameworks it shares;
  - the mods added in 3.4.0 (six cars, the clothes of three stores, Impact FX, Immersive
    Audio Distance) from archives with the real downloads' names and entries, as read from
    Nexus: each mod's file rule against its other files, folders that wrap an archive,
    read-me files and code lists left out, a missing requirement holding its store back, and
    the photo-mode clothes passed over;
  - mods that an earlier version installed and the set no longer has, removed on the next
    run, by name;
- Zenitex's military gear, Nola Dreamer's boutique and the hairstyles, with the
  files each rule passes over (Preem Hair's 4K file, Garment Support and Alt. Colors files,
  single hairs beside an all-in-one file, old replacer versions, raem's other stores), and
  the Zenitex pieces that need Phantom Liberty left out, with the reason, where it is missing;
- Equipment-EX: only with `--with-equipment-ex`, alone or with the mod set, and removed
  again with `--without-equipment-ex`; raem's jewellery only with both;
- what the mods need: Zenitex Core Dependency for the Zenitex outfits (not its colour sets),
  The Community Palette Project for the jewellery (a bare `.archive` installed into
  `archive/pc/mod`, and bare files in two folders passed over), Phantom Liberty for Iconic
  Shops; Immersive First Person with its Height file (not its file for Immersive Third
  Person), Katana Pack 2's file with every blade, Browser Extension's framework file and
  Curbside;
- downloads through the Nexus Mods API, from a stand-in API that lists every fixture
  download, decoys included:
  - with a Premium account's key, the whole of both sets downloaded, checked and
    installed, by the same file rules (not an archived release, an old version or a file a
    rule passes over), and nothing downloaded again on a rerun, which fetches no file
    list; a dry run that only lists what it would download;
  - a new release downloaded by the next run, which fetches that mod's file list alone;
  - downloads changed in one byte (MD5), cut short (size) or linked outside Nexus Mods'
    servers refused, neither installed nor kept; a file Nexus Mods' MD5 index lacks taken by
    the SHA-256 of its upload, and refused with another; a file with its upload's SHA-256
    taken while the MD5 lookup answers 525, and one without it named as unchecked, the fault
    Nexus Mods'; a file list cached without the SHA-256 values fetched again;
  - an account without Premium: nothing downloaded, each file linked;
  - the key from `NEXUS_API_KEY`, `--nexus-key-file` or the key file (with a warning when
    others can read it), `--no-nexus-api`, a file without a key, an API that does not
    answer, and the key found nowhere but in its file afterwards;
- the mods of round 7 by their newest files (the clubs' and the Afterlife's builds for 2.5
  over their 2.31 builds, Remastered, No Bouncers and Doors files; Night City Traffic
  Overhaul's file for 2.51 over those for 2.31 and 2.5; Loot Icons Extension's one file of
  1.67 over the Light and full files of 1.60; Prestige Glasses 2.0.1 over 1.11; no ArchV4,
  spoiler or no-highlights patch), Unified Mod Settings' keybindings overview key unset, FPP
  Speedometer without its toggle file, their co-op notes, and those needing Phantom Liberty
  left out without it;
- the mods of round 10 by their real file names and entries, over the files their rules pass
  over (the aerial takedowns' Non Lethal and Bare Hands Bloodless files, Preem Scopes' FOMOD,
  compatibility, Binoculars with Frame and No Scope Crosshairs files, Corpo Plaza's Colour
  Variants, Custom Cats' 4k replacer and variants); their notes; the Non Lethal file alone
  named as not installed; the Dogtown cat left out without Phantom Liberty;
- the mods of round 11 by their real file names and entries, over the releases before 2.5 of
  Dash Fix and Easier Controller Sprint, which are named as too old when they are the only
  ones; their notes, Pepe's scene with Immersive Bartenders among them;
- the mods of round 12 by their real file names and entries, each of the 29 components by its
  own file over every other current file of its mod (no file of those installed), the
  GT-R's sound file, the Quadra's hotfix and the Countach's update over their main files,
  the Dedka, Nova Traffic and Appearance Menu Mod files left out, the Ferrari's roof key
  moved to Home, and their notes;
- the mods of round 13 by their real file names and entries, one of them with a quote in
  its name: each of the 7 components by its own file, not the Huracan's Disable Mirrors
  and Custom Audio files or the Zenitex patch's main file, the Comfy Boots texture left out
  without Comfy Boots, the line added to GEAR's file for ArchiveXL, and GEAR's note;
- the mods of round 14 by their real file names and entries, four of them from rar archives:
  each of the 28 components by its own file over its mod's other current files (the Removed
  grace, the Limited HUD bars, the driver-loot file, the Camaro's Extras, the CET stamina
  file, the Sandevistan files that do not compile), the Dakar's copy of Vehicle Manufacturer
  Fix's script left out, Crowd Seat Overlap Fix left out though downloaded, and their notes;
- mods the script did not install cleared on install into the backup, put back by uninstall,
  and left alone with `--keep-other-mods` (with a warning of those that do not go with 2.51),
  but for a Vehicle Core 1's scripts beside the set's Vehicle Core 2, while the script's own
  mods keep what they write; `uninstall` naming a framework it puts back that does not go with
  2.51; of an older copy of a mod of the set, only the settings kept;
- a file left in the folder of an installed mod's scripts or tweaks moved to the backup, but
  not the two files of Night City Traffic Overhaul that are the player's;
- a GitHub download that fails, and the copy downloaded in a browser taken from Downloads;
- a 7z whose folders are read-only, unpacked as a normal user would: the file the script
  leaves out of it, and a link in it, stay out, and no temporary folder is left behind;
- the working folder in `~/.cache/nightcoop-linux/tmp`, not `/tmp`, removed at the end, or
  in `NIGHTCOOP_TMPDIR`; a run stopped, with the game folder unchanged, when it has too
  little room; staging that links the mods' files instead of copying them;
- the settings for co-op: written into the player's Mod Settings and Cyber Engine Tweaks
  files with their other values kept, put back on the next run, an overlay key the player
  chose kept, a rerun with nothing to do, and uninstall restoring the player's own files, with
  a copy of the settings as they were until then;
- the mods of round 9 by their real file names and entries, over the files their rules pass
  over (Updo's single styles, Makeup Enhancer's 64x64 file, Beautiful Makeup's newer file of
  the same name, the EKT makeup, No Load Popups, Purify's vanilla-aberration file, Apex
  Grapple's 1.0.7 and 2.31 files, Crowd Voice Unlocked's newer No Lip Sync and (2.31) files,
  Dual Wielding Fix's file for 2.5, the CET crowd patch, the parking spots' alt file, the
  240SX's older release); Updo's bare files placed in `archive/pc/mod`; Always First Equip's
  keys moved in both its files; Apex Grapple's, Silent Silencers' and Sit Anywhere's
  settings written, put back on the next run with the player's other choices kept; the
  notes; and a mod whose requirement is missing left out with the reason;
- the fixtures' add-on table matching the installer's, so that a change to one shows;
- install, update, restore and uninstall back to a byte-identical game folder.

`tests/mkfixtures.py` generates the PE files, archives (shaped like nightcoop.net's, the
mods' GitHub releases and Nexus Mods' downloads), the stand-in Nexus Mods API (its answers
as files) and a stand-in Proton, so the suite needs neither Steam, Wine nor network access.

CI runs the suite in Arch Linux, CachyOS and SteamOS (holo) containers and on Ubuntu. It
also builds the PKGBUILD with `makepkg`, checks it with `namcap`, and runs shellcheck. It runs
on pull requests into `main` only, not on every push; a new push to the pull request
cancels the run it replaces. It can also be started by hand from the Actions tab.

[`sandbox/`](sandbox) recreates the verification environments as Docker Compose services:

- the test suite on Arch, CachyOS and SteamOS 3.9 built from Valve's repositories;
- the PKGBUILD;
- the real-Proton checks. These are the verification matrix above, and a full online
  install and launch for patch 2.51 with `proton-cachyos`, the stand-in game and both mod
  sets.

Run one with `docker compose -f sandbox/compose.yaml run --rm --build experiments`. The
Sandbox CI workflow repeats them all on pull requests into `main` that change what they
test. It does not run on a schedule: start it from the Actions tab to check a new Proton,
RED4ext, NightCoop or SteamOS release.

`nightcoop-install __py <command> …` calls the embedded helper directly, which is useful
when debugging (for example, `__py gamever …/Cyberpunk2077.exe`).

## Licence

This repository is released under the [MIT Licence](LICENSE). NightCoop, RED4ext and
Microsoft's Visual C++ runtime are not part of it: the script downloads them from their
publishers when it runs, and their own licences apply.
