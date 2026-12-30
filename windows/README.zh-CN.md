# Windows 工具目录

[English](./README.md) | 简体中文

本目录用于存放轻量、透明、可本地自编译的 Windows 桌面小工具。

## 工具列表

*即将陆续上架，敬请期待。*

## 目录规范

每个 Windows 工具独立放置在一个子目录中：

```text
windows/
└── <tool-name>/
    ├── README.md          # 英文文档
    ├── README.zh-CN.md    # 简体中文文档
    ├── build.ps1          # 本地编译脚本
    └── src/               # 源代码
```
