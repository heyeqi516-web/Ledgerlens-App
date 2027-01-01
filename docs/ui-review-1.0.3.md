# Ledger 1.0.3 体验检查

## 先看什么

| 入口 | 第一眼 | 需要时再看 |
| --- | --- | --- |
| 概览与小票 | 当天净支出、交易和预算余量 | 账单明细、还款和退款原单 |
| 记一笔 | 金额、分类、账户、时间 | 输入备注时展开整行，更多操作里设置日期和周期 |
| 日历与报告 | 日期、收支和分组金额 | 明细、占比、折合来源、可关闭的洞察 |
| 钱包 | 净资产、余额不足的账户、卡片 | 点状态行看缺口，点卡看明细，长按排序 |
| 设置 | 待设置数量、当前值和入口 | 汇率、备份、提醒、助手页的 ⓘ |
| 搜索 | 明确输入功能名时，先给对应入口 | 流水、账户和相关服务 |

## 取舍

- 按任务分组，把当前位置和当前值留在原地。背景、分割线和工具栏不压过交易与余额。参考 [Apple 设计原则](https://developer.apple.com/design/human-interface-guidelines/design-principles/)、[Android 设置分组](https://developer.android.com/develop/ui/views/components/settings/organize-your-settings)和 [Linear 界面调整记录](https://linear.app/now/behind-the-latest-design-refresh)。
- 小字重复按钮含义就删。只在少数人需要的地方提供说明。后台限制仅在检测到时显示，明文文件、覆盖数据、联网范围等后果在操作前交代。参考 [Apple 应用内帮助](https://developer.apple.com/design/human-interface-guidelines/offering-help)、[GOV.UK 可展开说明](https://design-system.service.gov.uk/components/details/)和 [Monzo 文案规范](https://monzo.com/blog/weve-made-our-writing-system-available-to-all)。
- 按照 [Android 无障碍建议](https://developer.android.com/guide/topics/ui/accessibility/apps)检查点击区域、读屏名称和文本缩放。钱包状态行、汇率来源、游戏筛选和备注按钮的可点范围独立于图标尺寸。窄屏上日历保留七列，个别日期格宽不足 48 dp。

## 验收步骤

1. 按[页面检查](build.md#页面检查)分别运行普通、隐藏金额和英文场景。检查小票、报告、账户、输入以及设置页在深浅色下的当前值，留意省略号、被压小的数字、底栏遮挡和帮助关闭后的返回位置。
2. 用 `test/refund_views_test.dart` 核对当日支出 35 元、退回 26 元的净额。再检查跨月仅退款、日历缩放和隐藏金额。转账与退款不能计成新增消费。
3. 用 `test/spoken_controls_test.dart` 核对大字备注输入、收起、重开及键盘遮挡。用 `test/accessibility_privacy_test.dart` 核对隐藏金额后的可见文字和读屏内容。
4. 用 `test/navigation_performance_test.dart` 在翻票途中触发内存压力，再继续翻票。用 `test/brand_tile_test.dart` 检查不同显示尺寸能否共用同一张本地图。
5. 在真机上另测刷新率、快速拖动、逐格触感、系统键盘、权限和通知。桌面测试的耗时不能推算手机帧率。

## 本轮结果

- 按 43 个入口、8 种屏幕配置，分别跑了中文普通、中文隐藏金额和英文普通场景。三组各 344 项，包含页面打开、帮助和滚动抽查。已知英文界面仍有部分中文业务文案。
- 通过 838 项 Flutter 测试，9 项可选检查未启用。另用中文字体复查了其中 513 项交互，包括输入、保存、取消、恢复、预算、还款、隐私和授权。追加检查了日历手势、报告和退款等 156 项。这些场景与全量测试有重叠。
- 在不同窗口、字号和明暗主题下做了 4,000 轮切页、翻票、开合抽屉和搜索。逐轮核对账本修订号与动画回调，各组结束后比较流水编号、原币金额、账户、日期。该检查使用虚构数据。
- 在桌面组件测试里，40 张票据重复刷新 125 次，同一自定义图标使用的图像缓存键从 5,000 个降为 1 个。每次刷新耗时的中位数从约 8.1 ms 降到 3.5 ms。数据针对这项测试，包含测试框架开销。
- 快速模拟手势时，测试框架的事件队列会积压。让系统处理异步事件后再采样，800 轮操作中打开并关闭搜索 160 次，最后仍可访问 1 个搜索框对象。没有据此判断 Android 端的峰值内存。
