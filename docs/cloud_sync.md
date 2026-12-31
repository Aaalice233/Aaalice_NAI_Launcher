# 云备份协议与验证

本文维护当前代码的结构与不变量，OAuth 注册见 [cloud_drive_oauth.md](cloud_drive_oauth.md)。用户操作与数据选择边界见 [AGENTS.md](../AGENTS.md#云同步兼容性)。本文不记录历史迁移任务、某次机器的性能结果或真实服务通过状态。

## 代码入口

| 职责 | 入口 |
|---|---|
| 协议模型与限制 | [models.dart](../lib/core/cloud_sync/models.dart) |
| 同步协调、上传与下载 | [coordinator.dart](../lib/core/cloud_sync/coordinator.dart)、[snapshot_uploader.dart](../lib/core/cloud_sync/snapshot_uploader.dart)、[snapshot_transfer.dart](../lib/core/cloud_sync/snapshot_transfer.dart) |
| 小对象打包、清单分页与上传产物 | [snapshot_object_packer.dart](../lib/core/cloud_sync/snapshot_object_packer.dart)、[snapshot_manifest_encoder.dart](../lib/core/cloud_sync/snapshot_manifest_encoder.dart)、[snapshot_layout.dart](../lib/core/cloud_sync/snapshot_layout.dart)、[snapshot_upload_plan.dart](../lib/core/cloud_sync/snapshot_upload_plan.dart) |
| 查找云端已有对象、核对凭据 | [cloud_object_locator.dart](../lib/core/cloud_sync/backend/cloud_object_locator.dart)、[cloud_object_inventory_verifier.dart](../lib/core/cloud_sync/backend/cloud_object_inventory_verifier.dart)、[verified_object_log.dart](../lib/core/cloud_sync/verified_object_log.dart) |
| 有界调度、分批与进度 | [bounded_transfer_scheduler.dart](../lib/core/cloud_sync/bounded_transfer_scheduler.dart)、[item_batches.dart](../lib/core/cloud_sync/item_batches.dart)、[step_progress.dart](../lib/core/cloud_sync/step_progress.dart) |
| 后端契约与四种实现 | [backend/](../lib/core/cloud_sync/backend/) |
| 本地准备与持久化 | [app_cloud_sync_data_source.dart](../lib/data/cloud_sync/app_cloud_sync_data_source.dart)、[verified_blob_store.dart](../lib/data/cloud_sync/verified_blob_store.dart)、[blob_file_worker.dart](../lib/data/cloud_sync/blob_file_worker.dart)、[tag_preview_exporter.dart](../lib/data/cloud_sync/tag_preview_exporter.dart) |
| 拉取与恢复的逐条确认 | [change_review.dart](../lib/core/cloud_sync/change_review.dart)、[data/cloud_sync/review/](../lib/data/cloud_sync/review/)、[screens/cloud_sync/review/](../lib/presentation/screens/cloud_sync/review/) |
| 内容类型与适配器 | [content_selection.dart](../lib/core/cloud_sync/content_selection.dart)、[app_cloud_sync_adapters.dart](../lib/data/cloud_sync/app_cloud_sync_adapters.dart) |
| 业务入口与界面 | [providers/cloud_sync/](../lib/presentation/providers/cloud_sync/)、[screens/cloud_sync/](../lib/presentation/screens/cloud_sync/) |
| 回归测试 | [test/core/cloud_sync/](../test/core/cloud_sync/)、[test/data/cloud_sync/](../test/data/cloud_sync/) |

## 协议与数据身份

远端 namespace 内使用 `HEAD.json`、`snapshots/<snapshotId>.json` 和 `objects/<sha256>`。对象保存明文 payload，内容 SHA-256 是对象身份；manifest 保存记录身份与对象引用，HEAD 是可变的快照入口。

清单能放进单个文档（1 MiB）时写入 schema 3，放不下时写入分页的 schema 4；继续读取 schema 2 的 HEAD 和 manifest，namespace 不变。schema 3 的 `packs` 将一个传输对象映射到按顺序拼接的记录 payload SHA-256 列表；每个成员的长度仍来自原始记录引用。小于等于 64 KiB 的文本/元数据对象与小于等于 256 KiB 的二进制资源（如预览图）各自按约 1 MiB 分包，更大的对象独立传输。打包只减少网络对象数，不改变记录 ID、删除标记、内容 SHA-256 或逐条合并语义，也不增加总备份大小上限。

schema 4 的 `snapshots/<snapshotId>.json` 只是索引：快照身份、存活记录数，以及按顺序列出的清单页 `{objectId, size}`。清单页是普通的 `objects/<sha256>` 对象，不超过 1 MiB，内容为 `{"version":4,"kind":"records","records":[…]}` 或 `{"version":4,"kind":"packs","packs":{…}}`，其中的记录与分包写法和 schema 3 相同。单个索引可引用约一万页，记录数不再受单个文档的大小限制。

- 只有放不下的清单才分页，较小的备份仍与已发布客户端互通；记录减少后，下一次上传自动回到 schema 3。
- 读取端逐页校验长度与 SHA-256，合并后按记录 ID 排序，再按完整清单校验；缺页、重复、未知页类型或存活记录数不符必须报错。写入端可以改变记录在页间的分组，不需要升级 schema。
- 历史列表只读索引，不下载清单页。
- 每个分包的成员列表必须能放进一页，分包上限因此同时受字节数和成员数约束。
- 已发布版本可能写出比 1 MiB 多 64 字节以内的内联清单，读取端必须接受。

一次改动只应重传受影响的部分，因此新备份沿用上一份备份的划分（`SnapshotLayout`：分包、单独存放的对象、各清单页的起点）：

- 成员未变的分包原样保留，不重新读取内容；不满一半的分包并入这次要传的其他小对象。清单页沿用原来的起点，增减少量记录只改变所在的一页。
- 只增不改的记录单独分包、单独占清单页，改一个词条不会连带重传它们。适配器用 `CloudSyncAppendOnlyAdapter` 声明，目前只有固定词使用记录。这些记录在清单页里按分包的先后排列，新增的只改变最后一页，因此分包的顺序也要保存；按记录 ID 排列会让它们散落到每一页。旧版本把两类记录混在同一个包里：成员都没变时原样保留，有成员改了才拆开，否则升级后的第一次推送就要整份重传。
- 4.4.2 及更早版本把小图逐个存放。合计达到 512 KiB 时保持原样，因为打包会把云端已有的内容全部重传一次；云端没有备份时直接打包。只有旧版单独存放的图这样处理；新版推送时落单的小图，之后照常与其他小图合并打包。旧版能读取含图片的分包，但由它们推送时图片会重新逐个上传。
- 划分在上传开始前写入本地 `snapshot-layout.json`，中断后重新开始的上传因此得到同样的分包；拉取后随远端清单更新，缺失时从远端 HEAD 指向的清单读出。它只影响流量：本地文件或远端旧清单损坏、丢失都不得阻止备份，这时按本机的核对凭据推断哪些图片是逐个存放的；断网、限流、登录失效与 503 是暂时故障，直接报错，不能据此改变划分。分包 ID 与成员的对应关系必须正确，所以文件带校验和，校验不符按缺失处理。

以下规则适用于所有 schema：

- 下载先校验完整对象，再按声明长度拆分并逐个校验成员；重复引用、未知成员、错误长度或哈希不匹配必须报错。
- 中断的上传不续传，本地也不保存草稿：下一次操作从当前本地数据重新生成 manifest、清单页与分包，已上传的对象按内容 SHA-256 复用。已发布版本留下的未完成上传连同草稿文件一起清除，不再提交旧格式的 HEAD；其中的超限内联草稿本来就没有后端会接受。反过来，新版推送在写清单或提交 HEAD 的阶段中断后换回 4.4.2，它的第一次操作会报一次格式错误并清掉这次中断，再操作一次即可；本地数据和云端备份都不受影响，不为此保留草稿。
- 历史对象与快照不会因升级自动删除、迁移或重写。新版可拉取和恢复旧备份；旧客户端不支持比自己更新的 schema，跨设备使用新备份前需更新客户端。4.4.2 及更早版本不支持 schema 4：遇到分页备份时推送、拉取与合并都报格式错误，不改动本地数据和远端 HEAD；在逐个写入对象的后端上，失败的推送会留下对象和一份未被 HEAD 引用的快照，它会出现在历史列表中。
- 发布顺序为不可变 objects（含清单页）→ immutable manifest → HEAD。条件提交冲突必须显式处理，不能令 HEAD 指向不完整快照。
- manifest/HEAD 按当前模型严格解析；损坏、缺失或不匹配的对象必须在应用前报错。
- 有的 WebDAV 服务器边接收边写文件，上传中断会留下半截文件，不得因此挡住之后的操作：内容与名称不符的对象重新上传并覆盖；不是 JSON 的 HEAD 不影响连接，由下一次推送替换；不是 JSON 的 manifest 不列入历史。能解析但版本更新的 HEAD 仍须拒绝覆盖。
- 不同记录和快照可以复用相同内容；tombstone 不需要创建空 payload 对象。
- 单对象上限与传输并发是内存/协议约束，不是备份总量上限。大数据应按协议分块，不能静默跳过用户选择的内容。
- 格式或 namespace 变化须评估已有发布数据；不得未经授权删除旧 namespace，也不得恢复未发布的加密、KEY 或双写分支。

## 本地准备、预览与恢复

本地使用 verified blob store 与持久化 descriptor 保存对象引用。准备、上传、预览、应用与恢复应复用已校验的产物，避免重复复制完整 payload。

- 来源写入先经过临时文件、大小与 SHA-256 校验，再发布可引用对象；半成品不能标为 READY。
- 进程内可复用已验证句柄；跨进程重建引用后在实际读取时验证内容。文件大小、mtime、provider eTag 或 MD5 不能代替协议 SHA-256。
- 每条记录是一个小文件，由 `BlobFileWorker` 在后台 isolate 里成批读写和核对：Android 上每次异步文件调用要几毫秒，上万条逐个处理要十几分钟。写入者始终只有一个，因为 Windows 上多个写入者跨目录改名会互相等待，比逐个写还慢。每批最多 512 条，桌面 4 MiB、Android 1 MiB；读取来源文件时同时打开的不超过 16 个。多条记录引用同一个数据块时，只读取、核对一次。
- 一次暂存写出的几份 descriptor 内容大多相同，写第一份之前统一核对一遍数据块（`writeSnapshots`），任何一块缺失或损坏时一份都不发布。同一次操作读过的 descriptor 不再重读，但不能留到下一次操作。
- 整理本机内容时按类型依次导出，通过 `StepProgress` 累计已处理条数，压缩预览图也计入。后面的类型有多少条，要轮到时才知道，因此只显示条数，不显示总数和比例；各段各算各的总数，会让数字和进度条来回倒退。
- 导出、压缩预览图、读写分包时，每批之间响应暂停和取消，暂停后也不再发起下载。解析记录、核对数据块和补存合并基准不响应取消：它们很快，中途停下只会多留一个待收尾的操作。
- 词库预览图不重复压缩（`TagPreviewExporter`）。已是备份格式的图原样使用：再压一次画质会下降，字节也会变，拉取后没改过的图就要全部重传。其余的记住压缩结果，原图的大小和修改时间没变就不再读取和压缩。结果的内容存放在 blob store，`compressed-previews.json` 只记录它属于哪张原图；两者损坏、丢失或被回收都只是重新压缩一次，压缩参数变化时提高文件里的版本号。首次压缩时桌面最多同时 3 张，Android 一张一张来，以免多占内存；取消或强制关闭后，下次从已压好的继续。
- 确认前复核远端 HEAD，变化时报告预览过期，不能用旧结果覆盖新数据。本地数据变化时，合并预览同样过期；拉取与恢复则保留改过的条目，见下一节。
- 应用前完成 preflight、恢复数据与 journal 的持久化；中断后按实际 journal 收尾，不能把异常吞掉后继续宣布成功。
- journal 只记录阶段，不列出已完成对象；已传对象由后端 inventory 和已保存的核对凭据认出，不重复上传。已发布版本中断后可能留下带对象列表的 journal，读取端必须接受。
- 本地对象回收必须尊重 base、operation、recovery 和 preview 引用。引用损坏须报错，不能把无法解析的对象当作未引用对象删除。启动清理必须先于任何本地对象复用，否则下载刚复用的过期对象会被删掉。

### 拉取与恢复的逐条确认

会覆盖或删除本机数据的拉取与恢复都分两步。第一步只下载和比较，不写任何本地数据：拉取用 `pull`，恢复历史用 `previewRestore`。第二步 `confirmPull(accepted)` 或 `restore(id, accepted:)` 只写入用户勾选的条目，其余保持本机原样。只有纯新增、又不会撤销本机操作的拉取才在第一步直接写完。

比较的单位是用户认得出的条目，不是同步记录：固定词整表只有一条记录，按 ID 拆成单个固定词，联动按两端拆开；一起生效的设置项合成一条。

- 适配器通过 `CloudSyncReviewableAdapter.reviewSections` 描述自己的条目。没有描述的记录逐条列出，没有登记的字段和文件算作“其他内容”，新增数据类型或字段因此不会被悄悄覆盖。漏了描述的本机记录也必须列出，当成不存在就会被删除。新增同步类型时应补上描述与四种语言的名称。
- 字段缺失与 `false`、`0`、空内容视为相同，因为旧格式可能没有这个字段。缺失时默认开启的开关不能这样比，要先换算成实际生效的值，例如精准参考的“优先同款服装”。
- 来源以合并基准判断：仅云端、仅本机、两边都改过，或从未同步而无法判断。
- 默认只勾选“仅云端改过”的修改，以及本机没有删除过的新增。删除一律不勾选。本机删除过、云端仍有的条目列为未勾选的新增；恢复历史时则默认勾选，因为找回它们正是恢复的目的。
- 备份里某一类完全没有内容（包括只剩删除标记）时，不列出也不删除本机这一类。备份缺少的设置项、本机多出的 Skill 同样不算删除，因为备份说明不了它们是否被删。恢复历史在上传后补写本机时例外：目标是由本机数据得出的完整结果（`targetIsComplete`），少掉的就是用户选择删除的。
- 依赖由 `CloudSyncSelectionRules` 维护：勾选移入新分类的条目会带上该分类，取消分类会取消依赖它的条目。
- 会被云端覆盖、但本机没有加入备份的内容（例如未勾选备份的 Skill）由 `CloudSyncUnlistedContentAdapter` 读出来，补进比较用的本机快照（`UnlistedContent`），因此同样会列出、在写入前核对、写入失败时还原，但不会被发布。这些内容会在应用之外增减，每次都要重新读取，不能沿用连接时的列表。

以下差异不列出，直接处理：

| 差异 | 处理 |
|---|---|
| 使用次数、最近使用时间 | 保留本机的 |
| 插入新条目造成的序号顺延 | 本机没有调整过顺序时采用云端的；真正调过顺序则列为一条“排列顺序” |
| 固定词使用记录、数据包安装意图、旧版固定词分类 | 两边取并集，不覆盖也不删除 |
| 预览图在旧版本的设备上又压缩过，或 Skill 归档由其他应用版本压缩 | 内容视为相同，保留本机文件（`CloudSyncReencodingAdapter`）。4.4.2 及更早版本每次推送都会把收到的预览图再压一次。预览图比较画面而不是字节：换了图片库后，同一张图再压一次的字节就不同，而每压一次颜色都会偏一点（`TagLibraryThumbnailCompressor.isRecompressed`）。说明文件格式的字段（`RecordResource.describedBy`）跟着文件走 |
| 内置的默认随机预设 | 各设备自行生成，忽略 |

部分勾选的结果仍须是一份完整有效的数据。保留的条目所在分类被删除时移到顶层，词库、相簿、Vibe 与固定词都一样，不能指望本地存储自己移动，否则发布的内容会指向不存在的上级；云端条目的上级不存在，或两边移动后互为上级时，也移到顶层。自相矛盾的备份因此在拉取和恢复时会被理顺，合并则仍然拒绝它。

拉取完成后，合并基准是完整的云端快照，而不是写入的结果。没有勾选的条目因此仍算本机改动，下一次推送或合并以本机为准：保留的修改会写回云端，没有接受的云端新增会从云端移除。恢复历史会发布写入的结果，以它为基准。与写入结果不同的基准存放在操作目录的 `next-base`，中断后补存的也是它。

写入前的最后一刻，数据源重新导出将要写入的类型，与比较时逐条核对，使用次数变了也算不一致（`CloudSyncLocalDataChangedException`）。重新压缩过的同一张预览图、顺序不同的相簿成员不算，否则重启后续做的拉取永远对不上。一条记录可能装着许多条目，例如固定词整表，不核对就会把没有勾选的编辑也一起撤销。固定词使用记录这类只增不改的数据不核对，否则边生成图边拉取时会反复重来。

核对本身不能太慢：词库第一次导出要压缩全部预览图，数百张需要几分钟。这类适配器实现 `CloudSyncChangeStampAdapter`，词库用自身数据和预览图文件的大小、修改时间判断没有变过，就沿用比较时读到的内容，变了才重新导出。

不一致时不写任何数据，由协调器重新读取本机、重新计算，最多三次。改过的条目保留本机版本，并在结果提示里说明，不会让整张表作废。恢复历史在上传期间遇到编辑时，已发布的快照不变，再按同样的规则写入其余条目，编辑算作尚未推送的本机改动。待确认的拉取只保存在内存里，重启后需要重新拉取。

### 写入本地的批次与校验

写入本地时，适配器只收到变化的条目，拉取与回滚由同一个 `changesBetween` 算出。

- 元数据只列出资源分块的编号和长度，内容改了而长度不变时元数据完全相同，因此必须连同每个分块一起比较。写入前后都不存在的条目不算变化。
- `preflight` 不能要求被引用的条目也在同一批里，要按写入之后的本地数据校验，例如子相簿的父相簿可以只在本机。必须整份对照的规则（Skill 清单与 Skill 内容一致）放在 `validateSnapshot`，导出和写入时都用整份快照校验。
- 整表存放的内容不能在耗时步骤之前读出、之后写回，否则期间改过的其他条目会被旧内容盖掉。词库先存好预览图，写表前再读一次。
- 只写恢复点涵盖的条目。操作暂存之后才勾选的内容类型没有恢复数据，应用和回滚都不碰。
- 备份不再包含 Skill 时，快照里只剩删除标记，视为没有内容可写。拉取遇到 Skill 的删除标记不删除本机已安装的 Skill，因为取消勾选备份也会产生这种标记。
- Skill 归档的字节还取决于写入它的 `archive` 版本，升级这个依赖后每个 Skill 都会算一次变化。是否已安装按归档里的文件判断（`SkillArchiveItem.contentHash`），不能比较 zip 字节，否则放在子目录里的 Skill 会被当成冲突而拒绝。同名目录里有文件、却读不出 Skill 时拒绝写入：它没有出现在确认表里，不能覆盖。
- 回滚不做校验：条目都是本机导出的，拒绝只会让之后的操作全部卡住。会受其他本地数据影响的适配器实现 `CloudSyncRollbackAdapter`，放不回原位时退让：相簿移到根级，Skill 不替换拉取时也不会替换的内容。
- Skill 适配器在导出和回滚开始时清理中断的安装。`piUser` 目录由智能体设置导入和清理，这里不能动，否则会破坏正在进行的导入。

### 中断操作的收尾

下一次操作开始前先收尾上一次中断的操作，只看 journal 阶段，不看上次的错误类型（已发布版本留下的 `rollbackStarted` 除外，见下文）。还没写本地数据的操作一律作废：用户可能已经改过数据，而且现在要做的是另一件事。

| journal 阶段 | 本地数据 | 收尾方式 |
|---|---|---|
| `prepared`、`uploadingObjects`、`uploadingManifest` | 未改动 | 作废 |
| `committingHead` | 未改动 | 读一次 HEAD：已发布时只更新合并基准，否则作废；都不写本地数据 |
| `applyStarted` | 可能只写了一半 | 回滚（保留之后的编辑），并把 journal 退回未写本地的阶段；HEAD 和本机数据都没变时重新应用，否则作废 |
| `savingBase` | 已写完 | 只补存合并基准（拉取时为 `next-base`），保留之后的编辑 |
| `rollbackStarted` | 可能只回滚了一半 | 完成回滚（保留之后的编辑）后作废 |

- `applyStarted` 只能在全部校验通过、紧接着写本地数据时落盘，写完立即记为 `savingBase`，再核对 HEAD。提前记录或推迟确认，都会让收尾覆盖用户后来的编辑。
- 收尾时的回滚用同一套核对：一条记录里有写入前后两份快照都没有的内容，说明重启后又改过，保留现状。崩溃会留下新旧混合或缺少文件的记录，因此按字段核对，这些不算编辑。文件缺失时有的适配器会跳过整条记录，分不清是用户删除还是文件没换完，有文件的条目一律放回去。本机数据读不出来时无从判断，整体回滚。写入失败时当场进行的回滚不核对。
- 回滚不响应取消和暂停（`OperationToken.runUninterrupted`）。导出本机数据可以中途取消，而回滚前的核对也要导出：把取消当成“读不出来”会整体回滚，盖掉用户后来的编辑。
- 恢复历史与合并在上传之前先校验一次，不通过就作废，不能让其他设备收到本机拒绝的快照。上传期间本地数据可能又变了，写入前还要再校验一次；这时被拒绝的合并已经发布，按下文保存合并基准。
- 已发布版本在校验不通过、还没写本地数据时也会记下 `rollbackStarted`，并因回滚被同一项校验拒绝而停在这里。堆栈表明错误来自 `AppCloudSyncDataSource.apply` 的校验时，按未写本地数据收尾，保留之后的编辑；其余情况无法排除已经写过，完成回滚。
- 在写本地数据之前失败的操作当场清理；只有 HEAD 是否已提交无法确定时才留下 journal。
- 本地数据写完后，只有 HEAD 已被其他设备更新，或用户取消的是拉取，才当场撤回；其他错误保留已写入的数据，留下 journal 补存合并基准。
- 已发布但未应用的合并以恢复点作为合并基准，之后的合并因此不会误报冲突，也不会找回中断后删除的条目。恢复历史替换而不是合并本地数据，保留原基准。
- 恢复历史的预览保留到恢复成功；失败后再次确认仍要复核 HEAD，并重新读取本机数据。
- “清理旧备份并重新建立”在清空远端 namespace 之前先收尾，否则随后的推送无法判断中断的操作是否已发布。“删除云端备份”随即断开连接，不收尾，本地状态损坏时也能删除。

## 传输与后端能力

当前调度默认 Android 2 路/16 MiB 在途 payload，桌面 4 路/32 MiB；更保守的后端限制仍需遵守。暂停/取消阻止新任务，manifest/HEAD 的提交顺序保持串行。

后端读出的 revision 必须随存储字节变化，并应在只有元数据变化时保持不变：协调器跨请求比较它来判断其他写入者，服务端的元数据处理不能被当成远端前进；缺少内容级标签时才退回更粗的标签，代价是一次多余的冲突或重读。provider 的元数据级标签只用作条件请求的前提，已持久化的旧格式校验凭据仅在原标签未变时继续有效。

对象的校验凭据只由后端签发：上传、按 SHA-256 校验的读取与清单校验产出同一格式，上传器只持久化 `verifiedObjectProofs` 返回的凭据，不持久化 `putObject`/`readObject` 的原始 revision。凭据必须绑定本实例确实写入或校验过的字节；无法证明绑定时（如 WebDAV 的 PUT 响应缺少强 ETag）不签发，下次照常校验。手动备份模式的 WebDAV 也签发凭据，绑定读回内容时的 ETag；不带引号的 ETag（坚果云）只用来比较，弱 ETag 不算。凭据在核对、上传和拉取的过程中分批追加保存，失败或取消时也要落盘，否则下一次推送会把已传内容重新下载一遍；其中多数已不属于当前备份时，在上传完成后清理一次。本地记录最多 64 MiB（约 25 万个对象），写满后重新开始，代价只是再核对一次。

| 后端 | 维护约束 |
|---|---|
| OneDrive | 已有目录先只读解析，缺失时按明确的 fail 冲突语义创建并处理并发创建；复用分页 inventory；revision 取 `cTag`，上传后会自行变化的 `eTag` 只作 `If-Match`；HEAD 条件更新先核对 `cTag` 再用当时的 `eTag`，前提失败后重读核对、有限重试；模糊响应读回校验 |
| Google Drive | 授权审核未通过，新增连接入口暂时禁用；保留已保存连接、备份读取和后端实现。保持 `manualBackupOnly`，不把 version/headRevisionId 当作强 CAS；revision 取 `id:md5Checksum`，缺失 md5 时才退回含 version 的组合 |
| GitHub | 读取固定到一个 commit：文件按路径读原始内容，对象目录用非递归 tree 列出，不依赖整个仓库的递归 tree（超过 10 万条或 7 MB 会被截断）。对象通过 Git Database API 组织，tree 每 1000 个文件一批，commit/ref 一次发布，禁止逐文件 Contents API 替代原子提交。每次上传从新的暂存会话开始；中断前已传的 blob 凭核对凭据重新登记，建 tree 后读回目录，SHA 与大小不符就重新上传；目录列不出来时以 GitHub 接受 tree 为准，因为它会拒绝未知的 blob。404 要区分文件不存在与提交尚未同步到这台服务器，后者等待后重试，不能当作没有备份。首次推送在建分支前中断时，只含初始化提交的仓库仍视为空仓库 |
| WebDAV | 根据实际 ETag/条件写能力决定模式；能力不足或没有测试过时保持手动备份。保存与恢复连接只做只读验证，界面也没有测试写入能力的入口，所以应用里的 WebDAV 连接都按手动备份处理，不显示历史与删除；坚果云单并发，不自动合并或恢复历史。手动备份逐个对象读取、上传、再读回，只有凭据仍与清单中的 ETag 一致的对象可以跳过；断网、限流、登录失效或 503 时直接报错，不能退回逐个核对，那等于重新下载整份备份，只有服务器不让列目录时才退回。`objects` 里不是备份对象的文件与子目录（如坚果云的冲突副本）一律忽略 |
| WebDAV 远端维护 | 不执行自动 GC；缺少可证明安全的删除协调时不能猜测共享对象已无引用。删除整个备份时先核对两次清单，再先删 HEAD、后按 `If-Match` 删其余文件 |

单个文件超过大小限制（上传前的本地检查或 HTTP 413）归为 `payloadTooLarge`，只有服务端明确表示空间已满（WebDAV 与 OneDrive 的 HTTP 507、Google Drive 的存储配额错误）才归为 `quota`；两者的提示文案不同，不能互相替代。503 不分服务，都与限流共用“云存储繁忙或请求过于频繁”的提示：坚果云用它表示请求限额已用完，其他服务用它表示暂时过载。

重试须区分不可变对象与可变提交；429、Retry-After、响应丢失、409/412 等保留原始错误与上下文。不能盲目重放 HEAD 提交，只有重读确认内容 revision 未变时才能换用新的条件令牌重试。

保存连接仅保存并验证配置，不自动上传、下载、恢复或续跑待处理操作。OAuth/账户凭据和设备专属状态不进备份；本地图库图像字节不参与云备份。

固定词使用记录（`fixed-tag-usage`）是图库范围内的独立同步项，默认开启：usage 记录携带图片内容 SHA-256 与固定词快照指纹，snapshot 记录按指纹保存快照本体并跨图片去重，不含路径、账号或图片字节。

启动时立即开始恢复已保存连接，账号信息先于网络校验显示，首次恢复期间不显示重复登录入口；无已保存连接时不得重建正在编辑的设置表单。已连接时的前台刷新保留 Dashboard，首次恢复只读取一次 HEAD，成功后清除先前失败状态。自动上传、自动拉取仍未启用。

手动操作遇到已开始的前台连接检查时，等待该检查结束后继续，不把后台检查误报为重复同步；等待期间拒绝重复手动提交，检查失败保留原始错误。取消或断开连接后不得启动尚在等待的备份。

### 云端文件数量

旧备份的文件不会自动清理，云端文件会远多于当前备份。文件再多也不能阻止推送、拉取或中断后重新推送：

- OneDrive 逐页处理清单；Google Drive 也逐页读取，但把所有文件的元数据留在内存里；WebDAV 与 GitHub 一次返回整个目录，边接收边解析，不整份缓冲。坚果云每次最多返回 750 个条目，沿响应的 `Link: …; rel="next"` 读取后续页：每页收完才并入，重试因此不会重复计入；只取链接里的查询参数，凭据不会发往别的地址。
- 响应上限仍然保留：整份返回的清单 64 MiB，OneDrive 与 WebDAV 的分页清单 2000 页，Google Drive 1000 页（每页最多 1000 个文件），WebDAV 单个条目 64 KiB，单页、单个对象、清单文件与 HEAD 不变。上限只用于拒绝异常响应，不能成为备份的文件数上限。
- WebDAV 与 OneDrive 通过 `locateCloudObjects` 查找对象：先读清单；读到的文件超过 `max(10000, 所需对象数 × 40)`，或清单过大、中断、损坏、服务端返回 5xx 时，改为按名称逐个查询当前备份用到的对象。GitHub 的对象目录列不全或列不出来时，有凭据的对象直接登记，其余的上传前先按路径查一次。鉴权失败、限流与重复条目不能靠逐个查询绕过，读到清单中途才出现时也一样。
- GitHub 的快照目录列不全时，历史列表直接报错：被截掉的是最新的几份，不能当作完整的历史显示。
- 逐个查询、核对与 WebDAV 删除都走有界调度，核对进度逐个上报。
- 坚果云免费账号每 30 分钟限 600 次请求，超出后返回 503。大备份需要分几次推送，每次都要接着上次的进度，界面提示稍后重试。
- 发送超时按请求体大小放宽（30 秒加每 16 KiB 1 秒），慢速上行不会因单个对象较大而反复失败。响应接收中途断开按网络错误重试。

## 验证方式

日常修改优先运行受影响测试；下面的目录用于限定云同步范围：

~~~powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/test_affected.ps1 -Path "lib/core/cloud_sync,lib/data/cloud_sync,lib/presentation/providers/cloud_sync,lib/presentation/screens/cloud_sync"
~~~

协议、并发、恢复或性能变化时使用有总时限的基准入口：

~~~powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/run_cloud_sync_benchmark.ps1
~~~

该脚本默认包含 production 1 GiB round trip、补充 N/C 场景、provider contract（含 5 万个旧文件的目录）和进程内存采样，最多 600 秒。报告默认写入 `tool/.tmp/cloud-sync-benchmark/report.json`，不提交；不要为纯文档修改默认执行该基准。

改动列目录、核对、上传会话或打包时，另外用 `-ManyFiles` 让四种后端各完成一次由 5 万个独立文件组成的备份，包括中断后重新推送、再次推送和拉取；WebDAV 分普通服务器与坚果云两种行为各跑一次：

~~~powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/run_cloud_sync_benchmark.ps1 -ManyFiles
~~~

判断结果时区分：

- **逻辑指标**：对象复用、source open/hash 次数、网络/磁盘字节、请求数、在途预算。
- **进程指标**：实际 WorkingSet/RSS、峰值及采样范围；不能用调度器预留字节替代。
- **测试后端**：fake provider 和 loopback 证明其断言覆盖的协议行为，不证明公网服务的延迟、配额或账号兼容性。
- **真实服务**：按用户已明确授权的范围在隔离目标验证，记录账号类型、服务版本、场景、请求与结果；历史文档中的授权描述或通过结论不构成本次执行证据。

本地化变化后重新生成 ARB 输出并运行相关本地化测试；UI 自动化按 [运行验收技能](../.agents/skills/aaalice-runtime-verify/SKILL.md) 执行。所有检查仅报告本次实际结果。
