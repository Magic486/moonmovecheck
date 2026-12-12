# MoonMoveCheck · 文件搬家验收

把旧硬盘、Linux 目录或移动硬盘里的资料搬到新盘时，先确定每份文件应该落在哪，再按内容核对。MoonMoveCheck 能为 Windows 撞名文件生成改名草稿，接受用户确认的路径，找出漏件、坏件和放错位置的副本，并补拷空缺位置后复验。所有操作在本地执行。

版本 `0.2.0` 的命令行工具和库来自同一份[源码](https://github.com/Magic486/moonmovecheck/tree/v0.2.0)。[跨机实测与验证记录](https://github.com/Magic486/moonmovecheck/blob/main/docs/test-evidence.md)包含独立 SHA-256 对照结果。

## 跑一遍

使用 MoonBit 1.0 RC2 或 RC1 及 Node.js 24。命令行工具从源码构建。在空目录下执行以下命令即可运行自带的迁移示例，样本由脚本在临时目录创建，成功时输出 `CLI integration passed` 和平台名。

```sh
git clone --branch v0.2.0 --depth 1 https://github.com/Magic486/moonmovecheck.git
cd moonmovecheck
moon build --target js
node tests/e2e.cjs
```

使用自己的数据时，在源数据目录与目标数据目录之外存放 JSON 和 HTML 报告。

```sh
moon build --target js
node bin/moonmovecheck.cjs scan old inventory.json
node bin/moonmovecheck.cjs plan inventory.json windows draft.json --html review.html
node bin/moonmovecheck.cjs preflight draft.json new
node bin/moonmovecheck.cjs approve draft.json approved.json --inventory inventory.json
node bin/moonmovecheck.cjs repair approved.json old new --html result.html
```

`old` 和 `new` 是两个已有目录。`plan` 打印需要改名的路径。在运行 `approve` 前可以打开 `draft.json`，修改条目 `target` 字段，路径须保留确认后的父目录关系，且每个目标路径只对应一项。带 `--inventory` 的 `approve` 会对照原始源目录清单，只有源路径、大小和指纹保持一致时才保存已确认清单。原件和已有目标文件都受到保护。

`review.html` 可离线打开，只列发生变化的路径，包括因上级目录改名而改变位置的文件。编辑草稿后可运行 `preview draft.json review-updated.html` 重新生成审阅页。

`preflight` 在复制前快速核对目标路径。它只读目录和文件类型，标出被占用的目录、大小写冲突和无法遍历的位置。退出码 `0` 代表这一轮路径预检通过，同名现有文件的内容由 `verify` 核对。

如果已经用资源管理器、Robocopy 或其他方式完成复制，可以直接执行下面的命令。命令会重新扫描目标目录，按确认路径核对 SHA-256。

```sh
node bin/moonmovecheck.cjs verify approved.json new --html result-after-copy.html
```

旧盘暂时不在手边时，`fill approved.json new` 可利用目标盘上已核对过的同内容副本补到约定位置。它会再次校验候选内容，保留候选原件和已有目标文件，找不到可靠副本的项目继续留在报告里。

目标位置已有冲突时，可执行 `recover approved.json old new recovery`。`recovery` 应是单独的已有目录。工具将内容不一致、被占用或不可读取的项目中能核对的源件写入该目录，按原定路径读回验证。JSON 分别报告正式目标和恢复目录，退出码反映恢复副本的验收结果。正式目标与旧盘上的文件均会保留。

没有事前清单时，可比较两个目录的当前状态。直接比较会保留原路径和字母大小写。

```sh
node bin/moonmovecheck.cjs compare old new --html compare.html
```

JSON 结果写到标准输出。退出码 `0` 代表指定清单上的文件和目录通过，`1` 代表仍有差异或读取问题，`2` 代表输入或命令失败。目标已有的额外文件会单独列出。报告会把读不到的文件与真正缺失的文件区分开。内容相同但位置不同只作为候选提示，仍须确认预期路径上的文件。

## 目标规则和边界

| 规则 | 用途 |
| --- | --- |
| `windows` | 面向常见不区分大小写的目标目录。处理保留名、非法字符、尾随点或空格、过长的路径成分以及同目录撞名。改名会保留其他原本合规的名字。 |
| `fat32` | 采用 `windows` 命名规则，并提前报出大于 4 GiB 减 1 字节的文件。这个档位的大小边界有测试，实机跨系统用例使用 NTFS。 |
| `posix` | 保留大小写和文件名。Windows 上执行补拷须选 `windows` 或 `fat32`。 |

首版处理普通文件、空目录和 UTF-8 文件名，逐块计算 SHA-256。符号链接、联接点、特殊文件、文件权限和备用数据流超出完整性承诺。大小写等价按 Unicode 大写做保守预检，实际文件系统仍负责最终的排他创建。建议在源与目标静止时验收，清单是扫描时读到的内容，适用于对照那次清单。若发现源件修改，补拷会拒绝该文件。目标已有的坏件需要先由用户移出验收位置，再补拷并复验。硬中断可能留下暂存目录或占用目标名的残件，报告会显示它们，源文件和已有目标文件由用户处置。

## 可复现验证

Windows 和 Ubuntu 的 [CI](https://github.com/Magic486/moonmovecheck/actions/workflows/ci.yml) 各测试两套编译器与配套 core，分别为 `1.0.0-rc1+3c0520448` 和 `1.0.0-rc2+ca74ebe6d`。两套环境均使用 JS 后端。安装脚本固定了下载地址和 SHA-256，详见 [setup-toolchain.ps1](https://github.com/Magic486/moonmovecheck/blob/v0.2.0/scripts/setup-toolchain.ps1)。归档和注册表检查还需要 Python 3.12。

```sh
moon version --all
moon fmt --check
moon check --target js --deny-warn
moon test --target js --deny-warn
moon build --target js --deny-warn
node tests/e2e.cjs
python tests/package_consumer.py
```

在 Windows、已启动的 Docker Desktop 和不区分大小写的 NTFS 工作目录下，执行 `pwsh -File scripts/cross-platform.ps1`。脚本在 Linux 容器的文件系统上建立两份大小写撞名文件，生成并确认不同的 Windows 目标路径，复制到 Windows 工作目录。Windows 端运行 CLI 复验，并用 `Get-FileHash` 对照 Linux 的 `sha256sum`。样本字节由脚本生成，临时报告写入 `_build/`。

也可以在独立 Linux 主机上复现。Windows 端使用 Python 3.12、PowerShell 7 和已配置的 SSH 别名，执行 `python tests/ssh_roundtrip.py --host SSH_ALIAS`。脚本从当前 Git 提交构建 CLI，在 Linux 临时目录生成样本，在 Windows 对照源清单确认改名，经 SCP 传输，再进行跨机 SHA-256 核对。审阅页、验收页和脱敏证据写到 `_build/ssh-roundtrip-*`。

## 作为库使用

在自己的 MoonBit 项目中运行 `moon add Magic486/moonmovecheck@0.2.0`。公开 API 接收 `Inventory`，以 `build_plan` 生成草稿，用 `review_html()` 审阅改名，调用 `preflight` 检查路径，再由 `approve_against()` 对照原始清单确认。`audit` 核对目标端清单，`Report::to_html` 返回离线报告。CLI 的 Node.js 层负责文件系统、进程入口和流式哈希。

在本仓库运行 `python tests/package_consumer.py --registry` 可新建临时消费项目，从 Mooncakes 安装此版本并验证以上接口。省略 `--registry` 则测试本地打包结果。首版已确认的迁移清单仍可使用。手动构造 `Report` 的调用方需补上新增的 `target_conflicts` 字段。

## 来源与许可

MIT。目录映射、核对语义和补拷流程用 MoonBit 独立实现，开发有 AI 辅助。命名和容量规则参考 [Windows 文件命名](https://learn.microsoft.com/en-us/windows/win32/fileio/naming-a-file) 和 [文件系统功能对照](https://learn.microsoft.com/en-us/windows/win32/fileio/filesystem-functionality-comparison)，没有引入其实现代码。对比对象为 [MoonLibSync](https://mooncakes.io/docs/YKDshaxing/moonlibsync@0.7.3)、[FreeFileSync](https://freefilesync.org/manual.php?topic=comparison-settings) 和 [rclone check](https://rclone.org/commands/rclone_check/)。
