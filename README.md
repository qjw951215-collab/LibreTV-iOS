# LibreTV iOS · 原生 iPhone / iPad 视频播放器

[项目与订阅总目录](https://github.com/qjw951215-collab/OpenClash-Loon-Rules#项目与订阅总目录) / 独立应用 · iOS

适用于 iOS / iPadOS 16 及以上。连接自建 LibreTV HTTPS 服务，即可浏览点播片库、管理 JSON 订阅、跨源搜索和续播。仅使用有权访问的片源。

Native SwiftUI and AVPlayer client for self-hosted LibreTV on iPhone and iPad, with VOD browsing, source subscriptions, multi-source search, and resume playback.

[下载最新 iOS IPA（需签名）](https://github.com/qjw951215-collab/LibreTV-iOS/releases/latest/download/LibreTV.ipa) · [iOS 发行说明与校验](https://github.com/qjw951215-collab/LibreTV-iOS/releases/latest)

## 📺 点播源订阅

**libretv-sources（第三方社区维护）**

- 作者：[haojun19980728-prog](https://github.com/haojun19980728-prog)
- 原项目：[libretv-source-list](https://github.com/haojun19980728-prog/libretv-source-list)
- [打开订阅 JSON](https://raw.githubusercontent.com/haojun19980728-prog/libretv-source-list/main/libretv-sources.json)

```text
https://raw.githubusercontent.com/haojun19980728-prog/libretv-source-list/main/libretv-sources.json
```

在 App 的「设置 → 订阅管理 → 添加订阅」中粘贴链接并同步。该列表由第三方独立维护，本仓库仅记录来源，不代表对其可用性或各内容授权作保证；仅使用有权访问的内容。

**开放电影示例（3 部）**：[订阅 JSON](https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/open-sources.json) · [仓库文件](sources/open-sources.json)

```text
https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/open-sources.json
```

## 1.2.1 · 加载提速

- 首次连接仍需要验证服务器登录。已启用片源的首页与分类片库按服务器、片源和分类隔离缓存第一页及分页游标；10 分钟内直接复用，过期缓存最多保留 7 天并后台刷新。
- 返回首页、重新打开应用及下拉刷新时优先展示可用的缓存；刷新失败保留旧结果并可重试。回到前台超过 10 分钟会自动刷新首页。片源删除或停用后不会出现在片库中。
- 海报采用匿名、限额 HTTP 磁盘缓存；不向图片来源发送 LibreTV 登录 Cookie。缓存遵循图片服务器自身缓存策略。缓存不包括视频文件或服务端密码。
- Render 免费服务仍可能在空闲后休眠；此优化减少重复片库及海报请求，不保证消除首次连接或片源自身的延迟。

## 1.2 · 订阅管理

**删除已有订阅**　打开「设置 → 订阅管理」，在对应卡片点「删除订阅」。只删地址会保留现有片源。要一起移除，勾选片源并核对确认框里的数量。其他订阅仍在使用、手动添加或服务器默认的片源会保留。

**从 1.1 升级**　旧版只记录网址，无法追溯每个片源的归属。先在卡片点「同步」，检查标为「旧版 · 归属待确认」的匹配项。网址失效时，到「设置 → 全部点播源」，打开「仅看旧版待确认片源」，搜索名称或网址，再用「批量管理」移除。全局移除会影响所有订阅，同步不会自动恢复，可手动添加 API。

**日常管理**　可复制地址、添加、暂停、逐个同步或全部同步（最多三个并发）。同步失败保留上次数据。点「管理片源」可搜索、左滑或批量解除当前订阅关联。片源开关全局生效，暂停单个订阅则只影响它独有的片源。旧版待确认项独立保留，需手动停用或移除。

## 原生媒体首页

1. 从“继续观看”恢复进度，在“我的媒体”横向浏览。点击分类标题或卡片进入分页网格。分类和评分取自片源，只显示已加载条数，同名多源分别计算。没有分类的内容可在“全部影片”或底部“片库”查看。热榜仍展示精选内容，片库独立读取所有已启用的非成人点播源。
2. 首次只取各源第一页，最多同时请求四个源。点海报进入详情。不同来源的同名片保留各自播放入口，同源影片按编号去重。
3. 用左上角菜单选定单个源，再按它提供的分类筛选。部分源只返回当前页的分类。滑到底部点击“加载下一页”，各源独立翻页。
4. 展开“未加载”查看原因并重试。仅支持搜索、需要专用鉴权或返回非标准数据的源可能无法列出片库，可尝试原有搜索。刷新会重新加载第一页。

片库通过已登录的服务端 `/api/proxy` 请求苹果 CMS JSON 接口，尝试 `ac=detail` 和 `ac=videolist`，支持 `pg` 和 `t`。服务端可见所请求的片源地址。仅使用可信服务器和有权限的片源。

## 覆盖升级

保留原应用，用与旧版一致的签名团队、App ID 前缀和签名后 Bundle ID 安装。项目默认标识为 `com.libretv.ios.client`。关闭多开和随机改标识功能。若提示必须删除旧版，请先取消并检查签名。正常覆盖会沿用原有服务器、订阅、收藏和观看记录，登录过期后需重新验证。建议提前备份。

<!-- native-ui-gallery:start -->
## 原生界面预览（1.2.1）

以下由 iPhone 模拟器运行 SwiftUI 客户端获取，使用独立示例数据；不是网页截图，也不包含任何账号、密码或私人服务器记录。海报为 Blender Foundation 开放电影素材。

| 首页 | 搜索 | 影片详情 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/home.png" width="230" alt="首页"> | <img src="docs/screenshots/search.png" width="230" alt="搜索"> | <img src="docs/screenshots/detail.png" width="230" alt="详情"> |

| 片库 | 我的 | 设置 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/catalog.png" width="230" alt="全源片库"> | <img src="docs/screenshots/library.png" width="230" alt="收藏与历史"> | <img src="docs/screenshots/settings.png" width="230" alt="设置与片源"> |

| 订阅管理 | 分类浏览 |
| :---: | :---: |
| <img src="docs/screenshots/subscriptions.png" width="230" alt="订阅管理"> | <img src="docs/screenshots/category.png" width="230" alt="分类浏览"> |

| 竖屏播放 | 横屏播放 | 退出横屏 |
| :---: | :---: | :---: |
| <img src="docs/player/portrait.png" width="170" alt="竖屏播放"> | <img src="docs/player/landscape.png" width="320" alt="横屏播放"> | <img src="docs/player/returned.png" width="170" alt="退出横屏"> |

播放截图采用自制彩条视频，验证真实画面在横竖屏间仍可渲染；若模拟器返回旋转后的竖向原始缓冲图，仅在确认实际彩条方向正确后将截图归正。

示例海报：© Blender Foundation / [Big Buck Bunny](https://commons.wikimedia.org/wiki/File:Big_buck_bunny_poster_big.jpg)、[Sintel](https://commons.wikimedia.org/wiki/File:Sintel_poster.jpg)、[Tears of Steel](https://commons.wikimedia.org/wiki/File:Tos-poster.png)，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。截图仅展示客户端布局，不表示所有影片均有授权播放源。[当前模拟器截图记录](https://github.com/qjw951215-collab/LibreTV-iOS/actions/runs/50298117082)。
<!-- native-ui-gallery:end -->





## 功能

| 模块 | 功能 |
| --- | --- |
| 发现 | 原生海报首页、分类热榜、快捷搜索、继续观看 |
| 媒体库 | 收藏海报网格、分段切换、观看进度、续播、移除历史 |
| 搜索 | 多来源渐进结果、近期关键词、取消旧请求、空状态 |
| 播放 | 单一 AVPlayerLayer、横竖屏、双击快进/快退、倍速、画面适应/填充 |
| 网络 | 自适应 HLS、流畅模式、12 秒目标前向缓冲、缓存进度、慢网提示、线路切换 |
| 性能 | 推荐与详情短期缓存、并发封面请求合并、后台缩略图解码、匿名 HTTPS 封面直连/代理回退 |
| 设置 | HTTPS 服务登录、点播 API 管理、JSON 订阅导入、旧版点播源迁移 |

## 下载和安装

从 [最新版发行页](https://github.com/qjw951215-collab/LibreTV-iOS/releases/latest) 下载 `LibreTV.ipa`。需要自行签名并安装，支持 iOS 16 以上。只保留最新正式发行版。

已安装用户使用原服务地址和登录配置即可。首次使用：

1. 部署或准备自己的 LibreTV HTTPS 实例。
2. 打开客户端，在连接页面输入地址和访问密码。
3. 在设置里添加有权限的点播 API 或导入自己的 JSON 订阅。
4. 进入片库或搜索影片、收藏或在媒体库继续观看。播放器内可选择流畅模式和备用线路。

## 架构

- **呈现层**：SwiftUI 原生导航、发现、搜索、媒体库、详情与设置。
- **数据层**：独立 APIClient，按源流式搜索，短期缓存和取消请求。
- **本地存储**：MediaPersistence 持久化订阅、收藏、近期搜索与兼容旧版的观看进度。
- **媒体层**：PlaybackSession 管理 AVPlayer、缓冲、续播、线路、倍速；原生 AVPlayerLayer 保持同一视频画面。
- **图片层**：有界内存缓存、请求合并和后台缩略图解码，无凭证的图片直连失败后回退到服务端代理。

## 部署服务端

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https%3A%2F%2Fgithub.com%2Fqjw951215-collab%2FLibreTV-iOS)

本仓库包含 LibreTV 2.24.3 服务端部署配置。GitHub 本身不是持续运行的服务器。Render 免费实例会休眠并有资源限制；也可使用自己的主机运行 Docker Compose，详见 [部署指南](server/README.md)。

## 构建与验证

macOS、Xcode 和 XcodeGen：

```sh
python3 scripts/make_icon.py
xcodegen generate
xcodebuild -project LibreTV.xcodeproj -scheme LibreTV -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

GitHub Actions 执行模型与 URL 测试、arm64 IPA 打包、独立 iPhone 模拟器界面截图和本地彩条视频横竖屏渲染测试。通过后再发布。

实际网络速度仍取决于服务器、视频源和网络；自适应码率需要源支持。模拟器验证不等于真机性能或签名测试。本项目暂不包含完整商业播放器的专有解码、杜比授权、磁盘分段缓存、画中画、下载或直播功能。

## 隐私及授权

不内置影片、账号、密码或第三方影视订阅；没有遥测，不绕过 TLS。应用的独立设计参考公开的原生播放器体验，未复制第三方专有代码或品牌素材。仅连接你有权访问的媒体。上游 [LibreTV](https://github.com/LibreSpark/LibreTV) 服务端以 AGPL-3.0 许可发布。


## 支持项目 / Support this project

如果这个项目为你节省了时间、解决了实际问题，欢迎自愿请维护者喝杯咖啡，支持项目后续工作，包括原生播放器的开发、稳定性改进及 iOS 兼容性测试。每一份鼓励都能让持续维护多一份动力。

| 支付宝 | 微信支付 |
| :---: | :---: |
| <a href="https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/alipay.jpg"><img src="https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/alipay.jpg" alt="支付宝自愿赞赏二维码" width="180"></a> | <a href="https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/wechat.jpg"><img src="https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/wechat.jpg" alt="微信自愿赞赏二维码" width="180"></a> |
| [查看原图](https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/alipay.jpg) | [查看原图](https://raw.githubusercontent.com/qjw951215-collab/Solar-Multi-Model-MCP/main/docs/assets/support/wechat.jpg) |

**赞赏完全自愿。** 本仓库现有免费功能和使用方式保持不变，是否赞赏不影响下载、订阅或更新，也不承诺额外服务。感谢每一位使用、反馈和支持此项目的朋友！

### 反馈与 Star / Feedback

如果项目对你有帮助，欢迎在仓库右上角点击 ⭐ Star，方便之后找到更新。If this project helps, consider starring it. [反馈问题 / Issues](https://github.com/qjw951215-collab/LibreTV-iOS/issues) 时请不要附上账号、密码或私有订阅地址。
