# ClipStack 隐私与权限说明

- **纯本地存储、零联网上传**：剪贴板历史、离线截图 OCR 识字（Apple Vision 本机框架）与常用信息卡全部保存在 `~/Library/Application Support/ClipStack/`。
- **自动保护密码与敏感凭据**：默认跳过 1Password、Bitwarden、系统钥匙串等密码管理器及 `Concealed / Transient` 剪贴板类型；内置 Secret Guard 拦截常见 API Key 与私钥；重要条目可用 Touch ID 加密上锁。
- **辅助功能权限（可选）**：仅用于选中历史条目后自动模拟 `⌘V` 粘贴回上一个应用。**不授权时**点击回车仍可复制到剪贴板，手动按 `⌘V` 即可粘贴。
- **联网边界**：除你手动点击「检查更新」或自行在专家模式开启本地/外部 AI 快捷转换外，不会发起任何网络请求。
- **跨机同步**：可选一键同步非敏感「常用信息卡」到你的 `iCloud 云盘 / SuSuite / ClipStack-Cards/`，加密保险箱与阅后即焚条目绝不写入同步文件。
