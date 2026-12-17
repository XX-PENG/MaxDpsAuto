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

## 命令

| 命令 | 作用 |
| --- | --- |
| `/mdauto on` / `/mdauto off` | 启用 / 停用（别名 `/mda`） |
| `/mdauto bind <按键>` | 绑定按键，脱战生效；无参数则清除 |
| `/mdauto interval <秒>` | 轮询间隔，0.01 - 1，默认 0.05 |
| `/mdauto point <x> <y>` | 调整按钮相对屏幕中心的位置 |
| `/mdauto status` | 运行状态、当前推荐技能名与 spellID |

## 安装

仓库根目录就是插件目录（`MaxDpsAuto.toc` 在根上），目标文件夹名由安装命令给出：

```
rsync -a --exclude .git --exclude README.md --exclude .gitignore ./ "/Applications/World of Warcraft/_forever_/Interface/AddOns/MaxDpsAuto/"
```

游戏内 `/reload`，然后脱战执行一次 `/mdauto bind <按键>`。

## 边界

- 仅供个人自用。不重新分发、不打进整合包、不改动 MaxDps 的目录与文件命名。
