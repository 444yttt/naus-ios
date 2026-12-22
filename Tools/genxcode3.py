#!/usr/bin/env python3
"""Rebuild and validate the full app, standalone demo, App Clip, and both test targets."""
import argparse
from collections import defaultdict
import hashlib
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

SCRIPT = Path(__file__).resolve()
ROOT = SCRIPT.parents[1] if SCRIPT.parent.name == "Tools" else SCRIPT.parents[2] / "NAUS"
PROJECT = ROOT / "NAUS.xcodeproj"
APP, CLIP, LOCAL, UNIT, UI = TARGETS = ("NAUS", "NAUSClip", "NAUSLocal", "NAUSTests", "NAUSUITests")
APPS = (APP, CLIP, LOCAL)
GROUPS = (APP, CLIP, UNIT, UI)
CONFIGS = ("Debug", "Release")
PRODUCTS = {APP: ("app", "application", "wrapper.application"),
            CLIP: ("app", "application.on-demand-install-capable", "wrapper.application"),
            LOCAL: ("app", "application", "wrapper.application"),
            UNIT: ("xctest", "bundle.unit-test", "wrapper.cfbundle"),
            UI: ("xctest", "bundle.ui-testing", "wrapper.cfbundle")}
INFO = Path("NAUS/Info.plist")
CLIP_INFO = Path("NAUSClip/Info.plist")
ENTITLEMENTS = {APP: Path("NAUS/NAUS.entitlements"), CLIP: Path("NAUSClip/NAUSClip.entitlements")}
META = [INFO, CLIP_INFO, *ENTITLEMENTS.values()]
URL = "https://naus.studio/clip/dining"
BUNDLE = "studio.naus.app"
SHARED = Path("NAUS/ClipShared")
CATALOG = Path("NAUS/Resources/Assets.xcassets")
LIGHT = [CATALOG, CATALOG.parent / "ElmsSans-OFL.txt", CATALOG.parent / "ElmsSans.ttf"]
KINDS = {".swift": "sourcecode.swift", ".ttf": "file", ".txt": "text",
         ".entitlements": "text.plist.entitlements",
         ".xcassets": "folder.assetcatalog", ".plist": "text.plist.xml"}


def uid(name):
    return hashlib.sha256(("studio.naus:" + name).encode()).hexdigest()[:24].upper()


def add(key, isa, **fields):
    obj = uid(key)
    assert obj not in objects, key
    objects[obj] = dict(isa=isa, **fields)
    return obj


def files():
    source = {}
    for target in GROUPS:
        source[target] = sorted(p.relative_to(ROOT) for p in (ROOT / target).rglob("*.swift")
                                if p.is_file() and not any(x.startswith(".") for x in p.relative_to(ROOT).parts))
    source[CLIP] += [p for p in source[APP] if SHARED in p.parents]
    source[LOCAL] = source[APP]
    extra = sorted(p.relative_to(ROOT) for p in (ROOT / APP / "Resources").rglob("*")
                   if p.is_file() and p.suffix.lower() in (".txt", ".ttf")
                   and not any(x.startswith(".") or x.endswith(".xcassets") for x in p.relative_to(ROOT).parts))
    for group in [*source.values(), extra]:
        if len({p.name.casefold() for p in group}) != len(group):
            raise ValueError(f"Duplicate base names in a build phase: {group}")
    return source, [CATALOG, *extra]


def resources_for(target, resources):
    if target == CLIP:
        return LIGHT
    return resources if target in (APP, LOCAL) else []


def project_files(source, resources):
    return sorted(set([*META, *resources, *(p for batch in source.values() for p in batch)]))


def group_tree(paths):
    children = defaultdict(set)
    for p in paths:
        add("ref:" + str(p), "PBXFileReference", lastKnownFileType=KINDS[p.suffix.lower()],
            path=p.name, sourceTree="<group>")
        child = p
        for parent in p.parents:
            children[parent].add(child)
            child = parent
    # Keep app & tests navigable even while their first sources are being prepared.
    for target in GROUPS:
        children[Path()].add(Path(target))
        children.setdefault(Path(target), set())
    for directory in sorted(children):
        if directory == Path():
            continue
        refs = [uid(("group:" if p in children else "ref:") + str(p))
                for p in sorted(children[directory], key=lambda x: (x not in children, x.name))]
        add("group:" + str(directory), "PBXGroup", children=refs, path=directory.name, sourceTree="<group>")


def settings(target, config):
    debug = config == "Debug"
    if target == "project":
        cfg = dict(ALWAYS_SEARCH_USER_PATHS="NO", CLANG_ENABLE_MODULES="YES",
                   CLANG_ENABLE_OBJC_ARC="YES", CLANG_CXX_LANGUAGE_STANDARD="gnu++20",
                   GCC_C_LANGUAGE_STANDARD="gnu17", IPHONEOS_DEPLOYMENT_TARGET="17.0",
                   TARGETED_DEVICE_FAMILY="1,2", SUPPORTED_PLATFORMS="iphoneos iphonesimulator",
                   SUPPORTS_MACCATALYST="NO", SDKROOT="iphoneos", SWIFT_VERSION="5.0",
                   SWIFT_STRICT_CONCURRENCY="minimal", ENABLE_USER_SCRIPT_SANDBOXING="YES",
                   SWIFT_OPTIMIZATION_LEVEL="-Onone" if debug else "-O",
                   DEBUG_INFORMATION_FORMAT="dwarf" if debug else "dwarf-with-dsym")
        if debug:
            cfg.update(ENABLE_TESTABILITY="YES", ONLY_ACTIVE_ARCH="YES",
                       GCC_OPTIMIZATION_LEVEL="0", SWIFT_ACTIVE_COMPILATION_CONDITIONS="$(inherited) DEBUG",
                       GCC_PREPROCESSOR_DEFINITIONS=["DEBUG=1", "$(inherited)"])
        else:
            cfg.update(SWIFT_COMPILATION_MODE="wholemodule", VALIDATE_PRODUCT="YES",
                       ENABLE_NS_ASSERTIONS="NO")
        return cfg
    bundle = BUNDLE + {APP: "", CLIP: ".Clip", LOCAL: ".local", UNIT: ".tests", UI: ".uitests"}[target]
    cfg = dict(PRODUCT_NAME="$(TARGET_NAME)", PRODUCT_BUNDLE_IDENTIFIER=bundle,
               CODE_SIGN_STYLE="Automatic", MARKETING_VERSION="0.3.1", CURRENT_PROJECT_VERSION="4",
               LD_RUNPATH_SEARCH_PATHS=["$(inherited)", "@executable_path/Frameworks"])
    if target in APPS:
        cfg.update(ASSETCATALOG_COMPILER_APPICON_NAME="AppIcon",
                   INFOPLIST_FILE=str(CLIP_INFO if target == CLIP else INFO),
                   GENERATE_INFOPLIST_FILE="NO", ENABLE_PREVIEWS="YES")
        if target in ENTITLEMENTS:
            cfg["CODE_SIGN_ENTITLEMENTS"] = str(ENTITLEMENTS[target])
        if target == CLIP:
            cfg.update(SKIP_INSTALL="YES", ENABLE_ON_DEMAND_RESOURCES="NO",
                       ASSETCATALOG_COMPILER_STANDALONE_ICON_BEHAVIOR="none",
                       SWIFT_ACTIVE_COMPILATION_CONDITIONS="$(inherited) APPCLIP")
    else:
        cfg.update(GENERATE_INFOPLIST_FILE="YES", SKIP_INSTALL="YES")
        cfg["LD_RUNPATH_SEARCH_PATHS"].append("@loader_path/Frameworks")
        if target == UNIT:
            cfg.update(BUNDLE_LOADER="$(TEST_HOST)", TEST_HOST="$(BUILT_PRODUCTS_DIR)/NAUS.app/NAUS")
        else:
            cfg.update(TEST_TARGET_NAME=APP)
    return cfg


def configs(target):
    refs = [add("cfg:" + target + ":" + name, "XCBuildConfiguration",
                buildSettings=settings(target, name), name=name) for name in CONFIGS]
    return add("configs:" + target, "XCConfigurationList", buildConfigurations=refs,
               defaultConfigurationIsVisible="0", defaultConfigurationName="Release")


def phase(target, kind, members):
    refs = [add("build:" + target + ":" + str(p), "PBXBuildFile", fileRef=uid("ref:" + str(p)))
            for p in members]
    return add("phase:" + target + ":" + kind, "PBX" + kind + "BuildPhase",
               buildActionMask="2147483647", files=refs, runOnlyForDeploymentPostprocessing="0")


def build(source, resources):
    group_tree(project_files(source, resources))
    products, targets, attributes = [], [], {}
    for target in TARGETS:
        ext, kind, product_type = PRODUCTS[target]
        product = add("product:" + target, "PBXFileReference", explicitFileType=product_type,
                      includeInIndex="0", path=target + "." + ext, sourceTree="BUILT_PRODUCTS_DIR")
        products.append(product)
        deps = []
        att = {"CreatedOnToolsVersion": "16.0", "ProvisioningStyle": "Automatic"}
        if target in (UNIT, UI, APP):
            dependency = CLIP if target == APP else APP
            appid = uid("target:" + dependency)
            if target in (UNIT, UI):
                att["TestTargetID"] = appid
            proxy = add("proxy:" + target, "PBXContainerItemProxy", containerPortal=uid("project"),
                        proxyType="1", remoteGlobalIDString=appid, remoteInfo=dependency)
            deps.append(add("depends:" + target, "PBXTargetDependency", target=appid, targetProxy=proxy))
        phases = [phase(target, "Sources", source[target]), phase(target, "Frameworks", []),
                  phase(target, "Resources", resources_for(target, resources))]
        if target == APP:
            embedded = add("embed:clip", "PBXBuildFile", fileRef=uid("product:" + CLIP),
                           settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
            phases.append(add("phase:embed:clip", "PBXCopyFilesBuildPhase", name="Embed App Clips",
                              dstPath="$(CONTENTS_FOLDER_PATH)/AppClips", dstSubfolderSpec="16",
                              buildActionMask="2147483647", files=[embedded],
                              runOnlyForDeploymentPostprocessing="0"))
        tid = add("target:" + target, "PBXNativeTarget", name=target, productName=target,
                  productReference=product, productType="com.apple.product-type." + kind,
                  buildConfigurationList=configs(target), buildPhases=phases, buildRules=[], dependencies=deps)
        attributes[tid] = att
        targets.append(tid)
    product_group = add("group:Products", "PBXGroup", children=products, name="Products", sourceTree="<group>")
    main = add("root", "PBXGroup", children=[*(uid("group:" + t) for t in GROUPS), product_group],
               sourceTree="<group>")
    root = add("project", "PBXProject",
               attributes=dict(BuildIndependentTargetsInParallel="YES", LastSwiftUpdateCheck="1600",
                               LastUpgradeCheck="1600", TargetAttributes=attributes),
               buildConfigurationList=configs("project"), compatibilityVersion="Xcode 14.0",
               developmentRegion="ja", hasScannedForEncodings="0", knownRegions=["ja", "en", "Base"],
               mainGroup=main, productRefGroup=product_group, projectDirPath="", projectRoot="", targets=targets)
    by_kind = sorted(objects.items(), key=lambda pair: pair[1]["isa"])
    return dict(archiveVersion="1", classes={}, objectVersion="56", objects=dict(by_kind), rootObject=root)


def openstep(value, depth=0):
    """Emit Xcode's OpenStep ASCII plist format, UTF-8 strings included."""
    tab = "\t" * depth
    if isinstance(value, dict):
        body = "".join(tab + "\t" + openstep(k) + " = " + openstep(v, depth+1) + ";\n"
                       for k, v in value.items())
        return "{\n" + body + tab + "}"
    if isinstance(value, list):
        return "(\n" + "".join(tab + "\t" + openstep(v, depth+1) + ",\n" for v in value) + tab + ")"
    if re.fullmatch(r"[A-Za-z0-9_./]+", value) and "//" not in value:
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def scheme(selected):
    def ref(parent, target):
        ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary",
                      BlueprintIdentifier=uid("target:" + target), BlueprintName=target,
                      BuildableName=target + "." + PRODUCTS[target][0],
                      ReferencedContainer="container:NAUS.xcodeproj")
    def runnable(parent):
        ref(ET.SubElement(parent, "BuildableProductRunnable", runnableDebuggingMode="0"), selected)
    s = ET.Element("Scheme", LastUpgradeVersion="1600", version="1.7")
    build_action = ET.SubElement(s, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
    entries = ET.SubElement(build_action, "BuildActionEntries")
    test_targets = (UNIT, UI) if selected == APP else ()
    for name in (selected, *test_targets):
        enabled = "YES" if name == selected else "NO"
        ref(ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning=enabled,
                          buildForProfiling=enabled, buildForArchiving=enabled, buildForAnalyzing=enabled), name)
    debug = dict(buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                 selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB")
    tests = ET.SubElement(s, "TestAction", **debug, shouldUseLaunchSchemeArgsEnv="YES")
    testables = ET.SubElement(tests, "Testables")
    for name in test_targets:
        ref(ET.SubElement(testables, "TestableReference", skipped="NO", parallelizable="NO"), name)
    ref(ET.SubElement(tests, "MacroExpansion"), selected)
    launch = ET.SubElement(s, "LaunchAction", **debug, launchStyle="0", useCustomWorkingDirectory="NO",
                           ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES",
                           debugServiceExtension="internal", allowLocationSimulation="YES")
    runnable(launch)
    if selected == CLIP:
        ET.SubElement(ET.SubElement(launch, "EnvironmentVariables"), "EnvironmentVariable",
                      key="_XCAppClipURL", value=URL, isEnabled="YES")
    profile = ET.SubElement(s, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES",
                            savedToolIdentifier="", useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
    runnable(profile)
    ET.SubElement(s, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(s, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    ET.indent(s, "   ")
    return '<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(s, encoding="unicode") + "\n"


def validate(project, schemes, source, resources):
    """Check the project graph, source/resource membership and scheme references."""
    assert objects[project["rootObject"]]["isa"] == "PBXProject"
    seen = set()
    def walk(node):
        if isinstance(node, dict):
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)
        elif re.fullmatch("[A-F0-9]{24}", node) and node not in seen:
            seen.add(node)
            walk(objects[node])
    walk(project["rootObject"])
    assert seen == set(objects), "Orphaned project object"
    def referenced_files(obj_id, prefix=Path()):
        node = objects[obj_id]
        here = prefix / node.get("path", "")
        if node["isa"] == "PBXGroup":
            for child in node["children"]:
                yield from referenced_files(child, here)
        elif node["sourceTree"] == "<group>":
            yield here
    refs = list(referenced_files(objects[project["rootObject"]]["mainGroup"]))
    assert sorted(refs) == project_files(source, resources)
    for selected, xml in schemes.items():
        scheme_xml = ET.fromstring(xml)
        for element in scheme_xml.iter("BuildableReference"):
            target = objects[element.get("BlueprintIdentifier")]
            assert target["name"] == element.get("BlueprintName")
            assert objects[target["productReference"]]["path"] == element.get("BuildableName")
        expected_tests = {UNIT, UI} if selected == APP else set()
        assert {x.get("BlueprintName") for x in scheme_xml.findall(".//Testables//BuildableReference")} == expected_tests
        assert scheme_xml.find(".//LaunchAction//BuildableReference").get("BlueprintName") == selected
        assert scheme_xml.find(".//ProfileAction//BuildableReference").get("BlueprintName") == selected
        calls = scheme_xml.findall(".//LaunchAction//EnvironmentVariable")
        if selected == CLIP:
            assert [v.attrib for v in calls] == [dict(key="_XCAppClipURL", value=URL, isEnabled="YES")]
        else:
            assert not calls
    for t in TARGETS:
        target = objects[uid("target:" + t)]
        dep = {APP: CLIP, UNIT: APP, UI: APP}.get(t)
        assert [objects[d]["target"] for d in target["dependencies"]] == ([uid("target:" + dep)] if dep else [])
        phases = target["buildPhases"]
        assert len(phases) == (4 if t == APP else 3)
        for index, expected in [(0, source[t]), (2, resources_for(t, resources))]:
            actual = [objects[i]["fileRef"] for i in objects[phases[index]]["files"]]
            assert actual == [uid("ref:" + str(p)) for p in expected]
        if t == APP:
            embed = objects[phases[-1]]
            assert embed["isa"] == "PBXCopyFilesBuildPhase" and embed["dstSubfolderSpec"] == "16"
            assert embed["dstPath"] == "$(CONTENTS_FOLDER_PATH)/AppClips"
            assert [objects[x]["fileRef"] for x in embed["files"]] == [uid("product:" + CLIP)]
        if t == CLIP:
            assert target["productType"] == "com.apple.product-type.application.on-demand-install-capable"
        for cfg_id in objects[target["buildConfigurationList"]]["buildConfigurations"]:
            cfg = objects[cfg_id]["buildSettings"]
            assert cfg.get("CODE_SIGN_ENTITLEMENTS") == (str(ENTITLEMENTS[t]) if t in ENTITLEMENTS else None)
            assert (cfg["MARKETING_VERSION"], cfg["CURRENT_PROJECT_VERSION"]) == ("0.3.1", "4")
            if t == CLIP:
                assert cfg["SKIP_INSTALL"] == "YES" and cfg["PRODUCT_BUNDLE_IDENTIFIER"] == BUNDLE + ".Clip"
    assert source[LOCAL] == source[APP]
    assert set(source[CLIP]) & set(source[APP]) == {p for p in source[APP] if SHARED in p.parents}


def validate_inputs(source, resources):
    for key, batch in source.items():
        assert batch, "Missing Swift sources in " + key
    assert Path("NAUS/App.swift") in source[APP]
    assert any(SHARED in p.parents for p in source[CLIP]), "Missing shared Swift code"
    assert {p for p in source[CLIP] if SHARED not in p.parents} == {Path("NAUSClip/NAUSClipApp.swift")}
    for path in project_files(source, resources):
        assert (ROOT / path).exists(), path
    for target in APPS:
        entries = [p for p in source[target]
                   if re.search(r"^\s*@main\b", (ROOT / p).read_text(encoding="utf-8"), flags=re.M)]
        assert len(entries) == 1, (target, "Expected one Swift entry point", entries)
    assert (ROOT / CATALOG / "AppIcon.appiconset/Contents.json").is_file(), "Missing AppIcon"
    for t in (APP, CLIP):
        info = plistlib.loads((ROOT / (CLIP_INFO if t == CLIP else INFO)).read_bytes())
        fonts = {p.name for p in resources_for(t, resources) if p.suffix.lower() == ".ttf"}
        assert set(info.get("UIAppFonts", [])) == fonts, ("UIAppFonts resource mismatch", fonts)
        assert info["CFBundleIdentifier"] == "$(PRODUCT_BUNDLE_IDENTIFIER)"
        assert info["CFBundleVersion"] == "$(CURRENT_PROJECT_VERSION)"
        assert info["CFBundleShortVersionString"] == "$(MARKETING_VERSION)"
        entitlements = plistlib.loads((ROOT / ENTITLEMENTS[t]).read_bytes())
        domains = set(entitlements["com.apple.developer.associated-domains"])
        assert "appclips:naus.studio" in domains
        if t == CLIP:
            assert "NSAppClip" in info and not any(info["NSAppClip"].values())
            assert entitlements["com.apple.developer.on-demand-install-capable"] is True
            assert entitlements["com.apple.developer.parent-application-identifiers"] == ["$(AppIdentifierPrefix)" + BUNDLE]
            assert "applinks:naus.studio" not in domains
        else:
            assert "NSAppClip" not in info
            assert "applinks:naus.studio" in domains
            assert "com.apple.developer.parent-application-identifiers" not in entitlements


def main():
    global ROOT, PROJECT
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Validate the final on-disk project without changing it.")
    parser.add_argument("--root", type=Path, help="Project parent directory, e.g. extracted NAUS folder")
    args = parser.parse_args()
    if args.root:
        ROOT = args.root.resolve()
        PROJECT = ROOT / "NAUS.xcodeproj"
    source, resources = files()
    project = build(source, resources)
    schemes = {t: scheme(t) for t in APPS}
    validate(project, schemes, source, resources)
    validate_inputs(source, resources)
    pbx = PROJECT / "project.pbxproj"
    outputs = {pbx: "// !$*UTF8*$!\n" + openstep(project) + "\n"}
    for name, xml in schemes.items():
        outputs[PROJECT / "xcshareddata/xcschemes" / (name + ".xcscheme")] = xml
    for path, generated in outputs.items():
        if args.check:
            if not path.exists() or path.read_text(encoding="utf-8") != generated:
                raise SystemExit(f"Missing or stale {path.name}. Run {Path(__file__).name} to regenerate.")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(generated, encoding="utf-8")
    plutil = shutil.which("plutil") or SCRIPT.parents[2] / "tmp/swifttools/linux/usr/bin/plutil"
    if Path(plutil).is_file():
        subprocess.run([str(plutil), "-lint", "--", str(pbx), *[str(ROOT / p) for p in META]], check=True)
    print(", ".join(f"{k} {len(v)} Swift files" for k, v in source.items()))
    print(f"{len(resources)} app and {len(LIGHT)} App Clip resources, {len(objects)} verified objects.")
    print("Shared schemes NAUS, NAUSClip, NAUSLocal passed. Both test targets use NAUS.")


if __name__ == "__main__":
    objects = {}
    main()
