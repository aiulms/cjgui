package cjgui

/// Current public geometry epochs, read at the exact point where a synchronous operation needs them.
interface CjguiWindowGeometryVersions {
    func layoutVersionForGeometry(): Int64
    func transformVersionForGeometry(): Int64
}
