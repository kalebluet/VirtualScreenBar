# VirtualScreenBar

macOS 虚拟显示器菜单栏工具 · 0.2.3 预览版。

[下载 DMG 安装包（v0.2.3）](https://github.com/kalebluet/VirtualScreenBar/releases/tag/v0.2.3)

将 App 拖入 Applications。使用顺序：开启虚拟屏 → 系统设置设为主显示器 → 远程连接确认 → 人在电脑前测试 15 秒关屏与 Control+Option+Command+R 恢复 → 持续模式。

支持虚拟屏开关、防休眠、物理屏关闭、一键「恢复物理屏并关闭虚拟屏」、恢复快捷键、状态图标和恢复耗时日志。通过快捷键或菜单恢复物理屏后，会在物理屏正中央弹出置顶浮窗提醒（可直接按回车一键关闭虚拟屏再切用户）；切换用户或注销前也会自动尝试恢复物理屏并释放虚拟屏，独立进程在主程序退出或失去心跳时尝试恢复显示器。

未经过 Apple 公证，使用私有 API。只在 M1 Max / macOS 27.3.1 验证，其他硬件需实测。Intel 仅包含编译架构。恢复异常可重新插接显示器或重新登录。不要关闭 SIP 或 Gatekeeper。

本地处理，不上传屏幕内容。诊断在 ~/Library/Logs/VirtualScreenBar/restore.log。

构建：在 macOS 安装 Command Line Tools，运行 `zsh build.sh`。恢复程序不保证应对 WindowServer 故障或热插拔造成的显示 ID 变化。
