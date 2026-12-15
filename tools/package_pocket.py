#!/usr/bin/env python3
"""Assemble the Analogue Pocket SD-card package for TengaiPoketto.

  release/sd_card/Cores/danimanx.TengaiPoketto/   core JSONs + bitstream.rbf_r
  release/sd_card/Platforms/                      psikyo.json + _images/psikyo.bin
  release/sd_card/Assets/psikyo/                  instance JSONs + common/README.txt
  release/TengaiPoketto_Pocket_<version>.zip

bitstream.rbf_r is the Quartus .rbf with every byte bit-reversed (APF rule).
Game .rom files are NOT packaged: build them with tools/build_rom.py and copy
them to Assets/psikyo/common/.
"""
import argparse, json, os, shutil, sys, zipfile

BASE = "danimanx.TengaiPoketto"       # original core, left untouched
CORE = "Picotini.TengaiPocketDeluxe"  # mod, installed next to it
REV = bytes(int(f"{b:08b}"[::-1], 2) for b in range(256))

def main():
    here = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--rbf", default="src/fpga/output_files/pocket_tengai.rbf")
    ap.add_argument("--out", default="release")
    a = ap.parse_args()

    rbf = os.path.join(here, a.rbf)
    if not os.path.isfile(rbf):
        sys.exit(f"error: {rbf} not found (compile src/fpga/pocket_tengai.qpf first)")
    core_json = os.path.join(here, "deluxe", "core.json")
    version = json.load(open(core_json))["core"]["metadata"]["version"]

    out = os.path.join(here, a.out)
    sd = os.path.join(out, "sd_card")
    shutil.rmtree(sd, ignore_errors=True)
    for d in ("Cores", "Platforms", "Assets"):
        shutil.copytree(os.path.join(here, "apf", d), os.path.join(sd, d))

    # The mod reuses DanimanX's JSON files; only the files in qolim/ replace them.
    for parent in (os.path.join(sd, "Cores"), os.path.join(sd, "Assets", "psikyo")):
        os.rename(os.path.join(parent, BASE), os.path.join(parent, CORE))
    shutil.copytree(os.path.join(here, "deluxe"), os.path.join(sd, "Cores", CORE),
                    dirs_exist_ok=True)

    # Battle K-Road gets its own Controls menu, without the shmup labels.
    cfg = json.load(open(os.path.join(here, "deluxe", "input.json")))
    names = {
        4: "Light Punch",   # Y
        5: "Medium Punch",   # B
        6: "Heavy Punch",   # A
        7: "Light Kick",   # X
        8: "Medium Kick",   # L
        9: "Heavy Kick",   # R
    }
    keys = {4: "pad_btn_y", 5: "pad_btn_b", 6: "pad_btn_a",
            7: "pad_btn_x", 8: "pad_trig_l", 9: "pad_trig_r"}
    pad = cfg["input"]["controllers"][0]
    pad["mappings"] = (
        [{"id": i, "name": names[i], "key": keys[i]} for i in keys]
        + [m for m in pad["mappings"] if m["id"] >= 10])  # Start, Coin
    # It also gets its own Core Settings menu: no autofire or rotation (horizontal
    # game), no Lives (its DIP bits 4-5 are Blood Effects and Handicap Mode), no Bonus
    # Life (its DIP bit 6 selects a debug bank).
    menu = json.load(open(os.path.join(here, "deluxe", "interact.json")))
    base_menu = json.loads(json.dumps(menu))   # full menu, before the K-Road edits
    hidden = {3, 6, 20, 28, 29}  # Lives, Rotation, Autofire, Rank, Bonus Life
    menu["interact"]["variables"] = [
        v for v in menu["interact"]["variables"] if v["id"] not in hidden]
    # Its own DIP switches, listed right after Difficulty (id 2).
    entries = menu["interact"]["variables"]
    at = next(i for i, v in enumerate(entries) if v["id"] == 2) + 1
    entries[at:at] = [
        {"name": name, "id": num, "type": "list", "enabled": True,
         "persist": True, "writeonly": True, "address": address,
         "options": [{"name": n, "value": i}
                     for i, n in enumerate(("Default", "Off", "On"))],
         "defaultval": 0}
        for num, name, address in ((24, "Blood Effects", "0xF0000040"),
                                   (25, "Handicap Mode", "0xF0000044"))]
    # Found by name in any subfolder; the preset mirrors the game's folder.
    assets = os.path.join(sd, "Assets")
    presets = os.path.join(sd, "Presets", CORE)
    for root, _, files in os.walk(os.path.join(assets, "psikyo", CORE)):
        for name in files:
            if name.startswith("Battle K-Road") and name.endswith(".json"):
                for kind, preset in (("Input", cfg), ("Interact", menu)):
                    dest = os.path.join(presets, kind, os.path.relpath(root, assets))
                    os.makedirs(dest, exist_ok=True)
                    with open(os.path.join(dest, name), "w") as f:
                        json.dump(preset, f, indent=4)

    # The other games get a preset too, with Bonus Life reduced to their own two
    # values (MAME: Gunbird / Samurai Aces 400K or 600K, Strikers 1945 / Tengai
    # 600K or 800K). The base menu keeps the generic labels as a fallback.
    bonus = (("Gunbird", "400K (Default)", "600K"),
             ("Samurai Aces", "400K (Default)", "600K"),
             ("Sengoku Blade", "400K (Default)", "600K"),
             ("Strikers 1945", "600K (Default)", "800K"),
             ("Tengai", "600K (Default)", "800K"))
    for root, _, files in os.walk(os.path.join(assets, "psikyo", CORE)):
        for name in files:
            for game, low, high in bonus:
                if name.startswith(game) and name.endswith(".json"):
                    game_menu = json.loads(json.dumps(base_menu))
                    for v in game_menu["interact"]["variables"]:
                        if v["id"] == 29:   # Bonus Life
                            v["options"] = [{"name": low, "value": 0},
                                            {"name": high, "value": 1}]
                    dest = os.path.join(presets, "Interact", os.path.relpath(root, assets))
                    os.makedirs(dest, exist_ok=True)
                    with open(os.path.join(dest, name), "w") as f:
                        json.dump(game_menu, f, indent=4)

    data = open(rbf, "rb").read().translate(REV)
    open(os.path.join(sd, "Cores", CORE, "bitstream.rbf_r"), "wb").write(data)

    common = os.path.join(sd, "Assets", "psikyo", "common")
    os.makedirs(common, exist_ok=True)
    open(os.path.join(common, "README.txt"), "w").write(
        "Put the game .rom files here (tengai.rom, s1945.rom, gunbird.rom, ...).\n"
        "Build them from your MAME zips with:\n"
        "python3 tools/build_rom.py --all upstream/Arcade-Psikyo_MiSTer/releases <zips> <out>\n")

    zpath = os.path.join(out, f"TengaiPocketDeluxe_v{version}.zip")
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
        for root, _, files in os.walk(sd):
            for f in sorted(files):
                p = os.path.join(root, f)
                z.write(p, os.path.relpath(p, sd))
    print(f"bitstream.rbf_r: {len(data)} bytes")
    print(f"package: {zpath}")

if __name__ == "__main__":
    main()
