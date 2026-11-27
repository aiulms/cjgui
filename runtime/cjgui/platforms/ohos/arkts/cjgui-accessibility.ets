// CJGUI 鸿蒙无障碍投影（2026-11-09）
//
// 自绘界面在 ArkUI 里只是一个 XComponent：系统读屏看不到里面的按钮、输入框
// 与文字。本组件把核心 accepted 场景的语义节点（名称/角色/值/状态/bounds）
// 投影成一层**不可见**的 ArkUI 节点，供读屏遍历与动作；节点本身不绘制任何
// 内容，触摸也透明穿过（hitTestBehavior=None），可见画面仍完全由仓颉
// 自绘场景负责。
//
// 三条边界（与核心契约一致）：
//   * 语义只来自 accepted 场景快照；本层不持有、不推断、不写业务状态。
//   * 动作回走的仍是同一条触摸队列（axActivate → 按下+抬起），owner 准入、
//     按压租约与拒绝语义不变，无障碍不拥有第二条写路径。
//   * 快照不存在（无活动会话）时节点集合为空，绝不保留上一次画面的陈旧节点。
//
// 消费方只需在自己的页面 Stack 里挂载本组件：
//   import { CjguiAccessibilityOverlay } from '../proxy/cjgui-accessibility';
//   Stack() { ...; CjguiAccessibilityOverlay() }

import entryNapi from 'libentry.so';
import { hilog } from '@kit.PerformanceAnalysisKit';

interface CjguiAxNode {
  id: string;
  role: number;
  kind: number;
  name: string;
  value: string;
  x: number;
  y: number;
  w: number;
  h: number;
  cx: number;
  cy: number;
  enabled: number;
  selected: number;
  checked: number;
  interactive: number;
}

interface CjguiAxSnapshot {
  density: number;
  nodes: CjguiAxNode[];
}

// 刷新周期：读屏遍历不需要逐帧，快照解析有界（≤96 节点）。
const CJGUI_AX_REFRESH_MS: number = 600;

@Observed
class CjguiAxItem {
  readonly id: string;
  snapshot: CjguiAxNode;
  private snapshotJson: string;

  constructor(snapshot: CjguiAxNode) {
    this.id = snapshot.id;
    this.snapshot = snapshot;
    this.snapshotJson = JSON.stringify(snapshot);
  }

  update(snapshot: CjguiAxNode): void {
    const json: string = JSON.stringify(snapshot);
    if (json !== this.snapshotJson) {
      this.snapshotJson = json;
      this.snapshot = snapshot;
    }
  }
}

@Component
export struct CjguiAccessibilityOverlay {
  @State private axNodes: CjguiAxItem[] = [];
  private axSnapshotJson: string = '';
  private axTimer: number = -1;
  // 首份非空快照记一条有界诊断（节点数 + 前四个名称/角色），证明名称与角色
  // 真的从核心语义到达平台层；不随刷新重复打印。
  private axLogged: boolean = false;

  aboutToAppear(): void {
    this.refreshAxNodes();
    this.axTimer = setInterval(() => {
      this.refreshAxNodes();
    }, CJGUI_AX_REFRESH_MS);
  }

  aboutToDisappear(): void {
    if (this.axTimer >= 0) {
      clearInterval(this.axTimer);
      this.axTimer = -1;
    }
    this.axNodes = [];
    this.axSnapshotJson = '';
  }

  private refreshAxNodes(): void {
    const raw: string = (entryNapi.axSnapshot() as string) ?? '';
    // The accepted JSON includes all projected properties and action coordinates.
    if (raw === this.axSnapshotJson) {
      return;
    }
    if (raw.length === 0) {
      this.axNodes = [];
      this.axSnapshotJson = '';
      return;
    }
    let snapshot: CjguiAxSnapshot;
    try {
      snapshot = JSON.parse(raw) as CjguiAxSnapshot;
    } catch (failure) {
      return;
    }
    const next: CjguiAxNode[] = snapshot.nodes ?? [];
    this.axSnapshotJson = raw;

    // ForEach reuses a row by id. Update its observed item so the existing
    // Row keeps its accessibility identity while its properties change.
    const current = this.axNodes;
    const byId = new Map<string, CjguiAxItem>();
    for (const item of current) {
      byId.set(item.id, item);
    }
    const items: CjguiAxItem[] = [];
    for (const node of next) {
      let item = byId.get(node.id);
      if (item === undefined) {
        item = new CjguiAxItem(node);
      } else {
        item.update(node);
      }
      items.push(item);
    }
    if (items.length !== current.length || items.some((item, i) => item !== current[i])) {
      this.axNodes = items;
    }
    if (!this.axLogged && next.length > 0) {
      this.axLogged = true;
      let sample: string = '';
      const limit: number = next.length < 4 ? next.length : 4;
      for (let i = 0; i < limit; i++) {
        sample += `[role=${next[i].role}]${next[i].name}`;
        if (next[i].value.length > 0) {
          sample += `=${next[i].value}`;
        }
        sample += ' ';
      }
      hilog.info(0x0000, 'CjguiApp', 'accessibility projection: nodes=%{public}d sample=%{public}s',
        next.length, sample);
    }
  }

  build() {
    Stack() {
      ForEach(this.axNodes, (item: CjguiAxItem) => {
        CjguiAxRow({ item: item })
      }, (item: CjguiAxItem) => item.id)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}

@Component
struct CjguiAxRow {
  @ObjectLink item: CjguiAxItem;

  private roleOf(role: number): AccessibilityRoleType {
    switch (role) {
      case 5:
        return AccessibilityRoleType.BUTTON;
      case 13:
        return AccessibilityRoleType.CHECKBOX;
      case 89:
        return AccessibilityRoleType.SCROLL;
      case 111:
        return AccessibilityRoleType.TEXT_INPUT;
      default:
        return AccessibilityRoleType.TEXT;
    }
  }

  private descriptionOf(node: CjguiAxNode): string {
    let text: string = '';
    if (node.kind === 5 || node.kind === 6 || node.kind === 10 || node.kind === 7) {
      // 输入类：读屏要读出当前值，而不是只读标签。
      text = node.value;
    }
    if (node.checked !== 0) {
      text = text.length > 0 ? `${text} 已选中` : '已选中';
    } else if (node.kind === 7) {
      text = '未选中';
    }
    if (node.selected !== 0 && node.checked === 0) {
      text = text.length > 0 ? `${text} 已选择` : '已选择';
    }
    if (node.enabled === 0) {
      text = text.length > 0 ? `${text} 已停用` : '已停用';
    }
    return text;
  }

  build() {
    Row()
      .width(this.item.snapshot.w)
      .height(this.item.snapshot.h)
      .position({ x: this.item.snapshot.x, y: this.item.snapshot.y })
      // Physical input reaches the canvas. Accessibility activation uses onClick.
      .hitTestBehavior(HitTestMode.None)
      .enabled(this.item.snapshot.enabled !== 0)
      .accessibilityText(this.item.snapshot.name)
      .accessibilityDescription(this.descriptionOf(this.item.snapshot))
      .accessibilityRole(this.roleOf(this.item.snapshot.role))
      .accessibilityLevel('yes')
      .accessibilityChecked(this.item.snapshot.checked !== 0)
      .accessibilitySelected(this.item.snapshot.selected !== 0)
      .onClick(() => {
        const node = this.item.snapshot;
        if (node.enabled !== 0 && node.interactive !== 0) {
          entryNapi.axActivate(node.cx, node.cy);
        }
      })
  }
}
