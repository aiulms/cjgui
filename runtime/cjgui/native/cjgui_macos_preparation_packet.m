#import "cjgui_macos_preparation_packet.h"
#import <objc/runtime.h>
#include <stdatomic.h>

#ifdef CJGUI_INTERNAL_TESTING
static BOOL gCjguiOwnedPreparationAllocationFailureTest;
#endif

// Owned declaration bytes share the existing preparation slot and main wake.
// A valid private graph already caps declaration bytes at 2MiB and semantic
// help at 8KiB/node. 4MiB admits that full payload plus eight PODs/metadata;
// 16MiB globally bounds simultaneous transport without changing node limits.
static const uint64_t kCjguiPreparationOwnedSlotBytes = 4u*1024u*1024u;
static const uint64_t kCjguiPreparationOwnedGlobalBytes = 16u*1024u*1024u;
enum { CjguiOwnedMixedNodeCapacity = 32, CjguiOwnedMixedStringCapacity = 9 * CjguiOwnedMixedNodeCapacity };
static _Atomic(uint64_t) gCjguiPreparationOwnedBytes;
static _Atomic(uint64_t) gCjguiPreparationOwnedSlotBytes[CjguiMacNativeSessionCapacity];
static _Atomic(uint64_t) gCjguiPreparationOwnedCapacityNeed[CjguiMacNativeSessionCapacity];
void cjgui_internal_renderer_owner_notify_work(void);
@interface CjguiOwnedPreparationOperation () {
@public
    CjguiInternalRendererPreparationOperation operation;
    uint64_t words[32]; int64_t signedWords[32];
    uint64_t reservedBytes; NSUInteger slotIndex;
}
@end
@implementation CjguiOwnedPreparationOperation
- (const CjguiInternalRendererPreparationOperation *)wire { return &operation; }
- (uint64_t)byteCharge { return reservedBytes; }
- (void)dealloc {
    if(operation.strings) {
        for(uint32_t i=0;i<operation.stringCount;i++) free((void *)operation.strings[i]);
        free((void *)operation.strings);
    }
    free((void *)operation.nodes); free((void *)operation.geometry);
    free((void *)operation.commandRows);
    if(reservedBytes) {
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedSlotBytes[slotIndex],reservedBytes,memory_order_acq_rel);
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedBytes,reservedBytes,memory_order_acq_rel);
        // A capacity waiter is an actual wake subscriber, not a polling loop.
        cjgui_internal_renderer_owner_notify_work();
    }
}
@end

static BOOL CjguiOwnedPreparationCapacity(NSUInteger index,uint64_t bytes) {
    uint64_t local=atomic_load_explicit(&gCjguiPreparationOwnedSlotBytes[index],memory_order_acquire);
    uint64_t global=atomic_load_explicit(&gCjguiPreparationOwnedBytes,memory_order_acquire);
    return bytes<=kCjguiPreparationOwnedSlotBytes && local<=kCjguiPreparationOwnedSlotBytes-bytes &&
        bytes<=kCjguiPreparationOwnedGlobalBytes && global<=kCjguiPreparationOwnedGlobalBytes-bytes;
}
static BOOL CjguiOwnedPreparationReserve(NSUInteger index,uint64_t bytes) {
    uint64_t value=atomic_load_explicit(&gCjguiPreparationOwnedSlotBytes[index],memory_order_acquire);
    do {
        if(bytes>kCjguiPreparationOwnedSlotBytes || value>kCjguiPreparationOwnedSlotBytes-bytes)return NO;
    }while(!atomic_compare_exchange_weak(&gCjguiPreparationOwnedSlotBytes[index],&value,value+bytes));
    value=atomic_load_explicit(&gCjguiPreparationOwnedBytes,memory_order_acquire);
    do {
        if(bytes>kCjguiPreparationOwnedGlobalBytes || value>kCjguiPreparationOwnedGlobalBytes-bytes) {
            atomic_fetch_sub(&gCjguiPreparationOwnedSlotBytes[index],bytes);return NO;
        }
    }while(!atomic_compare_exchange_weak(&gCjguiPreparationOwnedBytes,&value,value+bytes));
    return YES;
}
_Static_assert(CJGUI_PREPARATION_COMMAND_BATCH_CAPACITY * CjguiPreparedMenuItemStrings <= CjguiOwnedMixedStringCapacity,
    "owned command strings must fit the admission scratch buffer");

static CjguiInternalRendererStatus CjguiOwnedPreparationSize(
    const CjguiInternalRendererPreparationOperation *r,uint64_t *bytes,
    size_t lengths[CjguiOwnedMixedStringCapacity]) {
    if(!r || r->kind<1 || r->kind>CJGUI_PREPARATION_OPERATION_COMMAND_BATCH || !bytes)
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    BOOL node=r->kind==CJGUI_PREPARATION_OPERATION_DECLARE || r->kind==CJGUI_PREPARATION_OPERATION_REUSE ||
        r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES;
    uint32_t nodeLimit=r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES
        ? CjguiOwnedMixedNodeCapacity : CJGUI_PRIVATE_PREPARATION_BATCH_CAPACITY;
    if(node && (!r->count || r->count>nodeLimit || !r->nodes || !r->geometry ||
        r->firstIndex>UINT32_MAX-r->count || r->stringCount!=r->count*9u))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if(r->kind==CJGUI_PREPARATION_OPERATION_MIXED_NODES && r->values32 &&
        (r->values32[0] >> r->count))return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    uint32_t expectedStrings=r->kind==CJGUI_PREPARATION_OPERATION_IMAGE?2u:
        (r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_ITEM?4u:0u);
    BOOL commands=r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH;
    if(commands) {
        if(!r->count || r->count>CJGUI_PREPARATION_COMMAND_BATCH_CAPACITY || !r->commandRows ||
            r->stringCount!=r->count*CjguiPreparedMenuItemStrings || r->firstIndex>UINT32_MAX-r->count)
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    } else if(!node && (r->count || r->stringCount!=expectedStrings))
        return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    if(r->stringCount && !r->strings)return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR;
    size_t rowBytes=commands?sizeof(*r->commandRows):sizeof(*r->nodes)+sizeof(*r->geometry);
    uint64_t total=class_getInstanceSize([CjguiOwnedPreparationOperation class])+
        (uint64_t)r->count*rowBytes+
        (uint64_t)r->stringCount*sizeof(char *);
    for(uint32_t i=0;i<r->stringCount;i++) {
        size_t limit=node && i%9u==8u ? 8192u : 2u*1024u*1024u;
        lengths[i]=r->strings[i]?strnlen(r->strings[i],limit+1u):0;
        if(lengths[i]>limit || total>kCjguiPreparationOwnedSlotBytes-lengths[i]-1u)
            return CJGUI_INTERNAL_RENDERER_TEXT_RESOURCE_BUDGET_EXCEEDED;
        total+=lengths[i]+1u;
    }
    *bytes=total;return CJGUI_INTERNAL_RENDERER_OK;
}
static CjguiOwnedPreparationOperation *CjguiCopyOwnedPreparation(NSUInteger index,
    const CjguiInternalRendererPreparationOperation *r,uint64_t bytes,
    const size_t lengths[CjguiOwnedMixedStringCapacity]) {
    CjguiOwnedPreparationOperation *p;
#ifdef CJGUI_INTERNAL_TESTING
    p=gCjguiOwnedPreparationAllocationFailureTest?nil:[CjguiOwnedPreparationOperation new];
#else
    p=[CjguiOwnedPreparationOperation new];
#endif
    if(!p) {
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedSlotBytes[index],bytes,memory_order_acq_rel);
        atomic_fetch_sub_explicit(&gCjguiPreparationOwnedBytes,bytes,memory_order_acq_rel);
        cjgui_internal_renderer_owner_notify_work();
        return nil;
    }
    p->reservedBytes=bytes;p->slotIndex=index;
    p->operation.kind=r->kind;p->operation.firstIndex=r->firstIndex;p->operation.count=r->count;
    p->operation.stringCount=r->stringCount;
    if(r->values32)memcpy(p->words,r->values32,sizeof(p->words));
    if(r->signedValues32)memcpy(p->signedWords,r->signedValues32,sizeof(p->signedWords));
    p->operation.values32=p->words;p->operation.signedValues32=p->signedWords;
    if(r->kind==CJGUI_PREPARATION_OPERATION_COMMAND_BATCH) {
        size_t size=(size_t)r->count*sizeof(*r->commandRows);
        void *commands=malloc(size);
        if(!commands)return nil;
        memcpy(commands,r->commandRows,size);
        p->operation.commandRows=commands;
    } else if(r->count) {
        void *nodes=malloc((size_t)r->count*sizeof(*r->nodes));p->operation.nodes=nodes;
        void *geometry=malloc((size_t)r->count*sizeof(*r->geometry));p->operation.geometry=geometry;
        if(!nodes || !geometry)return nil;
        memcpy(nodes,r->nodes,(size_t)r->count*sizeof(*r->nodes));
        memcpy(geometry,r->geometry,(size_t)r->count*sizeof(*r->geometry));
    }
    if(r->stringCount) {
        char **strings=calloc(r->stringCount,sizeof(char *));p->operation.strings=(const char *const *)strings;
        if(!strings)return nil;
        for(uint32_t i=0;i<r->stringCount;i++) {
            strings[i]=malloc(lengths[i]+1u);if(!strings[i])return nil;
            if(lengths[i])memcpy(strings[i],r->strings[i],lengths[i]);strings[i][lengths[i]]=0;
        }
    }
    return p;
}

CJGUI_MACOS_NATIVE_PRIVATE CjguiOwnedPreparationOperation *CjguiCreateOwnedPreparationPacket(
    NSUInteger slot, const CjguiInternalRendererPreparationOperation *wire,
    CjguiOwnedPreparationAdmission *admission) {
    size_t lengths[CjguiOwnedMixedStringCapacity] = {0};
    *admission = (CjguiOwnedPreparationAdmission){0};
    admission->wireStatus = CjguiOwnedPreparationSize(wire, &admission->bytes, lengths);
    if (admission->wireStatus != CJGUI_INTERNAL_RENDERER_OK) return nil;
    if (!CjguiOwnedPreparationReserve(slot, admission->bytes)) {
        atomic_store_explicit(&gCjguiPreparationOwnedCapacityNeed[slot], admission->bytes, memory_order_release);
        admission->capacityLimited = YES;
        return nil;
    }
    return CjguiCopyOwnedPreparation(slot, wire, admission->bytes, lengths);
}

CJGUI_MACOS_NATIVE_PRIVATE void CjguiClearOwnedPreparationCapacity(NSUInteger slot) {
    atomic_store_explicit(&gCjguiPreparationOwnedCapacityNeed[slot], 0, memory_order_release);
}

CJGUI_MACOS_NATIVE_PRIVATE BOOL CjguiOwnedPreparationCapacityBlocked(NSUInteger slot) {
    uint64_t needed = atomic_load_explicit(&gCjguiPreparationOwnedCapacityNeed[slot], memory_order_acquire);
    return needed && !CjguiOwnedPreparationCapacity(slot, needed);
}
