"""Generate the checked-in Xcode project using only Python's standard library.

Run after adding/removing Swift source files. No XcodeGen or package dependencies.
"""
from pathlib import Path
import hashlib
import json
import struct
import zlib
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "MyApp.xcodeproj"
objects = {}


def oid(name):
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()


def quote(value):
    return json.dumps(str(value), ensure_ascii=True)


def obj(name, value):
    key = oid(name)
    objects[key] = value
    return key


def refs(values):
    return "(" + ", ".join(values) + ("," if values else "") + ")"


def dictionary(values):
    return "{ " + " ".join(f"{key} = {value};" for key, value in values.items()) + " }"


def source_files(folder):
    files, builds = [], []
    for source in sorted(list((ROOT / folder).rglob("*.swift")) + list((ROOT / folder).rglob("*.metal"))):
        relative = source.relative_to(ROOT / folder).as_posix()
        file_id = obj(f"file:{folder}/{relative}", dictionary({
            "isa": "PBXFileReference", "lastKnownFileType": "sourcecode.metal" if source.suffix == ".metal" else "sourcecode.swift",
            "path": quote(relative), "sourceTree": quote("<group>"),
        }))
        files.append(file_id)
        builds.append(obj(f"build:{folder}/{relative}", dictionary({"isa": "PBXBuildFile", "fileRef": file_id})))
    return files, builds


def configs(name, settings):
    entries = []
    for mode in ["Debug", "Release"]:
        values = settings.copy()
        if mode == "Debug":
            values.update({"ONLY_ACTIVE_ARCH": "YES", "SWIFT_OPTIMIZATION_LEVEL": quote("-Onone"),
                           "SWIFT_ACTIVE_COMPILATION_CONDITIONS": quote("DEBUG $(inherited)")})
        else:
            values.update({"SWIFT_COMPILATION_MODE": "wholemodule", "SWIFT_OPTIMIZATION_LEVEL": quote("-O")})
        entries.append(obj(f"config:{name}:{mode}", dictionary({
            "isa": "XCBuildConfiguration", "buildSettings": dictionary(values), "name": mode,
            **({"baseConfigurationReference": mapbox_config} if name == "MyApp" else {}),
        })))
    return obj(f"configs:{name}", dictionary({"isa": "XCConfigurationList", "buildConfigurations": refs(entries),
                                            "defaultConfigurationIsVisible": "0", "defaultConfigurationName": "Release"}))


app_files, app_sources = source_files("MyApp")
unit_files, unit_sources = source_files("MyAppTests")
ui_files, ui_sources = source_files("MyAppUITests")
resource_builds = []
for path, kind in [("Resources/Media", "folder"), ("Resources/ref-images", "folder"), ("Resources/Licenses", "folder"),
                   ("Resources/PrivacyInfo.xcprivacy", "text.xml"),
                   ("Resources/BookV2/TribeBook.usdz", "file"),
                   ("Resources/BookV2/TribeStudio.skybox", "folder.skybox"),
                   ("Resources/Fonts/EditorialToday-SemiBold.ttf", "file"),
                   ("Resources/Assets.xcassets", "folder.assetcatalog")]:
    resource = obj(f"resource:{path}", dictionary({"isa": "PBXFileReference", "lastKnownFileType": kind,
                                                  "path": quote(path), "sourceTree": quote("<group>")}))
    app_files.append(resource)
    resource_builds.append(obj(f"resource-build:{path}", dictionary({"isa": "PBXBuildFile", "fileRef": resource})))
mapbox_config = obj("config:Mapbox", dictionary({"isa": "PBXFileReference", "lastKnownFileType": "text.xcconfig", "path": quote("../Config/Mapbox.xcconfig"), "sourceTree": quote("<group>")}))
app_files.append(mapbox_config)
app_files.append(obj("info", dictionary({"isa": "PBXFileReference", "lastKnownFileType": "text.plist.xml",
                                        "path": quote("Info.plist"), "sourceTree": quote("<group>")})))

common = {"CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
          "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
          "DEBUG_INFORMATION_FORMAT": quote("dwarf-with-dsym"), "ENABLE_TESTABILITY": "YES",
          "GCC_C_LANGUAGE_STANDARD": "gnu17", "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": "YES"}
project_configs = configs("Project", common)

voice_package = obj("package:VoiceRingKit", dictionary({"isa": "XCLocalSwiftPackageReference",
    "relativePath": quote("Packages/VoiceRingKit")}))
voice_product = obj("package-product:VoiceRingKit", dictionary({"isa": "XCSwiftPackageProductDependency",
    "package": voice_package, "productName": "VoiceRingKit"}))
voice_framework = obj("framework:VoiceRingKit", dictionary({"isa": "PBXBuildFile", "productRef": voice_product}))

beam_package = obj("package:BorderBeamKit", dictionary({"isa": "XCLocalSwiftPackageReference",
    "relativePath": quote("Packages/BorderBeamKit")}))
beam_product = obj("package-product:BorderBeamKit", dictionary({"isa": "XCSwiftPackageProductDependency",
    "package": beam_package, "productName": "BorderBeamKit"}))
beam_framework = obj("framework:BorderBeamKit", dictionary({"isa": "PBXBuildFile", "productRef": beam_product}))
book_package = obj("package:LeatherBook", dictionary({"isa": "XCLocalSwiftPackageReference",
    "relativePath": quote("Packages/LeatherBook")}))
book_product = obj("package-product:LeatherBook", dictionary({"isa": "XCSwiftPackageProductDependency",
    "package": book_package, "productName": "LeatherBook"}))
book_framework = obj("framework:LeatherBook", dictionary({"isa": "PBXBuildFile", "productRef": book_product}))
mapbox_package = obj("package:MapboxMaps", dictionary({"isa": "XCRemoteSwiftPackageReference",
    "repositoryURL": quote("https://github.com/mapbox/mapbox-maps-ios-binary.git"),
    "requirement": dictionary({"kind": "exactVersion", "version": quote("11.36.1")})}))
mapbox_product = obj("package-product:MapboxMaps", dictionary({"isa": "XCSwiftPackageProductDependency",
    "package": mapbox_package, "productName": "MapboxMaps"}))
mapbox_framework = obj("framework:MapboxMaps", dictionary({"isa": "PBXBuildFile", "productRef": mapbox_product}))
products = []
targets = []
target_ids = {name: oid(f"target:{name}") for name in ["MyApp", "MyAppTests", "MyAppUITests"]}
for name, sources, product_type in [
    ("MyApp", app_sources, "com.apple.product-type.application"),
    ("MyAppTests", unit_sources, "com.apple.product-type.bundle.unit-test"),
    ("MyAppUITests", ui_sources, "com.apple.product-type.bundle.ui-testing"),
]:
    is_app = name == "MyApp"
    extension = ".app" if is_app else ".xctest"
    product = obj(f"product:{name}", dictionary({"isa": "PBXFileReference", "explicitFileType": "wrapper.application" if is_app else "wrapper.cfbundle",
        "includeInIndex": "0", "path": quote(name + extension), "sourceTree": "BUILT_PRODUCTS_DIR"}))
    products.append(product)
    phases = []
    # Keep v1 assets available to their legacy tests. The app ships the v2
    # articulated model and environment through its own resource references.
    frameworks = [voice_framework, beam_framework, mapbox_framework] if is_app else [book_framework] if name == "MyAppTests" else []
    package_products = [voice_product, beam_product, mapbox_product] if is_app else [book_product] if name == "MyAppTests" else []
    for phase, isa, files in [("sources", "PBXSourcesBuildPhase", sources), ("frameworks", "PBXFrameworksBuildPhase", frameworks),
                              ("resources", "PBXResourcesBuildPhase", resource_builds if is_app else [])]:
        phases.append(obj(f"phase:{name}:{phase}", dictionary({"isa": isa, "buildActionMask": "2147483647", "files": refs(files),
                                                              "runOnlyForDeploymentPostprocessing": "0"})))
    settings = {"PRODUCT_NAME": quote("$(TARGET_NAME)"), "PRODUCT_BUNDLE_IDENTIFIER": quote(f"com.evanjohnstone.{name.lower()}"),
                "TARGETED_DEVICE_FAMILY": quote("1"), "CODE_SIGN_STYLE": "Automatic",
                "SWIFT_EMIT_LOC_STRINGS": "YES", "SUPPORTED_PLATFORMS": quote("iphoneos iphonesimulator"),
                "SUPPORTS_MACCATALYST": "NO", "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks")}
    dependencies = []
    if is_app:
        settings.update({"INFOPLIST_FILE": quote("MyApp/Info.plist"), "GENERATE_INFOPLIST_FILE": "NO",
                         "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "CURRENT_PROJECT_VERSION": "2", "MARKETING_VERSION": "1.0"})
    else:
        settings["GENERATE_INFOPLIST_FILE"] = "YES"
        if name == "MyAppTests":
            settings["TEST_HOST"] = quote("$(BUILT_PRODUCTS_DIR)/MyApp.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/MyApp")
            settings["BUNDLE_LOADER"] = quote("$(TEST_HOST)")
        else:
            settings["TEST_TARGET_NAME"] = "MyApp"
        proxy = obj(f"proxy:{name}", dictionary({"isa": "PBXContainerItemProxy", "containerPortal": oid("project"),
                    "proxyType": "1", "remoteGlobalIDString": target_ids["MyApp"], "remoteInfo": "MyApp"}))
        dependencies.append(obj(f"dependency:{name}", dictionary({"isa": "PBXTargetDependency", "target": target_ids["MyApp"], "targetProxy": proxy})))
    targets.append(obj(f"target:{name}", dictionary({"isa": "PBXNativeTarget", "buildConfigurationList": configs(name, settings),
        "buildPhases": refs(phases), "buildRules": "()", "dependencies": refs(dependencies), "name": name,
        "productName": name, "productReference": product, "productType": quote(product_type),
        "packageProductDependencies": refs(package_products)})))

groups = []
for name, children in [("MyApp", app_files), ("MyAppTests", unit_files), ("MyAppUITests", ui_files)]:
    groups.append(obj(f"group:{name}", dictionary({"isa": "PBXGroup", "children": refs(children), "path": name, "sourceTree": quote("<group>")})))
product_group = obj("products", dictionary({"isa": "PBXGroup", "children": refs(products), "name": "Products", "sourceTree": quote("<group>")}))
main_group = obj("main-group", dictionary({"isa": "PBXGroup", "children": refs(groups + [product_group]), "sourceTree": quote("<group>")}))
obj("project", dictionary({"isa": "PBXProject", "attributes": dictionary({"BuildIndependentTargetsInParallel": "YES",
    "LastUpgradeCheck": "2600", "TargetAttributes": dictionary({target_ids["MyApp"]: dictionary({"CreatedOnToolsVersion": "26.0"})})}),
    "buildConfigurationList": project_configs, "compatibilityVersion": quote("Xcode 14.0"), "developmentRegion": "en",
    "hasScannedForEncodings": "0", "knownRegions": "(en, Base)", "mainGroup": main_group, "productRefGroup": product_group,
    "projectDirPath": quote(""), "projectRoot": quote(""), "targets": refs(targets),
    "packageReferences": refs([voice_package, beam_package, book_package, mapbox_package])}))
PROJECT.mkdir(exist_ok=True)
content = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n"
content += "".join(f"\t\t{key} = {value};\n" for key, value in sorted(objects.items()))
content += f"\t}};\n\trootObject = {oid('project')};\n}}\n"
(PROJECT / "project.pbxproj").write_text(content, encoding="utf-8")

scheme_dir = PROJECT / "xcshareddata" / "xcschemes"
scheme_dir.mkdir(parents=True, exist_ok=True)


def buildable(name):
    suffix = ".app" if name == "MyApp" else ".xctest"
    return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target_ids[name]}" BuildableName="{name}{suffix}" BlueprintName="{name}" ReferencedContainer="container:MyApp.xcodeproj"/>'


scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2600" version="1.7">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">
    <BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{buildable("MyApp")}</BuildActionEntry></BuildActionEntries>
  </BuildAction>
  <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">
    <Testables><TestableReference skipped="NO">{buildable("MyAppTests")}</TestableReference><TestableReference skipped="NO">{buildable("MyAppUITests")}</TestableReference></Testables>
  </TestAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">
    <BuildableProductRunnable runnableDebuggingMode="0">{buildable("MyApp")}</BuildableProductRunnable>
  </LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{buildable("MyApp")}</BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
'''
(scheme_dir / "MyApp.xcscheme").write_text(scheme, encoding="utf-8")

# Unit-only device checks reuse the app's provisioning profile; they do not
# require a separate signed UI-test runner application.
device_scheme = ET.fromstring(scheme)
for testables in device_scheme.iter("Testables"):
    for testable in list(testables):
        if any(reference.get("BlueprintName") == "MyAppUITests"
               for reference in testable.iter("BuildableReference")):
            testables.remove(testable)
(scheme_dir / "CaptureDeviceRegression.xcscheme").write_text(
    '<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(device_scheme, encoding="unicode"),
    encoding="utf-8")
(scheme_dir / "LocalDeviceChecks.xcscheme").write_text(
    '<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(device_scheme, encoding="unicode"),
    encoding="utf-8")


workspace = PROJECT / "project.xcworkspace"
workspace.mkdir(exist_ok=True)
(workspace / "contents.xcworkspacedata").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<Workspace version="1.0"><FileRef location="self:"/></Workspace>\n')

# A code-drawn notebook glyph; Apple applies the final app-icon corner mask.
assets = ROOT / "MyApp/Resources/Assets.xcassets"
icon = assets / "AppIcon.appiconset"
icon.mkdir(parents=True, exist_ok=True)
(assets / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2))
(icon / "Contents.json").write_text(json.dumps({"images": [{"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}], "info": {"author": "xcode", "version": 1}}, indent=2))
rows = []
for y in range(1024):
    row = bytearray()
    for x in range(1024):
        left = 255 <= x < 373 and 245 <= y < 779
        right = 414 <= x < 769 and 245 <= y < 779
        cutout = 460 <= x < 713 and ((355 <= y < 390) or (470 <= y < 505) or (585 <= y < 620))
        row.extend((250, 248, 242) if (left or right) and not cutout else (15, 15, 15))
    rows.append(b"\0" + row)


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1024, 1024, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9)) + chunk(b"IEND", b"")
(icon / "AppIcon.png").write_bytes(png)
print(f"Generated {PROJECT.name}: {len(app_sources)} app sources, 2 test targets, bundled font and media.")

