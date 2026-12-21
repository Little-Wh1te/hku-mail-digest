# DemoData（虚构数据）

这里的 `inbox.json`、`bodies/`、`llm-demo-cache.json` 全部是**为了截图而虚构的邮件**，
与任何真实邮箱无关。`make_demo_data.py` 负责生成它们（手写了一份演示用的 LLM 结果缓存）。

重新生成：

```bash
python3 make_demo_data.py
```

用这份数据启动 App 的演示模式（不登录、不出网）：

```bash
cd ../..
HKU_DEMO_DATA="$PWD/Test/DemoData" HKU_DEMO_NOW="2026-12-11T18:30:00+08:00" \
  HKU_DEMO_TAB=home "build/HKU 邮件摘要.app/Contents/MacOS/HKUMailDigest"
```
