# Claude Code Statusline 设置指南

在 Claude Code 底部显示 **5小时会话用量 / 重置时间 / 上下文百分比**。

```
[Sonnet 4.6] 📁 myproject | ⏱️  12m 30s
██░░░░░░░░░░░░░░░░░░ 4% used  Resets 1pm
▓▓▓░░░░░░░ 27% ctx
```

---

## 快速开始

### 1. 创建 statusline 脚本

将 `statusline.sh`（见本目录）复制到 `~/.claude/statusline.sh`，并赋予执行权限：

```bash
cp statusline.sh ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

### 2. 在 Claude Code settings.json 中注册

编辑 `~/.claude/settings.json`，添加：

```json
{
  "statusCommand": "bash /Users/你的用户名/.claude/statusline.sh"
}
```

### 3. 重启 Claude Code

重新打开 Claude Code，statusline 即生效。

---

## 核心原理

### API 端点

Claude Code 的用量数据来自：

```
GET https://api.anthropic.com/api/oauth/usage
```

### 关键认证方式

```bash
# 1. 从 macOS Keychain 读取凭证
CREDS=$(security find-generic-password -s "Claude Code-credentials" -w)

# 2. 提取 OAuth Access Token（凭证是 JSON 格式）
TOKEN=$(echo "$CREDS" | python3 -c "
import json, sys
d = json.load(sys.stdin)
print(d['claudeAiOauth']['accessToken'])
")

# 3. 调用 API（必须带 anthropic-beta header！）
curl -s \
  -H "Authorization: Bearer $TOKEN" \
  -H "anthropic-beta: oauth-2025-04-20" \
  -H "Content-Type: application/json" \
  "https://api.anthropic.com/api/oauth/usage"
```

### API 返回结构

```json
{
    "five_hour": {
        "utilization": 4.0,
        "resets_at": "2026-02-22T06:00:00+00:00"
    },
    "seven_day": {
        "utilization": 52.0,
        "resets_at": "2026-02-24T13:00:00+00:00"
    },
    "seven_day_sonnet": {
        "utilization": 15.0,
        "resets_at": "2026-02-26T06:00:00+00:00"
    },
    "extra_usage": {
        "utilization": 53.44,
        "used_credits": 2672.0,
        "monthly_limit": 5000
    }
}
```

**注意字段名**：
- 用量是 `utilization`（不是 `utilized_percentage`）
- 重置时间是 `resets_at`（不是 `reset_at`）

---

## 版本升级后如何找新的 anthropic-beta 值

`anthropic-beta: oauth-2025-04-20` 这个值随 Claude Code 版本更新可能变化。升级后如果 statusline 失效，运行：

```bash
strings /opt/homebrew/Caskroom/claude-code/*/claude 2>/dev/null | grep 'CN="oauth-'
```

输出示例：`CN="oauth-2025-04-20"` → 把日期部分更新到 statusline.sh 里。

---

## 调试方法

```bash
# 开启 debug 模式，查看 API 原始响应
STATUSLINE_DEBUG=1 bash ~/.claude/statusline.sh <<< '{}'
cat /tmp/statusline_debug.log
```

日志会显示 token 长度和 API 原始返回，方便排查问题。

---

## 常见问题

| 问题 | 原因 | 解决 |
|------|------|------|
| 显示 `--% used` | 缺少 `anthropic-beta` header | 确认 header 值正确 |
| 403 Forbidden | 网络断线 / token 过期 | 运行 `claude /login` 重新登录 |
| token 提取失败 | Keychain 服务名变化 | 运行 `security find-generic-password -s "Claude Code-credentials" -w` 确认可读 |

---

## 参考

- 本方法通过逆向分析 Claude Code 二进制文件（`/opt/homebrew/Caskroom/claude-code/*/claude`）发现
- 参考项目：[steipete/CodexBar](https://github.com/steipete/CodexBar)（macOS 菜单栏 Claude 用量显示）
