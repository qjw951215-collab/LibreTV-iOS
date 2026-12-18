# LibreTV iOS

独立 iPhone 客户端（非官方）。5.0 版使用 SwiftUI 原生首页、搜索、详情、收藏/观看记录、数据源管理及 AVFoundation 原生播放器，通过 LibreTV API 连接你自己的 HTTPS 服务；不内置影视源、账号、密码，服务端可以通过本仓库的部署配置单独托管。

<!-- native-ui-gallery:start -->
## 原生界面预览（5.0）

以下由 iPhone 模拟器运行 SwiftUI 客户端获取，使用独立示例数据；不是网页截图，也不包含任何账号、密码或私人服务器记录。海报为 Blender Foundation 开放电影素材。

| 首页 | 搜索 | 影片详情 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/home.png" width="230" alt="首页"> | <img src="docs/screenshots/search.png" width="230" alt="搜索"> | <img src="docs/screenshots/detail.png" width="230" alt="详情"> |

| 我的 | 设置 |
| :---: | :---: |
| <img src="docs/screenshots/library.png" width="230" alt="收藏与历史"> | <img src="docs/screenshots/settings.png" width="230" alt="设置与片源"> |

示例海报：© Blender Foundation / [Big Buck Bunny](https://commons.wikimedia.org/wiki/File:Big_buck_bunny_poster_big.jpg)、[Sintel](https://commons.wikimedia.org/wiki/File:Sintel_poster.jpg)、[Tears of Steel](https://commons.wikimedia.org/wiki/File:Tos-poster.png)，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)。截图仅展示客户端布局，不表示所有影片均有授权播放源。[当前模拟器截图记录](https://github.com/qjw951215-collab/LibreTV-iOS/actions/runs/50246747451)。
<!-- native-ui-gallery:end -->


## v5.0.1 更新说明
- 单一 AVPlayerLayer 原生画面层，横屏时不创建第二个播放器窗口，针对进入全屏黑屏进行修复。
- 自适应 HLS、12 秒目标前向缓冲、可选流畅画质（峰值 2.5 Mbps）、进度保留重试和备用线路。
- 点播搜索按来源逐步显示结果，封面缓存及缩略图解码减少重复加载。
- 本次修复需要真机复测全屏/退出全屏与实际播放；网络和各源质量仍可能影响速度。

## v5.0 更新说明
- 全新的深海暗色界面，首页轮播推荐、快捷搜索与继续观看；海报与片名分离，减少遮挡。
- 原生搜索、详情、选集、收藏、观看记录和 AVFoundation 播放器。
- 设置中点播源折叠管理、订阅快速导入，通知改为非阻塞顶部提示。
- 构建只在客户端源码或打包流程变化时触发；发布与模拟器截图验证合并到同一流程，旧版安装包会自动移除。

## 下载
在 [Releases](https://github.com/qjw951215-collab/LibreTV-iOS/releases) 下载 `LibreTV.ipa`，或在 [Actions](https://github.com/qjw951215-collab/LibreTV-iOS/actions) 的成功构建中下载 LibreTV-IPA。IPA 为**未签名**设备构建，需要自行签名后侧载（iOS 16 或以上）。未经真机测试，签名工具的兼容性、实际播放和全屏体验需要在自己的 iPhone 上验证。

## 部署服务端

[![Deploy to Render](https://render.com/images/deploy-to-render-button.svg)](https://render.com/deploy?repo=https%3A%2F%2Fgithub.com%2Fqjw951215-collab%2FLibreTV-iOS)

本仓库包含上游 LibreTV 2.24.3 镜像的启动配置。GitHub 仅存储代码，不能运行持续在线的 Next.js 服务。Render 免费实例适合测试，闲置后会休眠、有流量限制。部署时请在 Render 安全配置访问密码，部署完成后将它提供的 HTTPS 网址填入 App。也支持自有主机 Docker Compose 部署：[服务端指南](server/README.md)。

## 使用
1. 准备可访问的 HTTPS LibreTV 实例。上游项目：[LibreSpark/LibreTV](https://github.com/LibreSpark/LibreTV)；[部署文档](https://github.com/LibreSpark/LibreTV/wiki/Deployment)。
2. 首次启动填写实例网址，不需要在这里提供密码；如服务要求登录，直接在网页中登录。
3. 登录后按首页热榜找片或搜索；在设置中添加点播 API 或导入订阅，详情页选集后使用原生播放器。旧版可尝试迁移同源本机 WebKit 点播源，迁移失败可重新导入订阅（不删除原有网页数据）。5.0 的直播、网页下载管理和网页历史迁移暂未实现。

客户端只在本机 UserDefaults 保存地址，WebKit 使用系统持久化站点数据。请不要把密码、访问令牌或其他秘密写进网址。客户端不采集遥测，不绕过 TLS 验证；服务器的隐私和访问政策由服务器运营者决定。

## 构建
macOS + Xcode，安装 XcodeGen，然后运行：

```sh
python3 scripts/make_icon.py
xcodegen generate
xcodebuild -project LibreTV.xcodeproj -scheme LibreTV -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

GitHub Actions 自动运行 URL 校验测试、编译及 IPA 结构验证。

## 关于
本客户端为独立实现，仅在 WKWebView 中打开用户配置的服务器；未复制上游源码、品牌图标或影视资源。LibreTV 上游为 AGPL-3.0，该服务端许可证不因这个独立客户端而改变。请只访问你有权访问的内容。
