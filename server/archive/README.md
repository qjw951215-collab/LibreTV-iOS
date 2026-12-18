# Internet Archive 开放影视接口

这是 LibreTV-iOS 同一仓库内的独立、无第三方依赖的 Apple CMS 点播元数据服务。它独立实现 Internet Archive Advanced Search 和 Item Metadata API，不复制其他项目源码。

- 仅查询已明确标注 Creative Commons 公共领域标记、CC0、CC BY 或 CC BY-SA 的条目，范围限定经典电影（1888–1930）、Prelinger / 政府档案和开放电影、动画集合，并排除不适宜条目。授权信息取自档案记录，不是对每个影片版权的独立法律鉴定；仅播放当地允许且有权访问的内容。
- 接口支持查询词、分类和翻页，详情重新核对授权与访问限制并选择公开 MP4。筛选标签可能有误，影片不保证全部有可用视频。直接播放 Archive 文件，本服务不传输或存储视频，不提供任意 URL 代理，不收集 LibreTV 用户密码。
- 有界元数据缓存（5 分钟）、并发限制及请求超时。超额或上游失败时返回真实错误，不假造记录。

## API
- GET /healthz
- GET /api.php/provide/vod?ac=videolist&pg=1
- GET /api.php/provide/vod?ac=videolist&wd=Sintel
- GET /api.php/provide/vod?ac=detail&ids=Sintel
- GET /api.php/provide/vod?ac=videolist&t=1&pg=1

## 测试
Node.js 22 或以上：`node --test test.mjs`；运行 `node archive.mjs` 默认 8080。
已用真实 Archive 查询核对分页、分类、Sintel 详情与公开 MP4 字节范围响应。目录查询返回候选记录数，不等于一一验证了播放许可和可播放性。

## 免费 Render 部署
同一个 GitHub 仓库，新建独立 Free web service 或使用已授权的同一免费云账户，以 Docker 运行，Root Directory 为 `server/archive`，Dockerfile 为该目录的 `Dockerfile`。健康检查路径 /healthz。原 LibreTV 服务不受改动，仍使用原密码。免费实例可能休眠；同一工作区的免费实例时间有共享限制。
部署验证成功后使用实际 HTTPS 服务地址拼接 /api.php/provide/vod 添加点播 API，或使用仓库里经核验后的订阅 JSON。

## 已部署的服务

- 订阅 URL：`https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/archive-sources.json`
- 点播 API URL：`https://libretv-ios-archive.onrender.com/api.php/provide/vod`
- 2026-12-18 初次上线验收：健康检查、真实目录第一页/第二页、Sintel 搜索与详情、分类检索均通过，所选目录返回约 5,550 个候选记录。样片 MP4 的 Range 请求为 HTTP 206；不表示每条候选均有可播放文件或地区授权。
