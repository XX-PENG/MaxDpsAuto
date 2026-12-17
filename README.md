# MaxDpsAuto

把 MaxDps 当前推荐的技能接到一个按键上：按下即施放，不按即不放。只用暴雪公开的安全按钮接口（`SecureActionButtonTemplate` + state 属性 + secure snippet），不含外部按键注入，也不读内存。

## 依赖

- World of Warcraft: Forever（`Interface 16001`）
- MaxDps v11.4.x 及对应职业模块，需自行安装。本仓库不包含 MaxDps 的任何文件——它是 All Rights Reserved。

## 实现

- 脏代码只写一个属性：`button:SetAttribute("state-md", spellID)`，战斗锁定期间同样允许。
- snippet 在安全环境里把这个数字翻译成 `type` / `spell`，施法由客户端在硬件事件里完成。
- 推荐值来自轮询 `MaxDps.Spell`，它由 `MaxDps:InvokeNextSpell()` 按 `db.global.interval`（默认 0.15s）刷新。不用 `MAXDPS_SPELL_UPDATE`，因为那个事件只在装了 WeakAuras 时才会发出。
- 按键用 `SetOverrideBindingClick` 绑到按钮，属于覆盖绑定，不写进玩家的按键设置表。
- 受保护的操作（建帧、`Show`/`Hide`、`SetPoint`、`EnableMouse`、绑定/解绑）统一走 `Defer`：脱战立刻做，战斗中按名字挂起，`PLAYER_REGEN_ENABLED` 时补做，后写的覆盖先写的。
- `Settings.lua` 复用 MaxDps 自带的 `StdUi`（`## Dependencies: MaxDps` 保证加载顺序），找不到就只剩斜杠命令，不影响施法。

## 设置界面

小地图右下方有个暴雪样式的角标（底图 + 图标 + 追踪按钮边框），图标就是当前推荐的技能，没推荐时是个怀表：

- 左键：开关设置窗口
- 右键：启用 / 停用
- 按住拖动：绕小地图转，角度存 `db.angle`

窗口里能改的都对应一条斜杠命令，另外三样是界面独有的：按键捕获、按钮解锁拖动、以及选项树里的那一页。

| 控件 | 说明 |
| --- | --- |
| 启用一键施放 | 对应 `/mdauto on` / `off` |
| 小地图图标 | 关掉角标，命令和选项页照旧 |
| 按键 | 点「改键」后按一个键，支持 Ctrl/Alt/Shift 组合、滚轮、鼠标侧键；右键或 ESC 取消。若该键在按键设置里已有绑定，下面一行会黄字提醒会抢掉什么 |
| 轮询间隔 | 0.01 - 1s，旁边标注 MaxDps 自身的刷新间隔，比它更快只是空转 |
| 按钮位置 | X/Y 滑杆 + 解锁拖动 + 回到屏幕中心；解锁期间安全按钮清空图标、底色变黄，点它不会施法 |
| 恢复默认 | 含按键，等于清库重填 |

窗口是轮询刷新的（0.25s），所以斜杠命令、拖动按钮、进出战都会同步到界面上。关窗自动把安全按钮锁回去，屏幕上不留可点击的施法位。

`/mdauto config` 也能开窗口；暴雪自己的插件背包（小地图旁的插件列表）里有入口，选项 → 插件 → MaxDpsAuto 有一页说明加跳转按钮（画布页，不用 Settings 列表项，避免污染选项搜索）。

## 命令

| 命令 | 作用 |
| --- | --- |
| `/mdauto on` / `/mdauto off` | 启用 / 停用（别名 `/mda`） |
| `/mdauto toggle` | 开关，给按键设置里的宏用 |
| `/mdauto bind <按键>` | 绑定按键，脱战生效；无参数则清除 |
| `/mdauto interval <秒>` | 轮询间隔，0.01 - 1，默认 0.05 |
| `/mdauto point <x> <y>` | 调整按钮相对屏幕中心的位置 |
| `/mdauto config` | 打开设置窗口（别名 `ui` / `options`） |
| `/mdauto reset` | 恢复全部默认值 |
| `/mdauto status` | 运行状态、当前推荐技能名与 spellID |

## 安装

### WowUp（推荐）

Release 资产名固定带 `-forever` 后缀，WowUp 的 GitHub provider 认它：

获取插件 → **Install from URL** → 填 `https://github.com/XX-PENG/MaxDpsAuto`。

之后每次发版在「我的插件」里会出现可更新项（版本号就是资产文件名，所以每次必须换名）。发版用仓库里的脚本：

```
./make-release.sh 1.2.0 '这一版的说明'
```

它会校验 `MaxDpsAuto.toc` 的 `## Version` 与参数一致、工作区干净且已推送，然后把 `MaxDpsAuto/` 打包到 zip 根（不带 GitHub zipball 的外层目录），再 `gh release create`。

### 手动

仓库根目录就是插件目录（`MaxDpsAuto.toc` 在根上），目标文件夹名由安装命令给出：

```
rsync -a --exclude .git --exclude README.md --exclude .gitignore ./ "/Applications/World of Warcraft/_forever_/Interface/AddOns/MaxDpsAuto/"
```

游戏内 `/reload`，然后脱战执行一次 `/mdauto bind <按键>`。

## 测试

`tests/harness.lua` 是游戏外的运行时回归：桩掉 `CreateFrame` / `InCombatLockdown` / `SetOverrideBindingClick` / StdUi，把 `Core.lua`、`Settings.lua` 真跑一遍，重点是战斗锁定期间的受保护调用——战斗中碰 `SetPoint` / `Show` / `EnableMouse` / 绑定会直接 error。

```
luajit tests/harness.lua
MDA_TRACE=1 luajit tests/harness.lua   # 顺带打印每一步动作与未预置的 API 桩
```

跑 `make-release.sh` 前建议先跑它，脚本打包的是 `git ls-files`，测试目录已排除在 zip 之外。

它只验逻辑，验不了暴雪安全环境的真实行为（snippet 在硬件事件里施法、taint 传播、`_forever_` 客户端的 API 差异），所以发版前仍要进游戏脱战试一次 `/mdauto bind`。

用 LuaJIT 而不是 `lua`：脚本依赖 `getfenv` / `setfenv` 和 WoW 的 Lua 5.1 语义，Lua 5.2 起这两个函数已被移除，5.4/5.5 直接跑不起来。

## 边界

- 仅供个人自用。不重新分发、不打进整合包、不改动 MaxDps 的目录与文件命名。
