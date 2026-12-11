# MoonMoveCheck · 文件搬家验收

**项目简介**　搬家前查目标盘上的撞名和占用，搬家后按用户确认的路径逐份核对内容。漏件可以补拷，同名坏件可以另存正确副本。结果可导出 HTML 和 JSON。

**方向与通用性**　开发者工具与本地数据迁移。支持个人换机、移动硬盘备份、NAS 迁移和团队文件交接。用户可用熟悉的工具复制，再用同一份清单验收。

**三个预期使用场景**

1. **Linux 迁到 Windows。** 用户导出源清单，先看撞名和目标占用，审阅改名后再确认。搬完按确认路径验收，确保两份同名原件都能找到。
2. **旧盘不在手边。** 用户载入清单和新盘目录，找出遗漏及放错位置的副本。工具复核已有副本的指纹，把能确认的内容补到缺失位置。
3. **遇到同名坏件。** 用户选一个独立恢复目录，工具从源目录取出符合原清单的文件并读回复验。正式目标和恢复目录分别出报告，原文件保留供人工核对。

**核心功能**　送审代码已实现路径预检、HTML 改名审阅、原清单核对、SHA-256 验收、中断后补拷及冲突文件恢复。MoonBit 负责规划、差异判定和报告，Node.js 负责文件读写与哈希。

**原创性与区别**　原创实现，采用 MIT 许可，移植来源项不适用。[MoonLibSync](https://mooncakes.io/docs/YKDshaxing/moonlibsync@0.7.3)、[FreeFileSync](https://freefilesync.org/manual.php?topic=comparison-settings) 和 [rclone](https://rclone.org/commands/rclone_check/) 已覆盖目录或内容核对。本项目将**原路径、人工确认的目标路径和逐份验收结果**贯穿搬家前后，可验收经过改名的文件和外部工具的复制结果。

**Linux 到 Windows 实测**　独立 Linux 主机生成内容不同的 `Report.pdf` 和 `report.pdf`。目标先放置同名目录，预检准确报错。排除占用并确认后，经 SCP 把两份文件搬成 NTFS 上的 `Report.pdf` 和 `report-2.pdf`。Windows 验收 **2/2**，`Get-FileHash` 与 Linux `sha256sum` 逐份一致。 [实测与提交证据](docs/test-evidence.md)

**参赛仓库**　[Magic486/moonmovecheck](https://github.com/Magic486/moonmovecheck)，送审代码基线 `8ee5d0d`。公开历史中列出 [10 项有实质变更的提交](docs/test-evidence.md#实质提交)，相邻的同类 CI 修复合并计为一项。
