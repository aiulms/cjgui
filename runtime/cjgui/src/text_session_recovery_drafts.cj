package cjgui

import std.collection.*

/// Recovery drafts outlive a lost native composition. This owner keeps
/// the quota and native handoff acknowledgements together. The text
/// session supplies current binding facts before the consumer may write.
class CjguiTextSessionRecoveryDrafts {
    private var recoveryDrafts: ArrayList<CjguiTextSessionRecoveryDraft> =
        ArrayList<CjguiTextSessionRecoveryDraft>()
    private var recoveryDraftSeq: Int64 = 0
    private var compositionRecoveryReceiver: ?CjguiTextSessionCompositionRecoveryReceiver = None
    private var compositionRecoveryReservation: ?CjguiTextSessionCompositionRecoveryReservation = None
    private var compositionRecoveryCallbackActive: Bool = false
    // Separately admitted native caret-prefix inputs. Their UTF-8 bytes and
    // slots stay charged until explicit discard/consume/ownership handoff.
    private var caretRecoveryDrafts: ArrayList<(CjguiTextSessionRecoveryDraft,
        InternalRendererCaretRecovery)> = ArrayList<(CjguiTextSessionRecoveryDraft,
        InternalRendererCaretRecovery)>()
    private var caretRecoveryBytes: Int64 = 0
    /// 防御性计账:begin 闸门使溢出不可达;若仍发生,最旧草稿被挤出的次数在此
    /// 如实计数(公开可读),绝不静默。
    private var recoveryDraftsDisplaced: Int64 = 0

    init(receiver: ?CjguiTextSessionCompositionRecoveryReceiver) {
        this.compositionRecoveryReceiver = receiver
    }

    func hasReceiver(): Bool { return this.compositionRecoveryReceiver.isSome() }
    func hasReservation(): Bool { return this.compositionRecoveryReservation.isSome() }
    func callbackIsActive(): Bool { return this.compositionRecoveryCallbackActive }

    func nextCompositionDraftId(): Int64 {
        this.recoveryDraftSeq += 1
        return this.recoveryDraftSeq
    }

    func retainCompositionDraft(draft: CjguiTextSessionRecoveryDraft): Unit {
        if (this.compositionRecoveryReservation.isSome()) {
            // Convert the reserved slot into the pool's sole pending draft.
            this.finishCompositionRecovery(Some(draft))
        } else {
            // 追加而非覆盖;容量闸门在组合 begin 处,这里防御性地保界并如实计数。
            if (Int64(this.recoveryDrafts.size) >= CJGUI_TEXT_SESSION_MAX_RECOVERY_DRAFTS) {
                this.recoveryDrafts.remove(at: 0)
                this.recoveryDraftsDisplaced += 1
            }
            this.recoveryDrafts.add(draft)
        }
    }

    // Installed only by the owning region when a new field session is bound.
    // It remains fixed for the lifetime of that binding.
    func setReceiver(receiver: ?CjguiTextSessionCompositionRecoveryReceiver): Unit {
        this.compositionRecoveryReceiver = receiver
    }

    func reserveCompositionRecovery(): Bool {
        if (Int64(this.recoveryDrafts.size) >= CJGUI_TEXT_SESSION_MAX_RECOVERY_DRAFTS) { return false }
        if (let Some(receiver) <- this.compositionRecoveryReceiver) {
            this.compositionRecoveryCallbackActive = true
            let requested = try {
                receiver.reserveCompositionRecovery()
            } finally {
                this.compositionRecoveryCallbackActive = false
            }
            let reservation = match (requested) {
                case Some(value) => value
                case None => return false
            }
            // A receiver may accidentally return an existing or settled slot.
            // Never settle a claim owned by a different live session.
            if (!reservation.claim()) { return false }
            this.compositionRecoveryReservation = Some(reservation)
        }
        return true
    }

    func finishCompositionRecovery(draft: ?CjguiTextSessionRecoveryDraft): Unit {
        let reservation = this.compositionRecoveryReservation
        this.compositionRecoveryReservation = None
        if (let Some(value) <- reservation) {
            this.compositionRecoveryCallbackActive = true
            try { value.finish(draft) } finally { this.compositionRecoveryCallbackActive = false }
        }
    }

    func retainCaretRecovery(recovery: InternalRendererCaretRecovery): (Bool, ?String) {
        let m = recovery.metadata
        let id = Int64(281474976710656u64 + m[0])
        for ((draft, previous) in this.caretRecoveryDrafts) {
            if (draft.draftId == id && previous.metadata[1] == m[1]) {
                return (draft.content == recovery.content && internalRendererFinishCaretRecovery(recovery, 1u32) ==
                    CJGUI_INTERNAL_RENDERER_OK, None)
            }
        }
        let bytes = recovery.content.toArray().size
        if (this.caretRecoveryDrafts.size >= 64 || bytes > 262144 - this.caretRecoveryBytes) {
            return (false, Some("input_recovery_capacity"))
        }
        let identity = "cjgui-input:${m[1]}:window:${m[2]}:binding:${m[3]}:context:${m[4]}:node:${m[13]}"
        let cause = "${recovery.reason};proxy=${m[8]};selection=${m[9]};after=${m[10]};nonce=${m[15]};ack=${m[19]}"
        let draft = CjguiTextSessionRecoveryDraft(id, recovery.content, Int64(m[6]), Int64(m[7]), Int64(m[5]),
            Int64(m[4]), -1, Int64(m[0]), identity, if (m[20] == UInt64(CJGUI_COMPOSABLE_UI_TEXT)) {
                1
            } else {
                0
            }, "caret_input_interrupted", cause)
        // Own the complete copy before confirming that native may release it.
        this.caretRecoveryDrafts.add((draft, recovery))
        if (internalRendererFinishCaretRecovery(recovery, 1u32) != CJGUI_INTERNAL_RENDERER_OK) {
            this.caretRecoveryDrafts.remove(at: this.caretRecoveryDrafts.size - 1)
            return (false, Some("input_recovery_handoff_unconfirmed"))
        }
        this.caretRecoveryBytes += bytes
        return (true, None)
    }

    func hasCaretRecovery(): Bool {
        !this.caretRecoveryDrafts.isEmpty()
    }

    // Consumer has retained the complete draft under the original document
    // identity. This releases the quota, and never writes owner content.
    func handoffCaretRecovery(draftId: Int64): (Bool, ?String) {
        var index: Int64 = 0
        while (index < this.caretRecoveryDrafts.size) {
            let (draft, recovery) = this.caretRecoveryDrafts[index]
            if (draft.draftId == draftId) {
                if (internalRendererFinishCaretRecovery(recovery, 2u32) != CJGUI_INTERNAL_RENDERER_OK) {
                    return (false, Some("input_recovery_release_unconfirmed"))
                }
                this.caretRecoveryBytes -= draft.content.toArray().size
                this.caretRecoveryDrafts.remove(at: index)
                return (true, None)
            }
            index += 1
        }
        return (false, None)
    }

    /// 未处理恢复草稿(新→旧);有界,每份带稳定身份。
    func recoveryDraftsValue(): Array<CjguiTextSessionRecoveryDraft> {
        let out = ArrayList<CjguiTextSessionRecoveryDraft>()
        var caretIndex = this.caretRecoveryDrafts.size - 1
        while (caretIndex >= 0) {
            out.add(this.caretRecoveryDrafts[caretIndex][0]);
            caretIndex -= 1
        }
        var index = Int64(this.recoveryDrafts.size) - 1
        while (index >= 0) {
            out.add(this.recoveryDrafts[index])
            index -= 1
        }
        return out.toArray()
    }

    /// 最新恢复草稿(只读观察;消费方据此在反馈区告知并保留可取回内容)。
    func recoveryDraftValue(): ?CjguiTextSessionRecoveryDraft {
        if (!this.caretRecoveryDrafts.isEmpty()) {
            return Some(this.caretRecoveryDrafts[this.caretRecoveryDrafts.size - 1][0])
        }
        if (Int64(this.recoveryDrafts.size) == 0) {
            return None
        }
        return Some(this.recoveryDrafts[this.recoveryDrafts.size - 1])
    }

    /// 防御性挤出的草稿数(begin 闸门使其正常为 0);公开可读的诚实计账。
    func recoveryDraftsDisplacedCount(): Int64 {
        return this.recoveryDraftsDisplaced
    }

    /// **写前校验**:某份草稿此刻能否被取回(身份匹配、绑定未换、恢复门未锁)。
    /// 消费方在提交任何正文之前调用;失败具名,草稿原样保留。
    func consumeRefusal(draftId: Int64, bound: Bool, calibration: Bool,
        context: Int64, binding: () -> String): String {
        for ((draft, recovery) in this.caretRecoveryDrafts) {
            if (draft.draftId == draftId) {
                if (!bound || calibration || draft.contextEpoch != context) {
                    return "recovery_draft_binding_lost"
                }
                if (internalRendererFinishCaretRecovery(recovery, 0u32) != CJGUI_INTERNAL_RENDERER_OK) {
                    return "input_recovery_origin_lost"
                }
                return ""
            }
        }
        for (draft in this.recoveryDrafts) {
            if (draft.draftId == draftId) {
                if (calibration) {
                    return "recalibration_required"
                }
                if (draft.contextEpoch != context || draft.bindingIdentity != binding()) {
                    return "recovery_draft_binding_lost"
                }
                return ""
            }
        }
        return "recovery_draft_absent"
    }

    /// **显式取回**:一次性交出指定身份的草稿并移出队列。取回后的落字是消费方
    /// 自己的一笔显式新编辑,不经旧 claim、不自动提交;身份/绑定/恢复门不符按名字
    /// 拒绝,草稿保留。消费方必须先以 `canConsumeRecoveryDraft` 做写前校验——本
    /// 方法自身也再核一次,但它不应是唯一的保护点。
    func consumeRecoveryDraft(draftId: Int64, validate: (Int64) -> Bool,
        handoff: (Int64) -> Bool): (?CjguiTextSessionRecoveryDraft, ?String) {
        for ((draft, _) in this.caretRecoveryDrafts) {
            if (draft.draftId == draftId) {
                if (!validate(draftId) || !handoff(draftId)) {
                    return (None, None)
                }
                return (Some(draft), Some(""))
            }
        }
        var index: Int64 = 0
        while (index < Int64(this.recoveryDrafts.size)) {
            let draft = this.recoveryDrafts[index]
            if (draft.draftId == draftId) {
                if (!validate(draftId)) {
                    return (None, None)
                }
                this.recoveryDrafts.remove(at: index)
                return (Some(draft), Some(""))
            }
            index += 1
        }
        return (None, Some("recovery_draft_absent"))
    }

    /// **显式放弃**指定身份的草稿(用户决定不要这份 preedit)。身份不符返回 false。
    func discardCompositionDraft(draftId: Int64): Bool {
        var index: Int64 = 0
        while (index < Int64(this.recoveryDrafts.size)) {
            if (this.recoveryDrafts[index].draftId == draftId) {
                this.recoveryDrafts.remove(at: index)
                return true
            }
            index += 1
        }
        return false
    }

}
