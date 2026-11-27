package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*

/// One application collection served through the shared catalog and range contract.
class PrototypeCollectionIndex {
    let resourceId: Int64
    let semanticId: String
    private let projection = CjguiComposableUiCollectionIndexProjection()

    init(resourceId: Int64, semanticId: String) {
        this.resourceId = resourceId
        this.semanticId = semanticId
    }

    private func text(domain: PrototypeProjectDomain, first: Int64, last: Int64,
        focus: ?String): String {
        return projection.project({ version: Int64 =>
            domain.collectionIndexText(version, first, last, semanticId: semanticId, focusedKey: focus) })
    }

    func resource(domain: PrototypeProjectDomain, first: Int64, last: Int64,
        focus!: ?String = None,
        scope!: ArrayList<CjguiSharedOperationField> = ArrayList<CjguiSharedOperationField>()):
        CjguiSharedOperationResource {
        let indexText = text(domain, first, last, focus)
        let fields = ArrayList<CjguiSharedOperationField>(scope)
        fields.add(CjguiSharedOperationField("collection", CjguiSharedOperationValue.string(semanticId)))
        fields.add(CjguiSharedOperationField("encoding",
            CjguiSharedOperationValue.string(CJGUI_COMPOSABLE_UI_COLLECTION_INDEX_ENCODING)))
        fields.add(CjguiSharedOperationField("total", CjguiSharedOperationValue.integer(domain.recordCount())))
        fields.add(CjguiSharedOperationField("visible", CjguiSharedOperationValue.integer(domain.visibleIndices().size)))
        fields.add(CjguiSharedOperationField("materializedStart", CjguiSharedOperationValue.integer(first)))
        fields.add(CjguiSharedOperationField("materializedEnd", CjguiSharedOperationValue.integer(last)))
        fields.add(CjguiSharedOperationField("selectedKey", CjguiSharedOperationValue.string(domain.selectedKey())))
        fields.add(CjguiSharedOperationField("indexBytes", CjguiSharedOperationValue.integer(cjguiUtf8Length(indexText))))
        fields.add(CjguiSharedOperationField("version", CjguiSharedOperationValue.integer(projection.currentVersion())))
        return CjguiSharedOperationResource(resourceId, "${semanticId}-index", fields)
    }

    func read(domain: PrototypeProjectDomain, first: Int64, last: Int64,
        start: Int64, end: Int64, expectedVersion: Int64, focus!: ?String = None): CjguiSharedOperationRangeRead {
        let indexText = text(domain, first, last, focus)
        let version = projection.currentVersion()
        if (expectedVersion >= 0 && expectedVersion != version) {
            return CjguiSharedOperationRangeRead(false, true, resourceId, version, start, end, "", "version_conflict")
        }
        let slice = cjguiComposableUiCollectionIndexRange(indexText, version, start, end)
        if (!slice.complete) {
            return CjguiSharedOperationRangeRead(false, false, resourceId, version, start, end, "", slice.pendingReason)
        }
        return CjguiSharedOperationRangeRead(true, false, resourceId, version,
            slice.actualStart, slice.actualStart + slice.byteCount(), slice.content, "available")
    }
}

/// Each declared list/card region has its own index and visible semantics.
/// The numeric resource scope is within this workspace connection.
func prototypeWorkspaceCollectionRegions(workspace: PrototypeWorkspace):
    ArrayList<(Int64, PrototypeWorkspaceRegion)> {
    let result = ArrayList<(Int64, PrototypeWorkspaceRegion)>()
    for (position in 0..workspace.regions.size) {
        let region = workspace.regions[position]
        if (region.viewKind == "list" || region.viewKind == "cards") {
            result.add((PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID + position, region))
        }
    }
    return result
}

func prototypeWorkspaceCollectionSemanticId(regionId: String): String {
    return "workspace-list-pane-${regionId}"
}

class PrototypeWorkspaceCollection {
    let region: PrototypeWorkspaceRegion
    let domain: PrototypeProjectDomain
    let index: PrototypeCollectionIndex

    init(resourceId: Int64, region: PrototypeWorkspaceRegion, domain: PrototypeProjectDomain) {
        this.region = region
        this.domain = domain
        this.index = PrototypeCollectionIndex(resourceId, prototypeWorkspaceCollectionSemanticId(region.id))
    }
}
