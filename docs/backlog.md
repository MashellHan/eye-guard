# Backlog

> 合并 `docs/bugs.md` + 已知技术债。按优先级排，从上往下做。
> 修的时候用 `/feature <描述>` 走完整流程。

更新时间：2026-04-27（I2 i18n 已完成）

---

## P0 — 基础设施（先补，否则 tester 形同虚设）

（已完成，见底部 ## 已完成）

---

## P0 — 核心功能失效

（已完成，见底部 ## 已完成）

## P1 — 用户体验破坏

（已完成，见底部 ## 已完成）

---

## P2 — 技术债（来自 review warning）

（已完成，见底部 ## 已完成）

---

## P3 — Nit

（已完成，见底部 ## 已完成）

---

## 已完成

- **I2** EyeGuard 全量本地化（zh-Hans 默认 + en）（task `20260506-1118-i18n`，2026-04-27）
  - 完成于 2026-04-27，commits `b3e1541` (catalog+infra) / `f5a3610` (view sweep) / `56087ee` (tests)，test report `.agent_workspace/tests/20260506-1118-i18n/report-iter2.md`
  - 新增：`Resources/{en,zh-Hans}.lproj/Localizable.strings` (619 keys 1:1 parity)、`L()` helper (Bundle.module)、`LanguageManager` + Preferences Language picker（Follow System / 中文 / English，写 AppleLanguages 后弹 NSAlert 重启）、`I18nBootstrap.didInject` 在 EyeGuardApp.init 之前 fire（必须早于 SwiftUI scene 解析任何本地化字符串）
  - 业务层修：HealthScoreCalculator 4 个 explanation funcs / DailyReportGenerator 全段 markdown / InsightGenerator 所有分支 case / Mascot bubble (MascotStateSync + MascotWindowController) / NightModeManager（locale-aware tuple selection）/ ColorAnalyzer (displayName + suggestion table 28 keys) / EyeHealthTip + EyeExercise 用 bilingual data tuples
  - View 层 sweep ~30 文件：menubar / notch panel / break overlay (Tier 1-3) / dashboard / report window / preferences / a11y labels — grep `Text("[A-Za-z\u4e00-\u9fff]+")` view 层 = 0
  - build-app.sh 加资源 bundle 拷贝 + zh-hans→zh-Hans 重命名（SPM 把 lproj 文件夹小写化）+ PlistBuddy 写 CFBundleLocalizations / CFBundleAllowMixedLocalizations / CFBundleDevelopmentRegion=zh-Hans + 失败 smoke check
  - 4 轮 dev / 2 轮 reviewer (r2 CHANGES_REQUESTED 4 critical → r3 PASS) / 2 轮 tester (iter1 FAIL 3 critical 跑 build/Bundle.module 不解析 zh → iter2 PASS)
  - tester PASS (249/249 unit, build clean, 0 critical 0 warning, perf 内：launch < thresholds, RSS / CPU 不退化)；reviewer 4 累计无 critical

- **B12** Notch 展开/收起动画两阶段化（参照灵动岛）（task `20260427-1646-notch-island-animation`，2026-04-27）
  - 完成于 2026-04-27，commit `9882527`，test report `.agent_workspace/tests/20260427-1646-notch-island-animation/report.md`
  - 排查：window 高度固定 400pt，所有形变在 SwiftUI 内 → 排除 NSWindow setFrame 跳变。根因是容器 spring + per-row content transitions 同时起跑导致割裂
  - Phase A 容器 morph：`interpolatingSpring(mass:1, stiffness:200, damping:22)` ζ≈0.78 ~3% overshoot；NotchShape 加 `animatableData` 让 cornerRadius 14↔18 跟随 spring 插值；call-site audit 确认 NotchShape 仅 NotchContainerView 一处构造
  - Phase B 内容 fade：删除 `rowTransition` static + 所有 per-row `.transition(...)`；整个 `.opened` VStack 包成单个 `.transition(.opacity)` + outer `.easeOut(0.22).delay(opened ? 0.13 : 0)` —— 进入延 130ms 等容器 spring 弹完，退出立即 fade-out 防 ghost frame
  - tester PASS：W2 height-throttle 0 warning（关键验收项）；UI 截图肉眼确认 cornerRadius 14→18 morph；233/233 unit；perf 全 OK
  - reviewer 1 warning：`.opened` 与 `else` 分支 12 children VStack 重复（plan 明确 out-of-scope，留作 B12.5 follow-up 抽 `@ViewBuilder`）

- **B11** Notch island 内容丰富化（task `20260427-1617-notch-rich-content`，2026-04-27）
  - 完成于 2026-04-27，commit `92b742b`，test report `.agent_workspace/tests/20260427-1617-notch-rich-content/report.md`
  - 新增：QuickActionsRow（Exercise + Tip ghost 按钮）、AIInsightRow（brain icon + insight 单行 + Report doc icon）、NotchFooterRow（Dashboard / Settings / Quit）；CompactStatsStrip 3 → 4 列（加 Exercises N/M）
  - Bridge 加 4 个 derived getter + 3 个 action + generateReport()；underlyingScheduler 仅供 Dashboard window controller 用，doc 注释禁止 view 直读 state（R1 守住）
  - 总高 ~360pt（实测）≪ 420pt 上限；W2 height-throttle 0 warning；reviewer PASS (0 critical, 2 warning hover affordance / report 抽 presenter 留作 follow-up)；tester PASS (233/233 unit, 5/5 UI, 0 critical, perf 全 OK)

- **B9 + B10** Break TTS 仍重复 + 息屏不停（task `20260424-0130-tts-screenlock`，2026-04-24）
  - 完成于 2026-04-24，test report `.agent_workspace/tests/20260424-0130-tts-screenlock/report.json`
  - B9 修复：BreakOverlayView 加 `isPrimary` + `hasCompleted` 守卫（mirror B2 的 Tier 3 模式），speakCountdown 与完成 speak 全 gate
  - B10 修复：新增 `BreakScheduler.cancelActiveBreak()`（不调 recordBreak，不污染 discipline streak / 当日 stats / quality avg）；增强 registerScreenLockObserver — 锁屏时 cancelActiveBreak + soundPlayer.stopSpeaking + post `.screenDidLock`；解锁时 reset sessionStartTime + currentSessionDuration；两个 overlay 监听 `.screenDidLock` 自动 dismiss + invalidate timer，onAppear 通过新静态 `BreakScheduler.isScreenCurrentlyLocked()` early-return（R1 不破：view 不注入 scheduler）
  - reviewer PASS (0 critical, 2 warning：nonisolated(unsafe) 可改 @MainActor / 缺 cancelActiveBreak 单测)；tester PASS (233/233 unit, 5/5 UI baseline 无 regress, 0 critical 2 warning：I1 idle CPU 5.48%（已知 B5 follow-up）/ I2 tier3 overlay CPU 54.8% — 留作后续 backlog）
- popover 透明度修复（背景换 windowBackgroundColor）
- HealthScore 可解释 breakdown + click-to-open popover
- 多 agent harness（dev / reviewer / tester + /feature skill）
- **I1** DebugTrigger 实现支持 test-matrix 全部 Tier A/B + Tier C 入口（task `20260423-1456-debugtrigger`，2026-04-23）
  - 完成于 2026-04-23，commit 见 git log，test report `.agent_workspace/tests/20260423-1456-debugtrigger/report.md` (iter3)
  - 注：tester iter3 verdict=FAIL 是因 idle CPU 超阈（已拆为 B5），DebugTrigger 自身的 mascot 5 状态可分 + menubar popover 渲染 + 全 15 state 截图都 PASS
- **B3** Notch take-a-break 无响应 + 倒计时卡 00:00（task `20260423-1649-notch-takebreak`，2026-04-23）
  - 完成于 2026-04-23，commit `2fdcf5e`，test report `.agent_workspace/tests/20260423-1649-notch-takebreak/report.json`
  - 修复：BreakScheduler.requestManualBreak 统一 manual-break 入口（mascot/menubar/notch 三路共用），updateNextBreak 在 overdue 时把 timeUntilNextBreak clamp 到 0
  - 注：tester PASS 但 3 条 regression 单测被列为 MISSING_COVERAGE warning（dev.md/tester.md 责任分工争议，留作后续 chore）；UI 截图因 Screen Recording 权限缺失被 skip，code path 由 reviewer 验证
- **B4** "开始眼保健操"按钮无响应（task `20260423-1730-exercise-button`，2026-04-23）
  - 完成于 2026-04-23，commit `2f2874a`，test report `.agent_workspace/tests/20260423-1730-exercise-button/report.json`
  - 修复：抽出共享 `ExercisePresenter` 接管全屏 exercise window；EyeGuardApp.init 注册一次 `.startExercisesFromBreak` observer（Notch 模式不再无响应）；BreakOverlayView Tier 2 按钮改 post notification（不再塞进 320pt 浮窗）
  - reviewer & tester 全 PASS，0 critical 0 warning
- **B1** Break overlay 白底文字不可读（task `20260423-1810-overlay-contrast`，2026-04-23）
  - 完成于 2026-04-23，commit `54c33c0`，test report `.agent_workspace/tests/20260423-1810-overlay-contrast/report.json`
  - 修复：Tier 2 加 black scrim (0.35) + 强制 white text，healthScore chip 背景换 .black.opacity(0.25)；Tier 3 不动
  - reviewer PASS (1 warn: icon 还是 .blue), tester PASS (UI 截图因 infra SKIPPED, code review 已确认)
- **N1/N2/N3** P3 nits 一并清理（直接修，无 plan/test，2026-04-23）
  - 完成于 2026-04-23
  - N1：W1 重构时 `hasDetail` Binding.get 已自动消失（旧 hoveredBreakdown/clickedBreakdown state 删除时随之清掉）
  - N2：`BreakdownRowView` 加 `.accessibilityElement(children: .combine)` + `.accessibilityLabel("name score of max")` + `.accessibilityHint("Double-tap to view detailed explanation")` + `.accessibilityAddTraits(.isButton)` —— 替代 `.help()` 给 VoiceOver 使用者
  - N3：`MenuBarView.swift:29` 改用 `AppColors.popoverBackground` 替代 inline `Color(NSColor.windowBackgroundColor)`
  - swift build + swift test 233/233 通过
- **W4** `qualityExplanation` 与 `calculateBreakQuality` 漂移风险（直接修，无 plan/test，2026-04-23）
  - 完成于 2026-04-23
  - 修复：抽 `breakQualityBaseMaxPoints = 6`、`breakQualityExerciseBonusPoints = 4` 到 EyeGuardConstants（doc 强制 base+bonus = max）；新增 `averageBreakQuality(_:)` 私有 helper，两个函数共用 → 消除两份独立的 avg-quality 计算公式；顺手把 disciplineExplanation 残留的 `streak / 3` magic 也换成 `disciplineRecoveryStreakThreshold` 常量（W3 后续清理）
  - swift build + swift test 233/233 通过
- **W3** `disciplineRecoveryPoints = 3` 缺医学引用（直接修，无 plan/test，2026-04-23）
  - 完成于 2026-04-23
  - 修复：抽 magic `3` 到 `EyeGuardConstants.disciplineRecoveryStreakThreshold`，doc 明确标注**非医学常量**（AAO/OSHA/NIOSH 不规定 streak 奖励，仅规定休息频率/时长），是 gamification 启发；HealthScoreCalculator 用具名常量；TODO 留作未来 user-tunable
  - swift build + swift test 233/233 通过；非 R6 违规（R6 仅约束医学常量），但 magic number 已消除
- **W2** `EyeGuardExpandedView` 高度测量（task `20260423-2230-height-measurement`，2026-04-23）
  - 完成于 2026-04-23，commit `2946415`，test report `.agent_workspace/tests/20260423-2230-height-measurement/report.json`
  - 修复：`measuredEyeGuardHeight` 改 `private(set)`；新增 `updateMeasuredEyeGuardHeight(_:)` setter，0.5pt diff guard + 500ms/10-write 滑动窗口节流（超限 `Log.notch.warning`）；view 不再直接写 viewModel 属性
- **W1** DRY breakdown 视图重复（task `20260423-2130-breakdown-dry`，2026-04-23）
  - 完成于 2026-04-23，commit `eedf647`，test report `.agent_workspace/tests/20260423-2130-breakdown-dry/report.json`
  - 修复：抽 `EyeGuard/Sources/UI/Shared/BreakdownRowView.swift`，配 `BreakdownTheme` enum (.menubar/.notch) 注入字体/颜色/宽度差异；MenuBarView + HealthScoreSection 调用方改用共享组件，删旧 helper + state；R1 不破（共享 view 只读 ScoreComponent）
  - 视觉 parity 验证通过；idle CPU 2.11%（B5 不退化）
- **B5** 稳态 idle CPU 超阈（task `20260423-2030-idle-cpu`，2026-04-23）
  - 完成于 2026-04-23，commit `9975646`，test report `.agent_workspace/tests/20260423-2030-idle-cpu/report.json`
  - 修复：(1) Mascot 鼠标追踪 10Hz Task.sleep poll → global NSEvent mouse-moved 事件监听（peek-mode 面板大半时间在屏外，event monitor > NSTrackingArea）；(2) Mascot bubble monitor 2Hz poll → `showBubble` didSet 回调；(3) MenuBar + Notch 倒计时 Text 套 `TimelineView(.periodic by: 1.0)`，把每秒 invalidation 隔离在 Text 节点内
  - 结果：30s 稳态 mean 3.01% → **2.16%**（target <3%），last-10s mean 3.45% → 1.57%（-55%），>3% 样本 13/30 → 7/30
  - 留 2 个 W 级 follow-up（mouse monitor 未 throttle、bubble didSet 初值同步）— tester 标 nice-to-have
- **B7** Notch hover 动画 + 内容单调（task `20260424-0030-notch-animation-content`，2026-04-23）
  - 完成于 2026-04-23，commit `39ff3e1`，test report `.agent_workspace/tests/20260424-0030-notch-animation-content/report.json`
  - 修复：
    1. `NotchContainerView` 动画 `easeOut(0.25)` → `spring(response: 0.38, dampingFraction: 0.78)`
    2. `EyeGuardExpandedView` 给每个 child section 加 per-row `.transition`（scale-from-top / move-from-top），由 `viewModel.status == .opened` gate 触发 SwiftUI insertion phase；不加 `.delay()` stagger（避免 W2 height-throttle 被打满）
    3. 新建 `CompactStatsStrip`（Done / Skip / Screen 3 列，~28pt），插入 NextBreakSection 与 BreakNowButton 之间
    4. `EyeGuardDataBridge` 新增 `breaksTakenToday` / `breaksSkippedToday` / `screenTimeFormattedShort` 三个 derived getter（与 MenuBar Today's Stats 同源 → 0 漂移）
  - 不加：display-mode 切换 / Preferences / Quit / Dashboard / AI Insight（保持 notch 一瞥即懂）
  - tester 实测 0 height-throttle 警告，spring 动画在 W2 budget 内
- **B8** Notch panel 字体对比度不足（直接修，无 plan/test，2026-04-23）
  - 完成于 2026-04-23，commit `3b7ed5c`
  - 修复：`AppColors.notch*` 6 项全面提亮（primary 0.85→1.0, secondary 0.7→0.85, tertiary 0.5→0.7, hint 0.4→0.6, barTrack 0.10→0.15, hoverTint 0.08→0.12）；ContinuousTimeSection/NextBreakSection/EyeGuardCollapsedContent inline opacity 改用常量
- **B6** Break overlay 弹出后倒计时 ~3s 就自动退出（task `20260423-1945-overlay-3s-dismiss`，2026-04-23）
  - 完成于 2026-04-23，commit `e8ea9a6`，test report `.agent_workspace/tests/20260423-1945-overlay-3s-dismiss/report.json`
  - 修复：FullScreenOverlayView/BreakOverlayView 的 `startCountdownTimer` 首行 `timer?.invalidate(); timer = nil` 防止 NSHostingView 重复 onAppear 叠加 N 个 Timer（N×1Hz → 20s 在 ~3s 跑完）；FullScreenOverlayView 加 onAppear re-entry guard；加 per-instance UUID 诊断日志
  - reviewer & tester 全 PASS（screenshot 实拍 4s 后 mandatory 倒计时还在 14:57，证明 1Hz 真实速率），UI baseline 4 张因 screencapture 窗口定位 infra flake 计为 SKIPPED_INFRA
- **B2** Break 结束语音重复播报 2 次（task `20260423-1900-tts-dup`，2026-04-23）
  - 完成于 2026-04-23，commit `0cee483`，test report `.agent_workspace/tests/20260423-1900-tts-dup/report.json`
  - 修复：FullScreenOverlayView 加 `isPrimary` 标志 + `hasCompleted` 守卫；OverlayWindow 按 NSScreen.main 选 primary，secondary 屏不发声不触发 onBreakTaken
  - reviewer & tester 全 PASS，0 critical 0 warning
