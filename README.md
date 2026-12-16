# 考研词卡 (Kaoyan Vocab)

简洁高效的考研英语抽卡背词工具（Flutter 跨端，Material 3 风格）。

- **电脑端**：直接打开网页使用 → https://chen-yu-zhou.github.io/kaoyan-vocab/
- **手机端（Android）**：前往 [Releases](https://github.com/CHen-YU-ZhoU/kaoyan-vocab/releases) 下载最新安装包（APK）
- **词汇来源**：考研常见词汇（10 Unit · 40 Lesson · 2,933 词条）

---

## 主要功能

- **课程抽卡**：按 Unit / Lesson 顺序、乱序、错词或自由组合多课抽卡；支持 3D 翻卡、左右滑动、键盘快捷键、美/英音朗读与助记笔记。
- **双轨错词逻辑**：
  - **课程页（覆盖逻辑）**：曾经不会的词再刷认识后会消除当前错词记录，曾经认识的词再刷错会重新计为错词。
  - **词本页（累计逻辑）**：一旦标记过「不会」即永久保留在错词本中并累计错次，支持筛选、释义遮罩自测与手动标记已攻克。
- **统计与多端同步**：学习时长、热图、趋势/累计曲线、高频错词 Top 15，支持离线优先 + 多端防冲突云同步。

---

## 多端云同步教程（两种方式任选）

数据默认保存在本地浏览器 / 手机中。如需在电脑与手机之间同步进度，打开应用内的 **「同步」** 页面，任选以下一种免费方案即可：

### 方法一：Google Drive（Apps Script 直连）
1. 登录 Google 账号，打开 [Google Apps Script](https://script.google.com/)，点击 **「新项目」**。
2. 清空默认代码，将本仓库 [sync/google_apps_script.gs](sync/google_apps_script.gs) 的内容完整粘贴进去。
3. 修改第 18 行的 `SYNC_TOKEN` 为你自己的私有口令（字母 + 数字）。
4. 点击右上角 **「部署」→「新建部署」**：
   - 类型选 **Web 应用**；
   - **执行身份** 选 **我**；
   - **谁可以访问** 选 **所有人**（无口令无法读写数据）。
5. 完成一次 Google 授权后，复制生成的 `/exec` 网址。
6. 在应用的 **「同步」** 页选择 **Drive**，填入该网址和你的 `SYNC_TOKEN`，点击 **「测试连接」→「立即同步」**。

### 方法二：GitHub Secret Gist（免 Google 环境）
1. 打开 GitHub → `Settings` → `Developer settings` → `Personal access tokens` → `Tokens (classic)` → **Generate new token (classic)**。
2. 只勾选 **`gist`** 权限，生成并复制 `ghp_...` Token。
3. 在应用的 **「同步」** 页选择 **Gist**，粘贴 Token（**Gist ID 留空即可**，首次同步会自动创建私有 Gist 并回填 ID），点击 **「测试连接」→「立即同步」**。

### 跨设备 1 秒配对
在一台设备配好同步后，点击 **「配对码」** 生成二维码或 `KVSYNC1:...` 配对码，在另一台设备点击 **「导入配对」** 即可自动完成配置并拉取云端进度。
