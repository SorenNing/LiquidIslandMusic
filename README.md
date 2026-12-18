# Island Music 27 (`LiquidIslandMusic`)

独立的 iOS 17+ 灵动岛音乐（Now Playing）展开面板真实 Metal 液态玻璃插件，完整移植自 **Folder 27 0.1.18**（`SorenNing/LiquidFolder`）的双进程 `Theseus Clear` 实时背景折射渲染引擎。

## 架构概览
- **SpringBoard 前端（`src/LIIslandMusic.mm`）**：
  - 钩住 `SBSystemApertureContainerView`（`layoutSubviews` / `didMoveToWindow` / `traitCollectionDidChange:`），精准识别 `systemApertureElementIdentifierNowPlaying` 展开态（`> 300×150pt`）；
  - 锁死 `_blobEnablingBlackFillView` 与 `_gainMapView` 在展开态下的 `alpha = 0`（防止过渡动画闪黑底），收起或后端未就绪时 100% 可逆还原；
  - 在容器最底层插入独立 `LIIslandBackdropView`（`+layerClass = CABackdropLayer`，连续圆角 `kCACornerCurveContinuous`，`userInteractionEnabled = NO`），固定暗色玻璃光学参数以保证白色专辑字与控件清晰可读。
- **backboardd 后端（`backboard/LI*.{h,mm}`）**：
  - 完整继承 Folder 27 0.1.18 的 `Theseus Clear` Metal 管线（原版侧暗带 + `1.3×` 亮边高光 `0.8` 混合 + 不透明外圈 + 屏边裁切 + 单 pass descriptor 复用 + 精确 uniform 缓存）；
  - 全部滤镜前缀（`com.ning.liquidislandmusic.theseus.*`）、32 个实例槽位、ObjC/C++ 符号、guard/probe/diagnostic 路径完全独立，与 Folder 27 / Notification 27 / GlassSwitchDock 和平共存。

## 构建说明
- 本仓库仅通过 `.github/workflows/build-manual.yml` 的 `workflow_dispatch` 手动触发双架构（`rootless arm64` + `roothide arm64e`）构建，push 不会自动触发 Actions。
- 作者：`Ning`
