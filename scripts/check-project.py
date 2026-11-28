#!/usr/bin/env python3
"""RemoteAgent 工程静态自检。

不依赖 DevEco / Node：检查资源引用、相对导入、路由页面、明暗色板与基本语法配对，
用于 CI 和改 UI 后的快速回归。

用法:
    python3 scripts/check-project.py
"""

from __future__ import annotations

import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ETS_ROOT = os.path.join(ROOT, "entry/src/main/ets")
RES = os.path.join(ROOT, "entry/src/main/resources")


def rel(path: str) -> str:
    return os.path.relpath(path, ROOT)


def load_json(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def collect_resources() -> tuple[set[str], set[str], set[str]]:
    colors: set[str] = set()
    strings: set[str] = set()
    media: set[str] = set()
    for sub in ("base", "dark"):
        p = os.path.join(RES, sub, "element/color.json")
        if os.path.exists(p):
            colors.update(c["name"] for c in load_json(p)["color"])
    p = os.path.join(RES, "base/element/string.json")
    if os.path.exists(p):
        strings.update(c["name"] for c in load_json(p)["string"])
    for p in glob.glob(os.path.join(RES, "base/media/*")):
        if not p.endswith(".json"):
            media.add(os.path.splitext(os.path.basename(p))[0])
    return colors, strings, media


def check_resources(errors: list[str]) -> None:
    colors, strings, media = collect_resources()
    for path in glob.glob(os.path.join(ETS_ROOT, "**/*.ets"), recursive=True):
        text = open(path, encoding="utf-8").read()
        for kind, name in re.findall(r"\$r\('app\.(color|media|string)\.([A-Za-z0-9_]+)'\)", text):
            if kind == "color" and name not in colors:
                errors.append(f"{rel(path)}: 缺少颜色 {name}")
            if kind == "string" and name not in strings:
                errors.append(f"{rel(path)}: 缺少字符串 {name}")
            if kind == "media" and name not in media:
                errors.append(f"{rel(path)}: 缺少媒体资源 {name}")


def check_colors(errors: list[str]) -> None:
    base = {c["name"]: c["value"] for c in load_json(os.path.join(RES, "base/element/color.json"))["color"]}
    dark = {c["name"]: c["value"] for c in load_json(os.path.join(RES, "dark/element/color.json"))["color"]}
    for name in sorted(set(base) - set(dark)):
        errors.append(f"dark/color.json: 缺少 {name}")
    for name in sorted(set(dark) - set(base)):
        errors.append(f"base/color.json: 缺少 {name}")


def check_imports(errors: list[str]) -> None:
    for path in glob.glob(os.path.join(ETS_ROOT, "**/*.ets"), recursive=True):
        text = open(path, encoding="utf-8").read()
        for target in re.findall(r"from '(\.{1,2}/[^']+)'", text):
            resolved = os.path.normpath(os.path.join(os.path.dirname(path), target))
            if not (os.path.exists(resolved + ".ets") or os.path.exists(resolved + ".ts")):
                errors.append(f"{rel(path)}: 导入不存在 {target}")


def check_pages(errors: list[str]) -> None:
    pages = load_json(os.path.join(RES, "base/profile/main_pages.json"))["src"]
    for page in pages:
        if not os.path.exists(os.path.join(ETS_ROOT, page + ".ets")):
            errors.append(f"main_pages.json: 页面不存在 {page}.ets")
    profiles = ["form_config.json", "backup_config.json"]
    for name in profiles:
        if not os.path.exists(os.path.join(RES, "base/profile", name)):
            errors.append(f"缺少 profile/{name}")


def check_ability_sources(errors: list[str]) -> None:
    module = open(os.path.join(ROOT, "entry/src/main/module.json5"), encoding="utf-8").read()
    for src in re.findall(r'"srcEntry"\s*:\s*"(\.[^"]+)"', module):
        p = os.path.normpath(os.path.join(ROOT, "entry/src/main", src))
        if not os.path.exists(p):
            errors.append(f"module.json5: Ability 源文件不存在 {src}")


def check_braces(errors: list[str]) -> None:
    """粗粒度语法配对：跳过注释、单双引号字符串；模板字符串按普通文本处理。"""
    for path in glob.glob(os.path.join(ETS_ROOT, "**/*.ets"), recursive=True):
        text = open(path, encoding="utf-8").read()
        i, n, depth, state, quote = 0, len(text), 0, "code", ""
        while i < n:
            c = text[i]
            if state == "code":
                if c == "/" and i + 1 < n and text[i + 1] == "/":
                    state = "line"
                    i += 2
                    continue
                if c == "/" and i + 1 < n and text[i + 1] == "*":
                    state = "block"
                    i += 2
                    continue
                if c in ("'", '"'):
                    state, quote = "string", c
                    i += 1
                    continue
                if c == "`":
                    state = "template"
                    i += 1
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                    if depth < 0:
                        errors.append(f"{rel(path)}: 多余的 }}")
                        break
                i += 1
            elif state == "line":
                if c == "\n":
                    state = "code"
                i += 1
            elif state == "block":
                if c == "*" and i + 1 < n and text[i + 1] == "/":
                    state = "code"
                    i += 2
                    continue
                i += 1
            elif state == "string":
                if c == "\\":
                    i += 2
                    continue
                if c == quote:
                    state = "code"
                i += 1
            else:  # template
                if c == "\\":
                    i += 2
                    continue
                if c == "`":
                    state = "code"
                i += 1
        if depth != 0:
            errors.append(f"{rel(path)}: 花括号未配对 (depth={depth})")


def main() -> int:
    errors: list[str] = []
    warnings: list[str] = []
    check_resources(errors)
    check_colors(errors)
    check_imports(errors)
    check_pages(errors)
    check_ability_sources(errors)
    check_braces(errors)

    # 轻量提醒：文件里出现过长函数 / 硬编码颜色（不阻断）
    for path in glob.glob(os.path.join(ETS_ROOT, "**/*.ets"), recursive=True):
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r"\.fontColor\('#[0-9A-Fa-f]{6,8}'\)|\.backgroundColor\('#[0-9A-Fa-f]{6,8}'\)", text):
            if "widget/" not in path:
                warnings.append(f"{rel(path)}: 硬编码颜色 {m.group(0)[:24]}")
                break

    print(f"扫描 ETS: {len(glob.glob(os.path.join(ETS_ROOT, '**/*.ets'), recursive=True))} 个文件")
    print(f"资源: {len(collect_resources()[0])} 色 / {len(collect_resources()[1])} 字符串 / {len(collect_resources()[2])} 媒体")
    if warnings:
        print("\n提示:")
        for w in warnings:
            print(f"  · {w}")
    if errors:
        print("\n错误:")
        for e in errors:
            print(f"  ✗ {e}")
        print(f"\n结论：FAIL（{len(errors)} 个错误）")
        return 1
    print("\n结论：PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
