# 第三方声明

Ledger 使用 [AGPL-3.0-only](LICENSE)。以下项目保留各自的许可和版权声明。

- Flutter、Dart、material_ui、crypto 及其他依赖的版本见 [pubspec.lock](app/pubspec.lock)。在应用「设置 → 关于」点版本号查看开源许可。随发行提供的源码压缩包另含构建时生成的 `FLUTTER-NOTICES.txt`。
- 相册图片方向使用 AndroidX ExifInterface 1.4.1 读取，遵循 [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0)。
- [Lucide](https://lucide.dev/license)、Feather 与 flutter_lucide 的许可见 [Lucide-LICENSE.txt](app/assets/Lucide-LICENSE.txt)。界面还使用 Flutter 提供的 Material Icons 和设备系统字体。
- 汇率由 [ExchangeRate-API](https://www.exchangerate-api.com/) 提供，数字资产报价来自 [CoinGecko](https://www.coingecko.com/)。
- 常用品牌目录保存名称、检索标识和资源地址。可选的联网资源包括[完美图标补全计划](https://github.com/pzcn/Perfect-Icons-Completion-Project)、[Dashboard Icons](https://github.com/homarr-labs/dashboard-icons)、[selfh.st](https://selfh.st/icons/)、[卡组织矢量标志](https://github.com/aaronfagan/svg-credit-card-payment-icons/tree/6dd023ae32415ed7b01bf809f15a25613a52098c/logo)、[运通方标](https://github.com/gilbarbara/logos/blob/875d71c5a8e4aa90a33f8b3ea15b8945de9cc183/logos/amex.svg)、[备用卡组织标志](https://github.com/That-Ambuj/payment-logos-png/tree/c18f6f69808fc1dd22c5c9214ddf14412abd1654/assets/cards) 和各品牌站点。缓存、用户导入的图片和第三方商标不属于项目的开源授权范围。文档截图中的品牌标识仅用于展示应用界面，权利归各自所有者。发布衍生作品前请分别核对图片和服务的使用条件。
- Ledger 是独立项目，与存根及所列品牌无隶属或合作关系。存根 v4 是支持导入的数据格式。测试账本为虚构数据。

## 本机文字识别

- [PaddleOCR PP-OCRv6 tiny 检测](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_det)与[识别](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec)模型使用 RapidAI 发布的 [RapidOCR v3.10.0](https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/README.md) ONNX 版本。[检测文件](https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6/det/PP-OCRv6_det_tiny.onnx)和[识别文件](https://www.modelscope.cn/models/RapidAI/RapidOCR/resolve/v3.10.0/onnx/PP-OCRv6/rec/PP-OCRv6_rec_tiny.onnx)仅重命名，内容未改。[版权声明](app/android/app/src/main/assets/ocr/NOTICE.txt)与 [Apache License 2.0](app/android/app/src/main/assets/Apache-2.0.txt) 随包提供。
- 文字识别使用 [Microsoft ONNX Runtime Android 1.24.3](https://github.com/microsoft/onnxruntime/tree/v1.24.3)。[MIT 许可](app/android/app/src/main/assets/ONNXRuntime-LICENSE.txt)与[第三方声明](app/android/app/src/main/assets/ONNXRuntime-ThirdPartyNotices.txt)随包提供。

## 本机语音识别

- 1.1.2 起优先从[魔搭的固定版本镜像](https://modelscope.cn/models/adaada88/sherpa-onnx-x-asr-480ms-streaming-zipformer-transducer-zh-en-int8/files)获取 k2-fsa 原始归档，GitHub ZIP 为备用。安装前核对归档和模型摘要。解压使用 Apache Commons Compress 1.27.1 和 Apache Commons IO 2.16.1，均采用 [Apache-2.0](app/android/app/src/main/assets/Apache-2.0.txt)。

- [X-ASR-zh-en](https://huggingface.co/GilgameshWind/X-ASR-zh-en) 来自 GilgameshWind 的 [X-ASR](https://github.com/Gilgamesh-J/X-ASR) 项目。Ledger 使用 k2-fsa 发布的 [480 ms 中英流式 INT8 模型](https://github.com/k2-fsa/sherpa-onnx/releases/tag/asr-models)，权重未修改。1.1.1 起作为独立可选 ZIP 分发，内含来源说明与 Apache-2.0 许可。
- Android 推理使用 [sherpa-onnx 2.0.4](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.4)。模型和接口使用 [Apache License 2.0](app/android/app/src/main/assets/Apache-2.0.txt)。运行库包含 Microsoft [ONNX Runtime](https://github.com/microsoft/onnxruntime)。
- ONNX Runtime 的 MIT 许可见 [ONNXRuntime-LICENSE.txt](app/android/app/src/main/assets/ONNXRuntime-LICENSE.txt)。

## 可选的语音和图片整理

- 客户端使用 [Google AI Edge LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) 的 Android 运行库 0.20.1，采用 [Apache License 2.0](app/android/app/src/main/assets/Apache-2.0.txt)。
- [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) 的 [LiteRT Community INT4 版本](https://huggingface.co/litert-community/Qwen3-0.6B-int4/tree/677c3daa175e7950962460ef052355a7f92e3049) 按需获取。采用 Apache License 2.0，未随 APK、源码或账本备份分发。
