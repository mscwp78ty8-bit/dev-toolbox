import plistlib
import sys

WT = {
    "Bundle ID": "com.tencent.inputmethod.wetype",
    "Input Mode": "com.tencent.inputmethod.wetype.pinyin",
    "InputSourceKind": "Input Mode",
}

path = sys.argv[1]
with open(path, "rb") as f:
    pl = plistlib.load(f)

enabled = [d for d in pl.get("AppleEnabledInputSources", []) if d.get("InputSourceKind") != "Keyboard Layout"]
enabled = [WT] + [d for d in enabled if d.get("Bundle ID") != "com.tencent.inputmethod.wetype"]

pl["AppleEnabledInputSources"] = enabled
pl["AppleSelectedInputSources"] = [WT]
pl["AppleInputSourceHistory"] = [WT]
pl["AppleCurrentKeyboardLayoutInputSourceID"] = "com.tencent.inputmethod.wetype.pinyin"

with open(path, "wb") as f:
    plistlib.dump(pl, f)

print("新 EnabledInputSources:")
for d in enabled:
    print("   ", d)