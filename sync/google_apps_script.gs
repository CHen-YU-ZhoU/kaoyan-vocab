/**
 * 考研词卡 · Google Drive 私有同步接口 (Google Apps Script)
 *
 * 部署步骤（约 2 分钟）：
 * 1. 打开 https://script.google.com -> 新建项目 -> 粘贴本文件全部内容
 * 2. 将下方 SYNC_TOKEN 修改为你自己的高强度自定义口令
 * 3. 点击右上角「部署」->「新建部署」-> 类型选「Web 应用」
 *    - 执行身份：我 (Me)
 *    - 谁可以访问：所有人 (Anyone)
 * 4. 首次部署点击授权（允许读写你自己的 Google Drive）
 * 5. 复制生成的 Web App URL（以 /exec 结尾）和你的 SYNC_TOKEN 填入 App「同步与设置」页即可。
 *
 * 数据存储位置：你的 Google Drive -> KaoyanVocabSync/kaoyan_vocab_sync.json
 */

const SYNC_TOKEN = 'CHANGE_ME_TO_YOUR_PRIVATE_TOKEN';
const FOLDER_NAME = 'KaoyanVocabSync';
const FILE_NAME = 'kaoyan_vocab_sync.json';

function doGet() {
  return _jsonResponse({
    ok: true,
    service: 'KaoyanVocab Google Drive Sync',
    message: 'Web App 运行正常，请在考研词卡 App 中使用 POST 同步。',
  });
}

function doPost(e) {
  const lock = LockService.getScriptLock();
  try {
    lock.waitLock(20000);
  } catch (err) {
    return _jsonResponse({ ok: false, error: '同步服务繁忙，请稍后重试' });
  }

  try {
    if (!e || !e.postData || !e.postData.contents) {
      return _jsonResponse({ ok: false, error: '请求体为空' });
    }

    const req = JSON.parse(e.postData.contents);
    const token = String(req.token || '').trim();
    if (!SYNC_TOKEN || SYNC_TOKEN === 'CHANGE_ME_TO_YOUR_PRIVATE_TOKEN') {
      return _jsonResponse({
        ok: false,
        error: '请先在 Apps Script 中修改默认 SYNC_TOKEN 后重新部署',
      });
    }
    if (token !== SYNC_TOKEN) {
      return _jsonResponse({ ok: false, error: 'Sync Token 验证失败' });
    }

    const action = String(req.action || '').toLowerCase();
    if (action === 'ping') {
      const file = _getSyncFile(false);
      return _jsonResponse({
        ok: true,
        message: 'Google Drive 私有同步接口连接成功',
        hasData: file !== null,
      });
    }

    if (action === 'pull') {
      const file = _getSyncFile(false);
      if (!file) {
        return _jsonResponse({ ok: true, payload: null });
      }
      const raw = file.getBlob().getDataAsString('UTF-8').trim();
      const payload = raw ? JSON.parse(raw) : null;
      return _jsonResponse({
        ok: true,
        payload: payload,
        updatedAt: file.getLastUpdated().getTime(),
      });
    }

    if (action === 'push') {
      if (!req.payload || typeof req.payload !== 'object') {
        return _jsonResponse({ ok: false, error: '缺少有效 payload' });
      }
      const file = _getSyncFile(true);
      file.setContent(JSON.stringify(req.payload));
      return _jsonResponse({
        ok: true,
        updatedAt: Date.now(),
      });
    }

    return _jsonResponse({ ok: false, error: '未知操作：' + action });
  } catch (err) {
    return _jsonResponse({ ok: false, error: String(err) });
  } finally {
    lock.releaseLock();
  }
}

function _getOrCreateFolder() {
  const iter = DriveApp.getFoldersByName(FOLDER_NAME);
  if (iter.hasNext()) {
    return iter.next();
  }
  return DriveApp.createFolder(FOLDER_NAME);
}

function _getSyncFile(createIfMissing) {
  const folder = _getOrCreateFolder();
  const files = folder.getFilesByName(FILE_NAME);
  if (files.hasNext()) {
    return files.next();
  }
  if (!createIfMissing) {
    return null;
  }
  return folder.createFile(FILE_NAME, '{}', MimeType.PLAIN_TEXT);
}

function _jsonResponse(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}
