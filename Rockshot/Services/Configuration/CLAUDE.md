# Services/Configuration/
> L2 | 父级: /CLAUDE.md

用户可编辑的 ~/.config/rockshot/config.toml 与默认值体系。无界面。
数据流: 启动 → RockshotRecommendedDefaults.registerDefaults → AutoImporter 读 config.toml → bootstrap 迁移 → SyncCoordinator 把实时设置回写文件。
UserDefaults 管不到的默认开启项（SMAppService 开机启动、PATH 上的 rockshot 链接）由 RockshotDefaultOnFeatures 真正执行一次。

成员清单
RockshotRecommendedDefaults.swift: 推荐默认值的单一事实源（register(defaults:)）与按 profile 版本的一次性迁移；“恢复默认设置”的基准
RockshotDefaultOnFeatures.swift: 开机启动只给新装用户（引导未开始且 profile 版本为 0、无 config.toml），移入「应用程序」后才注册；rockshot 命令新老用户各装一次，cliEnabled=false 或卸载过（cli.linkOptOut）不装
RockshotConfigurationService.swift: 导出与导入 config.toml 的门面
RockshotConfigurationAutoImporter.swift: 启动时文件变了才导入用户手改的 TOML
RockshotConfigurationImporter.swift: 把校验过的 TOML 写进各个 store；start_at_login 走 LoginItemManager
RockshotConfigurationExporter.swift: 从当前设置生成确定性 TOML；start_at_login 读 SMAppService 实际状态
RockshotConfigurationSyncCoordinator.swift: 防抖的后台同步，设置变化写回 config.toml
RockshotConfigurationDefaultDocument.swift: 默认与“恢复默认”时生成的完整 TOML
RockshotConfigurationReader.swift: 带校验问题收集的类型化读取
RockshotConfigurationResult.swift: 导入/导出结果模型
RockshotConfigurationPaths.swift: 配置文件路径与 ~ 展开；userHomeDirectory 取账户真实主目录
RockshotConfigurationFileWriter.swift: 原子写入，保留文件符号链接
RockshotConfigurationAccessGranting.swift: 配置文件夹的 macOS 授权流程
RockshotConfigurationColor.swift: 十六进制颜色转换
RockshotConfigurationShortcutCodec.swift / ShortcutsExporter.swift / ShortcutsImporter.swift: 快捷键的友好 TOML 写法与导入导出
RockshotConfigurationAutomationsCodec.swift / AutomationStepCodec.swift: [automations.<id>] 与其 steps 子表；未知步骤以 kind + json 原样往返
SimpleTOMLParser.swift / SimpleTOMLValue.swift / SimpleTOMLWriter.swift: 最小 TOML 解析、值树与确定性写出（JSON 一律 .sortedKeys）

[PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
