// Socket workers own queue admission, request leases and deadline handoff.
package cjgui_shared_operation_core

import std.collection.*
import std.collection.concurrent.*
import std.net.*
import std.sync.*
import std.time.*

private const CJGUI_SHARED_OPERATION_MAX_QUEUED_CLIENTS: Int64 = 8
private const CJGUI_SHARED_OPERATION_MAX_READY_REQUESTS: Int64 = 8
private const CJGUI_SHARED_OPERATION_MAX_READY_REQUEST_BYTES: Int64 = 16 * 1024 * 1024
// A complete request may wait for the owner only while it has not been
// claimed. Once claimed, the owner either executes it exactly once or a
// later connection close records that the response may be lost.
private const CJGUI_SHARED_OPERATION_READY_WAIT_DEADLINE_MS: Int64 = 256

public class CjguiSharedOperationTransportDiagnostics {
    /// Futures retained by this start's I/O state. This is lifecycle
    /// ownership, not a claim that every loop is currently executing.
    public let retainedWorkerCount: Int64
    /// Transport loops that entered and have not yet observed shutdown.
    /// This is an owner-local loop count, not an operating-system thread
    /// count; process sampling remains responsible for the latter.
    public let activeIoWorkerCount: Int64
    public let acceptedClientCount: Int64
    public let activeClientCount: Int64
    public let readyRequestCount: Int64
    public let queuedRequestBytes: Int64
    public let acceptedClientHighWater: Int64
    public let readyRequestHighWater: Int64
    public let readyRequestBytesHighWater: Int64

    public init(
        retainedWorkerCount: Int64,
        activeIoWorkerCount: Int64,
        acceptedClientCount: Int64,
        activeClientCount: Int64,
        readyRequestCount: Int64,
        queuedRequestBytes: Int64,
        acceptedClientHighWater: Int64,
        readyRequestHighWater: Int64,
        readyRequestBytesHighWater: Int64
    ) {
        this.retainedWorkerCount = retainedWorkerCount
        this.activeIoWorkerCount = activeIoWorkerCount
        this.acceptedClientCount = acceptedClientCount
        this.activeClientCount = activeClientCount
        this.readyRequestCount = readyRequestCount
        this.queuedRequestBytes = queuedRequestBytes
        this.acceptedClientHighWater = acceptedClientHighWater
        this.readyRequestHighWater = readyRequestHighWater
        this.readyRequestBytesHighWater = readyRequestBytesHighWater
    }
}

/// A complete peer request waits here until the window-owning thread has run
/// the real domain handler. Socket workers only move bounded bytes and never
/// obtain a second domain or UI owner.
internal class CjguiSharedOperationPendingClientRequest {
    let payload: String
    var exitReservationRejected: Bool = false
    var leaseId: Int64 = 0
    var diagnostic: ?CjguiSharedRequestDiagnostic = None
    func diagnosticMark(phase: Int64, pump!: Int64 = 0, terminal!: Int64 = 0): Unit {
        if (let Some(recorder) <- diagnostic) { recorder.mark(leaseId, phase, pump: pump, terminal: terminal) }
    }
    func diagnosticQueued(recorder: CjguiSharedRequestDiagnostic, depth: Int64, predecessor: Int64): Unit {
        diagnostic = Some(recorder)
        recorder.queued(leaseId, payload, readyDeadlineStarted, depth, predecessor)
    }
    var invocation: ?CjguiSharedOperationActionInvocation = None
    var admission: ?CjguiSharedOperationOwnerWriteAdmission = None
    var lastOwnerWriteTrace: String = ""
    private let responseQueue: ArrayBlockingQueue<CjguiSharedOperationPendingResponse>
    private var preparedReply: ?CjguiSharedOperationPendingResponse = None
    var readBudget: ?CjguiDetachedReadBudget = None
    var bindGeneration: Int64 = 0
    var detachedReadEnabled: Bool = true
    var encodingProbe: ?CjguiDetachedReadEncodingProbe = None
    private let lifecycleLock: Mutex
    private let lifecycleChanged: Condition
    // A complete frame creates this object immediately before it enters the
    // ready queue.  The owner checks this monotonic origin under the same
    // lock as its claim so a delayed worker cannot extend an unclaimed
    // request beyond the advertised absolute deadline.
    private let readyDeadlineStarted: MonoTime
    // waiting -> claimed -> cancelled is guarded as one transition. A
    // timeout may cancel only `waiting`; it can never race an owner into a
    // late mutation after reporting the request as expired.
    private var lifecycle: Int64
    private var ownerClaimed: Bool = false
    private var responsePublished: Bool

    init(payload: String) {
        this.payload = payload
        this.responseQueue = ArrayBlockingQueue<CjguiSharedOperationPendingResponse>(1)
        let mutex = Mutex()
        this.lifecycleLock = mutex
        this.lifecycleChanged = synchronized(mutex) { mutex.condition() }
        this.readyDeadlineStarted = MonoTime.now()
        this.lifecycle = 0
        this.responsePublished = false
    }

    func claimForOwner(): Bool {
        return synchronized(lifecycleLock) {
            diagnosticMark(2)
            if (lifecycle == 0) {
                if ((MonoTime.now() - readyDeadlineStarted).toMilliseconds() >=
                    CJGUI_SHARED_OPERATION_READY_WAIT_DEADLINE_MS) {
                    lifecycle = 2
                    lifecycleChanged.notifyAll()
                    diagnosticMark(4, terminal: 2)
                    false
                } else {
                    lifecycle = 1
                    ownerClaimed = true
                    lifecycleChanged.notifyAll()
                    diagnosticMark(3)
                    true
                }
            } else {
                false
            }
        }
    }

    func wasClaimed(): Bool { return synchronized(lifecycleLock) { ownerClaimed } }

    func readyAgeMs(): Int64 {
        return (MonoTime.now() - readyDeadlineStarted).toMilliseconds()
    }

    func cancelIfUnclaimed(): Bool {
        return synchronized(lifecycleLock) {
            if (lifecycle == 0) {
                lifecycle = 2
                lifecycleChanged.notifyAll()
                diagnosticMark(5, terminal: 2)
                true
            } else {
                false
            }
        }
    }

    func complete(response: String): Bool {
        return synchronized(lifecycleLock) {
            if (lifecycle == 1 && !responsePublished) {
                let reply = if (let Some(prepared) <- preparedReply) { prepared } else { CjguiSharedOperationPendingResponse(response) }
                if (responseQueue.tryAdd(reply)) {
                    preparedReply = None
                    responsePublished = true
                    lifecycleChanged.notifyAll()
                    diagnosticMark(8)
                    true
                } else {
                    false
                }
            } else {
                false
            }
        }
    }

    func cancel(): Unit {
        synchronized(lifecycleLock) {
            lifecycle = 2
            lifecycleChanged.notifyAll()
            diagnosticMark(22)
        }
    }

    func isWaitingForOwner(): Bool {
        return synchronized(lifecycleLock) {
            lifecycle == 0
        }
    }

    func isCancelled(): Bool {
        return synchronized(lifecycleLock) {
            lifecycle == 2
        }
    }

    func prepareReservedWire(body: String, reservation: CjguiDetachedReadReservation): Bool {
        return synchronized(lifecycleLock) {
            if (lifecycle != 1 || responsePublished || preparedReply.isSome()) { false }
            else { preparedReply = Some(CjguiSharedOperationPendingResponse(body, reservation: Some(reservation))); true }
        }
    }
    func prepareDetachedReply(range: CjguiDetachedRangeValue, reservation: CjguiDetachedReadReservation): Bool {
        return synchronized(lifecycleLock) {
            if (lifecycle != 1 || responsePublished || preparedReply.isSome()) { false }
            else { preparedReply = Some(CjguiSharedOperationPendingResponse(range, reservation)); true }
        }
    }
    // Only the owner discards an unpublished preparation. Cancellation never
    // pretends that an owner still inside a provider has dropped its buffers.
    func discardPreparedReply(): Unit {
        let reply = synchronized(lifecycleLock) { let owned = preparedReply; preparedReply = None; owned }
        if (let Some(owned) <- reply) { owned.discard() }
    }
    // Queue ownership belongs to its worker, including close-before-take.
    func discardQueuedReply(): Unit {
        if (let Some(owned) <- responseQueue.tryRemove()) { owned.discard() }
    }
    func waitForResponseWork(): ?CjguiSharedOperationPendingResponse {
        return synchronized(lifecycleLock) {
            while (!responsePublished && lifecycle != 2) { lifecycleChanged.wait() }
            responseQueue.tryRemove()
        }
    }

    // The original absolute ready deadline applies only before owner claim.
    // Claim, cancellation and completion signal the same existing lifecycle.
    func waitForOwnerClaim(): Bool {
        return synchronized(lifecycleLock) {
            while (lifecycle == 0) {
                let remaining = CJGUI_SHARED_OPERATION_READY_WAIT_DEADLINE_MS -
                    (MonoTime.now() - readyDeadlineStarted).toMilliseconds()
                if (remaining <= 0) {
                    lifecycle = 2
                    diagnosticMark(5, terminal: 2)
                    lifecycleChanged.notifyAll()
                    break
                }
                let _ = lifecycleChanged.wait(timeout: Duration.millisecond * remaining)
            }
            ownerClaimed
        }
    }
    func waitForResponse(): ?String {
        if (let Some(reply) <- waitForResponseWork()) { let body = reply.wire; reply.discard(); return body }
        return None
    }

    func hasPublishedResponse(): Bool {
        return synchronized(lifecycleLock) {
            responsePublished
        }
    }
}

internal class CjguiSharedOperationAcceptedClient {
    let client: StreamingSocket

    init(client: StreamingSocket) {
        this.client = client
    }
}

private class CjguiSharedOperationActiveClient {
    let leaseId: Int64
    let client: StreamingSocket

    init(leaseId: Int64, client: StreamingSocket) {
        this.leaseId = leaseId
        this.client = client
    }
}

private class CjguiSharedOperationPendingClientLease {
    let leaseId: Int64
    let request: CjguiSharedOperationPendingClientRequest
    var charged: Bool = true

    init(leaseId: Int64, request: CjguiSharedOperationPendingClientRequest) {
        this.leaseId = leaseId
        this.request = request
    }
}

class CjguiSharedOperationClientRead {
    let isComplete: Bool
    let payload: String
    let reason: String

    init(isComplete: Bool, payload: String, reason: String) {
        this.isComplete = isComplete
        this.payload = payload
        this.reason = reason
    }
}

/// Each start receives a distinct state object. Old I/O workers can only
/// finish or release their own state after close; they can never consume a
/// socket from a later descriptor/session.
internal class CjguiSharedOperationIoState {
    private let lock: Mutex
    private let changed: Condition
    private var ownerWorkNotifier: ?(() -> Unit) = None
    private var ownerNotificationPending: Bool = false
    private var exitReservation: Bool = false
    private var exitReservationClosing: Bool = false
    private var exitReservationRejections: Int64 = 0
    let diagnostic: ?CjguiSharedRequestDiagnostic
    let readBudget: CjguiDetachedReadBudget
    let bindGeneration: Int64
    let detachedReadEnabled: Bool
    let encodingProbe: ?CjguiDetachedReadEncodingProbe
    private var running: Bool
    private var queuedRequestBytes: Int64
    private var nextLeaseId: Int64
    private var acceptedClientCount: Int64
    private var readyRequestCount: Int64
    private var acceptedClientHighWater: Int64
    private var readyRequestHighWater: Int64
    private var readyRequestBytesHighWater: Int64
    private var activeIoWorkerCount: Int64
    private let acceptedClients: ArrayBlockingQueue<CjguiSharedOperationAcceptedClient>
    private let readyRequests: ArrayBlockingQueue<CjguiSharedOperationPendingClientRequest>
    private let activeClients: ArrayList<CjguiSharedOperationActiveClient>
    private let pendingRequests: ArrayList<CjguiSharedOperationPendingClientLease>
    private let workers: ArrayList<Future<Unit>>

    init(diagnostic!: ?CjguiSharedRequestDiagnostic = None,
        readBudget!: CjguiDetachedReadBudget = CjguiDetachedReadBudget(), bindGeneration!: Int64 = 0,
        detachedReadEnabled!: Bool = true, encodingProbe!: ?CjguiDetachedReadEncodingProbe = None) {
        this.diagnostic = diagnostic
        this.readBudget = readBudget; this.bindGeneration = bindGeneration
        this.detachedReadEnabled = detachedReadEnabled; this.encodingProbe = encodingProbe
        let mutex = Mutex()
        this.lock = mutex
        this.changed = synchronized(mutex) { mutex.condition() }
        this.running = true
        this.queuedRequestBytes = 0
        this.nextLeaseId = 1
        this.acceptedClientCount = 0
        this.readyRequestCount = 0
        this.acceptedClientHighWater = 0
        this.readyRequestHighWater = 0
        this.readyRequestBytesHighWater = 0
        this.activeIoWorkerCount = 0
        this.acceptedClients = ArrayBlockingQueue<CjguiSharedOperationAcceptedClient>(
            CJGUI_SHARED_OPERATION_MAX_QUEUED_CLIENTS)
        this.readyRequests = ArrayBlockingQueue<CjguiSharedOperationPendingClientRequest>(
            CJGUI_SHARED_OPERATION_MAX_READY_REQUESTS)
        this.activeClients = ArrayList<CjguiSharedOperationActiveClient>()
        this.pendingRequests = ArrayList<CjguiSharedOperationPendingClientLease>()
        this.workers = ArrayList<Future<Unit>>()
    }

    func retainWorker(worker: Future<Unit>): Unit {
        synchronized(lock) {
            workers.add(worker)
        }
    }

    func tryEnterWorker(): Bool {
        return synchronized(lock) {
            if (!running) {
                false
            } else {
                activeIoWorkerCount += 1
                true
            }
        }
    }

    func workerExited(): Unit {
        synchronized(lock) {
            activeIoWorkerCount -= 1
            if (activeIoWorkerCount < 0) {
                activeIoWorkerCount = 0
            }
            changed.notifyAll()
        }
    }

    func isRunning(): Bool {
        return synchronized(lock) {
            running
        }
    }

    func tryAccept(client: StreamingSocket): Bool {
        return synchronized(lock) {
            if (!running || !acceptedClients.tryAdd(CjguiSharedOperationAcceptedClient(client))) { return false }
            acceptedClientCount += 1
            if (acceptedClientCount > acceptedClientHighWater) {
                acceptedClientHighWater = acceptedClientCount
            }
            changed.notifyAll()
            true
        }
    }

    func takeAcceptedClient(): ?CjguiSharedOperationAcceptedClient {
        return synchronized(lock) {
            while (running) {
                if (let Some(accepted) <- acceptedClients.tryRemove()) {
                    acceptedClientCount = max(0, acceptedClientCount - 1)
                    return Some(accepted)
                }
                changed.wait()
            }
            None
        }
    }

    // Notification is only a wake hint. It must not execute owner/domain work
    // or capture a native window. Snapshots are called outside the state lock.
    func setOwnerWorkNotifier(notifier: ?(() -> Unit)): Unit {
        let wake: ?(() -> Unit) = synchronized(lock) {
            ownerWorkNotifier = if (running) { notifier } else { None }
            if (running && readyRequestCount > 0 && notifier.isSome()) {
                ownerNotificationPending = true
                notifier
            } else { None }
        }
        if (let Some(notify) <- wake) { notify() }
    }

    private func notifyOwnerWork(): Unit {
        let wake: ?(() -> Unit) = synchronized(lock) {
            if (running && !ownerNotificationPending && ownerWorkNotifier.isSome()) {
                ownerNotificationPending = true
                ownerWorkNotifier
            } else { None }
        }
        if (let Some(notify) <- wake) { notify() }
    }

    func activateClient(client: StreamingSocket): ?Int64 {
        return synchronized(lock) {
            if (!running) {
                None
            } else {
                let leaseId = nextLeaseId
                nextLeaseId += 1
                activeClients.add(CjguiSharedOperationActiveClient(leaseId, client))
                Some(leaseId)
            }
        }
    }

    func deactivateClient(leaseId: Int64): Unit {
        synchronized(lock) {
            var index = 0
            while (index < activeClients.size) {
                if (activeClients[index].leaseId == leaseId) {
                    let _ = activeClients.remove(at: index)
                    return
                }
                index += 1
            }
        }
    }

    func tryQueueRequest(request: CjguiSharedOperationPendingClientRequest): ?Int64 {
        let queued: ?Int64 = synchronized(lock) {
            if (running && exitReservation) {
                if (!exitReservationClosing) {
                    request.exitReservationRejected = true
                    exitReservationRejections += 1
                }
                return None
            }
            if (!running || readyRequestCount >= CJGUI_SHARED_OPERATION_MAX_READY_REQUESTS ||
                request.payload.size > CJGUI_SHARED_OPERATION_MAX_READY_REQUEST_BYTES ||
                queuedRequestBytes > CJGUI_SHARED_OPERATION_MAX_READY_REQUEST_BYTES - request.payload.size) {
                None
            } else {
                let next = nextLeaseId
                nextLeaseId += 1
                if (!readyRequests.tryAdd(request)) {
                    return None
                }
                queuedRequestBytes += request.payload.size
                readyRequestCount += 1
                if (readyRequestCount > readyRequestHighWater) {
                    readyRequestHighWater = readyRequestCount
                }
                if (queuedRequestBytes > readyRequestBytesHighWater) {
                    readyRequestBytesHighWater = queuedRequestBytes
                }
                request.leaseId = next
                request.readBudget = Some(readBudget); request.bindGeneration = bindGeneration
                request.detachedReadEnabled = detachedReadEnabled; request.encodingProbe = encodingProbe
                if (let Some(recorder) <- diagnostic) {
                    let predecessor = if (pendingRequests.size > 0) { pendingRequests[pendingRequests.size - 1].leaseId } else { 0 }
                    request.diagnosticQueued(recorder, readyRequestCount, predecessor)
                }
                pendingRequests.add(CjguiSharedOperationPendingClientLease(next, request))
                Some(next)
            }
        }
        if (queued.isSome()) { notifyOwnerWork() }
        return queued
    }

    // Reservation covers just one synchronous final commit attempt. Leases
    // include both ready and already-claimed requests until their I/O owner
    // releases them; the queue's ready counter alone is not sufficient.
    func tryReserveExit(): Bool {
        return synchronized(lock) {
            if (!running || exitReservation || pendingRequests.size > 0) { return false }
            exitReservation = true
            exitReservationClosing = false
            return true
        }
    }

    func releaseExitReservation(): Unit {
        synchronized(lock) { exitReservation = false; exitReservationClosing = false; changed.notifyAll() }
    }

    func sealCommittedExitReservation(): Unit {
        synchronized(lock) { exitReservationClosing = true }
    }

    func finishExitRejection(request: CjguiSharedOperationPendingClientRequest): Unit {
        synchronized(lock) {
            if (request.exitReservationRejected) {
                request.exitReservationRejected = false
                exitReservationRejections -= 1
                changed.notifyAll()
            }
        }
    }

    func waitForExitRejections(timeoutMs: Int64): Unit {
        let started = MonoTime.now()
        synchronized(lock) {
            while (exitReservationRejections > 0) {
                let remaining = timeoutMs - (MonoTime.now() - started).toMilliseconds()
                if (remaining <= 0) { return }
                let _ = changed.wait(timeout: Duration.millisecond * remaining)
            }
        }
    }

    // Pending leases stay charged while the UI owner prepares the predecessor.
    // Only bytes/queue notifications cross threads; callbacks run outside locks.
    func readyBatch(timeoutMs: UInt32, diagnosticPump!: Int64 = 0): ArrayList<CjguiSharedOperationPendingClientRequest> {
        if (diagnosticPump > 0) { if (let Some(r) <- diagnostic) { r.pumpPhase(diagnosticPump, 8) } }
        var batch = synchronized(lock) {
            ownerNotificationPending = false
            if (diagnosticPump > 0) { if (let Some(r) <- diagnostic) { r.pumpPhase(diagnosticPump, 9) } }
            let result = ArrayList<CjguiSharedOperationPendingClientRequest>()
            for (pending in pendingRequests) { if (pending.charged) { result.add(pending.request) } }
            result
        }
        if (diagnosticPump > 0) { if (let Some(r) <- diagnostic) { r.pumpPhase(diagnosticPump, 10) } }
        if (batch.size == 0 && timeoutMs > 0u32) {
            let _ = readyRequests.remove(Duration.millisecond * Int64(timeoutMs))
            batch = synchronized(lock) {
                let result = ArrayList<CjguiSharedOperationPendingClientRequest>()
                for (pending in pendingRequests) { if (pending.charged) { result.add(pending.request) } }
                result
            }
        }
        while (readyRequests.tryRemove().isSome()) { }
        return batch
    }

    func releaseReadyCharge(leaseId: Int64): Unit {
        synchronized(lock) {
            for (pending in pendingRequests) {
                if (pending.leaseId == leaseId && pending.charged) {
                    pending.charged = false
                    queuedRequestBytes -= pending.request.payload.size
                    readyRequestCount -= 1
                    if (pending.request.isCancelled()) {
                        var index = 0
                        while (index < pendingRequests.size) {
                            if (pendingRequests[index].leaseId == leaseId) { let _ = pendingRequests.remove(at: index); break }
                            index += 1
                        }
                    }
                    return
                }
            }
        }
    }

    func takeReadyRequest(timeoutMs: UInt32): ?CjguiSharedOperationPendingClientRequest {
        let batch = readyBatch(timeoutMs)
        if (batch.size == 0) { return None }
        let request = batch[0]
        releaseReadyCharge(request.leaseId)
        return Some(request)
    }

    func finishPendingRequest(leaseId: Int64): Unit {
        let removed: Bool = synchronized(lock) {
            var index = 0
            var found = false
            while (index < pendingRequests.size) {
                if (pendingRequests[index].leaseId == leaseId) {
                    let pending = pendingRequests[index]
                    // A cancelled queue tombstone still retains its payload.
                    // The owner drain (or stop) releases that original charge.
                    if (!pending.charged) {
                        let _ = pendingRequests.remove(at: index)
                        changed.notifyAll()
                        found = true
                    }
                    break
                }
                index += 1
            }
            found
        }
        if (removed) { notifyOwnerWork() }
    }

    func diagnostics(): CjguiSharedOperationTransportDiagnostics {
        return synchronized(lock) {
            CjguiSharedOperationTransportDiagnostics(
                workers.size,
                activeIoWorkerCount,
                acceptedClientCount,
                activeClients.size,
                readyRequestCount,
                queuedRequestBytes,
                acceptedClientHighWater,
                readyRequestHighWater,
                readyRequestBytesHighWater
            )
        }
    }

    /// Removes accounting for an unclaimed request that has timed out. Its
    /// queue slot is left as a cancelled tombstone until the owner drains it;
    /// ArrayBlockingQueue has no safe arbitrary removal, and a later owner
    /// must observe that tombstone rather than execute it.
    func expirePendingRequest(leaseId: Int64): Unit {
        discardPendingRequest(leaseId)
    }

    /// A headless finite consumer may close immediately after its final
    /// `pump` returns. That pump has dispatched a real domain action but its
    /// worker can still be between the response queue and the socket. Give
    /// only those already-published responses a bounded grace; incomplete
    /// peers and requests not yet dispatched are still cancelled by `stop`.
    func waitForPublishedResponses(timeoutMs: Int64): Unit {
        let started = MonoTime.now()
        synchronized(lock) {
            while (true) {
                var found = false
                for (pending in pendingRequests) {
                    if (pending.request.hasPublishedResponse()) {
                        found = true
                        break
                    }
                }
                let remaining = timeoutMs - (MonoTime.now() - started).toMilliseconds()
                if (!found || remaining <= 0) { return }
                let _ = changed.wait(timeout: Duration.millisecond * remaining)
            }
        }
    }

    /// Shutdown first revokes the endpoint and active sockets, then observes
    /// whether the fixed loops leave their *own* state within one bounded I/O
    /// slice window. A false result is not a join failure or a reason to
    /// block the window: a later start has a distinct state object and cannot
    /// be served or polluted by a delayed old loop.
    func waitForWorkersToExit(timeoutMs: Int64): Bool {
        let started = MonoTime.now()
        return synchronized(lock) {
            while (activeIoWorkerCount > 0) {
                let remaining = timeoutMs - (MonoTime.now() - started).toMilliseconds()
                if (remaining <= 0) { return false }
                let _ = changed.wait(timeout: Duration.millisecond * remaining)
            }
            true
        }
    }

    private func discardPendingRequest(leaseId: Int64): Unit {
        synchronized(lock) {
            var index = 0
            while (index < pendingRequests.size) {
                if (pendingRequests[index].leaseId == leaseId) {
                    let pending = pendingRequests[index]
                    // A cancelled queue tombstone still retains its payload.
                    // The owner drain (or stop) releases that original charge.
                    if (pending.charged) { return }
                    let _ = pendingRequests.remove(at: index)
                    return
                }
                index += 1
            }
        }
    }

    func stop(): Unit {
        let clientsToClose = ArrayList<StreamingSocket>()
        let requestsToCancel = ArrayList<CjguiSharedOperationPendingClientRequest>()
        let wake = synchronized(lock) {
            running = false
            let wake = ownerWorkNotifier
            ownerWorkNotifier = None
            ownerNotificationPending = false
            for (active in activeClients) {
                clientsToClose.add(active.client)
            }
            while (activeClients.size > 0) {
                let _ = activeClients.remove(at: activeClients.size - 1)
            }
            for (pending in pendingRequests) {
                requestsToCancel.add(pending.request)
            }
            while (pendingRequests.size > 0) {
                let _ = pendingRequests.remove(at: pendingRequests.size - 1)
            }
            queuedRequestBytes = 0
            acceptedClientCount = 0
            readyRequestCount = 0
            changed.notifyAll()
            wake
        }
        if (let Some(notify) <- wake) { notify() }
        for (request in requestsToCancel) {
            request.cancel()
        }
        while (let Some(accepted) <- acceptedClients.tryRemove()) {
            closeClientQuietly(accepted.client)
        }
        while (let Some(ready) <- readyRequests.tryRemove()) {
            ready.cancel()
        }
        for (client in clientsToClose) {
            closeClientQuietly(client)
        }
    }
}

func closeClientQuietly(client: StreamingSocket): Unit {
    try {
        client.close()
    } catch (_) {
    }
}
