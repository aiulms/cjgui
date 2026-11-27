package cjgui_shared_operation_core

import std.fs.*

@When[os == "macOS"]
foreign {
    func renamex_np(from: CString, to: CString, flags: UInt32): Int32
}

/// Experimental. Publishes a closed temporary file on the destination volume
/// to a new path. The caller owns temporary-file cleanup and failure reporting.
/// On macOS, Darwin RENAME_EXCL checks exclusivity at the publication point.
@When[os == "macOS"]
public func cjguiPublishNewFile(from: Path, to: Path): Unit {
    // Darwin <sys/stdio.h> RENAME_EXCL also covers a competing create after
    // the Cangjie 1.1.3 std.fs.rename existence check.
    let renameExclusive: UInt32 = 0x00000004u32
    let fromName = unsafe { LibC.mallocCString(from.toString()) }
    try (source = fromName.asResource()) {
        let toName = unsafe { LibC.mallocCString(to.toString()) }
        try (destination = toName.asResource()) {
            if (unsafe { renamex_np(source.value, destination.value, renameExclusive) } != 0) {
                throw Exception("file_publication_failed")
            }
        }
    }
}

/// Experimental. Other platforms retain the standard-library publication
/// with overwrite disabled.
@When[os != "macOS"]
public func cjguiPublishNewFile(from: Path, to: Path): Unit {
    rename(from, to: to, overwrite: false)
}
