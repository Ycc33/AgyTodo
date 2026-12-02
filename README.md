# AgyTodo

轻量级、纯本地、零第三方服务依赖的 macOS 原生 SwiftUI 桌面待办应用与 CLI 工具，专为与 Google Antigravity 协同工作流设计。

## 特性

- **纯本地实时同步（零轮询 / 零定时器）**：数据存储于 `~/.gemini/todo/todos.json`，应用通过 macOS 内核 `DispatchSource` 文件目录事件监听变更并秒级刷新 UI。
- **贴桌面层固定 + 交互即清晰**：
  - **贴桌面层（默认）**：固定在桌面壁纸之上、普通应用窗口之下，不可拖动误触；平时淡化至可自定义透明度，鼠标悬停或点击时平滑切换至实底清晰状态。
  - **始终置顶 / 普通窗口**：支持一键在三种窗口层级间切换；在非贴桌面层模式下可自由拖动位置与缩放窗口尺寸，位置与模式自动持久化记忆。
- **双态透明度实时调节**：顶栏提供滑块弹窗，分别调节「贴桌面静置透明度」与「点击 / 窗口透明度」，拖动实时预览。
- **按项目独立归档**：顶部动态生成各项目标签页，支持在「全部」下按项目分块展示，避免不同仓库/项目的待办混杂。
- **可勾选验收清单与技术备注**：每张待办卡片支持展开查看背景、`checklist` 逐项勾选、外链打开及等宽字体技术路径备注。
- **一键回原对话（零辅助功能权限）**：点击卡片上的「↗ 回对话」按钮，自动复制原对话标题并激活 Antigravity 窗口，按 `⌘K` 粘贴回车即可定位。
- **菜单栏常驻**：通过 `LSUIElement` 隐藏 Dock 图标，仅在顶部菜单栏显示未完成计数，支持左键显隐与右键快速操作。

## 目录结构

```text
.
├── bin/
│   └── agy-todo             # Python CLI 工具（原子读写 ~/.gemini/todo/todos.json）
├── resources/
│   └── Info.plist           # macOS 应用元数据配置
├── scripts/
│   ├── build.sh             # 一键生成图标、编译、签名并安装至 /Applications/AgyTodo.app
│   └── gen_icon.swift       # 生成矢量圆角图标集
└── src/
    ├── AppMain.swift        # 窗口管理、三态层级、焦点/悬停透明度与菜单栏入口
    ├── Models.swift         # 数据模型与项目配色映射
    ├── TodoStore.swift      # 本地 JSON 读写、目录事件监听、Antigravity 唤起
    └── Views.swift          # SwiftUI 毛玻璃浮窗、卡片详情、编辑器与透明度面板
```

## 快速构建与安装

需要 macOS 14.0+ 及 Xcode Command Line Tools（`swiftc`、`iconutil`、`codesign`）：

```bash
chmod +x scripts/build.sh
./scripts/build.sh --launch
```

构建产物默认安装至 `/Applications/AgyTodo.app`，`--launch` 参数会在构建完成后自动启动应用。

## CLI 使用说明

```bash
# 查看各项目待办统计
./bin/agy-todo projects

# 按项目分组查看未完成待办（加 --all 包含已完成，--json 输出原始 JSON）
./bin/agy-todo list
./bin/agy-todo list --project "my_project"

# 新增待办（默认同项目未完成标题防重）
./bin/agy-todo add \
  --project "my_project" \
  --title "完成真机兼容性测试" \
  --priority high \
  --summary "补充验证低版本系统回归项" \
  --check "验证蓝牙重连" \
  --check "验证音频路由切换" \
  --notes "关键文件：src/main.swift" \
  --conv-id "<conversation-uuid>" \
  --conv-title "<对话标题>"

# 勾选子验收项 / 标记完成 / 重新打开 / 更新 / 删除
./bin/agy-todo toggle-check --id todo-001 --index 1
./bin/agy-todo complete --id todo-001
./bin/agy-todo reopen --id todo-001
./bin/agy-todo update --id todo-001 --priority urgent
./bin/agy-todo delete --id todo-001

# 唤起桌面待办窗口
./bin/agy-todo open
```

## 数据文件格式（`~/.gemini/todo/todos.json`）

```json
{
  "version": 1,
  "items": [
    {
      "id": "todo-001",
      "project": "my_project",
      "title": "示例待办",
      "priority": "high",
      "completed": false,
      "summary": "背景描述",
      "checklist": [
        { "id": "c1", "text": "验收项 1", "done": false }
      ],
      "notes": "技术细节或文件路径",
      "conversationId": "",
      "conversationTitle": "",
      "externalLinks": [],
      "tags": [],
      "createdAt": "2026-12-02T08:00:00Z",
      "updatedAt": "2026-12-02T08:00:00Z"
    }
  ]
}
```
