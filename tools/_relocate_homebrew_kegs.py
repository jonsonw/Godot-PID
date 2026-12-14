#!/usr/bin/env python3
# tools/_relocate_homebrew_kegs.py  (one-off probe / probe, delete after use)
# One-off: finish the pour step Homebrew normally does inside its sandbox — rewrite
# @@HOMEBREW_PREFIX@@ in Mach-O load commands (LC_LOAD_DYLIB / LC_RPATH / LC_ID) and in
# text config files, then re-sign modified Mach-O binaries ad-hoc.
# 一次性脚本：补完 Homebrew 本应在沙箱内完成的 pour 重定位——把 Mach-O 加载命令
# （LC_LOAD_DYLIB / LC_RPATH / LC_ID）与文本配置里的 @@HOMEBREW_PREFIX@@ 重写为
# /opt/homebrew，并对改动的 Mach-O 重新做 ad-hoc 签名。
import os
import subprocess
import sys

PREFIX = "/opt/homebrew"
# Two placeholder variants exist in relocatable bottles / 瓶内有两类占位符：
REWRITES = [
    ("@@HOMEBREW_PREFIX@@", "/opt/homebrew"),
    ("@@HOMEBREW_CELLAR@@", "/opt/homebrew/Cellar"),
]
KEGS = [
    "brotli", "giflib", "gnupg", "gnutls", "gpgme", "gpgmepp", "graphite2",
    "harfbuzz", "icu4c@79", "jpeg-turbo", "libassuan", "libgcrypt",
    "libgpg-error", "libidn2", "libksba", "libtasn1", "libtiff", "libusb",
    "little-cms2", "lz4", "nettle", "npth", "nspr", "nss", "openjpeg",
    "p11-kit", "pinentry", "webp", "zstd", "poppler",
]


def is_macho(path: str) -> bool:
    try:
        with open(path, "rb") as f:
            magic = f.read(8)
    except OSError:
        return False
    if len(magic) < 4:
        return False
    import struct
    m = struct.unpack("<I", magic[:4])[0]
    return m in (0xFEEDFACF, 0xCFFAEDFE, 0xFEEDFACE, 0xCAFEBEDB) or \
        m in (0xCFFAEDFE, 0xBEBAFECA) or magic[:4] in (b"\xcf\xfa\xed\xfe",
                                                       b"\xfe\xed\xfa\xce",
                                                       b"\xce\xfa\xed\xfe",
                                                       b"\xca\xfe\xba\xbe")


def patched(cmd: list) -> str:
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        return " ".join(["ERR", r.stderr.strip().splitlines()[0] if r.stderr.strip() else "?"])
    return ""


def relocate_binary(path: str) -> list:
    """Rewrite placeholder load commands; returns error list. 重写加载命令并重签。"""
    errs = []
    # LC_LOAD_DYLIB entries / 加载项
    otool = subprocess.run(["/usr/bin/otool", "-L", path], capture_output=True, text=True)
    for line in otool.stdout.splitlines()[1:]:
        parts = line.strip().split(" (compatibility")
        if parts:
            old = parts[0].strip()
            new = old
            for ph, rep in REWRITES:
                new = new.replace(ph, rep)
            if new != old:
                e = patched(["/usr/bin/install_name_tool", "-change", old, new, path])
                if e:
                    errs.append(e)
    # LC_RPATH entries / 运行路径项
    otool_l = subprocess.run(["/usr/bin/otool", "-l", path], capture_output=True, text=True)
    lines = otool_l.stdout.splitlines()
    for i, line in enumerate(lines):
        if "LC_RPATH" in line and i + 1 < len(lines) and "path" in lines[i + 1]:
            old = lines[i + 1].strip().split(" (offset")[0].split()[1]
            new = old
            for ph, rep in REWRITES:
                new = new.replace(ph, rep)
            if new != old:
                e = patched(["/usr/bin/install_name_tool", "-rpath", old, new, path])
                if e:
                    errs.append(e)
    # LC_ID for dylibs / 动态库自身安装名
    if path.endswith(".dylib") or ".dylib." in path:
        otool_id = subprocess.run(["/usr/bin/otool", "-D", path],
                                  capture_output=True, text=True)
        for line in otool_id.stdout.splitlines()[1:]:
            name = line.strip()
            new = name
            for ph, rep in REWRITES:
                new = new.replace(ph, rep)
            if new != name:
                e = patched(["/usr/bin/install_name_tool", "-id", new, path])
                if e:
                    errs.append(e)
    if errs or True:
        e = patched(["/usr/bin/codesign", "-f", "-s", "-", path])
        if e:
            errs.append(e)
    return errs


def main() -> None:
    total_macho = 0
    total_text = 0
    problems = []
    for keg in KEGS:
        base = os.path.join(PREFIX, "Cellar", keg)
        if not os.path.isdir(base):
            problems.append("missing keg %s" % keg)
            continue
        for root, dirs, files in os.walk(base):
            for fn in files:
                p = os.path.join(root, fn)
                if os.path.islink(p):
                    continue
                if is_macho(p):
                    total_macho += 1
                    errs = relocate_binary(p)
                    if errs:
                        problems.append("%s: %s" % (p, errs[:2]))
                else:
                    try:
                        with open(p, "rb") as f:
                            raw = f.read()
                        if any(ph.encode() in raw for ph, _r in REWRITES) \
                                and b"\x00" not in raw[:4096]:
                            with open(p, "r", encoding="utf-8", errors="replace") as f:
                                text = f.read()
                            new_text = text
                            for ph, rep in REWRITES:
                                new_text = new_text.replace(ph, rep)
                            if new_text != text:
                                with open(p, "w", encoding="utf-8") as f:
                                    f.write(new_text)
                                total_text += 1
                    except (OSError, UnicodeDecodeError):
                        pass
    print("macho relocated: %d, text patched: %d" % (total_macho, total_text))
    if problems:
        print("PROBLEMS (%d):" % len(problems))
        for q in problems[:20]:
            print("  " + q)
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
