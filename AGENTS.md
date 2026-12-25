# ClipStack 开发、验证与发布规范

在 `ClipStack` 仓库中进行功能开发、修复或发版时，默认严格遵循以下闭环步骤：

## 1. 开发与架构约束
- 保持**零第三方依赖**，优先使用 macOS 原生框架（SwiftUI、AppKit、Carbon、Vision、QuickLookUI、ServiceManagement、CryptoKit 等）。
- 新增或重命名 Swift 源码/测试文件时，同步更新 `ClipStack.xcodeproj/project.pbxproj`。
- 重要逻辑变更需同步补充或更新 `ClipStackTests/ClipStackTests.swift` 单元测试。

## 2. 编译与测试验证
每完成一个阶段或一轮改动后，必须先本地验证通过（零错误、零 Swift 警告）：
```bash
xcodebuild test -project ClipStack.xcodeproj -scheme ClipStack -configuration Debug -derivedDataPath /tmp/clipstack-dd CODE_SIGNING_ALLOWED=NO
xcodebuild build -project ClipStack.xcodeproj -scheme ClipStack -configuration Release -derivedDataPath /tmp/clipstack-dd
```

## 3. 同步更新本机安装并重启
Release 构建通过后，将最新产物安装到 `/Applications/ClipStack.app` 并重启，确保本机始终运行最新版本：
```bash
pkill -x ClipStack 2>/dev/null || true
sleep 0.5
rm -rf /Applications/ClipStack.app
ditto /tmp/clipstack-release-dd/Build/Products/Release/ClipStack.app /Applications/ClipStack.app
rm -rf /tmp/clipstack-dd /tmp/clipstack-release-dd
open /Applications/ClipStack.app
```
启动后校验 `/Applications/ClipStack.app/Contents/Info.plist` 版本号与运行进程 PID。

## 4. 分批提交、推送与发版
- 每个独立阶段验证无误后分批提交并推送至 `origin main`：
  ```bash
  git -c credential.helper='!gh auth git-credential' push origin main
  ```
- 若改动涉及明显的 UI 变化，同步刷新 `docs/screenshots/` 实拍截图并更新 `README.md`。
- 发布新版本时：
  1. 在 `ClipStack.xcodeproj/project.pbxproj` 中递增 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`。
  2. 提交并创建附注标签（如 `git tag -a v0.x.y -m "Release v0.x.y"`），通过 `--follow-tags` 推送。
  3. 确认 GitHub Actions `Release` 工作流成功生成并发布 `.dmg`、`.zip` 与 `SHA256SUMS.txt`。
