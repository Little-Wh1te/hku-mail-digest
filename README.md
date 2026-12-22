# HKU 邮件摘要 · macOS

<p>
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13.0%2B-blue">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-AppKit-orange">
  <img alt="license MIT" src="https://img.shields.io/badge/license-MIT-green">
</p>

![首页](screenshots/home.png)


HKU发的邮件又多又杂：调课、作业、宣讲会、签证、缴费、日报周报混在一起。这个 App 的做法是：

- **接入大模型，逐封阅读邮件**（HKU 校内 API：DeepSeek / OpenAI；或 DeepSeek 官方 / OpenAI / 任意 OpenAI 兼容服务）：给出 7 类分类、重要度 1–5、具体类型、概括、建议行动与截止时间（带原文依据）；
- **首页只回答「今天该做什么」**：AI 每日概览 + 5 个统计 → 需要优先处理 → 过去 24 小时重点 → 分类入口 → AI 每周回顾；
- **「紧急事务」按截止时间自动分组**：紧急（≤2 天）/ 次紧急（≤7 天）/ 需关注（≤21 天）/ 已过期（近 3 天，放在最后供回顾）；
- **没配 Key 也能用**：自动回退到本地规则分类器，保证离线/无额度时仍然可用。

---

## 目录

- [2.1 修复](#21-修复了什么)
- [2.0 更新](#20-更新了什么)
- [大模型接入](#大模型接入)
- [界面](#界面)
- [安装与首次使用](#安装与首次使用)
- [数据与隐私](#数据与隐私)
- [自己构建](#自己构建)
- [常见问题](#常见问题)
- [已知限制](#已知限制)
- [License / 免责声明](#license--免责声明)

---

## 2.1 修复了什么

| 问题 | 修复 |
|---|---|
| **设置页一操作就转圈**：以前每输入一个字符都会触发全量重算（实测 895 封 × 本地规则 ≈ 4.2 秒）并自动重跑分析 | 输入框改为本地草稿，**停手 0.7 秒后才应用**；只是改 API Key 不再触发重算 / 重跑；给本地规则分析加了缓存（4 秒 → 毫秒级）；AI 分析改为 **4 路并发**，并对 HTTP 429（限速）按 `Retry-After` 等待重试 |
| **校内 API 连不上**：预设端点/模型不是 portal 上真实可用的，且把带 `?api-version=` 的完整 URL 又拼了一次 `/chat/completions`；模型留空时被当成"未配置" | 按 developer.hku.hk 的说明修正了两个校内预设（见下表）；`endpointString` 不再破坏带 query 的完整 URL；`api-key` 头按主机判断；**模型改为下拉选择**；旧配置自动迁移；新增 **「测试连接」** 按钮 |
| `gpt-6-luna` 等新模型返回 HTTP 500 | 实测当前网关只有 `gpt-4.1-nano` / `gpt-4.1-mini` / `gpt-4.1` 等旧系列可用；预设默认改为 `gpt-4.1-nano`，旧配置里的 `gpt-6-luna` 自动换成它 |

---

## 2.0 更新

| | 1.0 | 2.0 |
|---|---|---|
| 分析方式 | 本地规则（关键词 + 正则） | **大模型逐封阅读**：分类、重要度、类型、一句话概括、建议行动、截止时间；本地规则保留为回退 |
| 分类法 | 学业 / 求职 两大入口 + 其他 | **7 类**：课程学习 / 求职实习 / 行政事务 / 活动讲座 / 个人通信 / 通知推广 / 其他 |
| 首页结论 | 规则拼出的日报 / 周报 | **AI 每日概览**（一句话结论 + 摘要）与 **AI 每周回顾** |
| 分类页 | 按关键词分组 | 每封都有一句话概括 + 标签 + 截止日 + 重要度（1–5 星），可按「全部 / 重要 / 需行动」筛选、切换排序 |
| 截止时间 | 正则从正文里抓 | 大模型结合语义给出 `deadlines`（日期 + 原文依据），一条邮件可带多个截止时间 |
| 模型接入 | 无 | HKU 校内 API（DeepSeek / OpenAI）· DeepSeek 官方 · OpenAI · 自定义 OpenAI 兼容服务，可随时更换 |

---

## 大模型接入

### 在哪里设置

设置 → **大模型分析**：打开「启用大模型分析」开关 → 选一个模型服务 → 填 API Key（模型名、Base URL 也可改）。

| 预设 | 端点 | 默认模型 | 说明 |
|---|---|---|---|
| **HKU DeepSeek（校内）** | `https://api.hku.hk/foundry/student/models` | `DeepSeek-V4.1-Flash-1017` | 「Microsoft Foundry DeepSeek Service API (Students)」；模型可选 `DeepSeek-V4-Flash` / `V4-Pro` / `V3.2` / `Kimi-K3.1-Pro` |
| **HKU OpenAI（校内）** | `https://api.hku.hk/openai/student/v1` | `gpt-4.1-nano` | 「Azure OpenAI Service API (Students)」；模型可选 `gpt-4.1-mini` / `gpt-4.1` / `o4-mini` / `gpt-5-*` / `gpt-6-*` 等 |
| DeepSeek 官方 | `https://api.deepseek.com` | `deepseek-chat` | 按量付费 |
| OpenAI | `https://api.openai.com/v1` | `gpt-4o-mini` | 按量付费 |
| 自定义（OpenAI 兼容） | 自己填 | 自己填 | 任何兼容 `/chat/completions` 的服务（本地 Ollama、通义、Kimi 等） |

### HKU 校内 API 怎么配（以 portal 的 Request 说明为准）

HKU ITS developer portal（`developer.hku.hk` → APIs）给学生提供了两种 Chat Completions API，**都用 `api-key: <你的 Key>` 请求头**（不是 `Authorization: Bearer`），每个模型限速 **60 次/分钟**：

1. **Microsoft Foundry DeepSeek Service API (Students)**
   - `POST https://api.hku.hk/foundry/student/models/chat/completions`
   - 请求体：`{ "model": "DeepSeek-V4.1-Flash-1017", "messages": [...] }`
   - 模型：`DeepSeek-V4.1-Flash-1017`、`DeepSeek-V4-Flash`、`DeepSeek-V4-Pro`、`DeepSeek-V3.2`、`Kimi-K3.1-Pro`
2. **Azure OpenAI Service API (Students)**
   - `POST https://api.hku.hk/openai/student/v1/chat/completions`（V1，模型放 body）
   - 或部署式：`POST https://api.hku.hk/openai/student/deployments/{deployment-id}/chat/completions?api-version=2025-04-01-preview`
   - 模型：`gpt-4.1-nano`、`gpt-4.1-mini`、`gpt-4.1`、`o4-mini`、`gpt-5-*`、`gpt-6-*` 等（portal 的 Model 列表）

在 App 里：**设置 → 大模型分析 → 选「HKU DeepSeek（校内）」或「HKU OpenAI（校内）」→ 粘贴 Key → 点「测试连接」**。
旧的/手动粘贴的地址（比如 `.../deployments/gpt-6-luna/chat/completions?api-version=2025-04-01-preview` 且模型留空）会被自动归一化到 V1 接口 + `gpt-4.1-nano`。

> 实测（2026-12-22）：同一个 32 位 Key 对 `DeepSeek-V4.1-Flash-1017`、`gpt-4.1-nano`、`gpt-4.1-mini`、`gpt-4.1` 均返回 200；`gpt-6-luna` / `gpt-5-nano` / `gpt-5-mini` / `gpt-5.1` 当前返回 500（网关未开通），遇到 500 换回 4.1 系列即可。

- 密钥保存在 `~/Library/Application Support/HKUMailDigest/llm-config.json`（权限 600）；换模型 / 换提示词会自动让旧缓存失效并重新分析。
- **实测**：作者用 HKU DeepSeek 的 `DeepSeek-V4.1-Flash-1017` 对 895 封真实邮件做过全量分析，**161 秒跑完、失败 0 封**（75 批 × 12 封、4 路并发；App 内为每批 8 封、同样 4 路并发）。
- 说明：2026-12-22 在 Azure OpenAI `gpt-4.1-nano` 上实测 400 封约 20 分钟（同样 4 路并发，网关侧响应偏慢）；嫌慢可以切到「HKU DeepSeek（校内）」。
- 截图的数字来自虚构演示数据（31 封，预置了一份演示用 `llm-demo-cache.json`）。

### 它怎么分析

- **逐封阅读**：每封发给模型的内容 = 发件人、收件人、时间（HKT）、主题、正文前 **1400 字符**（去掉引用签名后的干净文本）。
- **每批 8 封、4 路并发**：一次请求返回一个 JSON 数组，每封包含：
  `category`（7 类之一）· `importance`（1–5）· `kind`（具体类型，如「作业截止」「考勤警告」「企业参访」）· `summary`（一句话中文概括）· `action`（建议行动）· `action_required` · `deadlines[]`（`date` + `raw` 原文依据）· `org` · `role` · `course_code` · `channel` · `link`。
- **概览**：日报 / 周报各自根据窗口内的分析结果再生成一段 `headline` + `overview`（如「两项今天截止，出勤警告待核实」）。
- **失败回退**：没配 Key / 关闭开关 / 网络或额度出错时，会自动用**本地规则**（关键词 + 截止日期解析）得到一份 7 类结果并在首页提示；不会因为模型挂了就什么都看不到。解析不了的批次会拆半重试，漏掉的邮件单独补一次。
- **增量缓存**：按 `SHA256(主题 + 正文前 5000 字符)` 做签名，只重跑变了的邮件；缓存保存在 `~/Library/Application Support/HKUMailDigest/llm-cache.json`。
- **手动重跑**：设置页有「重新分析全部邮件」。

---

## 界面

| 截图 | 说明 |
|---|---|
| ![首页](screenshots/home.png) | **概览**：AI 每日概览 + 统计 → 需要优先处理（未过期的截止 / 需你行动）→ 过去 24 小时重点 → 7 类入口 → AI 每周回顾 |
| ![紧急事务](screenshots/urgent.png) | **紧急事务**：按紧急程度分组（紧急 / 次紧急 / 需关注 / 已过期放最后），每条给出「做什么 + 什么时候前 + 原文依据」 |
| ![课程学习](screenshots/course.png) | **分类页**：标题上有「重要 N / 需行动 N」；可搜索、筛选「全部 / 重要 / 需行动」，排序「智能排序 / 最新收到 / 临近截止」；智能排序 = 重要度优先，同重要度下未过期的临近截止在前 |
| ![求职实习](screenshots/career.png) | 同上（岗位、宣讲会、企业参访…） |
| ![全部邮件](screenshots/allmail.png) | **全部邮件**：全量列表，搜索 + 「全部 / 重要 / 需行动 / 群发」筛选 |
| ![设置](screenshots/settings.png) | **设置**：大模型分析、账户、刷新、通知、关于 |

点任意一封邮件会弹出详情：AI 概括、建议行动、截止时间（含原文依据）、类型标签、发件人与原文链接。

---

## 安装与首次使用

### 下载

到本仓库的 **Releases** 页面下载 2.1 的安装包：

| 文件 | 用法 | 适合 |
|---|---|---|
| `HKU-Mail-Digest-2.1.dmg` | 双击挂载，把图标拖到旁边的「应用程序」文件夹 | 最常见，推荐 |
| `HKU-Mail-Digest-2.1.pkg` | 双击 → 一路「继续」→ 安装到 `/Applications` | 想要"正规安装流程"的感觉 |

> 应用是通用二进制（Apple Silicon + Intel），macOS 13.0 以上；本地 ad-hoc 签名，**未做 Apple 公证**。

### 第一次打开会被系统拦一下

三种解法任选：

1. **右键打开**：在「应用程序」里对着图标 **右键（Control + 点按）→ 打开**，弹窗里再点「打开」
2. **系统设置放行**：双击 → 点「完成」→ 系统设置 → 隐私与安全性 → 找到被拦截的应用 → 「仍要打开」
3. **一行命令**：`xattr -dr com.apple.quarantine "/Applications/HKU 邮件摘要.app"`

> 只有第一次需要这样。之后双击就正常打开。

### 首次启动

1. 首次启动会弹出一个登录窗口（App 内的 sheet），页面就是 Outlook 网页版：用**自己的** HKU 账号和密码登录，完成港大 MFA；
2. 登录成功后窗口会**自动关闭**，首页开始加载（先显示缓存，再后台刷新）；
3. 第一次拉到全部邮件后，如果你已在设置里启用大模型并填好 Key，App 会自动开始逐封 AI 分析（约 2–3 分钟 / 895 封，卡片上有进度条，可继续浏览）；
4. 没有 Key 也能用：先在 **设置 → 大模型分析** 选一个预设、粘贴 Key 并打开开关，然后到首页点「重新分析」即可（或点设置页的「重新分析全部邮件」）。

> 如果登录后窗口停了超过 30 秒没关闭：在窗口里点一下「收件箱」，或随便点开一封邮件——这会触发一次带令牌的请求，App 就能抓到。

---

## 数据与隐私

- **邮件读取**：直连 `outlook.office.com`，不经过任何中间服务器；登录走学校自己的网页 + MFA，App 只截获 Outlook 页面自身发出的 Bearer 令牌，**不保存密码**。
- **本地缓存**：`~/Library/Application Support/HKUMailDigest/cache.json`（邮件、分析、概览，纯 JSON，可随时删）。
- **大模型**：只有你启用后才会发请求；每次发送单封邮件的主题、发件人、时间与正文前 1400 字符到你**自己选择的**模型服务商。不启用则完全不出本机。
- **API Key**：只存在本机 `~/Library/Application Support/HKUMailDigest/llm-config.json`（权限 600），不写入日志、不进安装包。
- **AI 分析缓存**：`~/Library/Application Support/HKUMailDigest/llm-cache.json`；首页 / 周报概览也在里面。
- 设置里的「退出并清除数据」会同时清掉 Cookie、邮件缓存、AI 缓存与 Key。
- **仓库不含真实数据**：真实邮件快照（`.data/`）、浏览器登录态（`.browser/`）、API Key、构建产物都已写进 `.gitignore`；`screenshots/` 与 `app/Test/DemoData/` 使用的是**虚构演示数据**。

---

## 自己构建

```bash
cd app
./build.sh            # 产出通用二进制 build/HKU 邮件摘要.app
./package.sh          # 产出 build/release/HKU邮件摘要-2.1.dmg / .pkg
```

- 依赖：Xcode Command Line Tools（`swiftc` 5.8+），无需 Xcode 工程
- 源码结构：
  - `Sources/Core`：模型（`Models.swift`）、提示词与大模型客户端（`LLMService.swift`）、分类器与回退规则（`Classifier.swift`）、截止日期解析（`DeadlineParser.swift`）、日报/周报/紧急事务（`DigestBuilder.swift`）
  - `Sources/Net`：Outlook REST v2 客户端、WKWebView 令牌捕获
  - `Sources/UI`：SwiftUI 界面（概览 / 紧急事务 / 分类 / 全部邮件 / 详情 / 设置）与 `MailStore`
  - `Test/DemoData`：**虚构演示数据**（31 封）+ `make_demo_data.py`（生成脚本 + 手写演示用 LLM 缓存）
  - `Test/Snapshot`：离线渲染快照工具；`Test/DemoCache`：用真实 HKU GenAI 接口批量生成演示缓存的开发脚本

### 用虚构演示数据预览（无需登录 / 不出网）

```bash
cd app
HKU_DEMO_DATA="$PWD/Test/DemoData" HKU_DEMO_NOW="2026-12-11T18:30:00+08:00" \
  HKU_DEMO_TAB=home "build/HKU 邮件摘要.app/Contents/MacOS/HKUMailDigest"
```

`HKU_DEMO_TAB` 可选 `home / urgent / all / settings / category-course / category-career …`。

用 `Test/Snapshot` 离线渲染（ImageRenderer）：

```bash
# 以 Test/DemoData 为数据源，重新生成 build/shots 下的截图
HKU_SNAPSHOT_DATA="$PWD/Test/DemoData" ./build/snapshot build/shots
```

### 用真实接口生成演示缓存（开发用，会发请求）

```bash
HKU_KEY_FILE=/path/to/key HKU_NOW=2026-12-11T18:30:00+08:00 ./Test/run-demo-cache.sh
```

脚本会读取 `../.data/inbox.json`（形如 Outlook REST 的邮件数组）与正文缓存，批量调模型并把结果写到 `../.data/llm-demo-cache.json`。

---

## 常见问题

**Q：一定要配大模型才能用吗？**
不用。不配 Key 时用本地规则，仍能分类（7 类）、出日报/周报、找紧急事项；只是概括、重要度、截止时间不如大模型准。

**Q：Key 的额度怎么算？**
按你选的服务商计费。HKU 校内 API 走学生 AI Credits（在 developer.hku.hk 申请/查看），DeepSeek / OpenAI 按 token 收费。实测 895 封约 3 分钟跑完（约 112 次请求 + 2 次概览；网关限速 60 次/分钟，App 用 4 路并发）。

**Q：换模型要重新分析吗？**
换模型 / 换 Base URL 后，旧缓存签名不匹配会自动失效，下次启动重新分析。也可以直接点设置里的「重新分析全部邮件」。

**Q：设置页刚才卡住了 / 校内 API 连不上怎么办？**
2.1 已修：输入改为停手 0.7 秒后生效，并给规则分析加了缓存。校内 API 请在 portal 确认用的是上面的两个端点之一；App 的「测试连接」会直接显示 Key / 地址 / 模型哪一步有问题。

**Q：为什么某封邮件归到了「行政事务」不是「课程学习」？**
那是大模型按内容判断的（例如「签证提醒」虽然来自学院，但本质是行政手续）。分类页每封都带 `kind` 标签（如「签证提醒」「企业参访」），详情里能看到 AI 的一句话概括。个别边界例子可在 `LLMPrompt.system` 里继续加规则。

**Q：首页一直转圈，或提示"登录已过期"？**
点右上角「刷新」。若仍不行，设置 → 「重新登录」，会重新弹出登录页。

**Q：能读到已归档 / 垃圾邮件吗？**
目前只读**收件箱**。要扩展到其他文件夹可以改 `OutlookAPI`。

**Q：Intel Mac 能用吗？**
可以。安装包是通用二进制（x86_64 + arm64），macOS 13 以上都能跑。

**Q：朋友不是港大的，能用吗？**
不一定。登录与取信走的是 Outlook Web + REST v2，针对 `connect.hku.hk` 这类 **Microsoft 365 联合租户**设计；别的学校如果也用 M365 且没关 REST v2，通常也能用。大模型部分与学校无关。

---

## 已知限制

1. 首次必须过一次 MFA（学校策略要求，无法绕过）。
2. 正文只回填最近 21 天（每次最多 80 封），更早的邮件只有主题与摘要；大模型看到的正文节选最多 1400 字符，纯图片海报仍可能抓不到截止日。
3. 只解析收件箱，不含日历 / 附件内容 / 已发送。
4. 大模型输出偶有幻觉，重要事项请以原文邮件为准（详情页有原文链接）。
5. 应用为本地 ad-hoc 签名，未做 Apple 公证；跨设备传输后首次打开需右键 → 打开。
6. 只支持 macOS；界面为中文。

---

## License / 免责声明

[MIT](LICENSE) © 2026 Little-Wh1te

- 本项目是个人项目，**与香港大学（HKU）官方无关**，未获学校背书。
- 请仅用于**你自己的**邮箱，并遵守学校 IT 政策与邮件服务条款；不要用它读取他人的邮箱。
- 应用通过内置浏览器登录并复用 Outlook 网页会话，学校调整登录或接口后可能失效，需要自行修复。
- 大模型输出仅供参考，重要事项请以原邮件为准。
