# Ledgerlens

个人定制版，基于 [Sierror0908/Ledger 1.0.1](https://github.com/Sierror0908/Ledger/tree/b4f271b)，保留 AGPL-3.0-only 及原项目声明。以下原版下载链接指向上游，不能用于更新定制版。

首页点击周期图标进入周期账单。经典布局顶部显示月均、年度估算和自动记账开关，右上角加号选择服务或自定义。点账单查看票据，确认扣款、暂停或取消。仅个人账本开启全局与单项自动记账后生效。清单下方按原币种列出从今天起 30 天内的预计支出，排除已记、暂停、借款分期及转账。预计金额不会写入流水。

应用 ID 为 com.ledgerlens.app，与原版并存。迁移请从原版导出完整备份，在空白新版中预览恢复，核对账户、收支、订阅及提醒后再切换。避免两个应用同时开启支付通知和提醒。发布密钥保存在本机，CI 的临时签名包不能用于持续更新。

## 上游说明

<p align="center">
  <img src="docs/images/ledger.svg" width="76" alt="">
</p>

<h1 align="center">Ledger</h1>

<p align="center">每天一张小票，翻着看账。无需注册，离线可用。</p>

<p align="center">
  <a href="https://github.com/Sierror0908/Ledger/releases/latest"><img src="docs/images/version.svg" alt="下载 v1.0.1"></a>
  <img src="docs/images/android.svg" alt="Android 7.0 及以上">
  <a href="docs/build.md"><img src="docs/images/flutter.svg" alt="Flutter"></a>
  <a href="LICENSE"><img src="docs/images/license.svg" alt="AGPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://github.com/Sierror0908/Ledger/releases/latest"><strong>下载 APK</strong></a>　·　<a href="CHANGELOG.md">更新记录</a>　·　<a href="PRIVACY.md">隐私说明</a>　·　<a href="docs/build.md">参与开发</a>
</p>

<p align="center">
  <a href="docs/images/overview.png"><img src="docs/images/overview.png" width="31%" alt="概览 · 京东等 8 笔收支和日期尺"></a>
  <a href="docs/images/report.png"><img src="docs/images/report.png" width="31%" alt="报告 · 拖动两端，选中 12 月最后十天"></a>
  <a href="docs/images/wallet.png"><img src="docs/images/wallet.png" width="31%" alt="钱包 · 银行卡和支付账户"></a>
</p>

<p align="center">示例账本实拍，已开启品牌图标下载。</p>

## 先翻翻这本账

打开 Ledger 就能试用示例账本。左右滑动小票，一次翻一张。想找上周的某一天，拖动小票下方的日期尺更快。

- **记一笔**　点「＋」选分类、商家和付款账户。常买的早餐、每天的地铁票可以存进「随手记」。
- **查一笔**　双指缩放日历，从全年收支看到当天流水。当天的每张小票都标着金额和付款账户。
- **看一段时间**　在报告里选「自选」，拖动两端调整日期。按分类看餐饮开销，切到商户看常去哪家店。

<p align="center">
  <a href="docs/images/entry.png"><img src="docs/images/entry.png" width="31%" alt="记账 · 餐饮分类里的常用商家和付款账户"></a>
  <a href="docs/images/calendar.png"><img src="docs/images/calendar.png" width="31%" alt="日历 · 12 月 27 日的晚餐和滴滴出行"></a>
  <a href="docs/images/categories.png"><img src="docs/images/categories.png" width="31%" alt="月报 · 过去六个月和本月支出去向"></a>
</p>

## 换成自己的账本

在概览点「使用个人账本」。示例数据会单独保留。概览里的设置清单可以逐项跳过，或选「7 天后提醒」「不再提醒」。

| 想做的事 | 在哪里 |
| --- | --- |
| 每周控制开销，每月从发薪日算起 | 在「设置 → 记账」选周预算或月预算，分别设置每周和月报的起始日。 |
| 核对订阅和房租 | 在「周期账单」标记本期已扣。点错了可以原位撤销。 |
| 外币订阅用人民币卡付款 | 在周期账单里选原币和人民币账户。开启自动记账后按扣款日汇率折算，缺少当日报价时可手填实扣金额。 |
| 整理账户 | 长按钱包卡片拖动排序。转账时可单列手续费，也能记录借还款。 |
| 从旧账单接着记 | 在「数据与备份」追加人民币收支（CSV 或 JSON），预览并查重。换机前记得导出备份。 |

## 隐私与联网

账本保存在手机上。联网功能默认关闭。想显示截图里的品牌图标，可以在「设置 → 联网」开启 Wi-Fi 下载，缓存后离线也能显示。

- **支付通知**　可选识别微信和支付宝通知。默认先核对再入账，通知缺失时需要手动补记。
- **汇率与助手**　汇率可以手填或联网更新。本机问答可离线使用，在线问答支持预览将要发送的内容。
- **电脑助手**　在同一局域网内，用手机授权电脑查账。修改账单还需在手机上确认。[连接说明](app/android/app/src/main/assets/ledger-agent.md)

## 开发与许可

[构建与测试](docs/build.md) · [Android CI](.github/workflows/ci.yml) · [安全问题](SECURITY.md) · [第三方声明](NOTICE.md)

Ledger 采用 [GNU AGPL 3.0](LICENSE)（`AGPL-3.0-only`）。
