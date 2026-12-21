# 번들에 BUNDLE_INFO.txt와 THIRD_PARTY_LICENSES.txt를 쓴다 - build-windows.ps1 / build-linux.sh가 번들 Python으로 실행한다.
#   python bundle_info.py <dist_dir> <app_version> <node_version> <git_commit> <platform> <site_packages_label>
# BUNDLE_INFO.txt: 이 번들에 실제로 들어간 구성 요소 버전(문의 대응·재현용). 제어판 /api/version이 읽는다.
# THIRD_PARTY_LICENSES.txt: 번들에 포함된 Python 패키지/Node.js 모듈의 라이선스 목록(재배포 고지).
import datetime
import importlib.metadata as m
import json
import os
import platform
import sys

dist_dir, app_version, node_version, commit, platform_name, site_label = sys.argv[1:7]


def ver(n):
    try:
        return m.version(n)
    except Exception:
        return "unknown"


lines = [
    "bundle_version=" + app_version,
    "aiperf=" + ver("aiperf"),
    "mlflow=" + ver("mlflow"),
    "python=" + platform.python_version(),
    "node=" + node_version,
    "platform=" + platform_name,
    "git_commit=" + commit,
    "built_at=" + datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
]
open(os.path.join(dist_dir, "BUNDLE_INFO.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")


def lic(d):
    md = d.metadata
    expr = md.get("License-Expression")
    if expr:
        return expr
    cls = [c.split("::")[-1].strip() for c in (md.get_all("Classifier") or []) if c.startswith("License ::")]
    if cls:
        return "; ".join(cls)
    raw = (md.get("License") or "").strip().splitlines()
    return raw[0][:80] if raw else "UNKNOWN"


rows = sorted({(d.metadata["Name"], d.version, lic(d)) for d in m.distributions()}, key=lambda r: r[0].lower())
out = [
    "Ares for aiperf offline bundle v" + app_version + " - third-party components", "",
    "Each component is distributed under its own license; full license texts are in the",
    "package folders under " + site_label + " (*.dist-info) and control-panel/node_modules.", "",
    "[Runtimes]",
    "Python " + platform.python_version() + "  (PSF-2.0)  https://www.python.org",
    "Node.js " + node_version + "  (MIT)  https://nodejs.org", "",
    "[Python packages]",
]
out += ["%s %s  (%s)" % r for r in rows]
out += ["", "[Node.js modules (control-panel/node_modules)]"]
nm = os.path.join(dist_dir, "control-panel", "node_modules")
pkgs = []


def is_package_dir(root):
    parent = os.path.dirname(root)
    if os.path.basename(parent) == "node_modules":
        return True
    return os.path.basename(parent).startswith("@") and os.path.basename(os.path.dirname(parent)) == "node_modules"


for root, dirs, files in os.walk(nm):
    if "package.json" in files and is_package_dir(root):
        try:
            pj = json.load(open(os.path.join(root, "package.json"), encoding="utf-8"))
            license_value = pj.get("license") if isinstance(pj.get("license"), str) else "see package"
            pkgs.append((pj.get("name", os.path.basename(root)), pj.get("version", "?"), license_value))
        except Exception:
            pass
out += ["%s %s  (%s)" % p for p in sorted(set(pkgs))]
out += ["", "[Bundled web assets]", "xterm.js (MIT)  control-panel/public/vendor/xterm"]
open(os.path.join(dist_dir, "THIRD_PARTY_LICENSES.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print("BUNDLE_INFO.txt / THIRD_PARTY_LICENSES.txt written:", len(rows), "python packages,", len(set(pkgs)), "node modules")
