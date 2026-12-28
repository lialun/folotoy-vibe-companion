"""Build a signed, single-release Sparkle feed with no remote HTML or package installers."""
import argparse
import base64
import os
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
RELEASES = "https://github.com/lialun/folotoy-vibe-companion/releases/download/"
NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def build_number(version):
    parts = version.split(".")
    if len(parts) != 3 or any(not re.fullmatch(r"0|[1-9][0-9]{0,2}", x) for x in parts):
        raise ValueError("Expected three numeric components in 0...999")
    major, minor, patch = map(int, parts)
    return major * 1000000 + minor * 1000 + patch


def sign(tool, seed, *args):
    return subprocess.check_output([tool, "-f", "-", *args], input=seed).decode().strip()


def publish(version, output, tools):
    seed = os.environ.pop("VIBE_SPARKLE_ED25519", "").strip().encode()
    if len(base64.b64decode(seed, validate=True)) != 32:
        raise ValueError("Missing or invalid VIBE_SPARKLE_ED25519")
    archive = output / f"VibeCompanion-{version}-macOS.zip"
    signer = tools / "bin/sign_update"
    signature = sign(signer, seed, "-p", archive)
    # Check the public key embedded in the client, not just the supplied secret.
    subprocess.run(["xcrun", "swift", ROOT / "macos/verify-update.swift",
                    ROOT / "macos/app/Info.plist", archive, signature], check=True)
    ET.register_namespace("sparkle", NS[1:-1])
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Vibe Companion"
    ET.SubElement(channel, NS + "bundleIdentifier").text = "io.github.vibecompanion.mac"
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "Vibe Companion " + version
    ET.SubElement(item, NS + "version").text = str(build_number(version))
    ET.SubElement(item, NS + "shortVersionString").text = version
    ET.SubElement(item, NS + "minimumSystemVersion").text = "13.0"
    notes = (ROOT / "docs/vibe/release-notes.zh_CN.md").read_text().split("\n", 1)[1].strip()
    if not re.search(r"(?<![0-9.])" + re.escape(version) + r"(?![0-9.])", notes.splitlines()[0]):
        notes = "Vibe 伴侣 " + version
    notes = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", notes)
    notes = re.sub(r"^#+ ", "", notes.replace("**", "").replace("`", ""), flags=re.M)
    ET.SubElement(item, "description", {NS+"format": "plain-text"}).text = notes
    ET.SubElement(item, "enclosure", {"url": f"{RELEASES}v{version}/{archive.name}",
                  "length": str(archive.stat().st_size), "type": "application/octet-stream",
                  NS + "edSignature": signature})
    path = output / "appcast.xml"
    ET.ElementTree(rss).write(path, encoding="utf-8", xml_declaration=True)
    sign(signer, seed, path)
    sign(signer, seed, "--verify", path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("output", nargs="?", type=Path)
    parser.add_argument("tools", nargs="?", type=Path)
    args = parser.parse_args()
    if args.output:
        publish(args.version, args.output, args.tools)
    else:
        print(build_number(args.version.split("-", 1)[0]))
