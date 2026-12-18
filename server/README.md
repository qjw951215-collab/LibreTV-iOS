# LibreTV 服务端

本目录部署官方 [LibreTV v2.24.3](https://github.com/LibreSpark/LibreTV/releases/tag/v2.24.3) 容器（AGPL-3.0-or-later）；镜像源码、许可证与文档见[上游仓库](https://github.com/LibreSpark/LibreTV/tree/v2.24.3)。我们没有修改服务器代码。请仅访问有权访问的内容。

## Render 云部署（测试用途）
1. [打开 Render 部署表单](https://render.com/deploy?repo=https%3A%2F%2Fgithub.com%2Fqjw951215-collab%2FLibreTV-iOS)，登录自己的账号。
2. 确认套餐为 Free，并在表单中设置强且独立的 PASSWORD（不要提交至 GitHub）。PROXY_SECRET 由 Render 生成。
3. 创建服务，等待部署完成。从控制台复制分配的 `https://…onrender.com` 地址，填入 iPhone App 的服务器设置。浏览器和 App 内使用 PASSWORD 登录。
4. 如果免费服务闲置后唤醒较慢，这是预期行为。免费资源、带宽、内存有限，不适合保证长期持续的影视播放；请核对 Render 的[免费服务限制](https://render.com/docs/free)和[服务条款](https://render.com/terms)。如不希望产生费用，请勿升级付费方案。

## 自有 Docker 服务器
复制 `.env.example` 到 `.env`，设置强密码，再执行：
```sh
cd server
docker compose up -d
```
默认仅绑定主机 127.0.0.1:8080；通过自己的反向代理配置 HTTPS，再将 HTTPS URL 填到 App。不要将未加密的登录端口直接暴露在公网。

## 更新
版本固定为 2.24.3。更新时核对上游发布信息，再修改 Dockerfile 与 compose.yaml 镜像版本；重新部署并确认实际服务版本。iOS App 不需要为了服务端升级而重新安装。
