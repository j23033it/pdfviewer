"""Run the screenshot suite on available iOS simulators and collect PNG attachments."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess


PREFERRED = {
    "iPhone": ("iPhone 17 Pro", "iPhone 17", "iPhone 16 Pro", "iPhone 16"),
    "iPad": ("iPad Pro 13-inch", "iPad Air 13-inch", "iPad Pro 11-inch",
             "iPad Air 11-inch", "iPad ("),
}
EXPECTED = {
    "01_bookshelf_light.png", "02_reader_light.png", "03_outline_light.png",
    "04_search_light.png", "05_bookmarks_light.png", "06_settings_light.png",
    "07_bookshelf_dark.png", "08_reader_dark.png",
}


def device(devices, family, sdk):
    models = PREFERRED[family]
    candidates = []
    for runtime, entries in devices.items():
        version = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
        if not version:
            continue
        for entry in entries:
            if family in entry["name"]:
                runtime_version = tuple(map(int, version[1].split("-")))
                name = entry["name"]
                rank = next((i for i, model in enumerate(models)
                             if name == model or (family == "iPad" and name.startswith(model))),
                            len(models))
                candidates.append((runtime_version <= sdk, -rank, runtime_version,
                                   tuple(map(int, re.findall(r"\d+", name))), entry["udid"]))
    return max(candidates)[-1] if candidates else None


def attachments(node):
    if isinstance(node, list):
        for child in node:
            yield from attachments(child)
    elif isinstance(node, dict):
        if "exportedFileName" in node:
            yield node
        for child in node.values():
            yield from attachments(child)


def collect(exported, output):
    output.mkdir(parents=True, exist_ok=True)
    manifest = exported / "manifest.json"
    names = {}
    if manifest.exists():
        for entry in attachments(json.loads(manifest.read_text(encoding="utf-8"))):
            label = entry.get("suggestedHumanReadableName") or entry.get("name") or ""
            match = re.search(r"0[1-8]_[a-z]+_(?:light|dark)", label)
            if match:
                names[entry["exportedFileName"]] = match[0] + ".png"
    collected = set()
    for file in exported.rglob("*.png"):
        name = names.get(file.name, file.name)
        shutil.copyfile(file, output / name)
        collected.add(name)
    missing = EXPECTED - collected
    if missing:
        raise RuntimeError(f"Missing screenshots in {output}: {sorted(missing)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--family", choices=PREFERRED)
    args = parser.parse_args()
    devices = json.loads(subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "--json"]))["devices"]
    temp = Path(os.environ["RUNNER_TEMP"])
    sdk = subprocess.check_output(
        ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"], text=True)
    sdk_version = tuple(map(int, sdk.strip().split(".")))
    status = 0
    for family in ([args.family] if args.family else PREFERRED):
        udid = device(devices, family, sdk_version)
        if not udid:
            if family == "iPad" and not args.family:
                print("No iPad available, keeping iPhone screenshots.")
                continue
            print(f"No {family} simulator available")
            status = status or 1
            continue
        bundle = temp / f"{family}Screenshots.xcresult"
        exported = temp / f"exported-{family}"
        try:
            subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], check=True)
            subprocess.run(["xcrun", "simctl", "spawn", udid, "defaults", "write",
                            "com.apple.keyboard.preferences", "DidShowContinuousPathIntroduction",
                            "-bool", "true"], check=True)
            subprocess.run(["xcrun", "simctl", "ui", udid, "appearance", "light"], check=True)
            test = subprocess.run(["xcodebuild", "test", "-project", "ios/PdfShelf.xcodeproj",
                            "-scheme", "PdfShelf", "-destination", f"id={udid}",
                            "-parallel-testing-enabled", "NO", "-only-testing:PdfShelfUITests",
                            "-resultBundlePath", str(bundle), "CODE_SIGNING_ALLOWED=NO"], check=False)
            status = status or test.returncode
            export = subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle),
                            "--output-path", str(exported)], check=False)
            status = status or export.returncode
            collect(exported, Path("screenshots") / family.lower())
        except (OSError, RuntimeError, ValueError, subprocess.CalledProcessError) as error:
            print(f"{family}: {error}", flush=True)
            status = status or 1
        finally:
            subprocess.run(["xcrun", "simctl", "shutdown", udid], check=False)
    return status


if __name__ == "__main__":
    raise SystemExit(main())
