# 3DAppVersionSpoofer

- Apelin：使用 `apelin_project_build` 的 Rootless 目标。导入新工作区时，在已有 `apelin-project.json` 添加 `"external": {"script": "apelin/build.sh", "interpreter": "sh"}`；保留原来的项目 ID 和类型。不要直接运行打包脚本或在设备上安装 Theos。
- 两个入口 `Tweak.x`（Theos）和 `apelin/Entry.m` 共用 `AVSTweak.m`。SpringBoard 和 Settings 写配置，应用只读启动快照；规范、旧格式和读写边界集中在 `Shared/AVSConfig.m`。
- 审计结论、桌面 Theos 构建、配置测试和真机验收见 `AUDIT-ROOTLESS.md`。修改私有菜单或包隔离逻辑后，至少跑对应的正向和反向真机用例；加载日志不是行为验证。
- 上游包 ID、版本及作者保留。不使用 `packages/` 中的上游历史包测试当前源码，也不推送或发布本地构建。
