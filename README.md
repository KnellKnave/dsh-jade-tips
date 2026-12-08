# dsh-jade-tips

> 给 Windows 桌面上的每个图标盖一张“Jade 卡片”——悬停就能看清它是什么，不必先打开。

类似 Minecraft 里 WAILA / Jade 的悬停信息：光标停在桌面图标**或文件资源管理器里的文件**上，屏幕顶部浮出一张卡片，告诉你这个文件、文件夹、快捷方式或程序到底是什么。

![演示：悬停即见、程序身份与用途、文本预览](docs/images/demo.gif)

![悬停卡片](docs/images/card.png)

![文件夹预览](docs/images/folder.png)

![可执行文件：身份、用途与信任级别](docs/images/exe.png)

## 功能

**支持的位置**

- 桌面图标
- 文件资源管理器：悬停任意文件/文件夹行即可，与桌面表现一致

**基础信息**

- 文件：大小、修改时间；文件夹：顶层文件数 / 子文件夹数 / 修改时间（不递归，大目录也不卡）
- 快捷方式：解析出它指向的真实程序
- 回收站：里面有几个文件、几个文件夹

**中键钉住之后**

- 卡片不再消失、不再变淡，并且变成可点击
- 点路径行 → 复制完整路径；再按一次中键解除
- 右上角「预览 ▸」展开内容：
  - 文件夹 / 回收站：列出条目（名称短时自动分两列）
  - 文本与代码：前 12 行
  - 图片、视频封面、PDF、Office：系统缩略图
  - `.docx` / `.odt`：直接抽正文前 8 段
  - 可执行文件：身份、版本、用途与信任级别

**可执行文件的身份识别（不认文件名）**

按「.NET 程序集名 → 版本资源 → 二进制里的仓库/官网地址 → 文件名」四级识别。把 `Blender.exe` 改名成 `PCL2.exe`，它照样会被认成 Blender；反过来也一样。只有最后一级命中时才标注「命名推测」。

**信任级别**

| 级别 | 条件 | 悬停表现 |
|---|---|---|
| 可信 | Authenticode 签名有效 | 预览里绿点 + 发布者 |
| 未知 | 未签名，但身份可解析 | 预览里灰点 |
| 可疑 | 未签名且身份只能靠文件名，或 Defender 报警 | **悬停时即亮橙点** |

签名校验与 Defender 单文件扫描全部本地完成，**不上传文件**。

**用途查询**

联网时用 DSH 内置的搜索服务取摘要，交给你已配置的模型概括成一句中文，结果缓存到本地；离线时直接读缓存。查询失败会标记为「未知」，7 天后重试。

**其它**

- 超长文本默认等比缩小以完整显示；可切换为「省略」或「左右滚动」
- 深浅两套配色，按背景亮度自动切换
- 熄灯：3 秒无操作后淡出并沉到窗口底层，鼠标一动立刻回来

## 环境要求

- Windows 10 / 11
- [DeepSeek Harness](https://github.com/deepseek-ai) 桌面版（Host 插件运行在 `dsh-desktop-host` 子进程中）
- 用途查询需要 DSH 已配置可用的模型服务

## 安装

作为本地 link 依赖装入 DSH 的插件目录，然后在插件管理里启用 `jade-tips`：

```bash
# 以你的 DSH profile 实际路径为准
pnpm add link:/path/to/dsh-jade-tips
```

启用后卡片会自动出现在屏幕顶部（首次启动需几秒拉起 PowerShell 辅助进程）。

## 配置

在 `cordis.patch.yml` 的 `config` 段中调整：

| 键 | 默认值 | 说明 |
|---|---|---|
| `enabled` | `true` | 总开关 |
| `theme` | `dark` | `dark` / `light` / `auto` |
| `notifyOnDone` | `true` | DSH 在后台时，任务结束弹一张卡片 |
| `toastMs` | `2600` | 那张卡片停留多久（毫秒） |
| `dwellMs` | `500` | 悬停多久后出卡 |
| `fadeMs` | `3000` | 无操作多久后熄灯 |
| `coordMode` | `raw` | 光标坐标模式，通常无需改 |
| `backdrop` | `solid` | `solid` / `acrylic` |
| `overflow` | `fit` | `fit` 等比缩小 / `elide` 省略 / `marquee` 滚动 |
| `aiLookup` | `true` | 是否联网查询用途 |

## 隐私

- 只读取本地文件的元数据、图标与版本资源，不修改、不上传文件内容
- 联网查询只发送**程序识别名**（例如 `Plain Craft Launcher`），结果缓存在 `%LOCALAPPDATA%\dsh-jade-tips\`
- Defender 扫描调用本机 `MpCmdRun.exe`，数据不出本机
- 可随时用 `aiLookup: false` 完全关闭联网

## 已知限制

- 仅支持桌面图标（资源管理器窗口内暂不支持）
- 文件夹与回收站预览最多列出 18 项（双列 24 项）
- 用途查询依赖网络；无网时只显示已缓存的结果

## 开发

改动后推送前，先跑一遍自检（等价于 CI 的检查内容）：

```
powershell -ExecutionPolicy Bypass -File scripts\check.ps1
```

它做三件事：`index.js` 的 JS 语法、`assets/jade-bar.ps1` 的 PowerShell 语法、配置文件能否解析。任何一项失败都不会静默通过。

## 许可证

[MIT](./LICENSE)
