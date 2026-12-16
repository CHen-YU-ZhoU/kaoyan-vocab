# 考研词卡 · 手机与电脑双端云同步配置指南

本软件采用 **Local-First（本地优先、离线秒开）+ CRDT 防冲突双向合并** 架构，支持在 **Google Drive（Apps Script 私有直连）** 与 **GitHub Secret Gist** 两种免费零服务器云引擎之间随时切换，同时支持离线 JSON 备份导入导出。

---

## 方案一：Google Drive（Apps Script 私有直连，推荐）

所有记忆数据直接保存在你自己的 **Google Drive / `KaoyanVocabSync/kaoyan_vocab_sync.json`** 文件中；无需配置 Google Cloud Console、无需 Android SHA-1 证书，也**没有 7 天 OAuth 过期强制重登的烦恼**。

### 2 分钟部署步骤
1. 登录你的 Google 账号，打开 [Google Apps Script](https://script.google.com/)，点击左上角 **「新项目」**。
2. 删除编辑器中默认的 `myFunction`，将本目录的 `google_apps_script.gs` 全部内容复制粘贴进去。
3. 修改第 18 行的默认口令为你自己的私有密码（例如字母+数字组合）：
   ```javascript
   const SYNC_TOKEN = '你的私有同步口令';
   ```
4. 点击右上角 **「部署」→「新建部署」**：
   - 点击齿轮图标，选择类型：**Web 应用**；
   - **执行身份**：选择 **我（你的邮箱）**；
   - **谁可以访问**：选择 **所有人**（放心，请求必须携带你的 `SYNC_TOKEN` 才允许读写，没有口令无法访问你的数据）。
5. 点击 **「部署」**，按提示完成一次 Google Drive 授权（若提示“Google 尚未验证此应用”，点击左下角「高级」→「转至未命名项目（不安全）」→「允许」，因为这是你自己写的私人脚本）。
6. 复制生成的 **Web 应用网址**（以 `/exec` 结尾）。
7. 打开「考研词卡」App（先在电脑端填最方便）→ 底部/左侧 **「同步」** 标签页 → 选择 **Google Drive** → 填入 `/exec` 网址与你的 `SYNC_TOKEN` → 点击 **「测试连接」** 和 **「立即双向同步」**。

> 注意：每次修改 `google_apps_script.gs` 代码后，需要点「部署」→「管理部署」→ 选「新版本」重新部署才会生效。

---

## 方案二：GitHub Secret Gist（免梯子更稳、自带历史版本）

如果你希望在无 Google 访问环境下也随时同步，或想利用 GitHub Gist 自带的历史版本回滚能力：

1. 打开 GitHub → `Settings` → `Developer settings` → `Personal access tokens` → `Tokens (classic)` → **Generate new token (classic)**。
2. 只需勾选 **`gist`** 一项权限即可，过期时间按需选择，生成后复制 `ghp_...` Token。
3. 打开「考研词卡」→ **「同步」** 标签页 → 切换为 **GitHub Gist** → 粘贴 Token（**Gist ID 留空即可**，首次同步会自动为你创建一个仅你自己可见的 Secret Gist `kaoyan_vocab_sync.json` 并自动回填 ID）。
4. 点击 **「测试连接」** → **「立即双向同步」**。

---

## 电脑与手机 1 秒配对（免手敲长密钥）

在一台设备（如电脑）配好同步后：
1. 在「同步」页点击 **「生成配对二维码」**；
2. 手机系统相机/扫码工具扫一下即可获取 `KVSYNC1:...` 配对码（或点击「复制配对码」发给自己）；
3. 在另一台设备的「同步」页点击 **「导入配对码」**（自动识别剪贴板），确认后立即自动拉取合并云端进度！

---

## 多端离线防冲突同步原理

- **不会次数 / 认识次数 / 每日打卡数**：按 `deviceId` 分设备记录计数器（Grow-Only Counter CRDT）。例如手机地铁上离线刷了 50 词（标记 8 次不会），电脑在家离线刷了 30 词（标记 3 次不会），联网同步后系统逐设备取最大值再汇总，结果为 **80 词 / 11 次不会**，既不丢记录也不会重复累加。
- **收藏 / 已攻克 / 助记笔记**：按最后修改时间戳（LWW）合并，最新编辑自动胜出。
- **清零不会次数**：记录 `resetEpochMs` 重置纪元，跨端同步时不会把旧设备上的历史错次重新复活。
