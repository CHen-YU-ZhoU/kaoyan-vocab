# 考研词卡 (Kaoyan Vocab)

- **电脑端**：https://chen-yu-zhou.github.io/kaoyan-vocab/
- **手机端（Android）**：[Releases](https://github.com/CHen-YU-ZhoU/kaoyan-vocab/releases) 下载 APK
- **词汇来源**：考研常见词汇（10 Unit · 40 Lesson · 2,933 词条）

## 多端同步

在应用 **「同步」** 页任选一种方式：

### 1. Google Drive
1. 打开 [Google Apps Script](https://script.google.com/) 新建项目，粘贴 [sync/google_apps_script.gs](sync/google_apps_script.gs) 全部内容。
2. 修改第 16 行的 `SYNC_TOKEN` 为自定义口令。
3. 点击 **「部署」→「新建部署」**：类型选 **Web 应用**，执行身份选 **我**，访问权限选 **所有人**，授权后复制 `/exec` 网址。
4. 在应用 **「同步」** 页选 **Drive**，填入网址与口令，点击 **「测试连接」→「立即同步」**。

### 2. GitHub Gist
1. 打开 GitHub `Settings → Developer settings → Personal access tokens (classic)`，新建 Token，仅勾选 `gist` 权限并复制。
2. 在应用 **「同步」** 页选 **Gist**，填入 Token（Gist ID 留空），点击 **「测试连接」→「立即同步」**。

### 跨设备配对
在已配置设备点击 **「配对码」**，另一台设备点击 **「导入配对」** 即可。
