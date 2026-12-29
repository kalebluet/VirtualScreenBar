# VirtualScreenBar

macOS 虚拟显示器菜单栏工具 · 0.2.0 预览版。

提供虚拟屏开关、防休眠、物理屏关闭与快捷键恢复。安装包与源码正在整理上传。

使用顺序：开启虚拟屏，在系统设置设为主显示器；确认远程桌面正常；人在电脑前完成 15 秒关闭和 Control+Option+Command+R 恢复测试后，再使用持续模式。

未做 Apple 公证，使用 macOS 私有 API。只在 M1 Max / macOS 27.3.1 验证，其他硬件需实测。Intel 只有编译覆盖。恢复异常可重新插接显示器或重新登录。不要关闭 SIP 或 Gatekeeper。

本地处理，不上传屏幕内容。诊断日志保存在 ~/Library/Logs/VirtualScreenBar/restore.log。
