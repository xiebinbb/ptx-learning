"""PTX 静态校验。

本机（macOS / Apple Silicon）没有 ptxas，无法真正组装 PTX，
所以这里用一组结构检查兜底，至少能抓住最常见的手写错误：

  1. 缺少 .version / .target / .address_size
  2. 大括号不配平
  3. 使用了未声明的寄存器
  4. 使用的编号超出声明的寄存器数量（%r4 但只声明 %r<4>）

跑法：make check
"""

import re
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
EXAMPLES = sorted((ROOT / "examples").glob("*.ptx"))

# ---- 版本契约（见 docs/00-versions.md）----
# 全仓库钉死一组版本；改这里等于全仓库升级，按 docs/00-versions.md 的步骤走。
PINNED_VERSION = "8.5"
PINNED_TARGET = "sm_75"

# 需要更高架构的示例白名单：文件名 -> (target, 原因)
# 放宽的只有 .target，.version 仍然必须是 PINNED_VERSION。
ADVANCED: dict[str, tuple[str, str]] = {
    # 例："10-cp-async.ptx": ("sm_80", "cp.async 需要 Ampere 及以上"),
}

VALID_ARCHS = {f"sm_{cc}" for cc in (75, 80, 86, 89, 90, 100, 120)}

# 硬件内建的特殊寄存器，不需要声明
SPECIAL = {
    "tid", "ntid", "ctaid", "nctaid", "laneid", "warpid", "nwarpid",
    "smid", "gridid", "clock", "clock64", "lanemask_eq", "lanemask_le",
    "lanemask_lt", "lanemask_ge", "lanemask_gt",
}

DECL_RE = re.compile(
    r"\.reg\s+\.(?:pred|b|u|s|f)(?:\d+)?\s+(%[A-Za-z_]\w*)\s*<\s*(\d+)\s*>"
)
REG_RE = re.compile(r"%([A-Za-z_]\w*)")
VERSION_RE = re.compile(r"^\.version\s+(\S+)", re.MULTILINE)
TARGET_RE = re.compile(r"^\.target\s+(\S+)", re.MULTILINE)


def lint(text: str, filename: str = "") -> list[str]:
    """返回错误信息列表，空列表表示通过。"""
    errors: list[str] = []

    for need in (".version", ".target", ".address_size"):
        if need not in text:
            errors.append(f"缺少 {need}")

    # ---- 版本契约：.version 必须钉死，.target 只允许白名单放宽 ----
    m = VERSION_RE.search(text)
    if m and m.group(1) != PINNED_VERSION:
        errors.append(
            f".version 是 {m.group(1)}，本仓库钉的是 {PINNED_VERSION}"
            f"（见 docs/00-versions.md）"
        )

    m = TARGET_RE.search(text)
    if m:
        target = m.group(1)
        if target not in VALID_ARCHS:
            errors.append(f"未知架构 .target {target}")
        elif target != PINNED_TARGET:
            if filename not in ADVANCED:
                errors.append(
                    f".target 是 {target}，默认必须是 {PINNED_TARGET}；"
                    f"确实需要更高架构请加进 ADVANCED 白名单"
                )
            elif ADVANCED[filename][0] != target:
                errors.append(
                    f"ADVANCED 白名单声明 {ADVANCED[filename][0]}，文件里却写 {target}"
                )

    if text.count("{") != text.count("}"):
        errors.append("大括号不配平")

    decls = {name[1:]: int(count) for name, count in DECL_RE.findall(text)}
    if not decls:
        errors.append("没有任何 .reg 声明")

    body = DECL_RE.sub("", text)  # 去掉声明，剩下的才是使用

    for name in REG_RE.findall(body):
        if name in SPECIAL:
            continue
        # 找最长的、能作为前缀的声明基名：rd 优先于 r
        base = max(
            (b for b in decls if name.startswith(b) and name[len(b):].isdigit()),
            key=len,
            default=None,
        )
        if base is None:
            if name not in decls:
                errors.append(f"未声明的寄存器 %{name}")
            continue
        idx = int(name[len(base):])
        if idx >= decls[base]:
            errors.append(
                f"寄存器 %{name} 超出声明范围（只声明了 {decls[base]} 个 %{base}<{decls[base]}>）"
            )

    return errors


class LintTests(unittest.TestCase):
    def test_examples_exist(self):
        self.assertTrue(EXAMPLES, "examples/ 下没有任何 .ptx 文件")

    def test_examples_pass(self):
        for path in EXAMPLES:
            with self.subTest(example=path.name):
                errors = lint(path.read_text(encoding="utf-8"), path.name)
                self.assertEqual(errors, [], f"{path.name}: {errors}")

    def test_catches_undeclared_register(self):
        bad = ".version 8.5\n.target sm_75\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; add.u32 %r5, %r0, %r1; ret; }"
        self.assertTrue(any("超出" in e or "未声明" in e for e in lint(bad)))

    def test_catches_unbalanced_braces(self):
        bad = ".version 8.5\n.target sm_75\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret;"
        self.assertIn("大括号不配平", lint(bad))

    def test_catches_missing_version(self):
        bad = ".target sm_75\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        self.assertTrue(any(".version" in e for e in lint(bad)))

    def test_catches_version_drift(self):
        bad = ".version 9.0\n.target sm_75\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        self.assertTrue(
            any("钉的是 8.5" in e for e in lint(bad)),
            "版本漂移必须被抓住，否则讲义和示例会对不上",
        )

    def test_catches_target_drift(self):
        bad = ".version 8.5\n.target sm_90\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        errors = lint(bad)
        self.assertTrue(any("默认必须是 sm_75" in e for e in errors))
        self.assertTrue(any("ADVANCED" in e for e in errors))

    def test_rejects_unknown_arch(self):
        bad = ".version 8.5\n.target sm_42\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        self.assertTrue(any("未知架构" in e for e in lint(bad)))

    def test_advanced_allowlist_permits_target(self):
        src = ".version 8.5\n.target sm_80\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        with mock.patch.dict(ADVANCED, {"10-cp-async.ptx": ("sm_80", "cp.async")}):
            self.assertEqual(lint(src, "10-cp-async.ptx"), [])

    def test_advanced_allowlist_target_must_match(self):
        src = ".version 8.5\n.target sm_90\n.address_size 64\n" \
              ".entry k() { .reg .b32 %r<2>; ret; }"
        with mock.patch.dict(ADVANCED, {"10-cp-async.ptx": ("sm_80", "cp.async")}):
            self.assertTrue(
                any("却写" in e for e in lint(src, "10-cp-async.ptx"))
            )



if __name__ == "__main__":
    unittest.main()
