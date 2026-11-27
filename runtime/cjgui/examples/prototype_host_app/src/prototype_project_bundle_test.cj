package cjgui_prototype_host

import std.fs.*
import std.unittest.*

@Test
func prototypeProjectBundleRejectsRecursiveOversize(): Unit {
    let root = Directory.createTemp("/tmp")
    try {
        let first = Path("${root.toString()}/a")
        let second = Path("${root.toString()}/b")
        Directory.create(first, recursive: true)
        Directory.create(second, recursive: true)
        File.writeTo(first.join("one.bin"), Array<Byte>(30 * 1024, repeat: 0x61u8))
        File.writeTo(second.join("two.bin"), Array<Byte>(30 * 1024, repeat: 0x62u8))
        File.writeTo(root.join("prototype.json"), "{}".toArray())
        let refused = prototypeProjectBundleExport(root.toString(), "oversize")
        @Assert(refused.ok, false)
        @Assert(refused.reason.contains("上限"), true)
        // 拒绝不得改变当前项目：两个 30KiB 原文仍在，未被截断或删除。
        @Assert(File.readFrom(first.join("one.bin")).size == 30 * 1024, true)
        @Assert(File.readFrom(second.join("two.bin")).size == 30 * 1024, true)
        let small = Directory.createTemp("/tmp")
        File.writeTo(small.join("prototype.json"), "{}".toArray())
        let accepted = prototypeProjectBundleExport(small.toString(), "small")
        @Assert(accepted.ok, true)
        let _ = removeIfExists(small, recursive: true)
    } finally {
        let _ = removeIfExists(root, recursive: true)
    }
}
