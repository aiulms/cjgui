package cjgui


/// Run a directory choice for a live window and copy the platform result.
func internalRendererChooseDirectory(session: UInt64): CjguiDirectoryChoice {
    let capacity: UInt32 = 4096u32
    let buffer = Array<UInt8>(Int64(capacity), repeat: 0u8)
    let chosen = Array<UInt8>(1, repeat: 0u8)
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        let rawBuffer = acquireArrayRawData(buffer)
        let rawChosen = acquireArrayRawData(chosen)
        status = cjgui_internal_renderer_choose_directory(session, rawBuffer.pointer, capacity,
            rawChosen.pointer)
        releaseArrayRawData(rawChosen)
        releaseArrayRawData(rawBuffer)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) { return CjguiDirectoryChoice.Failed }
    if (chosen[0] == 0u8) { return CjguiDirectoryChoice.Cancelled }
    var length: Int64 = 0
    while (length < Int64(capacity) && buffer[length] != 0u8) {
        length += 1
    }
    if (length == 0 || length == Int64(capacity)) { return CjguiDirectoryChoice.Failed }
    return CjguiDirectoryChoice.Selected(String.fromUtf8(buffer.slice(0, length)))
}

// Mirrors the macOS file choice ABI. The buffer is owned by the managed
// request and borrowed only for the duration of take.
let CJGUI_FILE_CHOICE_PATH_CAPACITY: Int64 = 4096

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_begin_file_choice(session: UInt64, request: CPointer<UInt64>): Int32
    func cjgui_internal_renderer_begin_save_file_choice_at(session: UInt64, suggestedName: CPointer<UInt8>,
        length: UInt32, directory: CPointer<UInt8>, directoryLength: UInt32, request: CPointer<UInt64>): Int32
    func cjgui_internal_renderer_take_file_choice(session: UInt64, request: UInt64,
        path: CPointer<UInt8>, capacity: UInt32, length: CPointer<UInt32>): Int32
}

@When[os == "macOS"]
private func fileChoiceFailure(status: Int32): String {
    return match (status) {
        case 4 => "busy"
        case 5 => "window_not_ready"
        case 7 => "invalid_selection"
        case 8 => "path_too_long"
        case 9 => "invalid_suggested_name"
        case 10 => "invalid_initial_directory"
        case _ => "panel_failed"
    }
}

@When[os == "macOS"]
func internalRendererBeginFileChoice(session: UInt64, suggestedSaveName: ?String,
    initialDirectory: String): (CjguiFileChoiceStart, UInt64) {
    var request = 0u64
    let status = if (let Some(name) <- suggestedSaveName) {
        if (name.size > 255) { return (CjguiFileChoiceStart.Failed("invalid_suggested_name"), 0u64) }
        if (initialDirectory.size >= CJGUI_FILE_CHOICE_PATH_CAPACITY) {
            return (CjguiFileChoiceStart.Failed("invalid_initial_directory"), 0u64)
        }
        let bytes = name.toArray()
        let directory = initialDirectory.toArray()
        unsafe {
            let borrowed = acquireArrayRawData(bytes)
            let borrowedDirectory = acquireArrayRawData(directory)
            let result = cjgui_internal_renderer_begin_save_file_choice_at(session, borrowed.pointer,
                UInt32(bytes.size), borrowedDirectory.pointer, UInt32(directory.size), inout request)
            releaseArrayRawData(borrowedDirectory)
            releaseArrayRawData(borrowed)
            result
        }
    } else {
        unsafe { cjgui_internal_renderer_begin_file_choice(session, inout request) }
    }
    if (status == 1 && request != 0u64) { return (CjguiFileChoiceStart.Pending, request) }
    return (CjguiFileChoiceStart.Failed(fileChoiceFailure(status)), 0u64)
}

@When[os != "macOS"]
func internalRendererBeginFileChoice(session: UInt64, suggestedSaveName: ?String,
    initialDirectory: String): (CjguiFileChoiceStart, UInt64) {
    return (CjguiFileChoiceStart.Failed("unsupported_platform"), 0u64)
}

@When[os == "macOS"]
func internalRendererTakeFileChoice(session: UInt64, request: UInt64,
    buffer: Array<UInt8>): ?CjguiFileChoiceResult {
    var length = 0u32
    let status = unsafe {
        let borrowed = acquireArrayRawData(buffer)
        let value = cjgui_internal_renderer_take_file_choice(session, request, borrowed.pointer,
            UInt32(buffer.size), inout length)
        releaseArrayRawData(borrowed)
        value
    }
    if (status == 0 || status == 1) { return None }
    if (status == 3) { return Some(CjguiFileChoiceResult.Cancelled) }
    if (status != 2) { return Some(CjguiFileChoiceResult.Failed(fileChoiceFailure(status))) }
    if (length == 0u32 || Int64(length) > buffer.size) {
        return Some(CjguiFileChoiceResult.Failed("invalid_selection"))
    }
    return Some(CjguiFileChoiceResult.Selected(String.fromUtf8(buffer.slice(0, Int64(length)))))
}

@When[os != "macOS"]
func internalRendererTakeFileChoice(session: UInt64, request: UInt64,
    buffer: Array<UInt8>): ?CjguiFileChoiceResult { return None }
