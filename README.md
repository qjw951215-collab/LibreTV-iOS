# LibreTV iOS

独立 iPhone 客户端（非官方）。基于 SwiftUI 与 WKWebView，连接你自己的 LibreTV HTTPS 服务；不内置影视源、账号、密码，也不提供服务器托管。

## 下载
在 [Releases](https://github.com/qjw951215-collab/LibreTV-iOS/releases) 下载 `LibreTV.ipa`，或在 [Actions](https://github.com/qjw951215-collab/LibreTV-iOS/actions) 的成功构建中下载 LibreTV-IPA。IPA 为**未签名**设备构建，需要自行签名后侧载（iOS 16 或以上）。未经真机测试，签名工具的兼容性、实际播放和全屏体验需要在自己的 iPhone 上验证。

## 使用
1. 准备可访问的 HTTPS LibreTV 实例。上游项目：[LibreSpark/LibreTV](https://github.com/LibreSpark/LibreTV)；[部署文档](https://github.com/LibreSpark/LibreTV/wiki/Deployment)。
2. 首次启动填写实例网址，不需要在这里提供密码；如服务要求登录，直接在网页中登录。
3. 保存地址后可以打开、返回、刷新、全屏播放；右上角设置可更换地址。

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
