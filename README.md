# Ledgerlens

个人定制版，基于 [Sierror0908/Ledger 1.0.1](https://github.com/Sierror0908/Ledger/tree/b4f271b)，保留 AGPL-3.0-only 及原项目声明。

[下载最新版 APK](https://github.com/heyeqi516-web/Ledgerlens-App/releases/latest) · [更新记录](CHANGELOG.md) · [隐私说明](PRIVACY.md) · [问题反馈](https://github.com/heyeqi516-web/Ledgerlens-App/issues)

应用 ID 为 `com.ledgerlens.app`，与原版并存。迁移请从原版导出完整备份，在空白新版中预览恢复，核对账户、收支、订阅及提醒后再切换。避免两个应用同时开启支付通知和提醒。

自动更新只读取本仓库的公开 GitHub Releases，不需要登录或填写访问令牌。下载前核对公开安装包的包名、版本、大小和 SHA-256，安装 APK 前再次核对应用签名；最后由 Android 系统确认安装。正式版由本机发布密钥签名，CI 的临时调试签名包不能用于覆盖正式版。**从 Build 40 升级到 1.1.3 需手动安装一次**，之后可在应用内更新。

## Ledgerlens 功能

首页点击周期图标进入周期账单。经典布局顶部显示月均、年度估算和自动记账开关，右上角加号选择服务或自定义。点账单查看票据，确认扣款、暂停或取消。仅个人账本开启全局与单项自动记账后生效。清单下方按原币种列出从今天起 30 天内的预计支出，排除已记、暂停、借款分期及转账。预计金额不会写入流水。

设置里的「消息通知」集中管理到期提醒和支付通知：可设提前时间、自动记账成功/失败通知与合并方式、通知岛/超级岛样式和免打扰时间，也能检查通知权限、精确闹钟、振动、电池限制并重新安排全部提醒。

## 上游说明

以下徽章和下载链接属于上游原版 Ledger，只用于了解或安装原版；Ledgerlens 的安装包和更新不在上游发布页。

<p align="center">
  <img src="docs/images/ledger.svg" width="76" alt="">
</p>

<h1 align="center">Ledger</h1>

<p align="center">一款离线可用的 Android 记账本。每天一张小票，翻着看账。</p>

<p align="center">
  <a href="https://github.com/Sierror0908/Ledger/releases/latest"><img src="docs/images/version.svg" alt="下载 v1.1.2"></a>
  <img src="docs/images/android.svg" alt="Android 7.0 及以上">
  <a href="docs/build.md"><img src="docs/images/flutter.svg" alt="Flutter"></a>
  <a href="LICENSE"><img src="docs/images/license.svg" alt="AGPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://github.com/Sierror0908/Ledger/releases/download/v1.1.2/Ledger-1.1.2.apk"><strong>下载 APK · ARM64</strong></a>　·　<a href="https://sierror.lanzout.com/b0j25q14d">国内镜像</a>（5n00）　·　<a href="CHANGELOG.md">更新记录</a>　·　<a href="PRIVACY.md">隐私说明</a>　·　<a href="docs/build.md">参与开发</a>
</p>

<p align="center">
  <a href="docs/images/overview.png"><img src="docs/images/overview.png" width="31%" alt="概览 · 京东等 8 笔收支和日期尺"></a>
  <a href="docs/images/report.png"><img src="docs/images/report.png" width="31%" alt="月报 · 累计支出、同期对比和预算线"></a>
  <a href="docs/images/wallet.png"><img src="docs/images/wallet.png" width="31%" alt="钱包 · 银行卡和支付账户"></a>
</p>

<p align="center">Ledger 1.1 · 示例账本 · 已加载品牌图标 · 点图查看原图</p>

## 1.1 新增了什么

从 1.1.2 起，发现新版就能在应用内下载。旧版用户可先从上方下载 APK，直接覆盖安装，保留原有账本。镜像可能稍晚同步，请核对版本号。

- **说一句**　首次按提示安装语音识别包，再按住「＋」说「地铁三块，咖啡十二块五」。松手后核对草稿，说错了可以改，也可以上滑取消。
- **选几张图**　从相册分享账单或付款截图，一次最多 12 张。缺时间、疑似重复的流水会标出来，勾选后再记入。
- **问账本**　试试「本月支出饼图」。本机助手可以离线画图，在线助手还能按要求改账。默认只读，切到「修改需批准」后，每笔改动仍要你确认。

<p align="center">
  <a href="docs/images/voice.png"><img src="docs/images/voice.png" width="31%" alt="语音记账 · 按住说话，上滑取消"></a>
  <a href="docs/images/receipts.png"><img src="docs/images/receipts.png" width="31%" alt="图片记账 · 勾选三笔，另一笔待补时间"></a>
  <a href="docs/images/assistant.png"><img src="docs/images/assistant.png" width="31%" alt="本机助手 · 本月支出占比"></a>
</p>

<p align="center">语音和图片使用模拟输入，展示识别与核对界面。</p>

## 从今天翻到上个月

点「＋」选分类和商家，常买的早餐可以存进「随手记」。在概览左右滑动小票，一次翻一天，拖动日期尺能更快找到上周的某一笔。

双指缩放日历，从全年收支看到当天流水。想看发薪日到今天花了多少，在报告里选「自选」，拖动两端调整日期。再切到「商户」，看看最常去哪家店。

<p align="center">
  <a href="docs/images/entry.png"><img src="docs/images/entry.png" width="31%" alt="记一笔 · 餐饮分类、常用商家和付款账户"></a>
  <a href="docs/images/calendar.png"><img src="docs/images/calendar.png" width="31%" alt="日历 · 12 月 29 日的地铁和早餐"></a>
  <a href="docs/images/categories.png"><img src="docs/images/categories.png" width="31%" alt="报告 · 按分类或商户查看支出去向"></a>
</p>

## 换成自己的账本

在概览点「使用个人账本」。示例数据会单独保留。「待设置项」里，看过的项目会打勾，保留默认值也可以。点分组标题旁的「忽略」可略过整组剩余项。也可以选「7 天后提醒」或「不再提醒」。

| 想做的事 | 在哪里 |
| --- | --- |
| 每周控制开销，每月从发薪日算起 | 在「设置 → 记账」选周预算或月预算，分别设置每周和月报的起始日。 |
| 核对订阅和房租 | 在「周期账单」标记本期已扣。点错了可以原位撤销。 |
| 外币订阅用人民币卡付款 | 在周期账单里选原币和人民币账户。开启自动记账后按扣款日汇率折算，缺少当日报价时可手填实扣金额。 |
| 整理账户 | 长按钱包卡片拖动排序。转账时可单列手续费，也能记录借还款。 |
| 从旧账单接着记 | 在「数据与备份」追加人民币收支（CSV 或 JSON），预览并查重。换机前请导出 JSON，导出的明文文件请妥善保管。 |

## 隐私与联网

无需注册，账本保存在手机上。图片识别已内置。语音识别包按需安装，装好后可离线使用。

在「设置 → 联网 → 语音识别包」点「下载识别包」，默认从魔搭下载。遇到连接问题，可选「备用下载」走 GitHub。也可以在电脑上[下载 Ledger 语音包 ZIP](https://github.com/Sierror0908/Ledger/releases/download/v1.1.1/Ledger-voice-xasr-v1.zip)，传到手机后直接导入，无需解压。两条线路使用同一套中英模型，已安装的无需重下。

想显示截图里的品牌图标，可以在「设置 → 联网」开启 Wi-Fi 下载，缓存后离线也能显示。

- **支付通知**　微信和支付宝通知识别仍在测试中。默认先核对再入账，通知缺失时需要手动补记。
- **汇率与助手**　汇率可以手填或联网更新。本机问答可离线使用。在线查账会先发送问题，读取账本或历史对话需要授权。授权可选「整个账本」「当前范围」或「仅这次」。
- **电脑助手**　在同一局域网内，用手机授权电脑查账。修改账单还需在手机上确认。[连接说明](app/android/app/src/main/assets/ledger-agent.md)

## 开发与许可

[构建与测试](docs/build.md) · [Android CI](.github/workflows/ci.yml) · [安全问题](SECURITY.md) · [第三方声明](NOTICE.md)

Ledger 采用 [GNU AGPL 3.0](LICENSE)（`AGPL-3.0-only`）。
