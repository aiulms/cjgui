package cjgui_prototype_host

import std.collection.*
import std.env.*
import std.fs.*

// ——— 交付物资源定位（模板 / 模型工具）———
//
// 宿主随 app bundle 携带 `prototype-templates/` 与 `model-tools/`。定位顺序：
// 1. `CJGUI_PROTOTYPE_RESOURCES` 显式覆盖（开发/测试用）；
// 2. 本进程可执行文件（`getCommandLine()` 的 argv[0]，Finder/run.sh 都是绝对路径）
//    所在 `.app/Contents/MacOS` 推导出的 `Contents/Resources`；
// 3. 当前工作目录（仓库内直接运行时 app 目录）。
// 解析只依赖包内相对结构，不含作者机器绝对路径；找不到时返回空串由调用方具名降级。

/// 本进程的 argv[0]（Finder 与 run.sh 启动时均为可执行文件绝对路径）。
func prototypeCommandLinePath(): String {
    let command = getCommandLine()
    if (command.size > 0) {
        return command[0]
    }
    return ""
}

func prototypeIsExistingDirectory(path: String): Bool {
    if (path.size == 0) {
        return false
    }
    try {
        return File(path, OpenMode.Read).info.isDirectory()
    } catch (_: Exception) {
        return false
    }
}

private func prototypeResourceRootCandidates(): ArrayList<String> {
    let candidates = ArrayList<String>()
    let override = getVariable("CJGUI_PROTOTYPE_RESOURCES")
    if (let Some(value) <- override) {
        candidates.add(value)
    }
    let command = prototypeCommandLinePath()
    if (command.size > 0) {
        // .../CJGUIPrototypeHost.app/Contents/MacOS/CJGUIPrototypeHost -> Resources
        let macOSDir = prototypeParentDirectory(command)
        let contentsDir = prototypeParentDirectory(macOSDir)
        candidates.add("${contentsDir}/Resources")
    }
    let working = try {
        getWorkingDirectory().toString()
    } catch (_: Exception) {
        ""
    }
    if (working.size > 0) {
        candidates.add(working)
    }
    return candidates
}

/// 解析随包分发的资源目录（如 `prototype-templates`、`model-tools`）；
/// 逐个候选检查目录存在，命中即返回绝对路径，全部未命中返回 ""。
func prototypeResolveBundledDirectory(name: String): String {
    let working = try {
        getWorkingDirectory().toString()
    } catch (_: Exception) {
        ""
    }
    for (root in prototypeResourceRootCandidates()) {
        var candidate = "${root}/${name}"
        // argv[0] may itself be relative (direct binary launch); the connection
        // document must carry a path an external model can execute as-is.
        if (!candidate.startsWith("/") && working.size > 0) {
            candidate = "${working}/${candidate}"
        }
        if (prototypeIsExistingDirectory(candidate)) {
            return candidate
        }
    }
    return ""
}

/// 新建项目的默认父目录：`$HOME/CJGUI 原型项目`（不触碰 Desktop/Documents 的系统权限）。
func prototypeDefaultProjectsDirectory(): String {
    for (entry in getVariables()) {
        if (entry[0] == "HOME" && entry[1].size > 0) {
            return "${entry[1]}/CJGUI 原型项目"
        }
    }
    return "CJGUI 原型项目"
}
