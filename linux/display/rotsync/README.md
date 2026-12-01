# linux/display/rotsync：亮屏时画面不再先转一下

> **2026-11-24 起只在私有仓维护**：作者定了不再兼容无极、不再跟 Y700-linux 合并。这份从 Y700-linux `gen5` `645047a` 原样搬来，只把路径换成了私有仓的（`linux/…`）；下面写到无极（wuji）、两台共用、Y700-linux 的地方是搬家前的记录，以后改不用再管无极上能不能跑。

wuji 2026-11-13 写的（经过见 NOTES.md「唤醒时屏幕转一下」），同一天在 Gen5 上也查出这个毛病并装上。

## 毛病和原因

亮屏时画面先转到另一个方向，零点几秒后再转回来。KWin 6.6 熄屏时放开加速度计，亮屏重新订阅时第一下读数是 Undefined，这时它用「手动方向」（`kwinoutputconfig.json` 里最后一次手动设的方向）；等真读数到了才转回来。所以手动方向和当前方向不一样时就会转一下，一样时看不出来。

## 文件

| 文件 | 装到 | 作用 |
|---|---|---|
| `y700-keeprot.c` + 两个协议 XML | `/usr/local/bin/y700-keeprot` | 一个 Wayland 客户端：经 `kde_output_management_v2` 把输出的方向「设成它现在的方向」，KWin 就把手动方向也记成这个。`-f` 常驻，每次转屏后 1.5 s 再设一次。协议 XML 取 plasma-wayland-protocols v1.20.0（= KWin 6.6） |
| `y700-rotsync`、`y700-rotsync.service` | `/usr/local/bin/`、桌面用户的用户单元 | 用户服务，跑 `y700-keeprot -f DSI-1`（两台的内屏都叫 DSI-1） |
| `install.sh` | — | root 跑：现场编 `y700-keeprot`（要 `wayland-scanner`、`cc`、`libwayland-dev`），装上，enable 并重启用户服务；最后一行 `INSTALL_OK` |

## 安装和撤销

```sh
sh linux/display/rotsync/install.sh                                 # root
systemctl --user disable --now y700-rotsync                   # 撤销（桌面用户）
```

## 要点

- 不能用 `kscreen-doctor`：设一个和现在一样的方向时 libkscreen 什么都不发，所以要自己写这个客户端。要把手动方向对齐当前方向，也可以先转到别的方向再转回来，或者直接跑一次 `y700-keeprot DSI-1`。
- 第一版用脚本听 iio-sensor-proxy 的方向变化，转几十次一次都没收到；现在听的是 KWin 自己的输出事件。

## 测过

- wuji（2026-11-13）：`kscreen-doctor --dpms off/on` 后日志里不再有那一对转动；转方向后锁屏再亮屏，不再转。
- Gen5（2026-11-13）：先复现：熄屏 2 分钟以上再 dpms off/on，手动方向等于当前方向时 0 次转动；手动设成 90°、当前是 270° 时每次亮屏转两下。装上这里的原样文件后（`INSTALL_OK`，启动日志 `DSI-1 3 applied`）：第一次亮屏转一下（本来就该转的那次），之后两次都是 0 次。常驻约 1.5 MB，CPU 0 %。
