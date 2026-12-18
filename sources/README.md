# 公开授权点播测试源

- 名称：Blender 开放动画
- API：https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/open-vod.json
- 数据源订阅：https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/open-sources.json

这是一个静态 MacCMS 兼容 JSON 测试目录，固定返回一部影片，不支持服务器端搜索或分页，不是商业影视资源库。LibreTV 搜索输入 Big Buck Bunny 或 大雄兔 可测试；也可导入上方数据源订阅。

Big Buck Bunny © 2008 Blender Foundation / www.bigbuckbunny.org，依据 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) 授权。作者授权说明：[Peach Open Movie](https://peach.blender.org/about/)。HLS 链接来自 [Video-Dev 的公开 VOD 测试流目录](https://github.com/video-dev/streams/blob/master/ui/index.html)。本仓库仅保存目录和链接，不复制视频、账号或凭据。

## 新增目录

- [Sintel](https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/sintel.json) — © Blender Foundation, CC BY 3.0，授权：https://durian.blender.org/about/；流来自 Shaka Player 公开演示。
- [Tears of Steel](https://raw.githubusercontent.com/qjw951215-collab/LibreTV-iOS/main/sources/tears-of-steel.json) — © Blender Foundation, CC BY 3.0，授权：https://mango.blender.org/about/；流来自 https://docs.unified-streaming.com/documentation/vod/player-urls.html。

上述目录每个固定返回一部影片。订阅 JSON 现包含三个目录。播放清单已检查为 HTTP 200 和 HLS 格式，但尚未在 LibreTV 真机中验证。
