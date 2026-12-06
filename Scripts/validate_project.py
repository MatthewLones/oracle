"""Resource/project validation. Optional syntax checks use tree-sitter-swift.

This cannot replace an Xcode build or simulator/device UI verification.
"""
from pathlib import Path
import datetime
import json
import plistlib
import re
import struct
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
errors = []


def check(condition, message):
    if not condition:
        errors.append(message)


manifest = json.loads((ROOT / "MyApp/Resources/Media/accounts.json").read_text(encoding="utf-8"))
crops = json.loads((ROOT / "MyApp/Resources/Media/ReferenceMedia.json").read_text(encoding="utf-8"))
people = {person["id"] for person in manifest["people"]}
photos = {photo["id"] for photo in manifest["photos"]}
check(len(people) == len(manifest["people"]), "Duplicate person IDs")
check(len(photos) == len(manifest["photos"]), "Duplicate photo IDs")
check(manifest["currentUserID"] in people, "Current user is missing")
check(set(manifest["friendIDs"]) <= people, "Unknown friend ID")
for photo in manifest["photos"]:
    check(photo["ownerID"] in people, f"Unknown owner for {photo['id']}")
    datetime.datetime.fromisoformat(photo["date"].replace("Z", "+00:00"))
    check(photo["kind"] in {"photo", "video", "audio"}, f"Unknown media kind for {photo['id']}")
for message in manifest["messages"]:
    check(message["senderID"] in people and message["recipientID"] in people, "Unknown message participant")
    check(not message.get("photoID") or message["photoID"] in photos, "Unknown message photo")

filenames = [photo["filename"] for photo in manifest["photos"]]
filenames += [person["avatar"] for person in manifest["people"] if person["avatar"]]
avatar_dir = ROOT / "MyApp/Resources/Media/Discovery/Avatars"
avatars = json.loads((avatar_dir / "manifest.json").read_text())
check(len(avatars) == 48 and len(set(avatars)) == 48, "Expected 48 unique supplied animal avatars")
for avatar in avatars:
    check(Path(avatar).name == avatar and (avatar_dir / avatar).is_file(), f"Missing or unsafe avatar: {avatar}")
for filename in filenames:
    check(".." not in Path(filename).parts, f"Unsafe media path: {filename}")
    check((ROOT / "MyApp/Resources/Media" / filename).is_file() or filename in crops,
          f"No original or fallback for {filename}")
for filename, crop in crops.items():
    reference = ROOT / f"MyApp/Resources/ref-images/{crop['reference']}.png"
    check(reference.is_file(), f"Missing screenshot for {filename}")
    if reference.is_file():
        width, height = struct.unpack(">II", reference.read_bytes()[16:24])
        x, y, w, h = crop["rect"]
        check(x >= 0 and y >= 0 and w > 0 and h > 0 and x + w <= width and y + h <= height,
              f"Crop outside reference bounds: {filename}")

with (ROOT / "MyApp/Info.plist").open("rb") as source:
    info = plistlib.load(source)
for filename in info["UIAppFonts"]:
    check((ROOT / "MyApp/Resources/Fonts" / filename).is_file(), f"Missing registered font {filename}")
font_data = (ROOT / "MyApp/Resources/Fonts/EditorialToday-SemiBold.ttf").read_bytes()
num_tables = struct.unpack_from(">H", font_data, 4)[0]
tables = {font_data[12+i*16:16+i*16]: struct.unpack_from(">II", font_data, 20+i*16) for i in range(num_tables)}
offset, length = tables[b"name"]
_, count, string_offset = struct.unpack_from(">HHH", font_data, offset)
font_names = []
for index in range(count):
    platform, encoding, language, name_id, size, relative = struct.unpack_from(">HHHHHH", font_data, offset+6+index*12)
    if name_id == 6:
        font_names.append(font_data[offset+string_offset+relative:offset+string_offset+relative+size].decode("utf-16-be" if platform in (0,3) else "mac-roman"))
check("EditorialToday-SemiBold" in font_names, "Heading font PostScript name does not match")
ET.parse(ROOT / "MyApp.xcodeproj/xcshareddata/xcschemes/MyApp.xcscheme")
ET.parse(ROOT / "MyApp.xcodeproj/project.xcworkspace/contents.xcworkspacedata")

project = (ROOT / "MyApp.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
source_refs = re.findall(r'lastKnownFileType = sourcecode.swift; path = (?:"([^"\n]+)"|([^;\n]+));', project)
source_paths = [quoted or bare.strip() for quoted, bare in source_refs]
all_sources = list((ROOT / "MyApp").rglob("*.swift")) + list((ROOT / "MyAppTests").rglob("*.swift")) + list((ROOT / "MyAppUITests").rglob("*.swift"))
check(len(source_paths) == len(all_sources), "Regenerate the Xcode project: Swift source count differs")
for path in source_paths:
    check(any((ROOT / folder / path).is_file() for folder in ["MyApp", "MyAppTests", "MyAppUITests"]), f"Missing Swift file {path}")

try:
    from openstep_parser import OpenStepDecoder
    parsed = OpenStepDecoder.ParseFromString(project)
    objects = parsed["objects"]
    check(parsed["rootObject"] in objects, "Missing project root object")
    for key in re.findall(r"\b[A-F0-9]{24}\b", project):
        check(key in objects, f"Unresolved project reference {key}")
    print(f"OpenStep project parsed: {len(objects)} objects; all object references resolve.")
except ImportError:
    print("OpenStep parser unavailable; project parsing skipped.")

try:
    import tree_sitter
    import tree_sitter_swift
    parser = tree_sitter.Parser(tree_sitter.Language(tree_sitter_swift.language()))
    for source in all_sources:
        tree = parser.parse(source.read_bytes())
        if tree.root_node.has_error:
            nodes = [tree.root_node]
            while nodes:
                node = nodes.pop()
                if node.type == "ERROR" or node.is_missing:
                    errors.append(f"Swift syntax: {source.relative_to(ROOT)}:{node.start_point.row+1} {node.type}")
                nodes.extend(reversed(node.children))
    print(f"Parsed {len(all_sources)} Swift sources.")
except ImportError:
    print("Swift parser unavailable; syntax parsing skipped.")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(f"Passed: {len(people)} accounts, {len(photos)} photos, {len(crops)} fallback crops, font registration, plist, scheme, and source references.")
print("Xcode compilation and simulator interaction tests still require macOS.")

