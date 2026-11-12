# TODO

只列未完成事项，修掉一项删一项。最后同步：2026-11-12。

## 真机验证 / 潜在缺陷

- **UI 统一后的真机验收**：1.20.0{debug} 已通过无线调试安装并启动，相机/设置页中文界面正常；字号、圆角、颜色、行高、图标已全部收敛到 `utils/UiTokens.ets`，模拟器逐项验收通过，待真机确认标题栏字号、曲面屏边缘、手势与深色模式下的实际观感。
- **GPS 时间匹配**：`GpsRecorder.findClosest()` 默认容忍 30 分钟，拍摄时间按手机本地时间解析；相机时钟不准时会匹配不到轨迹。需用时钟不一致的相机验证，必要时补偿时钟差。
- **缩略图方向**：manifest v2 已记录 `corrected` / `exifRotate` / `exifFlip*`，命中时按标记补变换；仍需用 EXIF Orientation ≠ 1 的照片在真机确认方向与黑边裁剪。

## 功能

- 边框、水印、LUT、滤镜、美颜（均未实现）。

## 工程质量

- **单测覆盖**：现有 37 个用例，缺 `CameraService` 排序/清洗、`ThumbnailCache` 键与过期、下载注册表存在性校验。
- **拆分大文件**：`CameraService.ets` 2178 行、`PhotoViewer.ets` 2164 行、`GpsTrackViewerPage.ets` 1431 行。`CameraService` 同时管缩略图缓存、下载、GPS 匹配、缓存设置与扫描统计，可按职责拆分。
- **`GalleryPage` 手工缓存键**：全量分组、筛选、日期分组、行模型各有一份缓存与一组键，改动时容易漏。
- **普通 `Map` 不参与追踪**：`thumbnailPixelMapMap` / `orientedDisplaySizes` / `compressedCache` 靠手工版本号驱动刷新，可考虑换成 `@ObservedV2` 容器。
- **`PtpHost` 重复等待循环**：`getThumb` / `getObject` / `getPartialObject` 各有一份 `usbBusy` 轮询（150 × 200ms），合并成一个方法。
- **C++ 遗留文件**：`CMakeLists.txt` 只编译 `napi_init.cpp` 与 `ptp_engine.cpp`，但 `ptp.c`、`usb.c`、`ptp_client.*`、`gphoto2-port.h` 等仍在源码目录，移出或加说明，避免误改。
- **`README.md`**：只有 4 行，缺环境变量、构建方式、设备与真机要求。

## 尼康云创（仅调试，1.32.0）

- 2026-11-12 完成 UI 重构：标题栏玻璃分段控件（登录三模式 / 主视图三页签）、灵感库双列 hero + grid、相机设备卡 + 9 宫格槽位、登录页品牌头图与白卡表单；亮色/暗色、加载更多、详情 sheet 均已在模拟器验收。
- 已用真实账号（手机号 + 密码，2026-11-12 人工登录）验收：灵感库 144 条真实方案、已保存 11 条、可用相机 Z50II、相机 9 个真实槽位、真实缩略图、详情 sheet、移除确认。
- **短信验证码登录**需要真实手机号接收验证码，尚未端到端验证；短信流程依赖尼康 Keycloak 主题 HTML（action/session_code），主题改版会失效，出错时先看登录页 HTML 是否还有 `kc-sms-login-form`。
- `/bff/recipe/published` 在本账号返回 500 + `E01_9998`（没有方案册），当前版本不用它；已保存改走 `/bff/recipe` 的 `localRecipes`。
- 相机页 `recipe[].img` 是 URL 字符串，灵感库/已保存是 `{url}` 对象；`mapRecipe` 两种都兼容，改动接口映射时别只测一种。
- 相机列表的设备 ID / 槽位来自 `/bff/recipe/camera`，固件与连接状态来自 `/bff/home`；两边的 deviceId 可能不同，不要混用，当前按序列号或名称匹配。
- 模拟器在数据加载期间，标题栏 `LoadingProgress` / 材质可能画出蓝色斜线或三角形；加载完成后消失，属于模拟器 GPU 现象。打开「关闭磨砂玻璃」也仍可能出现，真机需复核。
- 未推送真机；真机测试需要用户批准。
