# 2026 年 12 月赛 · MoonMoveCheck 实测与提交证据

当前版本为 [GitHub v0.2.0](https://github.com/Magic486/moonmovecheck/releases/tag/v0.2.0) 和 [Mooncakes 0.2.0](https://mooncakes.io/docs/Magic486/moonmovecheck@0.2.0)。版本发布页列出对应的 CI 和安装验证信息。复查时可在该标签下运行 `python tests/package_consumer.py --registry`，通过独立模块验证改名审阅、路径预检、原清单确认与双文件验收。

下列跨机实测和首批提交记录对应 2026-12-11 的功能基线 [`8ee5d0d`](https://github.com/Magic486/moonmovecheck/commit/8ee5d0d53f194ebaab5f49aac6c45e2e899074e9)。首版 [0.1.0](https://github.com/Magic486/moonmovecheck/releases/tag/v0.1.0) 仅供历史对照。

## 独立 Linux 主机到 Windows NTFS

Linux 源端为 x86_64，Node.js 22.23.1。Windows 端为 Node.js 24.19.0，目标为不区分大小写的 NTFS 目录。两份样本由脚本生成，分别是不同内容的小文件。

1. Linux 上创建 `Report.pdf` 和 `report.pdf`，生成源清单、改名草稿和独立的 `sha256sum` 记录。
2. Windows 目标预放同名 `Report.pdf` 目录，预检指出错误类型。移开该测试目录后通过预检，使用原始源清单确认改名方案。
3. 两份文件按确认后的路径，经 SCP 从 Linux 写入 Windows。Windows `verify` 输出 `complete=true`、`matched=2`，Windows `Get-FileHash` 与 Linux `sha256sum` 的完整 SHA-256 逐份一致。

| Linux 源路径 | Windows 确认路径 | SHA-256 |
| --- | --- | --- |
| `Report.pdf` | `Report.pdf` | `90e32a1ed3423031696a31964e698c03aa5a39e0e6c1834e6d78ce1c5ba725b1` |
| `report.pdf` | `report-2.pdf` | `c725fd97551227e12bd9f2e0a326e3155f7071c6696ecbe616b1d9f989a3bf60` |

在 Windows 干净检出 `8ee5d0d` 后，使用 Python 3.12、PowerShell 7、Node.js 和 MoonBit 工具链执行以下命令。`SSH_ALIAS` 指向自行配置的 Linux 主机，脚本仅在其临时目录中布置测试文件。

```powershell
python tests/ssh_roundtrip.py --host SSH_ALIAS
```

[复现脚本](https://github.com/Magic486/moonmovecheck/blob/8ee5d0d53f194ebaab5f49aac6c45e2e899074e9/tests/ssh_roundtrip.py)

## 其他验证

- 本地 Windows 与 Linux 干净源码均通过 MoonBit `1.0.0-rc1+3c0520448` 的格式检查、无警告类型检查、JS 构建和 8 项单元测试。
- CLI 集成验证了篡改源指纹被拒、目标预检仅读路径、旧盘离线后的本地补件、同名坏件另存恢复副本、源文件变化后的拒绝补拷，以及中断重跑后的复验。
- 在独立 Windows 项目解包实际打包 ZIP，运行归档中的 CLI 并通过独立 API 用例。`0.1.0` 生成的已确认清单也在当前代码下成功验收。
- FAT32 的单文件大小边界有单元测试。跨机测试覆盖实际 NTFS。 [送审代码的 Windows / Ubuntu CI](https://github.com/Magic486/moonmovecheck/actions/runs/48756731705)

## 实质提交

代码基线在公开 `main` 有 11 条提交。下列按 10 项独立变更列出。`189b314` 是同一轮 Linux 可执行权限修复的前一步，归入 `78cce53`，材料整理提交也不计入本表。赛方按其口径审核有效性。

| 提交 | 实际变更 |
| --- | --- |
| [`4823a8d`](https://github.com/Magic486/moonmovecheck/commit/4823a8d608d40008dc8c9637b8018dc47d35612f) | 建立扫描、改名、确认、补拷和跨系统验收主流程 |
| [`4a1f788`](https://github.com/Magic486/moonmovecheck/commit/4a1f7884362d6b1f1e973edbd6bd058733f1def0) | 区分缺失、内容变化和放错位置，加入 HTML 与中断回归验证 |
| [`fd198fb`](https://github.com/Magic486/moonmovecheck/commit/fd198fbec12db46f62da5b86c6573f8c1964b1e9) | 建立双平台 CI、固定工具链、分发归档与独立消费检查 |
| [`78cce53`](https://github.com/Magic486/moonmovecheck/commit/78cce53711944b6298fdf8470438fa28bf3893ab) | 修复 Linux 发布归档内工具的可执行权限，使公开 CI 跑通 |
| [`080852b`](https://github.com/Magic486/moonmovecheck/commit/080852b4b674d9892f57eb929d695d56a0556965) | 让改名确认比对原始源清单，拒绝改动源路径或摘要 |
| [`66992c0`](https://github.com/Magic486/moonmovecheck/commit/66992c0c085be42c72c88e9f93c370237f142dad) | 预检目标路径和上级目录占用，阻止错误补拷 |
| [`dca5654`](https://github.com/Magic486/moonmovecheck/commit/dca56545ec0c80e4e736295b0bed5b28c8b3f6f7) | 旧盘离线时复核目标盘同内容副本并补缺 |
| [`a60027c`](https://github.com/Magic486/moonmovecheck/commit/a60027cfb36c6cc495d15829d173776771fa8d99) | 为被占用的目标另存并复验恢复副本，保留原位置 |
| [`504654d`](https://github.com/Magic486/moonmovecheck/commit/504654d36b25a8a8619247ddc74dbcdc8e555556) | 提供离线改名审阅，区分直接改名和上级目录改名 |
| [`8ee5d0d`](https://github.com/Magic486/moonmovecheck/commit/8ee5d0d53f194ebaab5f49aac6c45e2e899074e9) | 增加真实双主机复现脚本、目标占用反例及独立 SHA-256 核对 |
